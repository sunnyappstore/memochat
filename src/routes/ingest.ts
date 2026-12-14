import { Router } from 'express';
import { z } from 'zod';
import { UrlIngestionService } from '../llm/ingestion.js';
import { requireAuth, requireTenantAccess } from '../middleware/auth.js';

const IngestUrlSchema = z.object({
  url: z.string().url().max(2000),
  note: z.string().max(400).optional().default(''),
  provider: z.enum(['gemini', 'self-hosted']).optional().default('gemini'),
});

export function createIngestRouter(deps: { ingestion: UrlIngestionService }) {
  const api = Router();
  const { ingestion } = deps;

  api.post('/users/:userId/ingest/url', requireAuth, requireTenantAccess, async (req, res) => {
    const parsed = IngestUrlSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({ error: 'Invalid URL payload', details: parsed.error.flatten() });
    }
    try {
      const result = await ingestion.ingestUrl({
        userId: req.params.userId,
        url: parsed.data.url,
        note: parsed.data.note,
        provider: parsed.data.provider,
      });
      return res.status(201).json({ ingested: result });
    } catch (err) {
      return res.status(422).json({
        error: err instanceof Error ? err.message : 'URL ingestion failed',
      });
    }
  });

  return api;
}
