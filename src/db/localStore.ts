import crypto from 'node:crypto';
import fs from 'node:fs/promises';
import path from 'node:path';
import {
  AdminBroadcastLog,
  ChannelLink,
  ChatMessage,
  Conversation,
  FinanceTransaction,
  GoogleCalendarConnection,
  MemoryAuditLog,
  MemoryCategory,
  MemoryEntity,
  MemoryStatus,
  MemoryType,
  Reminder,
  ReminderRecurrence,
  ReminderStatus,
  StoredFile,
  StudyQuiz,
  UserMemory,
  UserProfile,
  UserRecord,
  UserSubscription,
} from '../types/index.js';
import {
  CreateMemoryInput,
  CreateQuizInput,
  CreateReminderInput,
  CreateStoredFileInput,
  CreateTransactionInput,
  CreateUserInput,
  IMemoryStore,
  UpsertChannelLinkInput,
  UpsertEntityInput,
  UpsertSubscriptionInput,
} from './store.js';

interface StoreData {
  users: UserRecord[];
  conversations: Conversation[];
  messages: ChatMessage[];
  memories: UserMemory[];
  entities: MemoryEntity[];
  auditLogs: MemoryAuditLog[];
  reminders: Reminder[];
  channelLinks: ChannelLink[];
  files: StoredFile[];
  subscriptions: UserSubscription[];
  calendarConnections: GoogleCalendarConnection[];
  transactions: FinanceTransaction[];
  quizzes: StudyQuiz[];
  adminBroadcasts?: AdminBroadcastLog[];
  passwordResetCodes?: Array<{ email: string; codeHash: string; expiresAt: string }>;
}

function cosineSimilarity(a: number[], b: number[]): number {
  const len = Math.min(a.length, b.length);
  if (len === 0) return 0;
  let dot = 0;
  let normA = 0;
  let normB = 0;
  for (let i = 0; i < len; i++) {
    dot += a[i] * b[i];
    normA += a[i] * a[i];
    normB += b[i] * b[i];
  }
  const denom = Math.sqrt(normA) * Math.sqrt(normB);
  return denom === 0 ? 0 : dot / denom;
}

function toPublicUser(u: UserRecord): UserProfile {
  const { passwordHash: _ph, ...pub } = u;
  return pub;
}

export class LocalJsonVectorStore implements IMemoryStore {
  readonly mode = 'local-json-vector' as const;
  private data: StoreData = {
    users: [],
    conversations: [],
    messages: [],
    memories: [],
    entities: [],
    auditLogs: [],
    reminders: [],
    channelLinks: [],
    files: [],
    subscriptions: [],
    calendarConnections: [],
    transactions: [],
    quizzes: [],
  };

  constructor(private filePath: string | null) {}

  async init(): Promise<void> {
    if (!this.filePath) return;
    try {
      const raw = await fs.readFile(this.filePath, 'utf-8');
      const parsed = JSON.parse(raw) as Partial<StoreData>;
      this.data = {
        users: parsed.users ?? [],
        conversations: parsed.conversations ?? [],
        messages: parsed.messages ?? [],
        memories: parsed.memories ?? [],
        entities: parsed.entities ?? [],
        auditLogs: parsed.auditLogs ?? [],
        reminders: parsed.reminders ?? [],
        channelLinks: parsed.channelLinks ?? [],
        files: parsed.files ?? [],
        subscriptions: parsed.subscriptions ?? [],
        calendarConnections: parsed.calendarConnections ?? [],
        transactions: parsed.transactions ?? [],
        quizzes: parsed.quizzes ?? [],
      };
    } catch {
      await this.persist();
    }
  }

  private async persist(): Promise<void> {
    if (!this.filePath) return;
    await fs.mkdir(path.dirname(this.filePath), { recursive: true });
    await fs.writeFile(this.filePath, JSON.stringify(this.data, null, 2), 'utf-8');
  }

  async createUser(input: CreateUserInput): Promise<UserProfile> {
    const email = input.email.trim().toLowerCase();
    if (this.data.users.some((u) => u.email.toLowerCase() === email)) {
      throw new Error('Email already registered');
    }
    const record: UserRecord = {
      id: input.id ?? `usr_${crypto.randomUUID()}`,
      email,
      passwordHash: input.passwordHash,
      name: input.name.trim(),
      role: input.role ?? 'user',
      avatarColor: input.avatarColor ?? '#15803d',
      bio: input.bio ?? '',
      timezone: input.timezone ?? 'UTC',
      createdAt: new Date().toISOString(),
    };
    this.data.users.push(record);
    await this.persist();
    return toPublicUser(record);
  }

  async listUsers(): Promise<UserProfile[]> {
    return this.data.users.map(toPublicUser);
  }

  async getUser(userId: string): Promise<UserProfile | null> {
    const found = this.data.users.find((u) => u.id === userId);
    return found ? toPublicUser(found) : null;
  }

  async getUserByEmail(email: string): Promise<UserRecord | null> {
    return this.data.users.find((u) => u.email.toLowerCase() === email.trim().toLowerCase()) ?? null;
  }

  async updateUserTimezone(userId: string, timezone: string): Promise<boolean> {
    const found = this.data.users.find((u) => u.id === userId);
    if (!found) return false;
    found.timezone = timezone.trim();
    await this.persist();
    return true;
  }

  async updateUserPassword(userId: string, passwordHash: string): Promise<boolean> {
    const found = this.data.users.find((u) => u.id === userId);
    if (!found) return false;
    found.passwordHash = passwordHash;
    await this.persist();
    return true;
  }

  async savePasswordResetCode(email: string, codeHash: string, expiresAt: string): Promise<void> {
    const normalized = email.trim().toLowerCase();
    const list = (this.data.passwordResetCodes ?? []).filter((c) => c.email !== normalized);
    list.push({ email: normalized, codeHash, expiresAt });
    this.data.passwordResetCodes = list;
    await this.persist();
  }

  async consumePasswordResetCode(email: string, codeHash: string): Promise<boolean> {
    const normalized = email.trim().toLowerCase();
    const now = Date.now();
    const list = this.data.passwordResetCodes ?? [];
    const idx = list.findIndex(
      (c) => c.email === normalized && c.codeHash === codeHash && Date.parse(c.expiresAt) > now
    );
    if (idx === -1) return false;
    list.splice(idx, 1);
    this.data.passwordResetCodes = list;
    await this.persist();
    return true;
  }

  async updateUserProfile(
    userId: string,
    updates: { name?: string; bio?: string }
  ): Promise<UserProfile | null> {
    const found = this.data.users.find((u) => u.id === userId);
    if (!found) return null;
    if (updates.name !== undefined) {
      found.name = updates.name.trim();
    }
    if (updates.bio !== undefined) {
      found.bio = updates.bio.trim();
    }
    await this.persist();
    const { passwordHash: _ph, ...profile } = found;
    return profile;
  }

  async updateUserAdminFlags(
    userId: string,
    updates: { isSuspended?: boolean; adminFlags?: string[] }
  ): Promise<UserProfile | null> {
    const found = this.data.users.find((u) => u.id === userId);
    if (!found) return null;
    if (updates.isSuspended !== undefined) {
      found.isSuspended = updates.isSuspended;
    }
    if (updates.adminFlags !== undefined) {
      found.adminFlags = [...new Set(updates.adminFlags.map((f) => f.trim().toLowerCase()).filter(Boolean))];
    }
    await this.persist();
    const { passwordHash: _ph, ...profile } = found;
    return profile;
  }

  async recordAdminBroadcast(
    input: Omit<AdminBroadcastLog, 'id' | 'createdAt'>
  ): Promise<AdminBroadcastLog> {
    const entry: AdminBroadcastLog = {
      id: `bcast_${crypto.randomUUID()}`,
      ...input,
      createdAt: new Date().toISOString(),
    };
    this.data.adminBroadcasts = [entry, ...(this.data.adminBroadcasts ?? [])].slice(0, 200);
    await this.persist();
    return entry;
  }

  async listAdminBroadcasts(limit = 50): Promise<AdminBroadcastLog[]> {
    return (this.data.adminBroadcasts ?? []).slice(0, limit);
  }

  async purgeUserData(userId: string): Promise<boolean> {
    const exists = this.data.users.some((u) => u.id === userId);
    if (!exists) return false;
    this.data.quizzes = this.data.quizzes.filter((q) => q.userId !== userId);
    this.data.transactions = this.data.transactions.filter((t) => t.userId !== userId);
    this.data.calendarConnections = this.data.calendarConnections.filter((c) => c.userId !== userId);
    this.data.subscriptions = this.data.subscriptions.filter((s) => s.userId !== userId);
    this.data.files = this.data.files.filter((f) => f.userId !== userId);
    this.data.channelLinks = this.data.channelLinks.filter((c) => c.userId !== userId);
    this.data.reminders = this.data.reminders.filter((r) => r.userId !== userId);
    this.data.entities = this.data.entities.filter((e) => e.userId !== userId);
    this.data.memories = this.data.memories.filter((m) => m.userId !== userId);
    this.data.auditLogs = this.data.auditLogs.filter((a) => a.userId !== userId);
    this.data.messages = this.data.messages.filter((m) => m.userId !== userId);
    this.data.conversations = this.data.conversations.filter((c) => c.userId !== userId);
    this.data.users = this.data.users.filter((u) => u.id !== userId);
    await this.persist();
    return true;
  }

  async listConversations(userId: string): Promise<Conversation[]> {
    return this.data.conversations
      .filter((c) => c.userId === userId)
      .sort((a, b) => Date.parse(b.updatedAt) - Date.parse(a.updatedAt));
  }

  async createConversation(userId: string, title = 'New Conversation'): Promise<Conversation> {
    const now = new Date().toISOString();
    const conv: Conversation = {
      id: crypto.randomUUID(),
      userId,
      title,
      rollingSummary: '',
      createdAt: now,
      updatedAt: now,
    };
    this.data.conversations.push(conv);
    await this.persist();
    return conv;
  }

  async getConversation(conversationId: string, userId: string): Promise<Conversation | null> {
    return (
      this.data.conversations.find((c) => c.id === conversationId && c.userId === userId) ?? null
    );
  }

  async updateConversationSummary(
    conversationId: string,
    userId: string,
    summary: string,
    title?: string
  ): Promise<void> {
    const conv = this.data.conversations.find(
      (c) => c.id === conversationId && c.userId === userId
    );
    if (!conv) return;
    conv.rollingSummary = summary;
    if (title) conv.title = title;
    conv.updatedAt = new Date().toISOString();
    await this.persist();
  }

  async addMessage(msg: Omit<ChatMessage, 'id' | 'createdAt'>): Promise<ChatMessage> {
    const now = new Date().toISOString();
    const full: ChatMessage = {
      ...msg,
      id: crypto.randomUUID(),
      createdAt: now,
    };
    this.data.messages.push(full);
    const conv = this.data.conversations.find(
      (c) => c.id === msg.conversationId && c.userId === msg.userId
    );
    if (conv) {
      conv.updatedAt = now;
      if (conv.title === 'New Conversation' && msg.role === 'user') {
        conv.title = msg.content.slice(0, 48);
      }
    }
    await this.persist();
    return full;
  }

  async getMessages(conversationId: string, userId: string, limit = 50): Promise<ChatMessage[]> {
    return this.data.messages
      .filter((m) => m.conversationId === conversationId && m.userId === userId)
      .slice(-limit);
  }

  async countUserMessagesSince(userId: string, sinceIso: string): Promise<number> {
    const sinceMs = Date.parse(sinceIso);
    return this.data.messages.filter(
      (m) => m.userId === userId && m.role === 'user' && Date.parse(m.createdAt) >= sinceMs
    ).length;
  }

  async countUserMessagesInRange(userId: string, fromIso: string, toIso: string): Promise<number> {
    const fromMs = Date.parse(fromIso);
    const toMs = Date.parse(toIso);
    return this.data.messages.filter((m) => {
      if (m.userId !== userId || m.role !== 'user') return false;
      const t = Date.parse(m.createdAt);
      return t >= fromMs && t <= toMs;
    }).length;
  }

  async listMemories(userId: string, includeInactive = false): Promise<UserMemory[]> {
    const allowed: MemoryStatus[] = includeInactive
      ? ['active', 'superseded', 'compacted']
      : ['active'];
    return this.data.memories
      .filter((m) => m.userId === userId && allowed.includes(m.status))
      .sort((a, b) => Date.parse(b.updatedAt) - Date.parse(a.updatedAt));
  }

  async createMemory(input: CreateMemoryInput): Promise<UserMemory> {
    const now = new Date().toISOString();
    const mem: UserMemory = {
      id: crypto.randomUUID(),
      userId: input.userId,
      category: input.category,
      memoryType: input.memoryType ?? (input.category === 'episodic' ? 'episodic' : 'semantic'),
      content: input.content,
      embedding: input.embedding,
      importance: Math.max(0, Math.min(1, input.importance)),
      status: 'active',
      supersededBy: null,
      sourceConversationId: input.sourceConversationId ?? null,
      validFrom: input.validFrom ?? now,
      validUntil: input.validUntil ?? null,
      accessCount: 0,
      compactedFrom: input.compactedFrom ?? [],
      createdAt: now,
      updatedAt: now,
      lastAccessedAt: now,
    };
    this.data.memories.push(mem);
    await this.persist();
    return mem;
  }

  async updateMemoryContent(
    memoryId: string,
    userId: string,
    updates: {
      content?: string;
      category?: MemoryCategory;
      memoryType?: MemoryType;
      importance?: number;
      embedding?: number[];
      validUntil?: string | null;
    }
  ): Promise<UserMemory | null> {
    const mem = this.data.memories.find(
      (m) => m.id === memoryId && m.userId === userId && m.status !== 'deleted'
    );
    if (!mem) return null;
    if (updates.content !== undefined) mem.content = updates.content;
    if (updates.category !== undefined) mem.category = updates.category;
    if (updates.memoryType !== undefined) mem.memoryType = updates.memoryType;
    if (updates.importance !== undefined) mem.importance = updates.importance;
    if (updates.embedding !== undefined) mem.embedding = updates.embedding;
    if (updates.validUntil !== undefined) mem.validUntil = updates.validUntil;
    mem.updatedAt = new Date().toISOString();
    await this.persist();
    return mem;
  }

  async markMemoryStatus(
    memoryId: string,
    userId: string,
    status: MemoryStatus,
    supersededBy?: string | null
  ): Promise<boolean> {
    const mem = this.data.memories.find((m) => m.id === memoryId && m.userId === userId);
    if (!mem) return false;
    mem.status = status;
    if (supersededBy !== undefined) mem.supersededBy = supersededBy;
    if (status === 'superseded' || status === 'compacted' || status === 'deleted') {
      mem.validUntil = mem.validUntil ?? new Date().toISOString();
    }
    mem.updatedAt = new Date().toISOString();
    await this.persist();
    return true;
  }

  async touchMemories(memoryIds: string[], userId: string): Promise<void> {
    const set = new Set(memoryIds);
    const now = new Date().toISOString();
    for (const mem of this.data.memories) {
      if (mem.userId === userId && set.has(mem.id)) {
        mem.lastAccessedAt = now;
        mem.accessCount = (mem.accessCount ?? 0) + 1;
      }
    }
    await this.persist();
  }

  async searchMemoriesByVector(
    userId: string,
    queryEmbedding: number[],
    topK: number
  ): Promise<Array<{ memory: UserMemory; similarity: number }>> {
    const nowMs = Date.now();
    return this.data.memories
      .filter((m) => {
        if (m.userId !== userId || m.status !== 'active') return false;
        if (m.validUntil && Date.parse(m.validUntil) <= nowMs) return false;
        return true;
      })
      .map((memory) => ({
        memory,
        similarity: cosineSimilarity(queryEmbedding, memory.embedding),
      }))
      .sort((a, b) => b.similarity - a.similarity)
      .slice(0, topK);
  }

  async upsertEntity(input: UpsertEntityInput): Promise<MemoryEntity> {
    const now = new Date().toISOString();
    const subj = input.subject.trim();
    const pred = input.predicate.trim().toUpperCase();
    const obj = input.object.trim();

    const existing = this.data.entities.find(
      (e) =>
        e.userId === input.userId &&
        !e.validUntil &&
        e.subject.toLowerCase() === subj.toLowerCase() &&
        e.predicate.toLowerCase() === pred.toLowerCase() &&
        e.object.toLowerCase() === obj.toLowerCase()
    );

    if (existing) {
      existing.confidence = Math.max(existing.confidence, input.confidence ?? 0.9);
      existing.sourceMemoryId = input.sourceMemoryId ?? existing.sourceMemoryId;
      existing.updatedAt = now;
      await this.persist();
      return existing;
    }

    const created: MemoryEntity = {
      id: crypto.randomUUID(),
      userId: input.userId,
      subject: subj,
      predicate: pred,
      object: obj,
      confidence: Math.max(0, Math.min(1, input.confidence ?? 0.9)),
      sourceMemoryId: input.sourceMemoryId ?? null,
      validFrom: now,
      validUntil: null,
      createdAt: now,
      updatedAt: now,
    };
    this.data.entities.push(created);
    await this.persist();
    return created;
  }

  async listEntities(userId: string, activeOnly = true): Promise<MemoryEntity[]> {
    const nowMs = Date.now();
    return this.data.entities
      .filter((e) => {
        if (e.userId !== userId) return false;
        if (activeOnly && e.validUntil && Date.parse(e.validUntil) <= nowMs) return false;
        return true;
      })
      .sort((a, b) => Date.parse(b.updatedAt) - Date.parse(a.updatedAt));
  }

  async expireEntity(entityId: string, userId: string): Promise<boolean> {
    const entity = this.data.entities.find((e) => e.id === entityId && e.userId === userId);
    if (!entity) return false;
    entity.validUntil = new Date().toISOString();
    entity.updatedAt = entity.validUntil;
    await this.persist();
    return true;
  }

  async addAuditLog(log: Omit<MemoryAuditLog, 'id' | 'createdAt'>): Promise<MemoryAuditLog> {
    const full: MemoryAuditLog = {
      ...log,
      id: crypto.randomUUID(),
      createdAt: new Date().toISOString(),
    };
    this.data.auditLogs.push(full);
    await this.persist();
    return full;
  }

  async listAuditLogs(userId: string, limit = 30): Promise<MemoryAuditLog[]> {
    return this.data.auditLogs
      .filter((l) => l.userId === userId)
      .slice(-limit)
      .reverse();
  }

  async createReminder(input: CreateReminderInput): Promise<Reminder> {
    const now = new Date().toISOString();
    const reminder: Reminder = {
      id: crypto.randomUUID(),
      userId: input.userId,
      title: input.title.trim(),
      notes: (input.notes ?? '').trim(),
      dueAt: new Date(input.dueAt).toISOString(),
      timezone: input.timezone ?? 'UTC',
      recurrence: input.recurrence ?? 'none',
      status: 'pending',
      channel: input.channel ?? 'web',
      channelTarget: input.channelTarget ?? null,
      followUpCount: 0,
      lastSentAt: null,
      googleEventId: input.googleEventId ?? null,
      createdAt: now,
      updatedAt: now,
    };
    this.data.reminders.push(reminder);
    await this.persist();
    return reminder;
  }

  async getReminder(reminderId: string, userId?: string): Promise<Reminder | null> {
    return (
      this.data.reminders.find(
        (r) => r.id === reminderId && (userId === undefined || r.userId === userId)
      ) ?? null
    );
  }

  async getReminderByGoogleEventId(userId: string, googleEventId: string): Promise<Reminder | null> {
    return (
      this.data.reminders.find(
        (r) => r.userId === userId && r.googleEventId === googleEventId
      ) ?? null
    );
  }

  async listReminders(userId: string, includeInactive = false): Promise<Reminder[]> {
    const activeStatuses: ReminderStatus[] = ['pending', 'snoozed', 'sent'];
    return this.data.reminders
      .filter((r) => r.userId === userId && (includeInactive || activeStatuses.includes(r.status)))
      .sort((a, b) => Date.parse(a.dueAt) - Date.parse(b.dueAt));
  }

  async listDueReminders(beforeIso: string): Promise<Reminder[]> {
    const cutoff = Date.parse(beforeIso);
    return this.data.reminders
      .filter(
        (r) =>
          (r.status === 'pending' || r.status === 'snoozed') &&
          Date.parse(r.dueAt) <= cutoff
      )
      .sort((a, b) => Date.parse(a.dueAt) - Date.parse(b.dueAt));
  }

  async updateReminder(
    reminderId: string,
    userId: string,
    updates: {
      title?: string;
      notes?: string;
      dueAt?: string;
      recurrence?: ReminderRecurrence;
      status?: ReminderStatus;
      followUpCount?: number;
      lastSentAt?: string | null;
      googleEventId?: string | null;
    }
  ): Promise<Reminder | null> {
    const rem = this.data.reminders.find((r) => r.id === reminderId && r.userId === userId);
    if (!rem) return null;
    if (updates.title !== undefined) rem.title = updates.title.trim();
    if (updates.notes !== undefined) rem.notes = updates.notes.trim();
    if (updates.dueAt !== undefined) rem.dueAt = new Date(updates.dueAt).toISOString();
    if (updates.recurrence !== undefined) rem.recurrence = updates.recurrence;
    if (updates.status !== undefined) rem.status = updates.status;
    if (updates.followUpCount !== undefined) rem.followUpCount = updates.followUpCount;
    if (updates.lastSentAt !== undefined) rem.lastSentAt = updates.lastSentAt;
    if (updates.googleEventId !== undefined) rem.googleEventId = updates.googleEventId;
    rem.updatedAt = new Date().toISOString();
    await this.persist();
    return rem;
  }

  async upsertChannelLink(input: UpsertChannelLinkInput): Promise<ChannelLink> {
    const now = new Date().toISOString();
    const extId = input.externalId.trim();
    // Enforce max 1 linked account per platform per user
    this.data.channelLinks = this.data.channelLinks.filter(
      (c) => !(c.userId === input.userId && c.platform === input.platform && c.externalId !== extId)
    );
    const existing = this.data.channelLinks.find(
      (c) => c.platform === input.platform && c.externalId === extId
    );
    if (existing) {
      existing.userId = input.userId;
      existing.displayName = input.displayName ?? existing.displayName;
      existing.updatedAt = now;
      await this.persist();
      return existing;
    }
    const created: ChannelLink = {
      id: crypto.randomUUID(),
      userId: input.userId,
      platform: input.platform,
      externalId: extId,
      displayName: input.displayName ?? '',
      createdAt: now,
      updatedAt: now,
    };
    this.data.channelLinks.push(created);
    await this.persist();
    return created;
  }

  async getChannelLink(
    platform: 'telegram' | 'whatsapp',
    externalId: string
  ): Promise<ChannelLink | null> {
    const extId = externalId.trim();
    return (
      this.data.channelLinks.find((c) => c.platform === platform && c.externalId === extId) ?? null
    );
  }

  async listChannelLinks(userId: string): Promise<ChannelLink[]> {
    return this.data.channelLinks.filter((c) => c.userId === userId);
  }

  async deleteChannelLinksByPlatform(
    userId: string,
    platform: 'telegram' | 'whatsapp'
  ): Promise<number> {
    const before = this.data.channelLinks.length;
    this.data.channelLinks = this.data.channelLinks.filter(
      (c) => !(c.userId === userId && c.platform === platform)
    );
    const removed = before - this.data.channelLinks.length;
    if (removed > 0) await this.persist();
    return removed;
  }

  async createStoredFile(input: CreateStoredFileInput): Promise<StoredFile> {
    const file: StoredFile = {
      id: input.id ?? crypto.randomUUID(),
      userId: input.userId,
      filename: input.filename,
      mimeType: input.mimeType,
      kind: input.kind,
      sizeBytes: input.sizeBytes,
      storageBackend: input.storageBackend,
      objectKey: input.objectKey,
      extractedSummary: input.extractedSummary ?? '',
      createdAt: new Date().toISOString(),
    };
    this.data.files.push(file);
    await this.persist();
    return file;
  }

  async getStoredFile(fileId: string, userId: string): Promise<StoredFile | null> {
    return this.data.files.find((f) => f.id === fileId && f.userId === userId) ?? null;
  }

  async listStoredFiles(userId: string): Promise<StoredFile[]> {
    return this.data.files
      .filter((f) => f.userId === userId)
      .sort((a, b) => Date.parse(b.createdAt) - Date.parse(a.createdAt));
  }

  async deleteStoredFile(fileId: string, userId: string): Promise<boolean> {
    const before = this.data.files.length;
    this.data.files = this.data.files.filter((f) => !(f.id === fileId && f.userId === userId));
    if (this.data.files.length === before) return false;
    await this.persist();
    return true;
  }

  async getSubscription(userId: string): Promise<UserSubscription> {
    const found = this.data.subscriptions.find((s) => s.userId === userId);
    if (found) return found;
    return {
      userId,
      plan: 'free',
      status: 'active',
      provider: 'none',
      providerRef: null,
      currentPeriodEnd: null,
      updatedAt: new Date().toISOString(),
    };
  }

  async upsertSubscription(input: UpsertSubscriptionInput): Promise<UserSubscription> {
    const now = new Date().toISOString();
    const existing = this.data.subscriptions.find((s) => s.userId === input.userId);
    if (existing) {
      existing.plan = input.plan;
      existing.status = input.status;
      existing.provider = input.provider;
      existing.providerRef = input.providerRef ?? existing.providerRef ?? null;
      existing.currentPeriodEnd = input.currentPeriodEnd ?? existing.currentPeriodEnd ?? null;
      existing.updatedAt = now;
      await this.persist();
      return existing;
    }
    const created: UserSubscription = {
      userId: input.userId,
      plan: input.plan,
      status: input.status,
      provider: input.provider,
      providerRef: input.providerRef ?? null,
      currentPeriodEnd: input.currentPeriodEnd ?? null,
      updatedAt: now,
    };
    this.data.subscriptions.push(created);
    await this.persist();
    return created;
  }

  async getGoogleCalendarConnection(userId: string): Promise<GoogleCalendarConnection | null> {
    return this.data.calendarConnections.find((c) => c.userId === userId) ?? null;
  }

  async upsertGoogleCalendarConnection(
    conn: Omit<GoogleCalendarConnection, 'updatedAt'>
  ): Promise<GoogleCalendarConnection> {
    const now = new Date().toISOString();
    const existing = this.data.calendarConnections.find((c) => c.userId === conn.userId);
    if (existing) {
      Object.assign(existing, conn, { updatedAt: now });
      await this.persist();
      return existing;
    }
    const created: GoogleCalendarConnection = { ...conn, updatedAt: now };
    this.data.calendarConnections.push(created);
    await this.persist();
    return created;
  }

  async deleteGoogleCalendarConnection(userId: string): Promise<boolean> {
    const before = this.data.calendarConnections.length;
    this.data.calendarConnections = this.data.calendarConnections.filter(
      (c) => c.userId !== userId
    );
    if (this.data.calendarConnections.length === before) return false;
    await this.persist();
    return true;
  }

  async createTransaction(input: CreateTransactionInput): Promise<FinanceTransaction> {
    const now = new Date().toISOString();
    const tx: FinanceTransaction = {
      id: crypto.randomUUID(),
      userId: input.userId,
      type: input.type,
      amount: Math.abs(Number(input.amount)),
      currency: (input.currency || 'USD').toUpperCase(),
      category: (input.category || 'other').toLowerCase(),
      counterparty: (input.counterparty || '').trim(),
      note: (input.note || '').trim(),
      occurredAt: input.occurredAt ? new Date(input.occurredAt).toISOString() : now,
      createdAt: now,
    };
    this.data.transactions.push(tx);
    await this.persist();
    return tx;
  }

  async listTransactions(userId: string, limit = 100): Promise<FinanceTransaction[]> {
    return this.data.transactions
      .filter((t) => t.userId === userId)
      .sort((a, b) => Date.parse(b.occurredAt) - Date.parse(a.occurredAt))
      .slice(0, limit);
  }

  async deleteTransaction(transactionId: string, userId: string): Promise<boolean> {
    const before = this.data.transactions.length;
    this.data.transactions = this.data.transactions.filter(
      (t) => !(t.id === transactionId && t.userId === userId)
    );
    if (this.data.transactions.length === before) return false;
    await this.persist();
    return true;
  }

  async createQuiz(input: CreateQuizInput): Promise<StudyQuiz> {
    const quiz: StudyQuiz = {
      id: crypto.randomUUID(),
      userId: input.userId,
      topic: input.topic.trim(),
      questions: input.questions,
      score: null,
      totalQuestions: input.questions.length,
      completedAt: null,
      createdAt: new Date().toISOString(),
    };
    this.data.quizzes.push(quiz);
    await this.persist();
    return quiz;
  }

  async getQuiz(quizId: string, userId: string): Promise<StudyQuiz | null> {
    return this.data.quizzes.find((q) => q.id === quizId && q.userId === userId) ?? null;
  }

  async listQuizzes(userId: string, limit = 20): Promise<StudyQuiz[]> {
    return this.data.quizzes
      .filter((q) => q.userId === userId)
      .sort((a, b) => Date.parse(b.createdAt) - Date.parse(a.createdAt))
      .slice(0, limit);
  }

  async recordQuizScore(quizId: string, userId: string, score: number): Promise<StudyQuiz | null> {
    const quiz = this.data.quizzes.find((q) => q.id === quizId && q.userId === userId);
    if (!quiz) return null;
    quiz.score = score;
    quiz.completedAt = new Date().toISOString();
    await this.persist();
    return quiz;
  }

  async mergeUserData(sourceUserId: string, targetUserId: string): Promise<void> {
    if (!sourceUserId || !targetUserId || sourceUserId === targetUserId) return;
    for (const c of this.data.conversations) if (c.userId === sourceUserId) c.userId = targetUserId;
    for (const m of this.data.messages) if (m.userId === sourceUserId) m.userId = targetUserId;
    for (const mem of this.data.memories) if (mem.userId === sourceUserId) mem.userId = targetUserId;
    for (const ent of this.data.entities) if (ent.userId === sourceUserId) ent.userId = targetUserId;
    for (const log of this.data.auditLogs) if (log.userId === sourceUserId) log.userId = targetUserId;
    for (const rem of this.data.reminders) if (rem.userId === sourceUserId) rem.userId = targetUserId;
    for (const f of this.data.files) if (f.userId === sourceUserId) f.userId = targetUserId;
    for (const tx of this.data.transactions) if (tx.userId === sourceUserId) tx.userId = targetUserId;
    for (const q of this.data.quizzes) if (q.userId === sourceUserId) q.userId = targetUserId;
    for (const link of this.data.channelLinks) if (link.userId === sourceUserId) link.userId = targetUserId;
    this.data.users = this.data.users.filter((u) => u.id !== sourceUserId);
    await this.persist();
  }
}
