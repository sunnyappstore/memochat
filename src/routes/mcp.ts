import { Router } from 'express';
import { SemanticMemoryCache } from '../cache/memoryCache.js';
import { config } from '../config.js';
import { IMemoryStore } from '../db/store.js';
import { IEmbeddingProvider } from '../llm/embeddings.js';
import { UrlIngestionService } from '../llm/ingestion.js';
import { MemoryRetrievalService } from '../memory/retrieval.js';
import { requireAuth } from '../middleware/auth.js';
import { ReminderSchedulerService } from '../reminders/scheduler.js';
import { CloudflareR2VaultService } from '../storage/r2Vault.js';
import { MemoryCategory, ReminderRecurrence } from '../types/index.js';

const MCP_TOOLS = [
  {
    name: 'search_memories',
    description:
      'Search the authenticated user’s persistent MemoKernel memories and knowledge graph using hybrid vector + recency + importance ranking.',
    inputSchema: {
      type: 'object',
      properties: {
        query: { type: 'string', description: 'Natural language search query (English, Bengali, or Banglish)' },
        topK: { type: 'number', description: 'Number of memories to return (default 6)' },
      },
      required: ['query'],
    },
  },
  {
    name: 'save_memory',
    description: 'Save a new persistent fact, preference, goal, constraint, or note to MemoKernel.',
    inputSchema: {
      type: 'object',
      properties: {
        content: { type: 'string', description: 'Atomic memory content to remember' },
        category: {
          type: 'string',
          enum: ['fact', 'preference', 'goal', 'episodic', 'constraint'],
        },
        importance: { type: 'number', description: 'Importance from 0.0 to 1.0 (default 0.8)' },
      },
      required: ['content'],
    },
  },
  {
    name: 'list_reminders',
    description: 'List upcoming and active reminders for the authenticated user.',
    inputSchema: {
      type: 'object',
      properties: {
        includeInactive: { type: 'boolean' },
      },
    },
  },
  {
    name: 'create_reminder',
    description: 'Schedule a proactive one-time or recurring reminder.',
    inputSchema: {
      type: 'object',
      properties: {
        title: { type: 'string' },
        notes: { type: 'string' },
        dueAt: { type: 'string', description: 'ISO-8601 timestamp' },
        recurrence: { type: 'string', enum: ['none', 'daily', 'weekly', 'monthly'] },
      },
      required: ['title', 'dueAt'],
    },
  },
  {
    name: 'list_files',
    description: 'List files stored in the user’s Cloudflare R2 File Vault along with download URLs and AI summaries.',
    inputSchema: {
      type: 'object',
      properties: {},
    },
  },
  {
    name: 'ingest_url',
    description: 'Fetch, summarize, and save any web URL or YouTube video into the user’s MemoKernel memory.',
    inputSchema: {
      type: 'object',
      properties: {
        url: { type: 'string' },
        note: { type: 'string' },
      },
      required: ['url'],
    },
  },
];

export interface McpRequest {
  jsonrpc?: string;
  id?: string | number | null;
  method?: string;
  params?: Record<string, unknown>;
}

export async function handleMcpRpc(
  userId: string,
  rpc: McpRequest,
  deps: {
    store: IMemoryStore;
    retrieval: MemoryRetrievalService;
    embedder: IEmbeddingProvider;
    scheduler: ReminderSchedulerService;
    vault: CloudflareR2VaultService;
    ingestion: UrlIngestionService;
    cache: SemanticMemoryCache;
  }
) {
  const id = rpc.id ?? null;
  const method = rpc.method ?? '';

  if (method === 'initialize') {
    return {
      jsonrpc: '2.0',
      id,
      result: {
        protocolVersion: '2024-11-05',
        capabilities: { tools: {} },
        serverInfo: {
          name: 'memokernel-mcp-server',
          version: '2.2.0',
        },
      },
    };
  }

  if (method === 'notifications/initialized' || method === 'ping') {
    return { jsonrpc: '2.0', id, result: {} };
  }

  if (method === 'tools/list') {
    return {
      jsonrpc: '2.0',
      id,
      result: { tools: MCP_TOOLS },
    };
  }

  if (method === 'tools/call') {
    const toolName = String(rpc.params?.name ?? '');
    const args = (rpc.params?.arguments ?? {}) as Record<string, unknown>;

    try {
      let payload: unknown;

      if (toolName === 'search_memories') {
        const query = String(args.query ?? '').trim();
        const topK = Number(args.topK) || 6;
        payload = await deps.retrieval.retrieveWithContext(userId, query, { topK });
      } else if (toolName === 'save_memory') {
        const content = String(args.content ?? '').trim();
        const category = (args.category as MemoryCategory) ?? 'fact';
        const importance = typeof args.importance === 'number' ? args.importance : 0.8;
        const embedding = await deps.embedder.embed(content);
        const created = await deps.store.createMemory({
          userId,
          category,
          memoryType: category === 'episodic' ? 'episodic' : 'semantic',
          content,
          embedding,
          importance,
        });
        await deps.cache.invalidateUser(userId);
        const { embedding: _e, ...pub } = created;
        payload = { saved: true, memory: pub };
      } else if (toolName === 'list_reminders') {
        const includeInactive = Boolean(args.includeInactive);
        payload = { reminders: await deps.store.listReminders(userId, includeInactive) };
      } else if (toolName === 'create_reminder') {
        const reminder = await deps.scheduler.createAndSchedule({
          userId,
          title: String(args.title ?? '').trim(),
          notes: String(args.notes ?? ''),
          dueAt: String(args.dueAt ?? ''),
          timezone: config.DEFAULT_TIMEZONE,
          recurrence: (args.recurrence as ReminderRecurrence) ?? 'none',
          channel: 'web',
        });
        payload = { scheduled: true, reminder };
      } else if (toolName === 'list_files') {
        const files = await deps.store.listStoredFiles(userId);
        const enriched = await Promise.all(
          files.map(async (f) => ({ ...f, downloadUrl: await deps.vault.getDownloadUrl(f) }))
        );
        payload = { files: enriched, vault: deps.vault.getStatus() };
      } else if (toolName === 'ingest_url') {
        payload = await deps.ingestion.ingestUrl({
          userId,
          url: String(args.url ?? ''),
          note: String(args.note ?? ''),
        });
      } else {
        return {
          jsonrpc: '2.0',
          id,
          error: { code: -32601, message: `Unknown MCP tool: ${toolName}` },
        };
      }

      return {
        jsonrpc: '2.0',
        id,
        result: {
          content: [{ type: 'text', text: JSON.stringify(payload, null, 2) }],
        },
      };
    } catch (err) {
      return {
        jsonrpc: '2.0',
        id,
        result: {
          isError: true,
          content: [
            {
              type: 'text',
              text: err instanceof Error ? err.message : 'MCP tool execution failed',
            },
          ],
        },
      };
    }
  }

  return {
    jsonrpc: '2.0',
    id,
    error: { code: -32601, message: `Unsupported MCP method: ${method}` },
  };
}

export function createMcpRouter(deps: {
  store: IMemoryStore;
  retrieval: MemoryRetrievalService;
  embedder: IEmbeddingProvider;
  scheduler: ReminderSchedulerService;
  vault: CloudflareR2VaultService;
  ingestion: UrlIngestionService;
  cache: SemanticMemoryCache;
}) {
  const api = Router();

  api.post('/mcp', requireAuth, async (req, res) => {
    const userId = req.authUser!.sub;
    const response = await handleMcpRpc(userId, req.body as McpRequest, deps);
    return res.json(response);
  });

  api.get('/mcp/info', requireAuth, (_req, res) => {
    res.json({
      protocol: 'MCP JSON-RPC 2.0 (Streamable HTTP)',
      endpoint: `${config.APP_BASE_URL.replace(/\/$/, '')}/api/mcp`,
      authHeader: 'Authorization: Bearer <your_memokernel_jwt>',
      tools: MCP_TOOLS.map((t) => t.name),
    });
  });

  return api;
}
