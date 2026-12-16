import { z } from 'zod';
import { SemanticMemoryCache } from '../cache/memoryCache.js';
import { config } from '../config.js';
import { IMemoryStore } from '../db/store.js';
import { IEmbeddingProvider } from '../llm/embeddings.js';
import { LLMRouter } from '../llm/router.js';
import { formatLocalTimeInTimezone, resolveTimezone } from '../reminders/timezone.js';
import {
  ExtractedMemoryCandidate,
  ExtractedReminderCandidate,
  ExtractedTransactionCandidate,
  LLMProviderMode,
  MessagingPlatform,
} from '../types/index.js';

const EntityTripletSchema = z.object({
  subject: z.string().min(1).max(80),
  predicate: z.string().min(1).max(60),
  object: z.string().min(1).max(120),
  confidence: z.number().min(0).max(1).optional().default(0.9),
});

const CandidateSchema = z.object({
  category: z.enum(['fact', 'preference', 'goal', 'episodic', 'constraint']),
  memoryType: z.enum(['episodic', 'semantic']).default('semantic'),
  content: z.string().min(3).max(300),
  importance: z.number().min(0).max(1).default(0.75),
  supersedesTopic: z.string().optional(),
  validUntil: z.string().nullable().optional(),
  entities: z.array(EntityTripletSchema).optional().default([]),
});

const ReminderCandidateSchema = z.object({
  title: z.string().min(2).max(200),
  notes: z.string().max(400).optional().default(''),
  dueAt: z.string().min(10),
  recurrence: z.enum(['none', 'daily', 'weekly', 'monthly']).optional().default('none'),
});

const TransactionCandidateSchema = z.object({
  type: z.enum(['expense', 'income', 'lent', 'borrowed']),
  amount: z.number().positive(),
  currency: z.string().max(10).optional().default('BDT'),
  category: z.string().max(40).optional().default('other'),
  counterparty: z.string().max(80).optional().default(''),
  note: z.string().max(240).default(''),
});

const ExtractionResponseSchema = z.object({
  memories: z.array(CandidateSchema).default([]),
  reminders: z.array(ReminderCandidateSchema).optional().default([]),
  transactions: z.array(TransactionCandidateSchema).optional().default([]),
});

const GEMINI_EXTRACTION_SCHEMA = {
  type: 'OBJECT',
  properties: {
    memories: {
      type: 'ARRAY',
      items: {
        type: 'OBJECT',
        properties: {
          category: {
            type: 'STRING',
            enum: ['fact', 'preference', 'goal', 'episodic', 'constraint'],
          },
          memoryType: {
            type: 'STRING',
            enum: ['episodic', 'semantic'],
          },
          content: { type: 'STRING' },
          importance: { type: 'NUMBER' },
          supersedesTopic: { type: 'STRING' },
          validUntil: { type: 'STRING', nullable: true },
          entities: {
            type: 'ARRAY',
            items: {
              type: 'OBJECT',
              properties: {
                subject: { type: 'STRING' },
                predicate: { type: 'STRING' },
                object: { type: 'STRING' },
                confidence: { type: 'NUMBER' },
              },
              required: ['subject', 'predicate', 'object'],
            },
          },
        },
        required: ['category', 'memoryType', 'content', 'importance'],
      },
    },
    reminders: {
      type: 'ARRAY',
      items: {
        type: 'OBJECT',
        properties: {
          title: { type: 'STRING' },
          notes: { type: 'STRING' },
          dueAt: { type: 'STRING' },
          recurrence: {
            type: 'STRING',
            enum: ['none', 'daily', 'weekly', 'monthly'],
          },
        },
        required: ['title', 'dueAt'],
      },
    },
    transactions: {
      type: 'ARRAY',
      items: {
        type: 'OBJECT',
        properties: {
          type: { type: 'STRING', enum: ['expense', 'income', 'lent', 'borrowed'] },
          amount: { type: 'NUMBER' },
          currency: { type: 'STRING' },
          category: { type: 'STRING' },
          counterparty: { type: 'STRING' },
          note: { type: 'STRING' },
        },
        required: ['type', 'amount', 'note'],
      },
    },
  },
  required: ['memories'],
};

const EXTRACTION_SYSTEM_PROMPT = `You are a precision multilingual memory, reminder, and knowledge-graph extraction engine for a consumer AI assistant.
You fluently understand English, Bengali (বাংলা), and Banglish (romanized Bengali such as "Kalke shokal 8 tay exam", "protidin rat 10 tay oshudh khabo", "ami Dhaka te thaki", "amar peanut allergy ache").

Given the current timestamp/timezone, a user's latest message, assistant reply, and existing active memories:
1. Extract durable, useful per-user facts/notes worth remembering in "memories".
2. Extract any time-bound reminder requests or scheduled tasks in "reminders" (converting relative phrases like "kalke shokal 8 tay", "আগামীকাল বিকেল ৫টায়", "in 30 minutes", "protidin shokal 9 tay" into exact ISO-8601 timestamps with timezone offset or UTC).

Memory Categories:
- "fact": biographical/stable facts or saved document/note details (location, job, family, pets, NID/prescription/bill info)
- "preference": likes, dislikes, diet, communication/formatting style, language preference
- "goal": active goals or projects
- "constraint": allergies, budget limits, medical/dietary restrictions, schedule constraints
- "episodic": time-bound events or recent experiences (set memoryType="episodic")

Memory Type:
- "semantic": durable long-term profile facts/preferences/constraints/goals
- "episodic": recent time-bound events that can later be compacted into semantic insights

Rules:
1. Ignore transient small talk ("hi", "thanks", "ok", "হ্যালো", "ধন্যবাদ"). Return {"memories": [], "reminders": []}.
2. Keep each memory atomic, self-contained, and written in clear third-person English or concise bilingual form ("User lives in Dhaka", "User has an exam tomorrow morning at 8 AM").
3. If the new fact updates or contradicts an existing memory, set "supersedesTopic" to a concise keyword describing the replaced attribute (e.g. "city", "diet", "job").
4. If the fact has a clear expiration date/time, set "validUntil" to an ISO-8601 timestamp; otherwise omit or set null.
5. Extract structured entity triplets in "entities" when concrete relationships exist (e.g. subject="User", predicate="LIVES_IN", object="Dhaka").
6. For "reminders": only extract when the user asks to be reminded or mentions a concrete upcoming task/deadline/alarm/recurring habit. Set "recurrence" to "daily" ("protidin"/"প্রতিদিন"), "weekly" ("proti shoptaho"/"প্রতি সপ্তাহে"), "monthly" ("proti mashe"/"প্রতি মাসে"), or "none".
7. For "transactions": extract any personal finance event mentioned in English, Bengali, or Banglish — e.g. expenses ("lunch e 350 taka khoroch holo" -> type="expense", amount=350, currency="BDT", category="food"), income ("salary 50000 tk pelam" -> type="income"), lent ("Rahim ke 1500 taka dhar dilam" -> type="lent", counterparty="Rahim"), borrowed ("Karim er kach theke 500 tk dhar nilam" -> type="borrowed", counterparty="Karim"). Default currency is "BDT" if "taka"/"tk"/"৳" is used.
8. Return STRICT JSON matching the schema.`;

export interface ExtractionOutcome {
  inserted: number;
  superseded: number;
  skippedDuplicates: number;
  entitiesUpserted: number;
  remindersCreated: number;
  transactionsLogged: number;
}

export type OnReminderCreatedHook = (params: {
  userId: string;
  candidate: ExtractedReminderCandidate;
  channel: MessagingPlatform;
  channelTarget?: string | null;
  timezone?: string;
}) => Promise<void>;

export class MemoryExtractorService {
  private onReminderCreated?: OnReminderCreatedHook;

  constructor(
    private store: IMemoryStore,
    private embedder: IEmbeddingProvider,
    private router: LLMRouter,
    private cache?: SemanticMemoryCache
  ) {}

  setReminderHook(hook: OnReminderCreatedHook): void {
    this.onReminderCreated = hook;
  }

  async extractAndPersist(params: {
    userId: string;
    conversationId: string;
    userMessage: string;
    assistantMessage: string;
    provider: LLMProviderMode;
    channel?: MessagingPlatform;
    channelTarget?: string | null;
    timezone?: string;
  }): Promise<ExtractionOutcome> {
    const {
      userId,
      conversationId,
      userMessage,
      assistantMessage,
      provider,
      channel = 'web',
      channelTarget = null,
      timezone = config.DEFAULT_TIMEZONE,
    } = params;
    const existingActive = await this.store.listMemories(userId, false);

    const existingList = existingActive
      .slice(0, 25)
      .map((m) => `- [${m.category}/${m.memoryType}] ${m.content}`)
      .join('\n');

    const effectiveTz = resolveTimezone(timezone, config.DEFAULT_TIMEZONE);
    const prompt = [
      `Current User Local Time: ${formatLocalTimeInTimezone(effectiveTz)}`,
      `Current UTC Time: ${new Date().toISOString()}`,
      `User Timezone: ${effectiveTz}`,
      `IMPORTANT: Interpret all user-mentioned times (e.g. "10:07 AM", "tomorrow 9 AM") in the User Timezone (${effectiveTz}) and output dueAt as an exact ISO-8601 timestamp with offset or UTC (Z).`,
      ``,
      `Existing Active Memories:\n${existingList || 'None'}`,
      ``,
      `Latest User Message:\n${userMessage}`,
      ``,
      `Assistant Reply:\n${assistantMessage}`,
    ].join('\n');

    const llmRes = await this.router.generate({
      provider,
      jsonMode: true,
      responseSchema: GEMINI_EXTRACTION_SCHEMA,
      temperature: 0.1,
      messages: [
        { role: 'system', content: EXTRACTION_SYSTEM_PROMPT },
        { role: 'user', content: prompt },
      ],
    });

    const cleaned = llmRes.text
      .trim()
      .replace(/^```json\s*/i, '')
      .replace(/```$/i, '')
      .trim();

    let candidates: ExtractedMemoryCandidate[] = [];
    let reminderCandidates: ExtractedReminderCandidate[] = [];
    let transactionCandidates: ExtractedTransactionCandidate[] = [];
    const parsedJson = JSON.parse(cleaned) as unknown;
    const validated = ExtractionResponseSchema.safeParse(parsedJson);
    if (!validated.success) {
      throw new Error(`Strict extraction schema validation failed: ${validated.error.message}`);
    }
    candidates = validated.data.memories;
    reminderCandidates = validated.data.reminders ?? [];
    transactionCandidates = validated.data.transactions ?? [];

    let inserted = 0;
    let superseded = 0;
    let skippedDuplicates = 0;
    let entitiesUpserted = 0;
    let remindersCreated = 0;
    let transactionsLogged = 0;

    for (const candidate of candidates) {
      const embedding = await this.embedder.embed(candidate.content);
      const nearest = await this.store.searchMemoriesByVector(userId, embedding, 6);

      // 1. Exact or near-exact duplicate check
      const exactDup = nearest.find(
        (n) =>
          n.memory.content.toLowerCase().trim() === candidate.content.toLowerCase().trim() ||
          n.similarity >= 0.94
      );
      if (exactDup) {
        skippedDuplicates++;
        continue;
      }

      // 2. Conflict / update detection
      const topic = candidate.supersedesTopic?.toLowerCase().trim();
      const conflicting = nearest.filter((n) => {
        if (n.memory.status !== 'active') return false;
        const sameCategory = n.memory.category === candidate.category;
        const topicMatch =
          Boolean(topic) &&
          (n.memory.content.toLowerCase().includes(topic!) ||
            (topic === 'city' && /lives in|moved to|city|located in|thaki|basa|থাকে|বাসা/i.test(n.memory.content)) ||
            (topic === 'location' && /lives in|moved to|located in|thaki|basa|থাকে|বাসা/i.test(n.memory.content)) ||
            (topic === 'diet' && /vegetarian|vegan|keto|diet|pescatarian|omnivore|khabar|খাবার/i.test(n.memory.content)));
        return topicMatch || (sameCategory && n.similarity >= 0.78);
      });

      const created = await this.store.createMemory({
        userId,
        category: candidate.category,
        memoryType: candidate.memoryType,
        content: candidate.content,
        embedding,
        importance: candidate.importance,
        sourceConversationId: conversationId,
        validUntil: candidate.validUntil ?? null,
      });
      inserted++;

      await this.store.addAuditLog({
        userId,
        memoryId: created.id,
        action: 'INSERT',
        details: {
          category: created.category,
          memoryType: created.memoryType,
          content: created.content,
        },
      });

      // Upsert structured Knowledge Graph triplets
      for (const triplet of candidate.entities ?? []) {
        await this.store.upsertEntity({
          userId,
          subject: triplet.subject,
          predicate: triplet.predicate,
          object: triplet.object,
          confidence: triplet.confidence ?? 0.9,
          sourceMemoryId: created.id,
        });
        entitiesUpserted++;
      }

      for (const old of conflicting) {
        await this.store.markMemoryStatus(old.memory.id, userId, 'superseded', created.id);
        superseded++;
        await this.store.addAuditLog({
          userId,
          memoryId: old.memory.id,
          action: 'SUPERSEDE',
          details: {
            oldContent: old.memory.content,
            newContent: created.content,
            supersededBy: created.id,
          },
        });
      }
    }

    // Persist & schedule extracted proactive reminders
    for (const rem of reminderCandidates) {
      const dueMs = Date.parse(rem.dueAt);
      if (Number.isNaN(dueMs)) continue;
      if (this.onReminderCreated) {
        await this.onReminderCreated({
          userId,
          candidate: rem,
          channel,
          channelTarget,
          timezone: effectiveTz,
        });
      } else {
        await this.store.createReminder({
          userId,
          title: rem.title,
          notes: rem.notes,
          dueAt: new Date(dueMs).toISOString(),
          timezone: effectiveTz,
          recurrence: rem.recurrence ?? 'none',
          channel,
          channelTarget,
        });
      }
      remindersCreated++;
    }

    // Persist extracted finance transactions (expenses, income, lent, borrowed)
    for (const tx of transactionCandidates) {
      if (!Number.isFinite(tx.amount) || tx.amount <= 0) continue;
      await this.store.createTransaction({
        userId,
        type: tx.type,
        amount: tx.amount,
        currency: tx.currency ?? 'BDT',
        category: tx.category ?? 'other',
        counterparty: tx.counterparty ?? '',
        note: tx.note,
      });
      transactionsLogged++;
    }

    if ((inserted > 0 || superseded > 0 || entitiesUpserted > 0) && this.cache) {
      await this.cache.invalidateUser(userId);
    }

    return {
      inserted,
      superseded,
      skippedDuplicates,
      entitiesUpserted,
      remindersCreated,
      transactionsLogged,
    };
  }
}
