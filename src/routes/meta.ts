import { Router } from 'express';
import { BillingService } from '../billing/service.js';
import { SemanticMemoryCache } from '../cache/memoryCache.js';
import { TelegramClient, WhatsAppClient } from '../channels/messaging.js';
import { IMemoryStore } from '../db/store.js';
import { IEmbeddingProvider } from '../llm/embeddings.js';
import { MultimodalProcessor } from '../llm/multimodal.js';
import { LLMRouter } from '../llm/router.js';
import { AsyncMemoryWorker } from '../memory/worker.js';
import { requireAuth, requireTenantAccess } from '../middleware/auth.js';
import { ReminderSchedulerService } from '../reminders/scheduler.js';
import { CloudflareR2VaultService } from '../storage/r2Vault.js';

export function createMetaRouter(deps: {
  store: IMemoryStore;
  router: LLMRouter;
  embedder: IEmbeddingProvider;
  cache: SemanticMemoryCache;
  worker: AsyncMemoryWorker;
  scheduler?: ReminderSchedulerService;
  multimodal?: MultimodalProcessor;
  telegram?: TelegramClient;
  whatsapp?: WhatsAppClient;
  vault?: CloudflareR2VaultService;
  billing?: BillingService;
}) {
  const api = Router();
  const {
    store,
    router,
    embedder,
    cache,
    worker,
    scheduler,
    multimodal,
    telegram,
    whatsapp,
    vault,
    billing,
  } = deps;

  api.get('/health', (_req, res) => {
    res.json({
      status: 'ok',
      version: '2.2.0-second-brain',
      storageMode: store.mode,
      vault: vault?.getStatus() ?? null,
      cache: cache.getStats(),
      worker: worker.getTelemetry(),
      reminders: scheduler?.getTelemetry() ?? null,
      multimodalConfigured: multimodal?.isConfigured() ?? false,
      channels: {
        telegramConfigured: telegram?.isConfigured() ?? false,
        whatsappConfigured: whatsapp?.isConfigured() ?? false,
      },
      billing: billing?.getStatus() ?? null,
      mcpEndpoint: '/api/mcp',
      embeddingProvider: embedder.name,
      llm: router.getStatus(),
      timestamp: new Date().toISOString(),
    });
  });

  api.get('/users/:userId/notifications', requireAuth, requireTenantAccess, async (req, res) => {
    const userId = req.params.userId;
    const sub = await store.getSubscription(userId);
    const isPro = Boolean(sub && sub.plan !== 'free' && sub.status === 'active');
    const broadcasts = await store.listAdminBroadcasts(50);
    const notifications = broadcasts
      .filter((b) => b.target === 'all' || (b.target === 'pro' ? isPro : !isPro))
      .map((b) => ({
        id: b.id,
        target: b.target,
        message: b.message,
        createdAt: b.createdAt,
      }));
    res.json({ notifications });
  });

  // Prometheus-compatible observability endpoint
  api.get('/metrics', (_req, res) => {
    const c = cache.getStats();
    const w = worker.getTelemetry();
    const lines = [
      '# HELP memokernel_cache_hits_total Total semantic memory cache hits',
      '# TYPE memokernel_cache_hits_total counter',
      `memokernel_cache_hits_total ${c.hits}`,
      '# HELP memokernel_cache_misses_total Total semantic memory cache misses',
      '# TYPE memokernel_cache_misses_total counter',
      `memokernel_cache_misses_total ${c.misses}`,
      '# HELP memokernel_worker_pending Current pending memory extraction jobs',
      '# TYPE memokernel_worker_pending gauge',
      `memokernel_worker_pending ${w.pending}`,
      '# HELP memokernel_worker_completed_total Total completed memory extraction jobs',
      '# TYPE memokernel_worker_completed_total counter',
      `memokernel_worker_completed_total ${w.completedTotal}`,
      '# HELP memokernel_worker_failed_total Total failed memory extraction jobs',
      '# TYPE memokernel_worker_failed_total counter',
      `memokernel_worker_failed_total ${w.failedTotal}`,
    ];
    res.setHeader('Content-Type', 'text/plain; version=0.0.4; charset=utf-8');
    res.send(lines.join('\n') + '\n');
  });

  // OpenAPI 3.1 spec for iOS (Swift), Android (Kotlin), and Ops clients
  api.get('/openapi.json', (_req, res) => {
    res.json({
      openapi: '3.1.0',
      info: {
        title: 'MemoKernel Enterprise Persistent Memory API',
        version: '2.0.0',
        description:
          'Production multi-tenant persistent memory AI backend with Bearer JWT authentication, pgvector HNSW retrieval, entity knowledge graphs, episodic-to-semantic compaction, and GDPR erasure.',
      },
      components: {
        securitySchemes: {
          bearerAuth: {
            type: 'http',
            scheme: 'bearer',
            bearerFormat: 'JWT',
          },
        },
      },
      security: [{ bearerAuth: [] }],
      paths: {
        '/api/auth/register': {
          post: {
            security: [],
            summary: 'Register a new user account and receive a Bearer JWT',
          },
        },
        '/api/auth/login': {
          post: {
            security: [],
            summary: 'Authenticate with email/password and receive a Bearer JWT',
          },
        },
        '/api/auth/me': {
          get: { summary: 'Get authenticated user profile' },
          delete: { summary: 'GDPR Article 17 Right to be Forgotten — permanently purge all user data' },
        },
        '/api/chat': {
          post: {
            summary: 'Send chat message with automatic memory + knowledge graph retrieval & async extraction (SSE or JSON)',
          },
        },
        '/api/users/{userId}/memories': {
          get: { summary: 'List memories, knowledge graph entities, and audit logs for authenticated user' },
          post: { summary: 'Explicitly create a persistent memory' },
        },
        '/api/users/{userId}/memories/compact': {
          post: { summary: 'Consolidate episodic memories into durable semantic profile memories' },
        },
        '/api/users/{userId}/memories/{memoryId}': {
          patch: { summary: 'Edit a stored memory (re-embeds automatically and invalidates cache)' },
          delete: { summary: 'Soft-delete a user memory' },
        },
        '/api/users/{userId}/reminders': {
          get: { summary: 'List active/past reminders and delivered notifications for user' },
          post: { summary: 'Create and schedule a proactive reminder (one-time or recurring)' },
        },
        '/api/users/{userId}/reminders/{reminderId}/snooze': {
          post: { summary: 'Snooze an active reminder by N minutes' },
        },
        '/api/users/{userId}/reminders/{reminderId}/complete': {
          post: { summary: 'Mark a reminder as completed' },
        },
        '/api/media/analyze': {
          post: { summary: 'Transcribe voice notes (Bengali/Banglish/English) or OCR images & PDFs' },
        },
        '/api/webhooks/telegram': {
          post: { security: [], summary: 'Telegram Bot API incoming webhook (text, voice, photo, document)' },
        },
        '/api/webhooks/whatsapp': {
          get: { security: [], summary: 'WhatsApp Cloud API webhook verification challenge' },
          post: { security: [], summary: 'WhatsApp Cloud API incoming messages webhook' },
        },
        '/api/users/{userId}/channels/link': {
          post: { summary: 'Link a Telegram or WhatsApp account to sync with this MemoKernel user' },
        },
        '/api/users/{userId}/files': {
          get: { summary: 'List original files stored in Cloudflare R2 Vault with presigned URLs' },
          post: { summary: 'Upload file to Cloudflare R2 Vault with optional Gemini OCR/transcription' },
        },
        '/api/users/{userId}/ingest/url': {
          post: { summary: 'Fetch, summarize, and save any Web URL or YouTube video into memory' },
        },
        '/api/mcp': {
          post: { summary: 'MCP JSON-RPC 2.0 Server (connect Claude, ChatGPT, or coding agents)' },
        },
        '/api/billing/plans': {
          get: { security: [], summary: 'List subscription plans and RevenueCat mobile billing status' },
        },
        '/api/billing/revenuecat/webhook': {
          post: { security: [], summary: 'RevenueCat webhook receiver for Google Play & App Store subscriptions' },
        },
        '/api/metrics': {
          get: { security: [], summary: 'Prometheus text metrics endpoint' },
        },
      },
    });
  });

  return api;
}
