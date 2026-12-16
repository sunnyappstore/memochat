import { Queue, Worker } from 'bullmq';
import { Redis } from 'ioredis';
import { config } from '../config.js';
import { CreateReminderInput, IMemoryStore } from '../db/store.js';
import { Reminder, ReminderRecurrence } from '../types/index.js';

export type ReminderDeliveryHandler = (
  reminder: Reminder,
  opts: { isFollowUp: boolean }
) => Promise<void>;

export interface ReminderNotification {
  reminderId: string;
  userId: string;
  title: string;
  notes: string;
  isFollowUp: boolean;
  deliveredAt: string;
}

export function computeNextOccurrence(dueAtIso: string, recurrence: ReminderRecurrence): string | null {
  if (recurrence === 'none') return null;
  const d = new Date(dueAtIso);
  if (Number.isNaN(d.getTime())) return null;
  if (recurrence === 'daily') {
    d.setUTCDate(d.getUTCDate() + 1);
  } else if (recurrence === 'weekly') {
    d.setUTCDate(d.getUTCDate() + 7);
  } else if (recurrence === 'monthly') {
    d.setUTCMonth(d.getUTCMonth() + 1);
  }
  return d.toISOString();
}

export class ReminderSchedulerService {
  readonly mode: 'bullmq-redis' | 'local-timer';
  private deliveryHandler: ReminderDeliveryHandler | null = null;
  private onReminderChanged: ((reminder: Reminder, event: 'created' | 'snoozed' | 'cancelled') => Promise<void>) | null = null;
  private bullConnection: Redis | null = null;
  private inboxRedis: Redis | null = null;
  private bullQueue: Queue | null = null;
  private bullWorker: Worker | null = null;
  private localTimer: NodeJS.Timeout | null = null;
  private webInbox = new Map<string, ReminderNotification[]>();
  private firedTotal = 0;

  constructor(private store: IMemoryStore, redisUrl = config.REDIS_URL) {
    const isServerless = Boolean(process.env.VERCEL);
    const cleanUrl = redisUrl.trim();
    const hasRedisUrl = Boolean(
      cleanUrl && (cleanUrl.startsWith('redis://') || cleanUrl.startsWith('rediss://'))
    );
    if (hasRedisUrl) {
      try {
        this.inboxRedis = new Redis(cleanUrl, {
          maxRetriesPerRequest: 2,
          lazyConnect: true,
        });
        this.inboxRedis.on('error', (err: Error) => {
          console.warn('[ReminderScheduler] Inbox Redis error:', err.message);
        });
      } catch {
        this.inboxRedis = null;
      }
    }
    if (hasRedisUrl && !isServerless) {
      this.mode = 'bullmq-redis';
      this.bullConnection = new Redis(cleanUrl, { maxRetriesPerRequest: null });
      this.bullQueue = new Queue('memokernel-reminders', {
        connection: this.bullConnection,
        defaultJobOptions: {
          attempts: 3,
          backoff: { type: 'exponential', delay: 2000 },
          removeOnComplete: 200,
          removeOnFail: 200,
        },
      });
      this.bullWorker = new Worker(
        'memokernel-reminders',
        async (job) => {
          const data = job.data as { reminderId: string; userId: string; isFollowUp?: boolean };
          await this.fireReminder(data.reminderId, data.userId, Boolean(data.isFollowUp));
        },
        { connection: this.bullConnection, concurrency: 5 }
      );
      this.bullWorker.on('failed', (_job, err) => {
        console.error('[ReminderScheduler] BullMQ job failed:', err.message);
      });
    } else {
      this.mode = 'local-timer';
    }
  }

  setDeliveryHandler(handler: ReminderDeliveryHandler): void {
    this.deliveryHandler = handler;
  }

  setChangeHandler(
    handler: (reminder: Reminder, event: 'created' | 'snoozed' | 'cancelled') => Promise<void>
  ): void {
    this.onReminderChanged = handler;
  }

  startLocalPoller(intervalMs = 15_000): void {
    // Never run background setInterval on serverless runtimes (e.g. Vercel):
    // Vercel freezes containers between HTTP requests, which can mark reminders 'sent'
    // in Postgres and freeze the Telegram/WhatsApp fetch() mid-flight.
    if (
      process.env.VERCEL ||
      this.mode !== 'local-timer' ||
      this.localTimer ||
      process.env.NODE_ENV === 'test'
    ) {
      return;
    }
    this.localTimer = setInterval(() => {
      void this.processDueNow().catch((err) => {
        console.error('[ReminderScheduler] Local poll error:', err);
      });
    }, intervalMs);
    this.localTimer.unref();
  }

  async createAndSchedule(input: CreateReminderInput): Promise<Reminder> {
    const reminder = await this.store.createReminder(input);
    await this.enqueueDelayedJob(reminder, false);
    if (this.onReminderChanged && !reminder.googleEventId) {
      void this.onReminderChanged(reminder, 'created').catch(() => undefined);
    }
    return reminder;
  }

  async snoozeReminder(reminderId: string, userId: string, minutes = 60): Promise<Reminder | null> {
    const nextDue = new Date(Date.now() + Math.max(1, minutes) * 60_000).toISOString();
    const updated = await this.store.updateReminder(reminderId, userId, {
      dueAt: nextDue,
      status: 'snoozed',
    });
    if (updated) {
      await this.enqueueDelayedJob(updated, false);
      if (this.onReminderChanged) {
        void this.onReminderChanged(updated, 'snoozed').catch(() => undefined);
      }
    }
    return updated;
  }

  async completeReminder(reminderId: string, userId: string): Promise<Reminder | null> {
    return this.store.updateReminder(reminderId, userId, { status: 'completed' });
  }

  async cancelReminder(reminderId: string, userId: string): Promise<Reminder | null> {
    const updated = await this.store.updateReminder(reminderId, userId, { status: 'cancelled' });
    if (updated && this.onReminderChanged) {
      void this.onReminderChanged(updated, 'cancelled').catch(() => undefined);
    }
    return updated;
  }

  async processDueNow(nowIso = new Date().toISOString()): Promise<number> {
    const due = await this.store.listDueReminders(nowIso);
    let processed = 0;
    for (const rem of due) {
      const fired = await this.fireReminder(rem.id, rem.userId, false);
      if (fired) processed++;
    }
    return processed;
  }

  async fireReminder(reminderId: string, userId: string, isFollowUp = false): Promise<boolean> {
    const rem = await this.store.getReminder(reminderId, userId);
    if (!rem) return false;
    if (rem.status === 'completed' || rem.status === 'cancelled') return false;
    if (!isFollowUp && rem.status === 'sent') return false;
    if (isFollowUp && rem.status !== 'sent') return false;

    const now = new Date().toISOString();
    const nextFollowUpCount = isFollowUp ? rem.followUpCount + 1 : rem.followUpCount;

    await this.store.updateReminder(rem.id, rem.userId, {
      status: 'sent',
      lastSentAt: now,
      followUpCount: nextFollowUpCount,
    });

    // Record in web notification inbox (Redis-backed when configured, with local fallback)
    const notification: ReminderNotification = {
      reminderId: rem.id,
      userId: rem.userId,
      title: rem.title,
      notes: rem.notes,
      isFollowUp,
      deliveredAt: now,
    };
    const list = this.webInbox.get(rem.userId) ?? [];
    list.unshift(notification);
    this.webInbox.set(rem.userId, list.slice(0, 30));
    if (this.inboxRedis) {
      const inboxKey = `memokernel:v2:inbox:${rem.userId}`;
      await this.inboxRedis
        .multi()
        .lpush(inboxKey, JSON.stringify(notification))
        .ltrim(inboxKey, 0, 29)
        .expire(inboxKey, 7 * 86_400)
        .exec()
        .catch(() => undefined);
    }
    this.firedTotal++;

    if (this.deliveryHandler) {
      await this.deliveryHandler(rem, { isFollowUp });
    }

    // Schedule next occurrence if recurring (only on initial fire, not follow-ups)
    if (!isFollowUp && rem.recurrence !== 'none') {
      const nextDue = computeNextOccurrence(rem.dueAt, rem.recurrence);
      if (nextDue) {
        await this.createAndSchedule({
          userId: rem.userId,
          title: rem.title,
          notes: rem.notes,
          dueAt: nextDue,
          timezone: rem.timezone,
          recurrence: rem.recurrence,
          channel: rem.channel,
          channelTarget: rem.channelTarget,
        });
      }
    }

    // Schedule follow-up nudge for non-recurring reminders if user hasn't marked it done
    if (
      rem.recurrence === 'none' &&
      nextFollowUpCount < config.REMINDER_MAX_FOLLOWUPS &&
      this.bullQueue
    ) {
      const delayMs = config.REMINDER_FOLLOWUP_MINUTES * 60_000;
      await this.bullQueue.add(
        'reminder-followup',
        { reminderId: rem.id, userId: rem.userId, isFollowUp: true },
        { delay: delayMs, jobId: `followup:${rem.id}:${nextFollowUpCount + 1}` }
      );
    }

    return true;
  }

  getDeliveredNotifications(userId: string): ReminderNotification[] {
    return this.webInbox.get(userId) ?? [];
  }

  async getDeliveredNotificationsAsync(userId: string): Promise<ReminderNotification[]> {
    if (this.inboxRedis) {
      try {
        const raw = await this.inboxRedis.lrange(`memokernel:v2:inbox:${userId}`, 0, 29);
        if (raw.length > 0) {
          return raw.map((item) => JSON.parse(item) as ReminderNotification);
        }
      } catch {
        // fallback to in-memory inbox
      }
    }
    return this.webInbox.get(userId) ?? [];
  }

  getTelemetry() {
    return {
      mode: this.mode,
      firedTotal: this.firedTotal,
    };
  }

  async close(): Promise<void> {
    if (this.localTimer) {
      clearInterval(this.localTimer);
      this.localTimer = null;
    }
    if (this.bullWorker) await this.bullWorker.close().catch(() => undefined);
    if (this.bullQueue) await this.bullQueue.close().catch(() => undefined);
    if (this.bullConnection) await this.bullConnection.quit().catch(() => undefined);
    if (this.inboxRedis) await this.inboxRedis.quit().catch(() => undefined);
  }

  private async enqueueDelayedJob(reminder: Reminder, isFollowUp: boolean): Promise<void> {
    if (!this.bullQueue) return;
    const delayMs = Math.max(0, Date.parse(reminder.dueAt) - Date.now());
    await this.bullQueue
      .add(
        'fire-reminder',
        { reminderId: reminder.id, userId: reminder.userId, isFollowUp },
        { delay: delayMs, jobId: `rem:${reminder.id}:${Date.parse(reminder.dueAt)}` }
      )
      .catch((err) => {
        console.error('[ReminderScheduler] Failed to enqueue BullMQ reminder:', err);
      });
  }
}
