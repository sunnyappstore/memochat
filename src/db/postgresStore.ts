import crypto from 'node:crypto';
import pg from 'pg';
import {
  AdminBroadcastLog,
  BillingProvider,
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
  MessagingPlatform,
  QuizQuestion,
  Reminder,
  ReminderRecurrence,
  ReminderStatus,
  StoredFile,
  StudyQuiz,
  SubscriptionPlan,
  SubscriptionStatus,
  TransactionType,
  UserMemory,
  UserProfile,
  UserRecord,
  UserRole,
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

const { Pool } = pg;

function toVectorLiteral(vec: number[]): string {
  return `[${vec.map((n) => (Number.isFinite(n) ? n : 0)).join(',')}]`;
}

function parseVector(val: unknown): number[] {
  if (Array.isArray(val)) return val.map(Number);
  if (typeof val === 'string') {
    return val
      .replace(/^\[|\]$/g, '')
      .split(',')
      .filter(Boolean)
      .map(Number);
  }
  return [];
}

export class PostgresPgVectorStore implements IMemoryStore {
  readonly mode = 'postgres-pgvector' as const;
  private pool: pg.Pool;

  constructor(databaseUrl: string) {
    const normalizedUrl = databaseUrl.replace(/([?&])sslmode=require(?=&|$)/i, '$1sslmode=verify-full');
    this.pool = new Pool({
      connectionString: normalizedUrl,
      max: 20,
      idleTimeoutMillis: 30_000,
      connectionTimeoutMillis: 8_000,
    });
  }

  async init(): Promise<void> {
    // Production init verifies DB connectivity & idempotently ensures admin flag columns exist.
    await this.pool.query('SELECT 1');
    await this.pool.query(
      `ALTER TABLE users ADD COLUMN IF NOT EXISTS is_suspended BOOLEAN NOT NULL DEFAULT FALSE`
    );
    await this.pool.query(
      `ALTER TABLE users ADD COLUMN IF NOT EXISTS admin_flags TEXT[] NOT NULL DEFAULT '{}'`
    );
    await this.pool.query(
      `CREATE TABLE IF NOT EXISTS admin_broadcasts (
         id TEXT PRIMARY KEY,
         admin_email TEXT NOT NULL,
         target TEXT NOT NULL,
         message TEXT NOT NULL,
         matched_count INT NOT NULL DEFAULT 0,
         sent_count INT NOT NULL DEFAULT 0,
         failed_count INT NOT NULL DEFAULT 0,
         created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
       )`
    );
    await this.pool.query(
      `CREATE TABLE IF NOT EXISTS password_reset_codes (
         email TEXT PRIMARY KEY,
         code_hash TEXT NOT NULL,
         expires_at TIMESTAMPTZ NOT NULL,
         created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
       )`
    );
  }

  async createUser(input: CreateUserInput): Promise<UserProfile> {
    const id = input.id ?? `usr_${crypto.randomUUID()}`;
    const email = input.email.trim().toLowerCase();
    const { rows } = await this.pool.query(
      `INSERT INTO users (id, email, password_hash, name, role, avatar_color, bio, timezone)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
       RETURNING id, email, name, role, avatar_color, bio, timezone, created_at`,
      [
        id,
        email,
        input.passwordHash,
        input.name.trim(),
        input.role ?? 'user',
        input.avatarColor ?? '#15803d',
        input.bio ?? '',
        input.timezone ?? 'UTC',
      ]
    );
    const r = rows[0];
    return {
      id: r.id,
      email: r.email,
      name: r.name,
      role: (r.role ?? 'user') as UserRole,
      avatarColor: r.avatar_color,
      bio: r.bio ?? '',
      timezone: r.timezone || 'UTC',
      createdAt: new Date(r.created_at).toISOString(),
    };
  }

  async listUsers(): Promise<UserProfile[]> {
    const { rows } = await this.pool.query(
      'SELECT id, email, name, role, avatar_color, bio, timezone, is_suspended, admin_flags, created_at FROM users ORDER BY created_at DESC'
    );
    return rows.map((r) => ({
      id: r.id,
      email: r.email ?? '',
      name: r.name,
      role: (r.role ?? 'user') as UserRole,
      avatarColor: r.avatar_color,
      bio: r.bio ?? '',
      timezone: r.timezone || 'UTC',
      isSuspended: Boolean(r.is_suspended),
      adminFlags: Array.isArray(r.admin_flags) ? r.admin_flags : [],
      createdAt: new Date(r.created_at).toISOString(),
    }));
  }

  async getUser(userId: string): Promise<UserProfile | null> {
    const { rows } = await this.pool.query(
      'SELECT id, email, name, role, avatar_color, bio, timezone, is_suspended, admin_flags, created_at FROM users WHERE id = $1',
      [userId]
    );
    const r = rows[0];
    if (!r) return null;
    return {
      id: r.id,
      email: r.email ?? '',
      name: r.name,
      role: (r.role ?? 'user') as UserRole,
      avatarColor: r.avatar_color,
      bio: r.bio ?? '',
      timezone: r.timezone || 'UTC',
      isSuspended: Boolean(r.is_suspended),
      adminFlags: Array.isArray(r.admin_flags) ? r.admin_flags : [],
      createdAt: new Date(r.created_at).toISOString(),
    };
  }

  async getUserByEmail(email: string): Promise<UserRecord | null> {
    const { rows } = await this.pool.query(
      'SELECT id, email, password_hash, name, role, avatar_color, bio, timezone, is_suspended, admin_flags, created_at FROM users WHERE LOWER(email) = LOWER($1)',
      [email.trim()]
    );
    const r = rows[0];
    if (!r) return null;
    return {
      id: r.id,
      email: r.email,
      passwordHash: r.password_hash ?? '',
      name: r.name,
      role: (r.role ?? 'user') as UserRole,
      avatarColor: r.avatar_color,
      bio: r.bio ?? '',
      timezone: r.timezone || 'UTC',
      isSuspended: Boolean(r.is_suspended),
      adminFlags: Array.isArray(r.admin_flags) ? r.admin_flags : [],
      createdAt: new Date(r.created_at).toISOString(),
    };
  }

  async updateUserTimezone(userId: string, timezone: string): Promise<boolean> {
    const { rowCount } = await this.pool.query(
      'UPDATE users SET timezone = $1, updated_at = NOW() WHERE id = $2',
      [timezone.trim(), userId]
    );
    return (rowCount ?? 0) > 0;
  }

  async updateUserPassword(userId: string, passwordHash: string): Promise<boolean> {
    const { rowCount } = await this.pool.query(
      'UPDATE users SET password_hash = $1, updated_at = NOW() WHERE id = $2',
      [passwordHash, userId]
    );
    return (rowCount ?? 0) > 0;
  }

  async savePasswordResetCode(email: string, codeHash: string, expiresAt: string): Promise<void> {
    const normalized = email.trim().toLowerCase();
    await this.pool.query(
      `INSERT INTO password_reset_codes (email, code_hash, expires_at, created_at)
       VALUES ($1, $2, $3, NOW())
       ON CONFLICT (email) DO UPDATE
         SET code_hash = EXCLUDED.code_hash,
             expires_at = EXCLUDED.expires_at,
             created_at = NOW()`,
      [normalized, codeHash, expiresAt]
    );
  }

  async consumePasswordResetCode(email: string, codeHash: string): Promise<boolean> {
    const normalized = email.trim().toLowerCase();
    const { rowCount } = await this.pool.query(
      `DELETE FROM password_reset_codes
       WHERE LOWER(email) = LOWER($1)
         AND code_hash = $2
         AND expires_at > NOW()`,
      [normalized, codeHash]
    );
    return (rowCount ?? 0) > 0;
  }

  async updateUserProfile(
    userId: string,
    updates: { name?: string; bio?: string }
  ): Promise<UserProfile | null> {
    const existing = await this.getUser(userId);
    if (!existing) return null;
    const nextName = updates.name !== undefined ? updates.name.trim() : existing.name;
    const nextBio = updates.bio !== undefined ? updates.bio.trim() : existing.bio;
    await this.pool.query(
      'UPDATE users SET name = $1, bio = $2, updated_at = NOW() WHERE id = $3',
      [nextName, nextBio, userId]
    );
    return this.getUser(userId);
  }

  async updateUserAdminFlags(
    userId: string,
    updates: { isSuspended?: boolean; adminFlags?: string[] }
  ): Promise<UserProfile | null> {
    const existing = await this.getUser(userId);
    if (!existing) return null;
    const nextSuspended = updates.isSuspended ?? existing.isSuspended ?? false;
    const nextFlags =
      updates.adminFlags !== undefined
        ? [...new Set(updates.adminFlags.map((f) => f.trim().toLowerCase()).filter(Boolean))]
        : existing.adminFlags ?? [];
    await this.pool.query(
      'UPDATE users SET is_suspended = $1, admin_flags = $2, updated_at = NOW() WHERE id = $3',
      [nextSuspended, nextFlags, userId]
    );
    return this.getUser(userId);
  }

  async recordAdminBroadcast(
    input: Omit<AdminBroadcastLog, 'id' | 'createdAt'>
  ): Promise<AdminBroadcastLog> {
    const id = `bcast_${crypto.randomUUID()}`;
    const { rows } = await this.pool.query(
      `INSERT INTO admin_broadcasts (id, admin_email, target, message, matched_count, sent_count, failed_count)
       VALUES ($1, $2, $3, $4, $5, $6, $7)
       RETURNING id, admin_email, target, message, matched_count, sent_count, failed_count, created_at`,
      [
        id,
        input.adminEmail,
        input.target,
        input.message,
        input.matchedCount,
        input.sentCount,
        input.failedCount,
      ]
    );
    const r = rows[0];
    return {
      id: r.id,
      adminEmail: r.admin_email,
      target: r.target as AdminBroadcastLog['target'],
      message: r.message,
      matchedCount: Number(r.matched_count),
      sentCount: Number(r.sent_count),
      failedCount: Number(r.failed_count),
      createdAt: new Date(r.created_at).toISOString(),
    };
  }

  async listAdminBroadcasts(limit = 50): Promise<AdminBroadcastLog[]> {
    const { rows } = await this.pool.query(
      `SELECT id, admin_email, target, message, matched_count, sent_count, failed_count, created_at
       FROM admin_broadcasts
       ORDER BY created_at DESC
       LIMIT $1`,
      [limit]
    );
    return rows.map((r) => ({
      id: r.id,
      adminEmail: r.admin_email,
      target: r.target as AdminBroadcastLog['target'],
      message: r.message,
      matchedCount: Number(r.matched_count),
      sentCount: Number(r.sent_count),
      failedCount: Number(r.failed_count),
      createdAt: new Date(r.created_at).toISOString(),
    }));
  }

  async purgeUserData(userId: string): Promise<boolean> {
    const existing = await this.getUser(userId);
    if (!existing) return false;
    await this.pool.query('SELECT purge_user_data($1)', [userId]);
    return true;
  }

  async listConversations(userId: string): Promise<Conversation[]> {
    const { rows } = await this.pool.query(
      `SELECT id, user_id, title, rolling_summary, created_at, updated_at
       FROM conversations
       WHERE user_id = $1
       ORDER BY updated_at DESC`,
      [userId]
    );
    return rows.map((r) => ({
      id: r.id,
      userId: r.user_id,
      title: r.title,
      rollingSummary: r.rolling_summary ?? '',
      createdAt: new Date(r.created_at).toISOString(),
      updatedAt: new Date(r.updated_at).toISOString(),
    }));
  }

  async createConversation(userId: string, title = 'New Conversation'): Promise<Conversation> {
    const { rows } = await this.pool.query(
      `INSERT INTO conversations (user_id, title)
       VALUES ($1, $2)
       RETURNING id, user_id, title, rolling_summary, created_at, updated_at`,
      [userId, title]
    );
    const r = rows[0];
    return {
      id: r.id,
      userId: r.user_id,
      title: r.title,
      rollingSummary: r.rolling_summary ?? '',
      createdAt: new Date(r.created_at).toISOString(),
      updatedAt: new Date(r.updated_at).toISOString(),
    };
  }

  async getConversation(conversationId: string, userId: string): Promise<Conversation | null> {
    const { rows } = await this.pool.query(
      `SELECT id, user_id, title, rolling_summary, created_at, updated_at
       FROM conversations
       WHERE id = $1 AND user_id = $2`,
      [conversationId, userId]
    );
    const r = rows[0];
    if (!r) return null;
    return {
      id: r.id,
      userId: r.user_id,
      title: r.title,
      rollingSummary: r.rolling_summary ?? '',
      createdAt: new Date(r.created_at).toISOString(),
      updatedAt: new Date(r.updated_at).toISOString(),
    };
  }

  async updateConversationSummary(
    conversationId: string,
    userId: string,
    summary: string,
    title?: string
  ): Promise<void> {
    await this.pool.query(
      `UPDATE conversations
       SET rolling_summary = $1,
           title = COALESCE($2, title),
           updated_at = NOW()
       WHERE id = $3 AND user_id = $4`,
      [summary, title ?? null, conversationId, userId]
    );
  }

  async addMessage(msg: Omit<ChatMessage, 'id' | 'createdAt'>): Promise<ChatMessage> {
    const { rows } = await this.pool.query(
      `INSERT INTO messages (conversation_id, user_id, role, content, provider, latency_ms, retrieved_memory_ids)
       VALUES ($1, $2, $3, $4, $5, $6, $7::jsonb)
       RETURNING id, conversation_id, user_id, role, content, provider, latency_ms, retrieved_memory_ids, created_at`,
      [
        msg.conversationId,
        msg.userId,
        msg.role,
        msg.content,
        msg.provider ?? null,
        msg.latencyMs ?? null,
        JSON.stringify(msg.retrievedMemoryIds ?? []),
      ]
    );
    await this.pool.query(
      `UPDATE conversations
       SET updated_at = NOW(),
           title = CASE
             WHEN title = 'New Conversation' AND $3 = 'user' THEN LEFT($4, 48)
             ELSE title
           END
       WHERE id = $1 AND user_id = $2`,
      [msg.conversationId, msg.userId, msg.role, msg.content]
    );
    const r = rows[0];
    return {
      id: r.id,
      conversationId: r.conversation_id,
      userId: r.user_id,
      role: r.role,
      content: r.content,
      provider: r.provider ?? undefined,
      latencyMs: r.latency_ms ?? undefined,
      retrievedMemoryIds: r.retrieved_memory_ids ?? [],
      createdAt: new Date(r.created_at).toISOString(),
    };
  }

  async getMessages(conversationId: string, userId: string, limit = 50): Promise<ChatMessage[]> {
    const { rows } = await this.pool.query(
      `SELECT id, conversation_id, user_id, role, content, provider, latency_ms, retrieved_memory_ids, created_at
       FROM (
         SELECT * FROM messages
         WHERE conversation_id = $1 AND user_id = $2
         ORDER BY created_at DESC
         LIMIT $3
       ) sub
       ORDER BY created_at ASC`,
      [conversationId, userId, limit]
    );
    return rows.map((r) => ({
      id: r.id,
      conversationId: r.conversation_id,
      userId: r.user_id,
      role: r.role,
      content: r.content,
      provider: r.provider ?? undefined,
      latencyMs: r.latency_ms ?? undefined,
      retrievedMemoryIds: r.retrieved_memory_ids ?? [],
      createdAt: new Date(r.created_at).toISOString(),
    }));
  }

  async countUserMessagesSince(userId: string, sinceIso: string): Promise<number> {
    const { rows } = await this.pool.query(
      `SELECT COUNT(*)::int AS cnt
       FROM messages
       WHERE user_id = $1 AND role = 'user' AND created_at >= $2`,
      [userId, sinceIso]
    );
    return Number(rows[0]?.cnt ?? 0);
  }

  async countUserMessagesInRange(userId: string, fromIso: string, toIso: string): Promise<number> {
    const { rows } = await this.pool.query(
      `SELECT COUNT(*)::int AS cnt
       FROM messages
       WHERE user_id = $1 AND role = 'user' AND created_at >= $2 AND created_at <= $3`,
      [userId, fromIso, toIso]
    );
    return Number(rows[0]?.cnt ?? 0);
  }

  private mapMemoryRow(r: Record<string, unknown>): UserMemory {
    return {
      id: String(r.id),
      userId: String(r.user_id),
      category: r.category as MemoryCategory,
      memoryType: (r.memory_type ?? 'semantic') as MemoryType,
      content: String(r.content),
      embedding: parseVector(r.embedding),
      importance: Number(r.importance),
      status: r.status as MemoryStatus,
      supersededBy: r.superseded_by ? String(r.superseded_by) : null,
      sourceConversationId: r.source_conversation_id ? String(r.source_conversation_id) : null,
      validFrom: r.valid_from ? new Date(String(r.valid_from)).toISOString() : new Date(String(r.created_at)).toISOString(),
      validUntil: r.valid_until ? new Date(String(r.valid_until)).toISOString() : null,
      accessCount: Number(r.access_count ?? 0),
      compactedFrom: Array.isArray(r.compacted_from) ? (r.compacted_from as string[]) : [],
      createdAt: new Date(String(r.created_at)).toISOString(),
      updatedAt: new Date(String(r.updated_at)).toISOString(),
      lastAccessedAt: new Date(String(r.last_accessed_at)).toISOString(),
    };
  }

  async listMemories(userId: string, includeInactive = false): Promise<UserMemory[]> {
    const statuses = includeInactive ? ['active', 'superseded', 'compacted'] : ['active'];
    const { rows } = await this.pool.query(
      `SELECT * FROM user_memories
       WHERE user_id = $1 AND status = ANY($2::text[])
       ORDER BY updated_at DESC`,
      [userId, statuses]
    );
    return rows.map((r) => this.mapMemoryRow(r));
  }

  async createMemory(input: CreateMemoryInput): Promise<UserMemory> {
    const { rows } = await this.pool.query(
      `INSERT INTO user_memories (
         user_id, category, memory_type, content, embedding, importance,
         source_conversation_id, valid_from, valid_until, compacted_from
       )
       VALUES ($1, $2, $3, $4, $5::vector, $6, $7, COALESCE($8::timestamptz, NOW()), $9::timestamptz, $10::jsonb)
       RETURNING *`,
      [
        input.userId,
        input.category,
        input.memoryType ?? (input.category === 'episodic' ? 'episodic' : 'semantic'),
        input.content,
        toVectorLiteral(input.embedding),
        Math.max(0, Math.min(1, input.importance)),
        input.sourceConversationId ?? null,
        input.validFrom ?? null,
        input.validUntil ?? null,
        JSON.stringify(input.compactedFrom ?? []),
      ]
    );
    return this.mapMemoryRow(rows[0]);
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
    const { rows } = await this.pool.query(
      `UPDATE user_memories
       SET content = COALESCE($1, content),
           category = COALESCE($2, category),
           memory_type = COALESCE($3, memory_type),
           importance = COALESCE($4, importance),
           embedding = COALESCE($5::vector, embedding),
           valid_until = CASE WHEN $6::boolean THEN $7::timestamptz ELSE valid_until END,
           updated_at = NOW()
       WHERE id = $8 AND user_id = $9 AND status <> 'deleted'
       RETURNING *`,
      [
        updates.content ?? null,
        updates.category ?? null,
        updates.memoryType ?? null,
        updates.importance ?? null,
        updates.embedding ? toVectorLiteral(updates.embedding) : null,
        updates.validUntil !== undefined,
        updates.validUntil ?? null,
        memoryId,
        userId,
      ]
    );
    return rows[0] ? this.mapMemoryRow(rows[0]) : null;
  }

  async markMemoryStatus(
    memoryId: string,
    userId: string,
    status: MemoryStatus,
    supersededBy?: string | null
  ): Promise<boolean> {
    const { rowCount } = await this.pool.query(
      `UPDATE user_memories
       SET status = $1,
           superseded_by = COALESCE($2, superseded_by),
           valid_until = CASE WHEN $1 IN ('superseded', 'compacted', 'deleted') THEN COALESCE(valid_until, NOW()) ELSE valid_until END,
           updated_at = NOW()
       WHERE id = $3 AND user_id = $4`,
      [status, supersededBy ?? null, memoryId, userId]
    );
    return (rowCount ?? 0) > 0;
  }

  async touchMemories(memoryIds: string[], userId: string): Promise<void> {
    if (!memoryIds.length) return;
    await this.pool.query(
      `UPDATE user_memories
       SET last_accessed_at = NOW(),
           access_count = access_count + 1
       WHERE user_id = $1 AND id = ANY($2::uuid[])`,
      [userId, memoryIds]
    );
  }

  async searchMemoriesByVector(
    userId: string,
    queryEmbedding: number[],
    topK: number
  ): Promise<Array<{ memory: UserMemory; similarity: number }>> {
    const { rows } = await this.pool.query(
      `SELECT *, 1 - (embedding <=> $1::vector) AS similarity
       FROM user_memories
       WHERE user_id = $2
         AND status = 'active'
         AND (valid_until IS NULL OR valid_until > NOW())
       ORDER BY embedding <=> $1::vector ASC
       LIMIT $3`,
      [toVectorLiteral(queryEmbedding), userId, topK]
    );
    return rows.map((r) => ({
      memory: this.mapMemoryRow(r),
      similarity: Number(r.similarity ?? 0),
    }));
  }

  async upsertEntity(input: UpsertEntityInput): Promise<MemoryEntity> {
    const { rows } = await this.pool.query(
      `INSERT INTO memory_entities (user_id, subject, predicate, object, confidence, source_memory_id)
       VALUES ($1, $2, $3, $4, $5, $6)
       ON CONFLICT (user_id, LOWER(subject), LOWER(predicate), LOWER(object)) WHERE valid_until IS NULL
       DO UPDATE SET confidence = GREATEST(memory_entities.confidence, EXCLUDED.confidence),
                     source_memory_id = COALESCE(EXCLUDED.source_memory_id, memory_entities.source_memory_id),
                     updated_at = NOW()
       RETURNING *`,
      [
        input.userId,
        input.subject.trim(),
        input.predicate.trim().toUpperCase(),
        input.object.trim(),
        Math.max(0, Math.min(1, input.confidence ?? 0.9)),
        input.sourceMemoryId ?? null,
      ]
    );
    const r = rows[0];
    return {
      id: r.id,
      userId: r.user_id,
      subject: r.subject,
      predicate: r.predicate,
      object: r.object,
      confidence: Number(r.confidence),
      sourceMemoryId: r.source_memory_id ?? null,
      validFrom: new Date(r.valid_from).toISOString(),
      validUntil: r.valid_until ? new Date(r.valid_until).toISOString() : null,
      createdAt: new Date(r.created_at).toISOString(),
      updatedAt: new Date(r.updated_at).toISOString(),
    };
  }

  async listEntities(userId: string, activeOnly = true): Promise<MemoryEntity[]> {
    const { rows } = await this.pool.query(
      `SELECT * FROM memory_entities
       WHERE user_id = $1 ${activeOnly ? 'AND (valid_until IS NULL OR valid_until > NOW())' : ''}
       ORDER BY updated_at DESC`,
      [userId]
    );
    return rows.map((r) => ({
      id: r.id,
      userId: r.user_id,
      subject: r.subject,
      predicate: r.predicate,
      object: r.object,
      confidence: Number(r.confidence),
      sourceMemoryId: r.source_memory_id ?? null,
      validFrom: new Date(r.valid_from).toISOString(),
      validUntil: r.valid_until ? new Date(r.valid_until).toISOString() : null,
      createdAt: new Date(r.created_at).toISOString(),
      updatedAt: new Date(r.updated_at).toISOString(),
    }));
  }

  async expireEntity(entityId: string, userId: string): Promise<boolean> {
    const { rowCount } = await this.pool.query(
      `UPDATE memory_entities SET valid_until = NOW(), updated_at = NOW()
       WHERE id = $1 AND user_id = $2`,
      [entityId, userId]
    );
    return (rowCount ?? 0) > 0;
  }

  async addAuditLog(log: Omit<MemoryAuditLog, 'id' | 'createdAt'>): Promise<MemoryAuditLog> {
    const { rows } = await this.pool.query(
      `INSERT INTO memory_audit_logs (user_id, memory_id, action, details)
       VALUES ($1, $2, $3, $4::jsonb)
       RETURNING id, user_id, memory_id, action, details, created_at`,
      [log.userId, log.memoryId ?? null, log.action, JSON.stringify(log.details)]
    );
    const r = rows[0];
    return {
      id: r.id,
      userId: r.user_id,
      memoryId: r.memory_id ?? null,
      action: r.action,
      details: r.details ?? {},
      createdAt: new Date(r.created_at).toISOString(),
    };
  }

  async listAuditLogs(userId: string, limit = 30): Promise<MemoryAuditLog[]> {
    const { rows } = await this.pool.query(
      `SELECT id, user_id, memory_id, action, details, created_at
       FROM memory_audit_logs
       WHERE user_id = $1
       ORDER BY created_at DESC
       LIMIT $2`,
      [userId, limit]
    );
    return rows.map((r) => ({
      id: r.id,
      userId: r.user_id,
      memoryId: r.memory_id ?? null,
      action: r.action,
      details: r.details ?? {},
      createdAt: new Date(r.created_at).toISOString(),
    }));
  }

  private mapReminderRow(r: Record<string, unknown>): Reminder {
    return {
      id: String(r.id),
      userId: String(r.user_id),
      title: String(r.title),
      notes: String(r.notes ?? ''),
      dueAt: new Date(String(r.due_at)).toISOString(),
      timezone: String(r.timezone ?? 'UTC'),
      recurrence: (r.recurrence ?? 'none') as ReminderRecurrence,
      status: (r.status ?? 'pending') as ReminderStatus,
      channel: (r.channel ?? 'web') as MessagingPlatform,
      channelTarget: r.channel_target ? String(r.channel_target) : null,
      followUpCount: Number(r.follow_up_count ?? 0),
      lastSentAt: r.last_sent_at ? new Date(String(r.last_sent_at)).toISOString() : null,
      googleEventId: r.google_event_id ? String(r.google_event_id) : null,
      createdAt: new Date(String(r.created_at)).toISOString(),
      updatedAt: new Date(String(r.updated_at)).toISOString(),
    };
  }

  async createReminder(input: CreateReminderInput): Promise<Reminder> {
    const { rows } = await this.pool.query(
      `INSERT INTO user_reminders (user_id, title, notes, due_at, timezone, recurrence, channel, channel_target, google_event_id)
       VALUES ($1, $2, $3, $4::timestamptz, $5, $6, $7, $8, $9)
       RETURNING *`,
      [
        input.userId,
        input.title.trim(),
        (input.notes ?? '').trim(),
        new Date(input.dueAt).toISOString(),
        input.timezone ?? 'UTC',
        input.recurrence ?? 'none',
        input.channel ?? 'web',
        input.channelTarget ?? null,
        input.googleEventId ?? null,
      ]
    );
    return this.mapReminderRow(rows[0]);
  }

  async getReminder(reminderId: string, userId?: string): Promise<Reminder | null> {
    const { rows } = userId
      ? await this.pool.query('SELECT * FROM user_reminders WHERE id = $1 AND user_id = $2', [
          reminderId,
          userId,
        ])
      : await this.pool.query('SELECT * FROM user_reminders WHERE id = $1', [reminderId]);
    return rows[0] ? this.mapReminderRow(rows[0]) : null;
  }

  async getReminderByGoogleEventId(userId: string, googleEventId: string): Promise<Reminder | null> {
    const { rows } = await this.pool.query(
      'SELECT * FROM user_reminders WHERE user_id = $1 AND google_event_id = $2 LIMIT 1',
      [userId, googleEventId]
    );
    return rows[0] ? this.mapReminderRow(rows[0]) : null;
  }

  async listReminders(userId: string, includeInactive = false): Promise<Reminder[]> {
    const statuses = includeInactive
      ? ['pending', 'snoozed', 'sent', 'completed', 'cancelled']
      : ['pending', 'snoozed', 'sent'];
    const { rows } = await this.pool.query(
      `SELECT * FROM user_reminders
       WHERE user_id = $1 AND status = ANY($2::text[])
       ORDER BY due_at ASC`,
      [userId, statuses]
    );
    return rows.map((r) => this.mapReminderRow(r));
  }

  async listDueReminders(beforeIso: string): Promise<Reminder[]> {
    const { rows } = await this.pool.query(
      `SELECT * FROM user_reminders
       WHERE status IN ('pending', 'snoozed') AND due_at <= $1::timestamptz
       ORDER BY due_at ASC
       LIMIT 100`,
      [beforeIso]
    );
    return rows.map((r) => this.mapReminderRow(r));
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
    const { rows } = await this.pool.query(
      `UPDATE user_reminders
       SET title = COALESCE($1, title),
           notes = COALESCE($2, notes),
           due_at = COALESCE($3::timestamptz, due_at),
           recurrence = COALESCE($4, recurrence),
           status = COALESCE($5, status),
           follow_up_count = COALESCE($6, follow_up_count),
           last_sent_at = CASE WHEN $7::boolean THEN $8::timestamptz ELSE last_sent_at END,
           google_event_id = CASE WHEN $9::boolean THEN $10 ELSE google_event_id END,
           updated_at = NOW()
       WHERE id = $11 AND user_id = $12
       RETURNING *`,
      [
        updates.title?.trim() ?? null,
        updates.notes?.trim() ?? null,
        updates.dueAt ? new Date(updates.dueAt).toISOString() : null,
        updates.recurrence ?? null,
        updates.status ?? null,
        updates.followUpCount ?? null,
        updates.lastSentAt !== undefined,
        updates.lastSentAt ?? null,
        updates.googleEventId !== undefined,
        updates.googleEventId ?? null,
        reminderId,
        userId,
      ]
    );
    return rows[0] ? this.mapReminderRow(rows[0]) : null;
  }

  async upsertChannelLink(input: UpsertChannelLinkInput): Promise<ChannelLink> {
    const extId = input.externalId.trim();
    // Enforce max 1 linked account per platform per user
    await this.pool.query(
      'DELETE FROM channel_links WHERE user_id = $1 AND platform = $2 AND external_id <> $3',
      [input.userId, input.platform, extId]
    );
    const { rows } = await this.pool.query(
      `INSERT INTO channel_links (user_id, platform, external_id, display_name)
       VALUES ($1, $2, $3, $4)
       ON CONFLICT (platform, external_id)
       DO UPDATE SET user_id = EXCLUDED.user_id,
                     display_name = COALESCE(NULLIF(EXCLUDED.display_name, ''), channel_links.display_name),
                     updated_at = NOW()
       RETURNING *`,
      [input.userId, input.platform, extId, input.displayName ?? '']
    );
    const r = rows[0];
    return {
      id: r.id,
      userId: r.user_id,
      platform: r.platform,
      externalId: r.external_id,
      displayName: r.display_name ?? '',
      createdAt: new Date(r.created_at).toISOString(),
      updatedAt: new Date(r.updated_at).toISOString(),
    };
  }

  async getChannelLink(
    platform: 'telegram' | 'whatsapp',
    externalId: string
  ): Promise<ChannelLink | null> {
    const { rows } = await this.pool.query(
      'SELECT * FROM channel_links WHERE platform = $1 AND external_id = $2',
      [platform, externalId.trim()]
    );
    const r = rows[0];
    if (!r) return null;
    return {
      id: r.id,
      userId: r.user_id,
      platform: r.platform,
      externalId: r.external_id,
      displayName: r.display_name ?? '',
      createdAt: new Date(r.created_at).toISOString(),
      updatedAt: new Date(r.updated_at).toISOString(),
    };
  }

  async listChannelLinks(userId: string): Promise<ChannelLink[]> {
    const { rows } = await this.pool.query(
      'SELECT * FROM channel_links WHERE user_id = $1 ORDER BY updated_at DESC',
      [userId]
    );
    return rows.map((r) => ({
      id: r.id,
      userId: r.user_id,
      platform: r.platform,
      externalId: r.external_id,
      displayName: r.display_name ?? '',
      createdAt: new Date(r.created_at).toISOString(),
      updatedAt: new Date(r.updated_at).toISOString(),
    }));
  }

  async deleteChannelLinksByPlatform(
    userId: string,
    platform: 'telegram' | 'whatsapp'
  ): Promise<number> {
    const res = await this.pool.query(
      'DELETE FROM channel_links WHERE user_id = $1 AND platform = $2',
      [userId, platform]
    );
    return res.rowCount ?? 0;
  }

  private mapFileRow(r: Record<string, unknown>): StoredFile {
    return {
      id: String(r.id),
      userId: String(r.user_id),
      filename: String(r.filename),
      mimeType: String(r.mime_type),
      kind: (r.kind ?? 'other') as StoredFile['kind'],
      sizeBytes: Number(r.size_bytes ?? 0),
      storageBackend: (r.storage_backend ?? 'cloudflare-r2') as StoredFile['storageBackend'],
      objectKey: String(r.object_key),
      extractedSummary: String(r.extracted_summary ?? ''),
      createdAt: new Date(String(r.created_at)).toISOString(),
    };
  }

  async createStoredFile(input: CreateStoredFileInput): Promise<StoredFile> {
    const id = input.id ?? crypto.randomUUID();
    const { rows } = await this.pool.query(
      `INSERT INTO user_files (id, user_id, filename, mime_type, kind, size_bytes, storage_backend, object_key, extracted_summary)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9)
       RETURNING *`,
      [
        id,
        input.userId,
        input.filename,
        input.mimeType,
        input.kind,
        input.sizeBytes,
        input.storageBackend,
        input.objectKey,
        input.extractedSummary ?? '',
      ]
    );
    return this.mapFileRow(rows[0]);
  }

  async getStoredFile(fileId: string, userId: string): Promise<StoredFile | null> {
    const { rows } = await this.pool.query(
      'SELECT * FROM user_files WHERE id = $1 AND user_id = $2',
      [fileId, userId]
    );
    return rows[0] ? this.mapFileRow(rows[0]) : null;
  }

  async listStoredFiles(userId: string): Promise<StoredFile[]> {
    const { rows } = await this.pool.query(
      'SELECT * FROM user_files WHERE user_id = $1 ORDER BY created_at DESC',
      [userId]
    );
    return rows.map((r) => this.mapFileRow(r));
  }

  async deleteStoredFile(fileId: string, userId: string): Promise<boolean> {
    const { rowCount } = await this.pool.query(
      'DELETE FROM user_files WHERE id = $1 AND user_id = $2',
      [fileId, userId]
    );
    return (rowCount ?? 0) > 0;
  }

  async getSubscription(userId: string): Promise<UserSubscription> {
    const { rows } = await this.pool.query(
      'SELECT * FROM user_subscriptions WHERE user_id = $1',
      [userId]
    );
    const r = rows[0];
    if (!r) {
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
    return {
      userId: r.user_id,
      plan: r.plan as SubscriptionPlan,
      status: r.status as SubscriptionStatus,
      provider: r.provider as BillingProvider,
      providerRef: r.provider_ref ?? null,
      currentPeriodEnd: r.current_period_end ? new Date(r.current_period_end).toISOString() : null,
      updatedAt: new Date(r.updated_at).toISOString(),
    };
  }

  async upsertSubscription(input: UpsertSubscriptionInput): Promise<UserSubscription> {
    const { rows } = await this.pool.query(
      `INSERT INTO user_subscriptions (user_id, plan, status, provider, provider_ref, current_period_end, updated_at)
       VALUES ($1, $2, $3, $4, $5, $6::timestamptz, NOW())
       ON CONFLICT (user_id)
       DO UPDATE SET plan = EXCLUDED.plan,
                     status = EXCLUDED.status,
                     provider = EXCLUDED.provider,
                     provider_ref = COALESCE(EXCLUDED.provider_ref, user_subscriptions.provider_ref),
                     current_period_end = COALESCE(EXCLUDED.current_period_end, user_subscriptions.current_period_end),
                     updated_at = NOW()
       RETURNING *`,
      [
        input.userId,
        input.plan,
        input.status,
        input.provider,
        input.providerRef ?? null,
        input.currentPeriodEnd ?? null,
      ]
    );
    const r = rows[0];
    return {
      userId: r.user_id,
      plan: r.plan as SubscriptionPlan,
      status: r.status as SubscriptionStatus,
      provider: r.provider as BillingProvider,
      providerRef: r.provider_ref ?? null,
      currentPeriodEnd: r.current_period_end ? new Date(r.current_period_end).toISOString() : null,
      updatedAt: new Date(r.updated_at).toISOString(),
    };
  }

  async getGoogleCalendarConnection(userId: string): Promise<GoogleCalendarConnection | null> {
    const { rows } = await this.pool.query(
      'SELECT * FROM google_calendar_connections WHERE user_id = $1',
      [userId]
    );
    const r = rows[0];
    if (!r) return null;
    return {
      userId: r.user_id,
      googleEmail: r.google_email ?? '',
      accessToken: r.access_token,
      refreshToken: r.refresh_token ?? '',
      expiresAt: new Date(r.expires_at).toISOString(),
      calendarId: r.calendar_id ?? 'primary',
      lastSyncedAt: r.last_synced_at ? new Date(r.last_synced_at).toISOString() : null,
      updatedAt: new Date(r.updated_at).toISOString(),
    };
  }

  async upsertGoogleCalendarConnection(
    conn: Omit<GoogleCalendarConnection, 'updatedAt'>
  ): Promise<GoogleCalendarConnection> {
    const { rows } = await this.pool.query(
      `INSERT INTO google_calendar_connections (user_id, google_email, access_token, refresh_token, expires_at, calendar_id, last_synced_at, updated_at)
       VALUES ($1, $2, $3, $4, $5::timestamptz, $6, $7::timestamptz, NOW())
       ON CONFLICT (user_id)
       DO UPDATE SET google_email = COALESCE(NULLIF(EXCLUDED.google_email, ''), google_calendar_connections.google_email),
                     access_token = EXCLUDED.access_token,
                     refresh_token = COALESCE(NULLIF(EXCLUDED.refresh_token, ''), google_calendar_connections.refresh_token),
                     expires_at = EXCLUDED.expires_at,
                     calendar_id = EXCLUDED.calendar_id,
                     last_synced_at = COALESCE(EXCLUDED.last_synced_at, google_calendar_connections.last_synced_at),
                     updated_at = NOW()
       RETURNING *`,
      [
        conn.userId,
        conn.googleEmail,
        conn.accessToken,
        conn.refreshToken,
        conn.expiresAt,
        conn.calendarId || 'primary',
        conn.lastSyncedAt ?? null,
      ]
    );
    const r = rows[0];
    return {
      userId: r.user_id,
      googleEmail: r.google_email ?? '',
      accessToken: r.access_token,
      refreshToken: r.refresh_token ?? '',
      expiresAt: new Date(r.expires_at).toISOString(),
      calendarId: r.calendar_id ?? 'primary',
      lastSyncedAt: r.last_synced_at ? new Date(r.last_synced_at).toISOString() : null,
      updatedAt: new Date(r.updated_at).toISOString(),
    };
  }

  async deleteGoogleCalendarConnection(userId: string): Promise<boolean> {
    const { rowCount } = await this.pool.query(
      'DELETE FROM google_calendar_connections WHERE user_id = $1',
      [userId]
    );
    return (rowCount ?? 0) > 0;
  }

  private mapTransactionRow(r: Record<string, unknown>): FinanceTransaction {
    return {
      id: String(r.id),
      userId: String(r.user_id),
      type: r.type as TransactionType,
      amount: Number(r.amount),
      currency: String(r.currency ?? 'USD'),
      category: String(r.category ?? 'other'),
      counterparty: String(r.counterparty ?? ''),
      note: String(r.note ?? ''),
      occurredAt: new Date(String(r.occurred_at)).toISOString(),
      createdAt: new Date(String(r.created_at)).toISOString(),
    };
  }

  async createTransaction(input: CreateTransactionInput): Promise<FinanceTransaction> {
    const { rows } = await this.pool.query(
      `INSERT INTO user_transactions (user_id, type, amount, currency, category, counterparty, note, occurred_at)
       VALUES ($1, $2, $3, $4, $5, $6, $7, COALESCE($8::timestamptz, NOW()))
       RETURNING *`,
      [
        input.userId,
        input.type,
        Math.abs(Number(input.amount)),
        (input.currency || 'USD').toUpperCase(),
        (input.category || 'other').toLowerCase(),
        (input.counterparty || '').trim(),
        (input.note || '').trim(),
        input.occurredAt ?? null,
      ]
    );
    return this.mapTransactionRow(rows[0]);
  }

  async listTransactions(userId: string, limit = 100): Promise<FinanceTransaction[]> {
    const { rows } = await this.pool.query(
      `SELECT * FROM user_transactions
       WHERE user_id = $1
       ORDER BY occurred_at DESC
       LIMIT $2`,
      [userId, limit]
    );
    return rows.map((r) => this.mapTransactionRow(r));
  }

  async deleteTransaction(transactionId: string, userId: string): Promise<boolean> {
    const { rowCount } = await this.pool.query(
      'DELETE FROM user_transactions WHERE id = $1 AND user_id = $2',
      [transactionId, userId]
    );
    return (rowCount ?? 0) > 0;
  }

  private mapQuizRow(r: Record<string, unknown>): StudyQuiz {
    const questions = Array.isArray(r.questions) ? (r.questions as QuizQuestion[]) : [];
    return {
      id: String(r.id),
      userId: String(r.user_id),
      topic: String(r.topic),
      questions,
      score: r.score === null || r.score === undefined ? null : Number(r.score),
      totalQuestions: Number(r.total_questions ?? questions.length),
      completedAt: r.completed_at ? new Date(String(r.completed_at)).toISOString() : null,
      createdAt: new Date(String(r.created_at)).toISOString(),
    };
  }

  async createQuiz(input: CreateQuizInput): Promise<StudyQuiz> {
    const { rows } = await this.pool.query(
      `INSERT INTO user_quizzes (user_id, topic, questions, total_questions)
       VALUES ($1, $2, $3::jsonb, $4)
       RETURNING *`,
      [input.userId, input.topic.trim(), JSON.stringify(input.questions), input.questions.length]
    );
    return this.mapQuizRow(rows[0]);
  }

  async getQuiz(quizId: string, userId: string): Promise<StudyQuiz | null> {
    const { rows } = await this.pool.query(
      'SELECT * FROM user_quizzes WHERE id = $1 AND user_id = $2',
      [quizId, userId]
    );
    return rows[0] ? this.mapQuizRow(rows[0]) : null;
  }

  async listQuizzes(userId: string, limit = 20): Promise<StudyQuiz[]> {
    const { rows } = await this.pool.query(
      `SELECT * FROM user_quizzes
       WHERE user_id = $1
       ORDER BY created_at DESC
       LIMIT $2`,
      [userId, limit]
    );
    return rows.map((r) => this.mapQuizRow(r));
  }

  async recordQuizScore(quizId: string, userId: string, score: number): Promise<StudyQuiz | null> {
    const { rows } = await this.pool.query(
      `UPDATE user_quizzes
       SET score = $1, completed_at = NOW()
       WHERE id = $2 AND user_id = $3
       RETURNING *`,
      [score, quizId, userId]
    );
    return rows[0] ? this.mapQuizRow(rows[0]) : null;
  }

  async mergeUserData(sourceUserId: string, targetUserId: string): Promise<void> {
    if (!sourceUserId || !targetUserId || sourceUserId === targetUserId) return;
    const client = await this.pool.connect();
    try {
      await client.query('BEGIN');
      await client.query('UPDATE conversations SET user_id = $1 WHERE user_id = $2', [
        targetUserId,
        sourceUserId,
      ]);
      await client.query('UPDATE messages SET user_id = $1 WHERE user_id = $2', [
        targetUserId,
        sourceUserId,
      ]);
      await client.query('UPDATE user_memories SET user_id = $1 WHERE user_id = $2', [
        targetUserId,
        sourceUserId,
      ]);
      // Avoid unique constraint collisions on active entity triplets before moving
      await client.query(
        `DELETE FROM memory_entities src
         USING memory_entities tgt
         WHERE src.user_id = $2
           AND tgt.user_id = $1
           AND src.valid_until IS NULL
           AND tgt.valid_until IS NULL
           AND LOWER(src.subject) = LOWER(tgt.subject)
           AND LOWER(src.predicate) = LOWER(tgt.predicate)
           AND LOWER(src.object) = LOWER(tgt.object)`,
        [targetUserId, sourceUserId]
      );
      await client.query('UPDATE memory_entities SET user_id = $1 WHERE user_id = $2', [
        targetUserId,
        sourceUserId,
      ]);
      await client.query('UPDATE memory_audit_logs SET user_id = $1 WHERE user_id = $2', [
        targetUserId,
        sourceUserId,
      ]);
      await client.query('UPDATE user_reminders SET user_id = $1 WHERE user_id = $2', [
        targetUserId,
        sourceUserId,
      ]);
      await client.query('UPDATE user_files SET user_id = $1 WHERE user_id = $2', [
        targetUserId,
        sourceUserId,
      ]);
      await client.query('UPDATE user_transactions SET user_id = $1 WHERE user_id = $2', [
        targetUserId,
        sourceUserId,
      ]);
      await client.query('UPDATE user_quizzes SET user_id = $1 WHERE user_id = $2', [
        targetUserId,
        sourceUserId,
      ]);
      await client.query('UPDATE channel_links SET user_id = $1 WHERE user_id = $2', [
        targetUserId,
        sourceUserId,
      ]);
      await client.query('DELETE FROM users WHERE id = $1', [sourceUserId]);
      await client.query('COMMIT');
    } catch (err) {
      await client.query('ROLLBACK');
      throw err;
    } finally {
      client.release();
    }
  }
}
