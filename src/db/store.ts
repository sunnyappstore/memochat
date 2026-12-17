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

export interface CreateUserInput {
  id?: string;
  email: string;
  passwordHash: string;
  name: string;
  role?: UserRole;
  avatarColor?: string;
  bio?: string;
  timezone?: string;
}

export interface CreateMemoryInput {
  userId: string;
  category: MemoryCategory;
  memoryType?: MemoryType;
  content: string;
  embedding: number[];
  importance: number;
  sourceConversationId?: string | null;
  validFrom?: string;
  validUntil?: string | null;
  compactedFrom?: string[];
}

export interface UpsertEntityInput {
  userId: string;
  subject: string;
  predicate: string;
  object: string;
  confidence?: number;
  sourceMemoryId?: string | null;
}

export interface CreateReminderInput {
  userId: string;
  title: string;
  notes?: string;
  dueAt: string;
  timezone?: string;
  recurrence?: ReminderRecurrence;
  channel?: MessagingPlatform;
  channelTarget?: string | null;
  googleEventId?: string | null;
}

export interface UpsertChannelLinkInput {
  userId: string;
  platform: 'telegram' | 'whatsapp';
  externalId: string;
  displayName?: string;
}

export interface CreateStoredFileInput {
  id?: string;
  userId: string;
  filename: string;
  mimeType: string;
  kind: 'audio' | 'image' | 'pdf' | 'other';
  sizeBytes: number;
  storageBackend: 'cloudflare-r2' | 'local-vault';
  objectKey: string;
  extractedSummary?: string;
}

export interface UpsertSubscriptionInput {
  userId: string;
  plan: SubscriptionPlan;
  status: SubscriptionStatus;
  provider: BillingProvider;
  providerRef?: string | null;
  currentPeriodEnd?: string | null;
}

export interface CreateTransactionInput {
  userId: string;
  type: TransactionType;
  amount: number;
  currency?: string;
  category?: string;
  counterparty?: string;
  note?: string;
  occurredAt?: string;
}

export interface CreateQuizInput {
  userId: string;
  topic: string;
  questions: QuizQuestion[];
}

export interface IMemoryStore {
  readonly mode: 'postgres-pgvector' | 'local-json-vector';
  init(): Promise<void>;

  // Users & Auth (No hardcoded seeders)
  createUser(input: CreateUserInput): Promise<UserProfile>;
  getUser(userId: string): Promise<UserProfile | null>;
  getUserByEmail(email: string): Promise<UserRecord | null>;
  listUsers(): Promise<UserProfile[]>;
  updateUserTimezone(userId: string, timezone: string): Promise<boolean>;
  updateUserPassword(userId: string, passwordHash: string): Promise<boolean>;
  savePasswordResetCode(email: string, codeHash: string, expiresAt: string): Promise<void>;
  consumePasswordResetCode(email: string, codeHash: string): Promise<boolean>;
  updateUserProfile(
    userId: string,
    updates: { name?: string; bio?: string }
  ): Promise<UserProfile | null>;
  updateUserAdminFlags(
    userId: string,
    updates: { isSuspended?: boolean; adminFlags?: string[] }
  ): Promise<UserProfile | null>;
  purgeUserData(userId: string): Promise<boolean>;
  mergeUserData(sourceUserId: string, targetUserId: string): Promise<void>;
  recordAdminBroadcast(input: Omit<AdminBroadcastLog, 'id' | 'createdAt'>): Promise<AdminBroadcastLog>;
  listAdminBroadcasts(limit?: number): Promise<AdminBroadcastLog[]>;

  // Conversations & Messages
  listConversations(userId: string): Promise<Conversation[]>;
  createConversation(userId: string, title?: string): Promise<Conversation>;
  getConversation(conversationId: string, userId: string): Promise<Conversation | null>;
  updateConversationSummary(
    conversationId: string,
    userId: string,
    summary: string,
    title?: string
  ): Promise<void>;

  addMessage(msg: Omit<ChatMessage, 'id' | 'createdAt'>): Promise<ChatMessage>;
  getMessages(conversationId: string, userId: string, limit?: number): Promise<ChatMessage[]>;
  countUserMessagesSince(userId: string, sinceIso: string): Promise<number>;
  countUserMessagesInRange(userId: string, fromIso: string, toIso: string): Promise<number>;

  // Memories (Strict per-user isolation on every query)
  listMemories(userId: string, includeInactive?: boolean): Promise<UserMemory[]>;
  createMemory(input: CreateMemoryInput): Promise<UserMemory>;
  updateMemoryContent(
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
  ): Promise<UserMemory | null>;
  markMemoryStatus(
    memoryId: string,
    userId: string,
    status: MemoryStatus,
    supersededBy?: string | null
  ): Promise<boolean>;
  touchMemories(memoryIds: string[], userId: string): Promise<void>;

  // Vector similarity search scoped strictly to userId + temporal validity
  searchMemoriesByVector(
    userId: string,
    queryEmbedding: number[],
    topK: number
  ): Promise<Array<{ memory: UserMemory; similarity: number }>>;

  // Knowledge Graph Entities
  upsertEntity(input: UpsertEntityInput): Promise<MemoryEntity>;
  listEntities(userId: string, activeOnly?: boolean): Promise<MemoryEntity[]>;
  expireEntity(entityId: string, userId: string): Promise<boolean>;

  // Audit logs
  addAuditLog(log: Omit<MemoryAuditLog, 'id' | 'createdAt'>): Promise<MemoryAuditLog>;
  listAuditLogs(userId: string, limit?: number): Promise<MemoryAuditLog[]>;

  // Proactive Reminders
  createReminder(input: CreateReminderInput): Promise<Reminder>;
  getReminder(reminderId: string, userId?: string): Promise<Reminder | null>;
  getReminderByGoogleEventId(userId: string, googleEventId: string): Promise<Reminder | null>;
  listReminders(userId: string, includeInactive?: boolean): Promise<Reminder[]>;
  listDueReminders(beforeIso: string): Promise<Reminder[]>;
  updateReminder(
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
  ): Promise<Reminder | null>;

  // Messaging Channel Links (Telegram / WhatsApp)
  upsertChannelLink(input: UpsertChannelLinkInput): Promise<ChannelLink>;
  getChannelLink(platform: 'telegram' | 'whatsapp', externalId: string): Promise<ChannelLink | null>;
  listChannelLinks(userId: string): Promise<ChannelLink[]>;
  deleteChannelLinksByPlatform(userId: string, platform: 'telegram' | 'whatsapp'): Promise<number>;

  // Cloudflare R2 / Original File Vault
  createStoredFile(input: CreateStoredFileInput): Promise<StoredFile>;
  getStoredFile(fileId: string, userId: string): Promise<StoredFile | null>;
  listStoredFiles(userId: string): Promise<StoredFile[]>;
  deleteStoredFile(fileId: string, userId: string): Promise<boolean>;

  // Billing Subscriptions
  getSubscription(userId: string): Promise<UserSubscription>;
  upsertSubscription(input: UpsertSubscriptionInput): Promise<UserSubscription>;

  // Google Calendar 2-Way Sync
  getGoogleCalendarConnection(userId: string): Promise<GoogleCalendarConnection | null>;
  upsertGoogleCalendarConnection(
    conn: Omit<GoogleCalendarConnection, 'updatedAt'>
  ): Promise<GoogleCalendarConnection>;
  deleteGoogleCalendarConnection(userId: string): Promise<boolean>;

  // Finance & Expense Tracker
  createTransaction(input: CreateTransactionInput): Promise<FinanceTransaction>;
  listTransactions(userId: string, limit?: number): Promise<FinanceTransaction[]>;
  deleteTransaction(transactionId: string, userId: string): Promise<boolean>;

  // AI Study Quizzes
  createQuiz(input: CreateQuizInput): Promise<StudyQuiz>;
  getQuiz(quizId: string, userId: string): Promise<StudyQuiz | null>;
  listQuizzes(userId: string, limit?: number): Promise<StudyQuiz[]>;
  recordQuizScore(quizId: string, userId: string, score: number): Promise<StudyQuiz | null>;
}
