import crypto from 'node:crypto';
import { describe, expect, it } from 'vitest';
import { BillingService } from '../src/billing/service.js';
import { SemanticMemoryCache } from '../src/cache/memoryCache.js';
import { GoogleCalendarService } from '../src/calendar/googleCalendar.js';
import { parseConfig } from '../src/config.js';
import {
  assertSafeExternalUrl,
  decryptSecret,
  encryptSecret,
  verifyWhatsAppSignature,
} from '../src/security/crypto.js';
import {
  TelegramClient,
  UnifiedChannelOrchestrator,
  WhatsAppClient,
  buildTelegramReminderKeyboard,
  buildWhatsAppInteractiveReminderPayload,
  markdownToTelegramHtml,
} from '../src/channels/messaging.js';
import { LocalJsonVectorStore } from '../src/db/localStore.js';
import { IEmbeddingProvider, localDeterministicEmbedding } from '../src/llm/embeddings.js';
import {
  UrlIngestionService,
  extractYouTubeVideoId,
  stripHtmlToText,
} from '../src/llm/ingestion.js';
import { MultimodalProcessor, mergeMessageWithAttachments } from '../src/llm/multimodal.js';
import { LLMGenerateOptions, LLMGenerateResult, LLMRouter } from '../src/llm/router.js';
import { MemoryCompactionService } from '../src/memory/compactor.js';
import { MemoryExtractorService } from '../src/memory/extractor.js';
import { MemoryRetrievalService, computeRecencyScore } from '../src/memory/retrieval.js';
import { AsyncMemoryWorker } from '../src/memory/worker.js';
import { signAccessToken, verifyAccessToken } from '../src/middleware/auth.js';
import { StudyQuizService } from '../src/quiz/generator.js';
import { ReminderSchedulerService, computeNextOccurrence } from '../src/reminders/scheduler.js';
import { verifyRevenueCatAuthHeader } from '../src/routes/billing.js';
import { computeFinanceSummary } from '../src/routes/finance.js';
import { handleMcpRpc } from '../src/routes/mcp.js';
import { CloudflareR2VaultService } from '../src/storage/r2Vault.js';

const testEmbedder: IEmbeddingProvider = {
  name: 'test-deterministic-embedder',
  async embed(text: string) {
    return localDeterministicEmbedding(text, 768);
  },
};

class StubStructuredLLMRouter extends LLMRouter {
  private responses: string[];
  constructor(responses: string[]) {
    super('');
    this.responses = [...responses];
  }
  override async generate(_options: LLMGenerateOptions): Promise<LLMGenerateResult> {
    const next = this.responses.shift() ?? JSON.stringify({ memories: [] });
    return { text: next, providerUsed: 'stub:structured-json' };
  }
}

describe('Enterprise Persistent Memory Engine', () => {
  it('enforces strict per-user isolation with zero hardcoded seeders', async () => {
    const store = new LocalJsonVectorStore(null);
    await store.init();
    expect((await store.listUsers()).length).toBe(0);

    const userA = await store.createUser({
      email: 'a@example.com',
      passwordHash: 'hash',
      name: 'User A',
    });
    const userB = await store.createUser({
      email: 'b@example.com',
      passwordHash: 'hash',
      name: 'User B',
    });

    const retrieval = new MemoryRetrievalService(store, testEmbedder);
    await store.createMemory({
      userId: userA.id,
      category: 'constraint',
      content: 'User is vegetarian and allergic to peanuts',
      embedding: await testEmbedder.embed('User is vegetarian and allergic to peanuts'),
      importance: 0.95,
    });
    await store.createMemory({
      userId: userB.id,
      category: 'preference',
      content: 'User loves steak and lives in Austin',
      embedding: await testEmbedder.embed('User loves steak and lives in Austin'),
      importance: 0.85,
    });

    const resA = await retrieval.retrieve(userA.id, 'Suggest dinner for vegetarian');
    const resB = await retrieval.retrieve(userB.id, 'Suggest dinner for vegetarian');

    expect(resA.length).toBe(1);
    expect(resA[0].memory.userId).toBe(userA.id);
    expect(resB.every((r) => r.memory.userId === userB.id)).toBe(true);
    expect(resB.some((r) => r.memory.content.includes('peanuts'))).toBe(false);
  });

  it('extracts structured memories + knowledge graph triplets and supersedes conflicts', async () => {
    const store = new LocalJsonVectorStore(null);
    await store.init();
    const cache = new SemanticMemoryCache('');
    const user = await store.createUser({
      email: 'nadia@example.com',
      passwordHash: 'hash',
      name: 'Nadia',
    });
    const conv = await store.createConversation(user.id);

    const router = new StubStructuredLLMRouter([
      JSON.stringify({
        memories: [
          {
            category: 'fact',
            memoryType: 'semantic',
            content: 'User lives in Sydney',
            importance: 0.9,
            supersedesTopic: 'city',
            entities: [{ subject: 'User', predicate: 'LIVES_IN', object: 'Sydney', confidence: 0.95 }],
          },
        ],
      }),
      JSON.stringify({
        memories: [
          {
            category: 'fact',
            memoryType: 'semantic',
            content: 'User lives in Melbourne',
            importance: 0.95,
            supersedesTopic: 'city',
            entities: [{ subject: 'User', predicate: 'LIVES_IN', object: 'Melbourne', confidence: 0.98 }],
          },
        ],
      }),
    ]);

    const extractor = new MemoryExtractorService(store, testEmbedder, router, cache);

    const first = await extractor.extractAndPersist({
      userId: user.id,
      conversationId: conv.id,
      userMessage: 'I live in Sydney.',
      assistantMessage: 'Noted!',
      provider: 'gemini',
    });
    expect(first.inserted).toBe(1);
    expect(first.entitiesUpserted).toBe(1);

    const second = await extractor.extractAndPersist({
      userId: user.id,
      conversationId: conv.id,
      userMessage: 'I moved to Melbourne.',
      assistantMessage: 'Congrats on the move!',
      provider: 'gemini',
    });
    expect(second.inserted).toBe(1);
    expect(second.superseded).toBe(1);

    const active = await store.listMemories(user.id, false);
    expect(active.some((m) => m.content.includes('Melbourne'))).toBe(true);
    expect(active.some((m) => m.content.includes('Sydney'))).toBe(false);

    const entities = await store.listEntities(user.id, true);
    expect(entities.some((e) => e.object === 'Melbourne')).toBe(true);
  });

  it('compacts episodic memories into durable semantic profile facts', async () => {
    const store = new LocalJsonVectorStore(null);
    await store.init();
    const user = await store.createUser({
      email: 'compact@example.com',
      passwordHash: 'hash',
      name: 'Compact User',
    });

    await store.createMemory({
      userId: user.id,
      category: 'episodic',
      memoryType: 'episodic',
      content: 'User had pasta for lunch on Monday',
      embedding: await testEmbedder.embed('User had pasta for lunch on Monday'),
      importance: 0.6,
    });
    await store.createMemory({
      userId: user.id,
      category: 'episodic',
      memoryType: 'episodic',
      content: 'User cooked risotto on Wednesday',
      embedding: await testEmbedder.embed('User cooked risotto on Wednesday'),
      importance: 0.6,
    });

    const router = new StubStructuredLLMRouter([
      JSON.stringify({
        semanticMemories: [
          {
            category: 'preference',
            content: 'User enjoys Italian cuisine such as pasta and risotto',
            importance: 0.88,
          },
        ],
      }),
    ]);

    const compactor = new MemoryCompactionService(store, testEmbedder, router);
    const res = await compactor.compactUserMemories(user.id, 'gemini', true);
    expect(res.episodicCompacted).toBe(2);
    expect(res.semanticCreated).toBe(1);

    const active = await store.listMemories(user.id, false);
    expect(active.length).toBe(1);
    expect(active[0].memoryType).toBe('semantic');
  });

  it('enforces temporal validity, GDPR Article 17 erasure, and JWT verification', async () => {
    const store = new LocalJsonVectorStore(null);
    await store.init();
    const user = await store.createUser({
      email: 'gdpr@example.com',
      passwordHash: 'hash',
      name: 'GDPR User',
    });

    const token = signAccessToken(user);
    const payload = verifyAccessToken(token);
    expect(payload.sub).toBe(user.id);
    expect(payload.email).toBe('gdpr@example.com');

    // Expired memory should not be retrieved
    await store.createMemory({
      userId: user.id,
      category: 'fact',
      content: 'User is staying at a hotel in Perth',
      embedding: await testEmbedder.embed('User is staying at a hotel in Perth'),
      importance: 0.9,
      validUntil: new Date(Date.now() - 60_000).toISOString(),
    });
    const retrieval = new MemoryRetrievalService(store, testEmbedder);
    const found = await retrieval.retrieve(user.id, 'hotel in Perth');
    expect(found.length).toBe(0);

    // Recency score check
    const now = Date.now();
    expect(computeRecencyScore(new Date(now).toISOString(), now)).toBeCloseTo(1.0, 2);

    // GDPR full purge
    const purged = await store.purgeUserData(user.id);
    expect(purged).toBe(true);
    expect(await store.getUser(user.id)).toBeNull();
    expect((await store.listMemories(user.id, true)).length).toBe(0);
  });

  it('produces non-zero Unicode-safe embeddings for Bengali and Banglish queries', async () => {
    const store = new LocalJsonVectorStore(null);
    await store.init();
    const user = await store.createUser({
      email: 'bangla@example.com',
      passwordHash: 'hash',
      name: 'Rahim',
    });

    const bnVec = localDeterministicEmbedding('আগামীকাল সকাল ৮টায় বিশ্ববিদ্যালয়ের পরীক্ষা আছে');
    expect(bnVec.some((v) => v !== 0)).toBe(true);

    await store.createMemory({
      userId: user.id,
      category: 'episodic',
      memoryType: 'episodic',
      content: 'আগামীকাল সকাল ৮টায় বিশ্ববিদ্যালয়ের পরীক্ষা আছে',
      embedding: bnVec,
      importance: 0.9,
    });

    const retrieval = new MemoryRetrievalService(store, testEmbedder);
    const hits = await retrieval.retrieve(user.id, 'পরীক্ষা কবে সকাল ৮টায়');
    expect(hits.length).toBe(1);
    expect(hits[0].similarityScore).toBeGreaterThan(0.2);
  });

  it('extracts Banglish reminders, schedules proactively, recurs, snoozes, and completes', async () => {
    const store = new LocalJsonVectorStore(null);
    await store.init();
    const user = await store.createUser({
      email: 'rem@example.com',
      passwordHash: 'hash',
      name: 'Tanvir',
    });
    const conv = await store.createConversation(user.id);
    const scheduler = new ReminderSchedulerService(store, '');

    const deliveredTitles: string[] = [];
    scheduler.setDeliveryHandler(async (rem) => {
      deliveredTitles.push(rem.title);
    });

    const duePast = new Date(Date.now() - 5_000).toISOString();
    const router = new StubStructuredLLMRouter([
      JSON.stringify({
        memories: [
          {
            category: 'constraint',
            memoryType: 'semantic',
            content: 'User takes blood pressure medicine every night at 10 PM',
            importance: 0.9,
          },
        ],
        reminders: [
          {
            title: 'Take medicine (Oshudh khao)',
            notes: 'Protidin rat 10 tay',
            dueAt: duePast,
            recurrence: 'daily',
          },
        ],
      }),
    ]);

    const extractor = new MemoryExtractorService(store, testEmbedder, router);
    extractor.setReminderHook(async ({ userId, candidate, channel, channelTarget }) => {
      await scheduler.createAndSchedule({
        userId,
        title: candidate.title,
        notes: candidate.notes,
        dueAt: candidate.dueAt,
        recurrence: candidate.recurrence ?? 'none',
        channel,
        channelTarget,
      });
    });

    const outcome = await extractor.extractAndPersist({
      userId: user.id,
      conversationId: conv.id,
      userMessage: 'Protidin rat 10 tay oshudh khawar kotha mone korai dio',
      assistantMessage: 'অবশ্যই, প্রতিদিন রাত ১০টায় রিমাইন্ডার সেট করে দিলাম।',
      provider: 'gemini',
      channel: 'telegram',
      channelTarget: '123456',
    });

    expect(outcome.inserted).toBe(1);
    expect(outcome.remindersCreated).toBe(1);

    // Fire due reminder -> should deliver and auto-create next daily occurrence
    const firedCount = await scheduler.processDueNow();
    expect(firedCount).toBe(1);
    expect(deliveredTitles).toEqual(['Take medicine (Oshudh khao)']);

    const allReminders = await store.listReminders(user.id, true);
    expect(allReminders.length).toBe(2); // 1 sent + 1 newly scheduled next day
    const nextPending = allReminders.find((r) => r.status === 'pending');
    expect(nextPending).toBeDefined();
    expect(computeNextOccurrence(duePast, 'daily')).toBe(nextPending!.dueAt);

    // Snooze & complete
    const snoozed = await scheduler.snoozeReminder(nextPending!.id, user.id, 30);
    expect(snoozed?.status).toBe('snoozed');
    const completed = await scheduler.completeReminder(nextPending!.id, user.id);
    expect(completed?.status).toBe('completed');
    await scheduler.close();
  });

  it('orchestrates Telegram & WhatsApp channels with account sync and multimodal merging', async () => {
    const store = new LocalJsonVectorStore(null);
    await store.init();
    const router = new StubStructuredLLMRouter([
      'ঠিক আছে, কালকে সকাল ৮টায় পরীক্ষার রিমাইন্ডার সেট করলাম!',
      JSON.stringify({ memories: [], reminders: [] }),
    ]);
    const retrieval = new MemoryRetrievalService(store, testEmbedder);
    const extractor = new MemoryExtractorService(store, testEmbedder, router);
    const worker = new AsyncMemoryWorker(extractor, '');
    const scheduler = new ReminderSchedulerService(store, '');
    const multimodal = new MultimodalProcessor('');

    const orchestrator = new UnifiedChannelOrchestrator({
      store,
      router,
      retrieval,
      worker,
      multimodal,
      scheduler,
      telegram: new TelegramClient(''),
      whatsapp: new WhatsAppClient('', ''),
    });

    // Incoming Telegram /start command provisions user
    const startRes = await orchestrator.handleIncomingMessage({
      platform: 'telegram',
      externalId: 'tg_998877',
      displayName: 'Nadia',
      text: '/start',
    });
    expect(startRes.replyText).toContain('MemoKernel');

    // Link WhatsApp to the same user (multi-platform sync)
    await store.upsertChannelLink({
      userId: startRes.userId,
      platform: 'whatsapp',
      externalId: '8801711000000',
      displayName: 'Nadia WA',
    });

    // Incoming WhatsApp Banglish message resolves to the SAME userId
    const waRes = await orchestrator.handleIncomingMessage({
      platform: 'whatsapp',
      externalId: '8801711000000',
      displayName: 'Nadia WA',
      text: 'Kalke shokal 8 tay amar exam mone korai dio',
    });
    expect(waRes.userId).toBe(startRes.userId);
    expect(waRes.replyText).toContain('রিমাইন্ডার');

    // Verify multimodal attachment text merging helper
    const merged = mergeMessageWithAttachments('Amar prescription save rakho', [
      {
        kind: 'image',
        mimeType: 'image/jpeg',
        filename: 'rx.jpg',
        extractedText: 'Napa Extra 500mg - 1+0+1 after meal for 5 days',
      },
    ]);
    expect(merged).toContain('[Image/Photo: rx.jpg]');
    expect(merged).toContain('Napa Extra 500mg');

    await scheduler.close();
    await worker.close();
  });

  it('archives files in R2/Local Vault, ingests URLs/YouTube, serves MCP JSON-RPC, and tracks billing', async () => {
    const store = new LocalJsonVectorStore(null);
    await store.init();
    const cache = new SemanticMemoryCache('');
    const user = await store.createUser({
      email: 'secondbrain@example.com',
      passwordHash: 'hash',
      name: 'Sadia',
    });

    // 1. File Vault (Cloudflare R2 S3 client with local-vault fallback in tests)
    const vault = new CloudflareR2VaultService(store, {
      accountId: '',
      accessKeyId: '',
      secretAccessKey: '',
      bucketName: '',
      localDir: null,
    });
    const uploaded = await vault.uploadBase64({
      userId: user.id,
      filename: 'prescription.pdf',
      mimeType: 'application/pdf',
      dataBase64: Buffer.from('%PDF-1.4 sample prescription').toString('base64'),
      extractedSummary: 'Dr. Karim prescribed Vitamin D3 weekly',
    });
    expect(uploaded.kind).toBe('pdf');
    expect(uploaded.objectKey).toContain(`users/${user.id}/`);
    expect((await store.listStoredFiles(user.id)).length).toBe(1);
    const dlUrl = await vault.getDownloadUrl(uploaded);
    expect(dlUrl).toContain(`/files/${uploaded.id}/download`);

    // 2. URL & YouTube Ingestion
    expect(extractYouTubeVideoId('https://www.youtube.com/watch?v=dQw4w9WgXcQ')).toBe('dQw4w9WgXcQ');
    expect(extractYouTubeVideoId('https://youtu.be/abc123XYZ')).toBe('abc123XYZ');
    expect(stripHtmlToText('<title>Hello</title><script>x()</script><p>World</p>').text).toBe(
      'Hello World'
    );

    const router = new StubStructuredLLMRouter([]);
    const ingestion = new UrlIngestionService(store, testEmbedder, router, cache);
    const ingested = await ingestion.ingestUrl({
      userId: user.id,
      url: 'https://youtu.be/abc123XYZ',
      note: 'System design lecture',
      rawContentOverride: 'Distributed caching and pgvector indexing tutorial',
    });
    expect(ingested.sourceType).toBe('youtube');
    expect(ingested.memory.content).toContain('[YouTube]');

    // 3. MCP JSON-RPC 2.0 Server
    const retrieval = new MemoryRetrievalService(store, testEmbedder, cache);
    const scheduler = new ReminderSchedulerService(store, '');
    const mcpDeps = { store, retrieval, embedder: testEmbedder, scheduler, vault, ingestion, cache };

    const initRes = await handleMcpRpc(user.id, { jsonrpc: '2.0', id: 1, method: 'initialize' }, mcpDeps);
    expect((initRes as { result?: { serverInfo?: { name: string } } }).result?.serverInfo?.name).toBe(
      'memokernel-mcp-server'
    );

    const listToolsRes = await handleMcpRpc(
      user.id,
      { jsonrpc: '2.0', id: 2, method: 'tools/list' },
      mcpDeps
    );
    expect((listToolsRes as { result?: { tools: unknown[] } }).result?.tools.length).toBe(6);

    const saveRes = await handleMcpRpc(
      user.id,
      {
        jsonrpc: '2.0',
        id: 3,
        method: 'tools/call',
        params: {
          name: 'save_memory',
          arguments: { content: 'User prefers Cloudflare R2 for file storage', category: 'preference' },
        },
      },
      mcpDeps
    );
    expect((saveRes as { result?: { content: Array<{ text: string }> } }).result?.content[0].text).toContain(
      'Cloudflare R2'
    );

    const listFilesRes = await handleMcpRpc(
      user.id,
      {
        jsonrpc: '2.0',
        id: 4,
        method: 'tools/call',
        params: { name: 'list_files', arguments: {} },
      },
      mcpDeps
    );
    expect(
      (listFilesRes as { result?: { content: Array<{ text: string }> } }).result?.content[0].text
    ).toContain('prescription.pdf');

    // 4. Billing (RevenueCat Mobile In-App Subscriptions)
    const billing = new BillingService(store);
    expect((await store.getSubscription(user.id)).plan).toBe('free');
    const rcPurchase = await billing.handleRevenueCatEvent({
      type: 'INITIAL_PURCHASE',
      id: 'rc_evt_001',
      app_user_id: user.id,
      product_id: 'memokernel_pro_yearly',
      expiration_at_ms: Date.now() + 365 * 86_400_000,
    });
    expect(rcPurchase.handled).toBe(true);
    expect(rcPurchase.subscription?.plan).toBe('pro_yearly');
    expect(rcPurchase.subscription?.provider).toBe('revenuecat');
    expect(rcPurchase.subscription?.currentPeriodEnd).toBeTruthy();

    // RevenueCat webhook secret verification
    expect(verifyRevenueCatAuthHeader('Bearer rc_secret_xyz', 'rc_secret_xyz')).toBe(true);
    expect(verifyRevenueCatAuthHeader('Bearer wrong_secret', 'rc_secret_xyz')).toBe(false);

    // RevenueCat EXPIRATION downgrades back to free
    const rcExpire = await billing.handleRevenueCatEvent({
      type: 'EXPIRATION',
      id: 'rc_evt_002',
      app_user_id: user.id,
    });
    expect(rcExpire.subscription?.plan).toBe('free');

    // Cleanup & GDPR purge removes files and subscription too
    expect(await vault.deleteFile(uploaded.id, user.id)).toBe(true);
    expect(await store.purgeUserData(user.id)).toBe(true);
    expect((await store.listStoredFiles(user.id)).length).toBe(0);
    await scheduler.close();
  });

  it('handles Telegram/WhatsApp interactive buttons and Google Calendar 2-way sync', async () => {
    const store = new LocalJsonVectorStore(null);
    await store.init();
    const user = await store.createUser({
      email: 'gcal@example.com',
      passwordHash: 'hash',
      name: 'Farhan',
    });

    await store.upsertChannelLink({
      userId: user.id,
      platform: 'telegram',
      externalId: 'tg_btn_1',
      displayName: 'Farhan TG',
    });
    await store.upsertChannelLink({
      userId: user.id,
      platform: 'whatsapp',
      externalId: '8801700112233',
      displayName: 'Farhan WA',
    });

    const scheduler = new ReminderSchedulerService(store, '');
    const router = new StubStructuredLLMRouter([]);
    const retrieval = new MemoryRetrievalService(store, testEmbedder);
    const extractor = new MemoryExtractorService(store, testEmbedder, router);
    const worker = new AsyncMemoryWorker(extractor, '');
    const multimodal = new MultimodalProcessor('');

    const orchestrator = new UnifiedChannelOrchestrator({
      store,
      router,
      retrieval,
      worker,
      multimodal,
      scheduler,
      telegram: new TelegramClient(''),
      whatsapp: new WhatsAppClient('', ''),
    });

    const dueFuture = new Date(Date.now() + 3_600_000).toISOString();
    const rem = await scheduler.createAndSchedule({
      userId: user.id,
      title: 'Client Zoom Call',
      dueAt: dueFuture,
      channel: 'telegram',
      channelTarget: 'tg_btn_1',
    });

    // 1. Verify interactive keyboard & WhatsApp button payloads
    const tgKb = buildTelegramReminderKeyboard(rem.id);
    expect(tgKb.inline_keyboard[0][0].callback_data).toBe(`rem:done:${rem.id}`);
    expect(tgKb.inline_keyboard[0][1].callback_data).toBe(`rem:snooze60:${rem.id}`);

    const waPayload = buildWhatsAppInteractiveReminderPayload('8801700112233', '🔔 Reminder', rem.id);
    expect(waPayload.type).toBe('interactive');
    expect(waPayload.interactive.action.buttons.length).toBe(3);

    expect(markdownToTelegramHtml('1. **The Barn** — `espresso` <script>')).toBe(
      '1. <b>The Barn</b> — <code>espresso</code> &lt;script&gt;'
    );

    // 2. Simulate WhatsApp tap on [⏰ Snooze 1h] then Telegram tap on [✅ Done]
    const snoozeAction = await orchestrator.handleInteractiveAction({
      platform: 'whatsapp',
      externalId: '8801700112233',
      actionPayload: `rem:snooze60:${rem.id}`,
    });
    expect(snoozeAction.ok).toBe(true);
    expect((await store.getReminder(rem.id, user.id))?.status).toBe('snoozed');

    const doneAction = await orchestrator.handleInteractiveAction({
      platform: 'telegram',
      externalId: 'tg_btn_1',
      actionPayload: `rem:done:${rem.id}`,
      callbackQueryId: 'cbq_123',
    });
    expect(doneAction.ok).toBe(true);
    expect((await store.getReminder(rem.id, user.id))?.status).toBe('completed');

    // 3. Google Calendar 2-Way Sync (Push MemoKernel reminder + Pull Google event without duplicates)
    await store.upsertGoogleCalendarConnection({
      userId: user.id,
      googleEmail: 'farhan@gmail.com',
      accessToken: 'valid-access-token',
      refreshToken: 'refresh-tok',
      expiresAt: new Date(Date.now() + 3_600_000).toISOString(),
      calendarId: 'primary',
      lastSyncedAt: null,
    });

    const remToPush = await scheduler.createAndSchedule({
      userId: user.id,
      title: 'Dentist Appointment',
      dueAt: new Date(Date.now() + 7_200_000).toISOString(),
      channel: 'web',
    });

    const gcalEventDue = new Date(Date.now() + 10_800_000).toISOString();
    const mockFetch: typeof fetch = async (input, init) => {
      const url = String(input);
      if (url.includes('/events') && init?.method === 'POST') {
        return new Response(JSON.stringify({ id: 'gcal_pushed_001' }), { status: 200 });
      }
      if (url.includes('/events?') && (!init?.method || init.method === 'GET')) {
        return new Response(
          JSON.stringify({
            items: [
              {
                id: 'gcal_pulled_999',
                summary: 'Team Standup (Google Calendar)',
                description: 'Daily sync',
                start: { dateTime: gcalEventDue, timeZone: 'Asia/Dhaka' },
              },
            ],
          }),
          { status: 200 }
        );
      }
      return new Response(JSON.stringify({}), { status: 200 });
    };

    const gcal = new GoogleCalendarService(store, scheduler, mockFetch);
    const sync1 = await gcal.syncTwoWay(user.id);
    expect(sync1.pushed).toBe(1);
    expect(sync1.pulled).toBe(1);
    expect((await store.getReminder(remToPush.id, user.id))?.googleEventId).toBe('gcal_pushed_001');
    expect((await store.getReminderByGoogleEventId(user.id, 'gcal_pulled_999'))?.title).toBe(
      'Team Standup (Google Calendar)'
    );

    // Second sync should NOT duplicate already-synced events
    const sync2 = await gcal.syncTwoWay(user.id);
    expect(sync2.pushed).toBe(0);
    expect(sync2.pulled).toBe(0);

    await scheduler.close();
    await worker.close();
  });

  it('tracks Banglish expenses/lent/borrowed and generates & grades AI Study Quizzes', async () => {
    const store = new LocalJsonVectorStore(null);
    await store.init();
    const user = await store.createUser({
      email: 'student@example.com',
      passwordHash: 'hash',
      name: 'Mahmud',
    });
    const conv = await store.createConversation(user.id);

    // 1. Automatic Banglish finance extraction (expense + lent)
    const router = new StubStructuredLLMRouter([
      JSON.stringify({
        memories: [
          {
            category: 'fact',
            memoryType: 'semantic',
            content: 'pgvector HNSW uses hierarchical navigable small world graphs for sub-5ms cosine search',
            importance: 0.9,
          },
        ],
        reminders: [],
        transactions: [
          {
            type: 'expense',
            amount: 350,
            currency: 'BDT',
            category: 'food',
            note: 'Lunch at Dhanmondi',
          },
          {
            type: 'lent',
            amount: 1500,
            currency: 'BDT',
            category: 'loan',
            counterparty: 'Rahim',
            note: 'Rahim ke dhar dilam',
          },
        ],
      }),
      // Second response for Study Quiz generation
      JSON.stringify({
        topic: 'pgvector Indexing',
        questions: [
          {
            question: 'What graph structure does pgvector HNSW use?',
            options: ['B-Tree', 'Hierarchical Navigable Small World', 'Hash Table', 'Trie'],
            correctIndex: 1,
            explanation: 'HNSW stands for Hierarchical Navigable Small World graphs.',
          },
          {
            question: 'What latency can HNSW cosine search achieve per user?',
            options: ['5 seconds', 'Sub-5ms', '1 minute', '500ms'],
            correctIndex: 1,
            explanation: 'Scoped per-user HNSW queries run in under 5ms.',
          },
        ],
      }),
    ]);

    const extractor = new MemoryExtractorService(store, testEmbedder, router);
    const extRes = await extractor.extractAndPersist({
      userId: user.id,
      conversationId: conv.id,
      userMessage: 'Aaj lunch e 350 taka khoroch holo ar Rahim ke 1500 tk dhar dilam',
      assistantMessage: 'হিসাব সেভ করে রাখলাম!',
      provider: 'gemini',
    });
    expect(extRes.transactionsLogged).toBe(2);

    const txs = await store.listTransactions(user.id);
    const summary = computeFinanceSummary(txs);
    expect(summary.totalExpense).toBe(350);
    expect(summary.totalLent).toBe(1500);
    expect(summary.byCategory.food).toBe(350);

    // 2. Study Quiz Generation & Grading
    const retrieval = new MemoryRetrievalService(store, testEmbedder);
    const quizService = new StudyQuizService(store, retrieval, router);
    const quiz = await quizService.generateQuiz({
      userId: user.id,
      topic: 'pgvector',
      count: 2,
    });
    expect(quiz.questions.length).toBe(2);

    const graded = await quizService.submitQuiz({
      userId: user.id,
      quizId: quiz.id,
      answers: [1, 0], // 1 right, 1 wrong
    });
    expect(graded.score).toBe(1);
    expect(graded.percentage).toBe(50);
    expect(graded.breakdown[0].isCorrect).toBe(true);
    expect(graded.breakdown[1].isCorrect).toBe(false);

    // GDPR purge removes transactions & quizzes
    expect(await store.purgeUserData(user.id)).toBe(true);
    expect((await store.listTransactions(user.id)).length).toBe(0);
    expect((await store.listQuizzes(user.id)).length).toBe(0);
  });

  it('verifies WhatsApp X-Hub-Signature-256 HMAC signatures', () => {
    const secret = 'test-whatsapp-app-secret-12345';
    const rawPayload = JSON.stringify({ entry: [{ id: '123' }] });
    const validSig =
      'sha256=' + crypto.createHmac('sha256', secret).update(rawPayload).digest('hex');

    expect(verifyWhatsAppSignature(rawPayload, validSig, secret)).toBe(true);
    expect(verifyWhatsAppSignature(rawPayload + 'tampered', validSig, secret)).toBe(false);
    expect(verifyWhatsAppSignature(rawPayload, validSig, 'wrong-secret')).toBe(false);
    expect(verifyWhatsAppSignature(rawPayload, 'md5=deadbeef', secret)).toBe(false);
    expect(verifyWhatsAppSignature(rawPayload, undefined, secret)).toBe(false);
  });

  it('blocks SSRF targets in URL ingestion (localhost, private IPs, metadata, non-HTTP)', async () => {
    await expect(assertSafeExternalUrl('http://localhost:3000/api/health')).rejects.toThrow();
    await expect(assertSafeExternalUrl('http://127.0.0.1/admin')).rejects.toThrow();
    await expect(
      assertSafeExternalUrl('http://169.254.169.254/latest/meta-data/')
    ).rejects.toThrow();
    await expect(assertSafeExternalUrl('http://10.0.0.1/internal')).rejects.toThrow();
    await expect(assertSafeExternalUrl('http://[::1]:8080/')).rejects.toThrow();
    await expect(assertSafeExternalUrl('file:///etc/passwd')).rejects.toThrow();

    // DNS rebinding / hostname resolving to private IP must be blocked
    await expect(
      assertSafeExternalUrl('https://evil.example.com/secret', async () => [
        { address: '192.168.1.10' },
      ])
    ).rejects.toThrow(/private\/reserved IP/);

    // Public IP resolution succeeds
    const safe = await assertSafeExternalUrl('https://example.com/article', async () => [
      { address: '93.184.216.34' },
    ]);
    expect(safe.hostname).toBe('example.com');
  });

  it('encrypts and decrypts OAuth tokens at rest and enforces production JWT_SECRET', () => {
    const key = 'super-strong-encryption-key-material-32bytes';
    const rawToken = 'ya29.a0AfH6SM_example_google_access_token';
    const encrypted = encryptSecret(rawToken, key);
    expect(encrypted).not.toBe(rawToken);
    expect(encrypted.startsWith('enc:v1:')).toBe(true);
    expect(decryptSecret(encrypted, key)).toBe(rawToken);
    // Legacy unencrypted tokens pass through safely
    expect(decryptSecret('legacy-plaintext-token', key)).toBe('legacy-plaintext-token');

    // Production fail-fast on missing or weak JWT_SECRET
    expect(() =>
      parseConfig({ NODE_ENV: 'production', JWT_SECRET: '' } as unknown as NodeJS.ProcessEnv)
    ).toThrow(/JWT_SECRET/);
    expect(() =>
      parseConfig({
        NODE_ENV: 'production',
        JWT_SECRET: 'replace-with-a-strong-64-char-random-secret-key',
      } as unknown as NodeJS.ProcessEnv)
    ).toThrow(/JWT_SECRET/);

    const validProd = parseConfig({
      NODE_ENV: 'production',
      JWT_SECRET: 'a1b2c3d4e5f6g7h8i9j0k1l2m3n4o5p6q7r8s9t0',
    } as unknown as NodeJS.ProcessEnv);
    expect(validProd.JWT_SECRET).toBe('a1b2c3d4e5f6g7h8i9j0k1l2m3n4o5p6q7r8s9t0');
  });

  it('enforces Free Starter plan quotas and unlocks limits on Pro subscription', async () => {
    const store = new LocalJsonVectorStore(null);
    await store.init();
    const billing = new BillingService(store);
    const user = await store.createUser({
      email: 'quota@example.com',
      passwordHash: 'hash',
      name: 'Quota User',
    });

    // Free plan allows 10 active reminders
    for (let i = 0; i < 10; i++) {
      await store.createReminder({
        userId: user.id,
        title: `Reminder ${i + 1}`,
        dueAt: new Date(Date.now() + (i + 1) * 3_600_000).toISOString(),
      });
    }
    const remBlocked = await billing.checkQuota(user.id, 'reminders');
    expect(remBlocked.allowed).toBe(false);
    expect(remBlocked.limit).toBe(10);

    // Free plan blocks vault upload exceeding 25 MB
    const vaultBlocked = await billing.checkQuota(user.id, 'vault', 26 * 1024 * 1024);
    expect(vaultBlocked.allowed).toBe(false);

    // Upgrading to Pro Monthly via RevenueCat unlocks unlimited reminders and 10 GB vault
    await billing.activateSubscription(user.id, 'pro_monthly', 'revenuecat', 'rc_test_quota');
    const remAllowed = await billing.checkQuota(user.id, 'reminders');
    expect(remAllowed.allowed).toBe(true);
    const vaultAllowed = await billing.checkQuota(user.id, 'vault', 26 * 1024 * 1024);
    expect(vaultAllowed.allowed).toBe(true);
  });

  it('merges synthetic channel-only user data into linked web user', async () => {
    const store = new LocalJsonVectorStore(null);
    await store.init();
    const webUser = await store.createUser({
      email: 'web@example.com',
      passwordHash: 'hash',
      name: 'Web User',
    });
    const tgUser = await store.createUser({
      email: 'telegram_12345@channels.memokernel.local',
      passwordHash: 'hash',
      name: 'Telegram User',
    });
    const conv = await store.createConversation(tgUser.id, 'Telegram Chat');
    await store.addMessage({
      conversationId: conv.id,
      userId: tgUser.id,
      role: 'user',
      content: 'I live in Berlin',
    });
    await store.createMemory({
      userId: tgUser.id,
      category: 'fact',
      content: 'User lives in Berlin',
      embedding: await testEmbedder.embed('User lives in Berlin'),
      importance: 0.9,
    });

    await store.mergeUserData(tgUser.id, webUser.id);

    expect(await store.getUser(tgUser.id)).toBeNull();
    expect((await store.listMemories(webUser.id)).length).toBe(1);
    expect((await store.listConversations(webUser.id)).length).toBe(1);
  });

  it('links Telegram account via 1-click /start deep-link token and rejects reuse', async () => {
    const store = new LocalJsonVectorStore(null);
    await store.init();
    const cache = new SemanticMemoryCache('');
    const webUser = await store.createUser({
      email: 'oneclick@example.com',
      passwordHash: 'hash',
      name: 'Robiul',
    });

    const router = new StubStructuredLLMRouter([]);
    const retrieval = new MemoryRetrievalService(store, testEmbedder, cache);
    const extractor = new MemoryExtractorService(store, testEmbedder, router, cache);
    const worker = new AsyncMemoryWorker(extractor, '');
    const scheduler = new ReminderSchedulerService(store, '');
    const orchestrator = new UnifiedChannelOrchestrator({
      store,
      router,
      retrieval,
      worker,
      multimodal: new MultimodalProcessor(''),
      scheduler,
      telegram: new TelegramClient(''),
      whatsapp: new WhatsAppClient('', ''),
      cache,
    });

    await cache.setEphemeralValue('tg-link:lk_testtoken123', webUser.id, 600);

    const res = await orchestrator.handleIncomingMessage({
      platform: 'telegram',
      externalId: '99887766',
      displayName: 'Robiul TG',
      text: '/start lk_testtoken123',
    });
    expect(res.userId).toBe(webUser.id);
    expect(res.replyText).toContain('Connected to your MemoKernel account (Robiul)');

    const links = await store.listChannelLinks(webUser.id);
    expect(links.some((l) => l.platform === 'telegram' && l.externalId === '99887766')).toBe(true);

    // Token is single-use and cannot be replayed
    const replay = await orchestrator.handleIncomingMessage({
      platform: 'telegram',
      externalId: '99887766',
      text: '/start lk_testtoken123',
    });
    expect(replay.replyText).toContain('expired');
  });
});
