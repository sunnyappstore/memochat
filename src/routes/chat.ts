import { Router } from 'express';
import { z } from 'zod';
import { BillingService } from '../billing/service.js';
import { IMemoryStore } from '../db/store.js';
import {
  MultimodalProcessor,
  inferAttachmentKind,
  mergeMessageWithAttachments,
} from '../llm/multimodal.js';
import { LLMProviderError, LLMRouter } from '../llm/router.js';
import { buildChatMessages } from '../memory/promptBuilder.js';
import { MemoryRetrievalService } from '../memory/retrieval.js';
import { AsyncMemoryWorker } from '../memory/worker.js';
import { requireAuth, requireTenantAccess } from '../middleware/auth.js';
import { isValidTimezone, resolveTimezone } from '../reminders/timezone.js';
import { CloudflareR2VaultService } from '../storage/r2Vault.js';

const AttachmentSchema = z.object({
  kind: z.enum(['audio', 'image', 'pdf']).optional(),
  mimeType: z.string().min(3).max(100),
  dataBase64: z.string().min(10),
  filename: z.string().max(180).optional(),
});

const ChatRequestSchema = z
  .object({
    conversationId: z.string().optional(),
    message: z.string().max(4000).optional().default(''),
    attachments: z.array(AttachmentSchema).max(3).optional().default([]),
    provider: z.enum(['gemini', 'self-hosted']).default('gemini'),
    stream: z.boolean().default(true),
    timezone: z.string().max(64).optional(),
  })
  .refine((d) => d.message.trim().length > 0 || d.attachments.length > 0, {
    message: 'Either message text or at least one attachment is required',
  });

export function createChatRouter(deps: {
  store: IMemoryStore;
  router: LLMRouter;
  retrieval: MemoryRetrievalService;
  worker: AsyncMemoryWorker;
  multimodal?: MultimodalProcessor;
  vault?: CloudflareR2VaultService;
  billing?: BillingService;
}) {
  const api = Router();
  const { store, router, retrieval, worker, multimodal, vault, billing } = deps;

  api.get('/users/:userId/conversations', requireAuth, requireTenantAccess, async (req, res) => {
    const conversations = await store.listConversations(req.params.userId);
    res.json({ conversations });
  });

  api.post('/users/:userId/conversations', requireAuth, requireTenantAccess, async (req, res) => {
    const user = await store.getUser(req.params.userId);
    if (!user) return res.status(404).json({ error: 'User not found' });
    const title = typeof req.body?.title === 'string' ? req.body.title : 'New Conversation';
    const conversation = await store.createConversation(user.id, title);
    return res.status(201).json({ conversation });
  });

  api.get(
    '/users/:userId/conversations/:conversationId/messages',
    requireAuth,
    requireTenantAccess,
    async (req, res) => {
      const { userId, conversationId } = req.params;
      const conv = await store.getConversation(conversationId, userId);
      if (!conv) return res.status(404).json({ error: 'Conversation not found' });
      const messages = await store.getMessages(conversationId, userId, 100);
      return res.json({ conversation: conv, messages });
    }
  );

  api.post('/media/analyze', requireAuth, async (req, res) => {
    const parsed = AttachmentSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({ error: 'Invalid media payload', details: parsed.error.flatten() });
    }
    if (!multimodal) {
      return res.status(503).json({ error: 'Multimodal processor unavailable' });
    }
    try {
      const result = await multimodal.processAttachment({
        ...parsed.data,
        kind: parsed.data.kind ?? inferAttachmentKind(parsed.data.mimeType),
      });
      return res.json({ media: result });
    } catch (err) {
      if (err instanceof LLMProviderError) {
        return res.status(err.statusCode).json({ error: err.message, code: err.code });
      }
      return res.status(500).json({
        error: err instanceof Error ? err.message : 'Media processing failed',
      });
    }
  });

  api.post('/chat', requireAuth, async (req, res) => {
    const parsed = ChatRequestSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({ error: 'Invalid request', details: parsed.error.flatten() });
    }

    const userId = req.authUser!.sub;
    const { attachments, provider, stream, timezone } = parsed.data;
    let message = parsed.data.message.trim();
    const user = await store.getUser(userId);
    if (!user) return res.status(404).json({ error: 'Authenticated user not found' });
    if (user.isSuspended) {
      return res.status(403).json({
        error: 'Your account has been suspended. Please contact support.',
        code: 'ACCOUNT_SUSPENDED',
      });
    }

    const userTz = resolveTimezone(timezone, user.timezone);
    if (isValidTimezone(timezone) && timezone.trim() !== user.timezone) {
      await store.updateUserTimezone(userId, timezone.trim()).catch(() => undefined);
    }

    if (billing) {
      const quota = await billing.checkQuota(userId, 'messages');
      if (!quota.allowed) {
        return res.status(402).json({
          error: quota.reason,
          code: 'QUOTA_EXCEEDED',
          quota,
        });
      }
    }

    if (attachments.length > 0) {
      if (!multimodal) {
        return res.status(503).json({ error: 'Multimodal processor not configured' });
      }
      try {
        const processed = await multimodal.processMany(
          attachments.map((a) => ({
            ...a,
            kind: a.kind ?? inferAttachmentKind(a.mimeType),
          }))
        );
        if (vault) {
          for (let i = 0; i < attachments.length; i++) {
            const att = attachments[i];
            const proc = processed[i];
            await vault
              .uploadBase64({
                userId,
                filename: att.filename || `attachment-${i + 1}`,
                mimeType: att.mimeType,
                dataBase64: att.dataBase64,
                extractedSummary: proc?.extractedText ?? '',
              })
              .catch(() => undefined);
          }
        }
        message = mergeMessageWithAttachments(message, processed);
      } catch (err) {
        if (err instanceof LLMProviderError) {
          return res.status(err.statusCode).json({ error: err.message, code: err.code });
        }
        return res.status(500).json({
          error: err instanceof Error ? err.message : 'Attachment processing failed',
        });
      }
    }

    let conversation = parsed.data.conversationId
      ? await store.getConversation(parsed.data.conversationId, userId)
      : null;

    if (!conversation) {
      conversation = await store.createConversation(userId);
    }

    const startedAt = Date.now();
    const recentHistory = await store.getMessages(conversation.id, userId, 12);
    const retrievalRes = await retrieval.retrieveWithContext(userId, message, { topK: 6 });
    const activeReminders = await store.listReminders(userId, false);
    const storedFiles = await store.listStoredFiles(userId);

    const userMsg = await store.addMessage({
      conversationId: conversation.id,
      userId,
      role: 'user',
      content: message,
    });

    const llmMessages = buildChatMessages({
      user,
      retrievedMemories: retrievalRes.memories,
      retrievedEntities: retrievalRes.entities,
      activeReminders,
      storedFiles,
      recentHistory,
      rollingSummary: conversation.rollingSummary,
      currentUserMessage: message,
      timezone: userTz,
    });

    if (stream) {
      res.setHeader('Content-Type', 'text/event-stream');
      res.setHeader('Cache-Control', 'no-cache');
      res.setHeader('Connection', 'keep-alive');
      res.flushHeaders?.();

      const sendEvent = (event: string, data: unknown) => {
        res.write(`event: ${event}\ndata: ${JSON.stringify(data)}\n\n`);
      };

      sendEvent('meta', {
        conversationId: conversation.id,
        userMessage: userMsg,
        retrievedMemories: retrievalRes.memories,
        retrievedEntities: retrievalRes.entities,
        cacheHit: retrievalRes.cacheHit,
      });

      try {
        const result = await router.generate({
          provider,
          messages: llmMessages,
          onToken: (token) => sendEvent('token', { token }),
        });

        const latencyMs = Date.now() - startedAt;
        const assistantMsg = await store.addMessage({
          conversationId: conversation.id,
          userId,
          role: 'assistant',
          content: result.text,
          provider: result.providerUsed,
          latencyMs,
          retrievedMemoryIds: retrievalRes.memories.map((r) => r.memory.id),
        });

        const extractionJob = {
          userId,
          conversationId: conversation.id,
          userMessage: message,
          assistantMessage: result.text,
          provider,
          timezone: userTz,
        };
        if (process.env.VERCEL) {
          await worker.processImmediately(extractionJob);
        } else {
          worker.enqueue(extractionJob);
        }

        sendEvent('done', {
          conversationId: conversation.id,
          assistantMessage: assistantMsg,
          providerUsed: result.providerUsed,
          latencyMs,
          memoryExtractionQueued: true,
        });
        res.end();
      } catch (err) {
        const code = err instanceof LLMProviderError ? err.code : 'GENERATION_FAILED';
        sendEvent('error', {
          code,
          message: err instanceof Error ? err.message : 'Generation failed',
        });
        res.end();
      }
      return;
    }

    // Standard JSON mode for mobile SDKs
    try {
      const result = await router.generate({
        provider,
        messages: llmMessages,
      });
      const latencyMs = Date.now() - startedAt;

      const assistantMsg = await store.addMessage({
        conversationId: conversation.id,
        userId,
        role: 'assistant',
        content: result.text,
        provider: result.providerUsed,
        latencyMs,
        retrievedMemoryIds: retrievalRes.memories.map((r) => r.memory.id),
      });

      const extractionJob = {
        userId,
        conversationId: conversation.id,
        userMessage: message,
        assistantMessage: result.text,
        provider,
      };
      if (process.env.VERCEL) {
        await worker.processImmediately(extractionJob);
      } else {
        worker.enqueue(extractionJob);
      }

      return res.json({
        conversationId: conversation.id,
        userMessage: userMsg,
        assistantMessage: assistantMsg,
        retrievedMemories: retrievalRes.memories,
        retrievedEntities: retrievalRes.entities,
        cacheHit: retrievalRes.cacheHit,
        providerUsed: result.providerUsed,
        latencyMs,
        memoryExtractionQueued: true,
      });
    } catch (err) {
      if (err instanceof LLMProviderError) {
        return res.status(err.statusCode).json({ error: err.message, code: err.code });
      }
      return res.status(500).json({
        error: err instanceof Error ? err.message : 'Generation failed',
        code: 'GENERATION_FAILED',
      });
    }
  });

  // Google Play AI-Generated Content Policy: user report/flag endpoint for AI responses
  const ReportAiSchema = z.object({
    messageId: z.string().max(120).optional(),
    conversationId: z.string().max(120).optional(),
    reason: z.string().min(2).max(120),
    details: z.string().max(1000).optional().default(''),
    snippet: z.string().max(500).optional().default(''),
  });

  api.post('/chat/report', requireAuth, async (req, res) => {
    const parsed = ReportAiSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({ error: 'Invalid report payload', details: parsed.error.flatten() });
    }
    const reportId = `rpt_${Date.now()}`;
    console.warn('[AI_CONTENT_REPORT]', {
      reportId,
      userId: req.authUser?.sub,
      messageId: parsed.data.messageId ?? null,
      conversationId: parsed.data.conversationId ?? null,
      reason: parsed.data.reason,
      details: parsed.data.details,
      snippet: parsed.data.snippet.slice(0, 200),
      reportedAt: new Date().toISOString(),
    });
    return res.status(201).json({ reported: true, reportId });
  });

  return api;
}
