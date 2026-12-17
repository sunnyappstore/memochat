import path from 'node:path';
import { fileURLToPath } from 'node:url';
import cors from 'cors';
import express from 'express';
import { rateLimit } from 'express-rate-limit';
import helmet from 'helmet';
import { BillingService } from './billing/service.js';
import { SemanticMemoryCache } from './cache/memoryCache.js';
import { RedisRateLimitStore } from './cache/redisRateLimitStore.js';
import { GoogleCalendarService } from './calendar/googleCalendar.js';
import {
  TelegramClient,
  UnifiedChannelOrchestrator,
  WhatsAppClient,
} from './channels/messaging.js';
import { config } from './config.js';
import { LocalJsonVectorStore } from './db/localStore.js';
import { PostgresPgVectorStore } from './db/postgresStore.js';
import { IMemoryStore } from './db/store.js';
import { GeminiEmbeddingProvider } from './llm/embeddings.js';
import { UrlIngestionService } from './llm/ingestion.js';
import { MultimodalProcessor } from './llm/multimodal.js';
import { LLMRouter } from './llm/router.js';
import { MemoryCompactionService } from './memory/compactor.js';
import { MemoryExtractorService } from './memory/extractor.js';
import { MemoryRetrievalService } from './memory/retrieval.js';
import { AsyncMemoryWorker } from './memory/worker.js';
import { StudyQuizService } from './quiz/generator.js';
import { ReminderSchedulerService } from './reminders/scheduler.js';
import { createAdminRouter } from './routes/admin.js';
import { createAuthRouter } from './routes/auth.js';
import { createBillingRouter } from './routes/billing.js';
import { createCalendarRouter } from './routes/calendar.js';
import { createChatRouter } from './routes/chat.js';
import { createFilesRouter } from './routes/files.js';
import { createFinanceRouter } from './routes/finance.js';
import { createIngestRouter } from './routes/ingest.js';
import { createMcpRouter } from './routes/mcp.js';
import { createMemoriesRouter } from './routes/memories.js';
import { createMetaRouter } from './routes/meta.js';
import { createQuizRouter } from './routes/quiz.js';
import { createRemindersRouter } from './routes/reminders.js';
import { createWebhooksRouter } from './routes/webhooks.js';
import { CloudflareR2VaultService } from './storage/r2Vault.js';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

export async function createApp(customStore?: IMemoryStore) {
  const store: IMemoryStore =
    customStore ??
    (config.DATABASE_URL
      ? new PostgresPgVectorStore(config.DATABASE_URL)
      : new LocalJsonVectorStore(
          process.env.VERCEL ? null : path.resolve(process.cwd(), config.LOCAL_DATA_FILE)
        ));

  await store.init();

  const cache = new SemanticMemoryCache(config.REDIS_URL);
  const embedder = new GeminiEmbeddingProvider();
  const router = new LLMRouter();
  const multimodal = new MultimodalProcessor();
  const vault = new CloudflareR2VaultService(store);
  const ingestion = new UrlIngestionService(store, embedder, router, cache);
  const billing = new BillingService(store);
  const retrieval = new MemoryRetrievalService(store, embedder, cache);
  const extractor = new MemoryExtractorService(store, embedder, router, cache);
  const compactor = new MemoryCompactionService(store, embedder, router, cache);
  const worker = new AsyncMemoryWorker(extractor, config.REDIS_URL);
  const scheduler = new ReminderSchedulerService(store, config.REDIS_URL);
  const googleCalendar = new GoogleCalendarService(store, scheduler);
  const quizService = new StudyQuizService(store, retrieval, router);
  const telegram = new TelegramClient();
  const whatsapp = new WhatsAppClient();
  const orchestrator = new UnifiedChannelOrchestrator({
    store,
    router,
    retrieval,
    worker,
    multimodal,
    scheduler,
    telegram,
    whatsapp,
    vault,
    cache,
    billing,
  });

  // Wire Google Calendar 2-way auto-push on reminder create/snooze/cancel
  scheduler.setChangeHandler(async (reminder, event) => {
    if (event === 'cancelled') {
      if (reminder.googleEventId) {
        await googleCalendar.deleteCalendarEvent(reminder.userId, reminder.googleEventId);
      }
      return;
    }
    await googleCalendar.pushReminderToCalendar(reminder);
  });

  // Wire extracted chat reminders directly into the proactive scheduler
  extractor.setReminderHook(async ({ userId, candidate, channel, channelTarget, timezone }) => {
    await scheduler.createAndSchedule({
      userId,
      title: candidate.title,
      notes: candidate.notes,
      dueAt: candidate.dueAt,
      timezone: timezone || config.DEFAULT_TIMEZONE,
      recurrence: candidate.recurrence ?? 'none',
      channel,
      channelTarget,
    });
  });

  // Wire proactive reminder delivery to Telegram / WhatsApp / Web inbox
  scheduler.setDeliveryHandler((reminder, opts) => orchestrator.deliverReminder(reminder, opts));
  scheduler.startLocalPoller();

  const app = express();
  app.set('trust proxy', 1);
  const helmetMiddleware =
    (helmet as unknown as { default?: (opts?: Record<string, unknown>) => express.RequestHandler })
      .default ??
    (helmet as unknown as (opts?: Record<string, unknown>) => express.RequestHandler);
  app.use(
    helmetMiddleware({
      contentSecurityPolicy: false,
      crossOriginOpenerPolicy: { policy: 'same-origin-allow-popups' },
    })
  );
  app.use(cors());
  app.use(
    express.json({
      limit: '15mb',
      verify: (req, _res, buf) => {
        (req as express.Request & { rawBody?: Buffer }).rawBody = buf;
      },
    })
  );

  const cleanRedisUrl = config.REDIS_URL.trim();
  const rateLimitStore =
    cleanRedisUrl && (cleanRedisUrl.startsWith('redis://') || cleanRedisUrl.startsWith('rediss://'))
      ? new RedisRateLimitStore(cleanRedisUrl)
      : undefined;

  const apiLimiter = rateLimit({
    windowMs: config.RATE_LIMIT_WINDOW_MS,
    max: config.RATE_LIMIT_MAX_REQUESTS,
    standardHeaders: true,
    legacyHeaders: false,
    validate: { forwardedHeader: false },
    ...(rateLimitStore ? { store: rateLimitStore } : {}),
    message: { error: 'Rate limit exceeded. Please retry shortly.', code: 'RATE_LIMITED' },
  });
  app.use('/api', apiLimiter);

  app.use(
    '/api',
    createMetaRouter({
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
    })
  );
  app.use('/api', createAuthRouter({ store, cache }));
  app.use('/api', createAdminRouter({ store, billing, cache, scheduler, telegram, vault }));
  app.use('/api', createChatRouter({ store, router, retrieval, worker, multimodal, vault, billing }));
  app.use('/api', createMemoriesRouter({ store, embedder, worker, compactor, cache, billing }));
  app.use('/api', createRemindersRouter({ store, scheduler, billing }));
  app.use('/api', createFilesRouter({ store, vault, multimodal, embedder, cache, billing }));
  app.use('/api', createIngestRouter({ ingestion }));
  app.use('/api', createMcpRouter({ store, retrieval, embedder, scheduler, vault, ingestion, cache }));
  app.use('/api', createBillingRouter({ store, billing }));
  app.use('/api', createCalendarRouter({ store, calendar: googleCalendar }));
  app.use('/api', createFinanceRouter({ store }));
  app.use('/api', createQuizRouter({ store, quizService }));
  app.use('/api', createWebhooksRouter({ store, orchestrator, telegram, whatsapp, cache }));

  // Serve Production Console & Mobile API Client UI
  const publicDir = path.resolve(process.cwd(), 'public');
  app.use(express.static(publicDir));
  app.get('/admin', (_req, res) => {
    res.sendFile(path.join(publicDir, 'admin.html'));
  });
  app.get('/privacy', (_req, res) => {
    res.sendFile(path.join(publicDir, 'privacy.html'));
  });
  app.get('/terms', (_req, res) => {
    res.sendFile(path.join(publicDir, 'terms.html'));
  });
  app.get('/playstoreassets', (_req, res) => {
    res.sendFile(path.join(publicDir, 'playstoreassets.html'));
  });
  app.get('*', (_req, res) => {
    res.sendFile(path.join(publicDir, 'index.html'));
  });

  return {
    app,
    store,
    cache,
    retrieval,
    extractor,
    compactor,
    worker,
    scheduler,
    orchestrator,
    vault,
    ingestion,
    billing,
    rateLimitStore,
  };
}

// Default Express entrypoint for Vercel native Express framework runtime
const vercelApp = express();
vercelApp.set('trust proxy', 1);
let cachedAppPromise: ReturnType<typeof createApp> | null = null;

vercelApp.use(async (req, res, next) => {
  try {
    if (!cachedAppPromise) {
      cachedAppPromise = createApp().catch((err) => {
        cachedAppPromise = null;
        throw err;
      });
    }
    const { app } = await cachedAppPromise;
    return app(req, res, next);
  } catch (err) {
    console.error('[MemoKernel] App initialization error:', err);
    res.status(500).json({
      error: 'Server initialization failed',
      detail: err instanceof Error ? err.message : String(err),
    });
  }
});

export default vercelApp;

const isDirectRun =
  process.argv[1] && path.resolve(process.argv[1]) === path.resolve(__filename);

if (isDirectRun) {
  createApp()
    .then(({ app, store, cache, worker, scheduler, vault, rateLimitStore }) => {
      const server = app.listen(config.PORT, () => {
        console.log(`\n🌿 MemoKernel Enterprise Server running at http://localhost:${config.PORT}`);
        console.log(`   Storage:   ${store.mode}`);
        console.log(`   Vault:     ${vault.backend}${vault.getStatus().bucket ? ` (${vault.getStatus().bucket})` : ''}`);
        console.log(`   Cache:     ${cache.backend}`);
        console.log(`   Worker:    ${worker.mode}`);
        console.log(`   Reminders: ${scheduler.mode} (tz: ${config.DEFAULT_TIMEZONE})`);
        console.log(`   MCP:       http://localhost:${config.PORT}/api/mcp`);
        console.log(
          `   Channels:  Telegram=${config.TELEGRAM_BOT_TOKEN ? 'configured' : 'unconfigured'} | WhatsApp=${config.WHATSAPP_ACCESS_TOKEN && config.WHATSAPP_PHONE_NUMBER_ID ? 'configured' : 'unconfigured'}`
        );
        console.log(
          `   Gemini:    ${config.GEMINI_API_KEY ? `configured (${config.GEMINI_CHAT_MODEL})` : 'NOT CONFIGURED (set GEMINI_API_KEY in .env)'}`
        );
        console.log(`   Self-Host: ${config.SELF_HOSTED_LLM_URL} (${config.SELF_HOSTED_LLM_MODEL})`);
        console.log(`   OpenAPI:   http://localhost:${config.PORT}/api/openapi.json`);
        console.log(`   Metrics:   http://localhost:${config.PORT}/api/metrics\n`);
      });

      const shutdown = async () => {
        server.close();
        await scheduler.close();
        await worker.close();
        await cache.close();
        await rateLimitStore?.close();
        process.exit(0);
      };
      process.on('SIGINT', shutdown);
      process.on('SIGTERM', shutdown);
    })
    .catch((err) => {
      console.error('Failed to start MemoKernel server:', err);
      process.exit(1);
    });
}
