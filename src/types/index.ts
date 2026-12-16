export type MemoryCategory = 'fact' | 'preference' | 'goal' | 'episodic' | 'constraint';
export type MemoryType = 'episodic' | 'semantic';
export type MemoryStatus = 'active' | 'superseded' | 'compacted' | 'deleted';
export type LLMProviderMode = 'gemini' | 'self-hosted';
export type UserRole = 'user' | 'admin';
export type MessagingPlatform = 'web' | 'telegram' | 'whatsapp';
export type ReminderRecurrence = 'none' | 'daily' | 'weekly' | 'monthly';
export type ReminderStatus = 'pending' | 'sent' | 'snoozed' | 'completed' | 'cancelled';

export interface MediaAttachment {
  kind: 'audio' | 'image' | 'pdf';
  mimeType: string;
  dataBase64: string;
  filename?: string;
}

export interface Reminder {
  id: string;
  userId: string;
  title: string;
  notes: string;
  dueAt: string; // ISO-8601 UTC timestamp
  timezone: string;
  recurrence: ReminderRecurrence;
  status: ReminderStatus;
  channel: MessagingPlatform;
  channelTarget?: string | null; // telegram chat_id or whatsapp phone number
  followUpCount: number;
  lastSentAt?: string | null;
  googleEventId?: string | null;
  createdAt: string;
  updatedAt: string;
}

export interface GoogleCalendarConnection {
  userId: string;
  googleEmail: string;
  accessToken: string;
  refreshToken: string;
  expiresAt: string;
  calendarId: string;
  lastSyncedAt?: string | null;
  updatedAt: string;
}

export type TransactionType = 'expense' | 'income' | 'lent' | 'borrowed';

export interface FinanceTransaction {
  id: string;
  userId: string;
  type: TransactionType;
  amount: number;
  currency: string;
  category: string;
  counterparty: string;
  note: string;
  occurredAt: string;
  createdAt: string;
}

export interface QuizQuestion {
  question: string;
  options: string[];
  correctIndex: number;
  explanation: string;
}

export interface StudyQuiz {
  id: string;
  userId: string;
  topic: string;
  questions: QuizQuestion[];
  score: number | null;
  totalQuestions: number;
  completedAt: string | null;
  createdAt: string;
}

export interface ChannelLink {
  id: string;
  userId: string;
  platform: 'telegram' | 'whatsapp';
  externalId: string; // telegram chat_id or whatsapp wa_id (phone)
  displayName: string;
  createdAt: string;
  updatedAt: string;
}

export interface StoredFile {
  id: string;
  userId: string;
  filename: string;
  mimeType: string;
  kind: 'audio' | 'image' | 'pdf' | 'other';
  sizeBytes: number;
  storageBackend: 'cloudflare-r2' | 'local-vault';
  objectKey: string;
  extractedSummary: string;
  createdAt: string;
}

export type SubscriptionPlan = 'free' | 'pro_monthly' | 'pro_yearly';
export type SubscriptionStatus = 'active' | 'cancelled' | 'past_due';
export type BillingProvider = 'none' | 'revenuecat';

export interface UserSubscription {
  userId: string;
  plan: SubscriptionPlan;
  status: SubscriptionStatus;
  provider: BillingProvider;
  providerRef?: string | null;
  currentPeriodEnd?: string | null;
  updatedAt: string;
}

export interface UserProfile {
  id: string;
  email: string;
  name: string;
  role: UserRole;
  avatarColor: string;
  bio: string;
  timezone?: string;
  isSuspended?: boolean;
  adminFlags?: string[];
  createdAt: string;
}

export interface UserRecord extends UserProfile {
  passwordHash: string;
}

export interface AdminBroadcastLog {
  id: string;
  adminEmail: string;
  target: 'all' | 'free' | 'pro';
  message: string;
  matchedCount: number;
  sentCount: number;
  failedCount: number;
  createdAt: string;
}

export interface Conversation {
  id: string;
  userId: string;
  title: string;
  rollingSummary: string;
  createdAt: string;
  updatedAt: string;
}

export interface ChatMessage {
  id: string;
  conversationId: string;
  userId: string;
  role: 'user' | 'assistant' | 'system';
  content: string;
  provider?: string;
  latencyMs?: number;
  retrievedMemoryIds?: string[];
  createdAt: string;
}

export interface UserMemory {
  id: string;
  userId: string;
  category: MemoryCategory;
  memoryType: MemoryType;
  content: string;
  embedding: number[];
  importance: number; // 0.0 to 1.0
  status: MemoryStatus;
  supersededBy?: string | null;
  sourceConversationId?: string | null;
  validFrom: string;
  validUntil?: string | null;
  accessCount: number;
  compactedFrom?: string[];
  createdAt: string;
  updatedAt: string;
  lastAccessedAt: string;
}

export interface MemoryEntity {
  id: string;
  userId: string;
  subject: string;
  predicate: string;
  object: string;
  confidence: number;
  sourceMemoryId?: string | null;
  validFrom: string;
  validUntil?: string | null;
  createdAt: string;
  updatedAt: string;
}

export interface RetrievedMemory {
  memory: Omit<UserMemory, 'embedding'>;
  similarityScore: number;
  recencyScore: number;
  importanceScore: number;
  finalScore: number;
}

export interface MemoryAuditLog {
  id: string;
  userId: string;
  memoryId?: string | null;
  action: 'INSERT' | 'UPDATE' | 'SUPERSEDE' | 'COMPACT' | 'DELETE' | 'RETRIEVE' | 'GDPR_PURGE';
  details: Record<string, unknown>;
  createdAt: string;
}

export interface ExtractedEntityTriplet {
  subject: string;
  predicate: string;
  object: string;
  confidence?: number;
}

export interface ExtractedReminderCandidate {
  title: string;
  notes?: string;
  dueAt: string; // ISO-8601 timestamp
  recurrence?: ReminderRecurrence;
}

export interface ExtractedTransactionCandidate {
  type: TransactionType;
  amount: number;
  currency?: string;
  category?: string;
  counterparty?: string;
  note: string;
}

export interface ExtractedMemoryCandidate {
  category: MemoryCategory;
  memoryType: MemoryType;
  content: string;
  importance: number;
  supersedesTopic?: string;
  validUntil?: string | null;
  entities?: ExtractedEntityTriplet[];
}

export interface ChatTurnResult {
  conversationId: string;
  userMessage: ChatMessage;
  assistantMessage: ChatMessage;
  retrievedMemories: RetrievedMemory[];
  retrievedEntities: MemoryEntity[];
  providerUsed: string;
  latencyMs: number;
  memoryExtractionQueued: boolean;
}
