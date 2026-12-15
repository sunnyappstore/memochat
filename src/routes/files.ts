import { Router } from 'express';
import { z } from 'zod';
import { BillingService } from '../billing/service.js';
import { SemanticMemoryCache } from '../cache/memoryCache.js';
import { IMemoryStore } from '../db/store.js';
import { IEmbeddingProvider } from '../llm/embeddings.js';
import { MultimodalProcessor, inferAttachmentKind } from '../llm/multimodal.js';
import { requireAuth, requireTenantAccess } from '../middleware/auth.js';
import { CloudflareR2VaultService } from '../storage/r2Vault.js';

const UploadFileSchema = z.object({
  filename: z.string().min(1).max(180),
  mimeType: z.string().min(3).max(100),
  dataBase64: z.string().min(8),
  analyzeWithAI: z.boolean().optional().default(true),
  saveAsMemory: z.boolean().optional().default(true),
});

export function createFilesRouter(deps: {
  store: IMemoryStore;
  vault: CloudflareR2VaultService;
  multimodal: MultimodalProcessor;
  embedder: IEmbeddingProvider;
  cache: SemanticMemoryCache;
  billing?: BillingService;
}) {
  const api = Router();
  const { store, vault, multimodal, embedder, cache, billing } = deps;

  api.get('/users/:userId/files', requireAuth, requireTenantAccess, async (req, res) => {
    const files = await store.listStoredFiles(req.params.userId);
    const enriched = await Promise.all(
      files.map(async (f) => ({
        ...f,
        downloadUrl: await vault.getDownloadUrl(f),
      }))
    );
    res.json({ files: enriched, vault: vault.getStatus() });
  });

  api.post('/users/:userId/files', requireAuth, requireTenantAccess, async (req, res) => {
    const parsed = UploadFileSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({ error: 'Invalid file upload payload', details: parsed.error.flatten() });
    }

    const { userId } = req.params;
    const { filename, mimeType, dataBase64, analyzeWithAI, saveAsMemory } = parsed.data;
    if (billing) {
      const incomingBytes = Buffer.byteLength(dataBase64, 'base64');
      const quota = await billing.checkQuota(userId, 'vault', incomingBytes);
      if (!quota.allowed) {
        return res.status(402).json({
          error: quota.reason,
          code: 'QUOTA_EXCEEDED',
          quota,
        });
      }
    }
    let extractedSummary = '';

    if (analyzeWithAI && multimodal.isConfigured()) {
      try {
        const processed = await multimodal.processAttachment({
          kind: inferAttachmentKind(mimeType),
          mimeType,
          dataBase64,
          filename,
        });
        extractedSummary = processed.extractedText;
      } catch (err) {
        console.warn('[FilesRouter] AI analysis skipped/failed:', err instanceof Error ? err.message : err);
      }
    }

    const stored = await vault.uploadBase64({
      userId,
      filename,
      mimeType,
      dataBase64,
      extractedSummary,
    });

    let memoryCreated = null;
    if (saveAsMemory && extractedSummary.trim()) {
      const memContent = `Saved file "${stored.filename}": ${extractedSummary.slice(0, 260)}`;
      const embedding = await embedder.embed(memContent);
      const created = await store.createMemory({
        userId,
        category: 'fact',
        memoryType: 'semantic',
        content: memContent,
        embedding,
        importance: 0.85,
      });
      await cache.invalidateUser(userId);
      const { embedding: _e, ...pub } = created;
      memoryCreated = pub;
    }

    const downloadUrl = await vault.getDownloadUrl(stored);
    return res.status(201).json({
      file: { ...stored, downloadUrl },
      memoryCreated,
    });
  });

  api.get('/users/:userId/files/:fileId/download', requireAuth, requireTenantAccess, async (req, res) => {
    const file = await store.getStoredFile(req.params.fileId, req.params.userId);
    if (!file) return res.status(404).json({ error: 'File not found' });

    if (file.storageBackend === 'cloudflare-r2') {
      const signedUrl = await vault.getDownloadUrl(file);
      return res.redirect(302, signedUrl);
    }

    const buf = await vault.readLocalBuffer(file);
    if (!buf) return res.status(404).json({ error: 'File binary unavailable on local vault' });
    res.setHeader('Content-Type', file.mimeType);
    res.setHeader('Content-Disposition', `inline; filename="${file.filename.replace(/"/g, '')}"`);
    return res.send(buf);
  });

  api.delete('/users/:userId/files/:fileId', requireAuth, requireTenantAccess, async (req, res) => {
    const deleted = await vault.deleteFile(req.params.fileId, req.params.userId);
    if (!deleted) return res.status(404).json({ error: 'File not found' });
    return res.json({ deleted: true, fileId: req.params.fileId });
  });

  return api;
}
