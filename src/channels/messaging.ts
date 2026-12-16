import crypto from 'node:crypto';
import bcrypt from 'bcryptjs';
import { BillingService } from '../billing/service.js';
import { SemanticMemoryCache } from '../cache/memoryCache.js';
import { config } from '../config.js';
import { IMemoryStore } from '../db/store.js';
import {
  MultimodalProcessor,
  inferAttachmentKind,
  mergeMessageWithAttachments,
} from '../llm/multimodal.js';
import { LLMRouter } from '../llm/router.js';
import {
  buildChatMessages,
  extractVaultFileIds,
  stripVaultFileTags,
} from '../memory/promptBuilder.js';
import { MemoryRetrievalService } from '../memory/retrieval.js';
import { AsyncMemoryWorker } from '../memory/worker.js';
import { ReminderSchedulerService } from '../reminders/scheduler.js';
import { formatLocalTimeInTimezone, isValidTimezone, resolveTimezone } from '../reminders/timezone.js';
import { computeFinanceSummary } from '../routes/finance.js';
import { CloudflareR2VaultService } from '../storage/r2Vault.js';
import { MediaAttachment, Reminder } from '../types/index.js';

export interface IncomingChannelMessage {
  platform: 'telegram' | 'whatsapp';
  externalId: string;
  displayName?: string;
  text?: string;
  attachments?: MediaAttachment[];
}

export interface ChannelReplyResult {
  userId: string;
  conversationId: string;
  replyText: string;
  delivered: boolean;
}

export function buildTelegramReminderKeyboard(reminderId: string) {
  return {
    inline_keyboard: [
      [
        { text: '✅ Done', callback_data: `rem:done:${reminderId}` },
        { text: '⏰ Snooze 1h', callback_data: `rem:snooze60:${reminderId}` },
      ],
      [
        { text: '📅 Tomorrow', callback_data: `rem:snooze1440:${reminderId}` },
        { text: '❌ Cancel', callback_data: `rem:cancel:${reminderId}` },
      ],
    ],
  };
}

export function buildWhatsAppInteractiveReminderPayload(
  toPhone: string,
  text: string,
  reminderId: string
) {
  return {
    messaging_product: 'whatsapp',
    to: toPhone,
    type: 'interactive',
    interactive: {
      type: 'button',
      body: { text: text.slice(0, 1024) },
      action: {
        buttons: [
          { type: 'reply', reply: { id: `rem:done:${reminderId}`, title: '✅ Done' } },
          { type: 'reply', reply: { id: `rem:snooze60:${reminderId}`, title: '⏰ Snooze 1h' } },
          { type: 'reply', reply: { id: `rem:snooze1440:${reminderId}`, title: '📅 Tomorrow' } },
        ],
      },
    },
  };
}

/**
 * Safely converts basic Markdown (**bold**, *italic*, `code`) into Telegram HTML
 * while escaping raw HTML characters so Telegram never rejects the payload.
 */
export function markdownToTelegramHtml(text: string): string {
  const escaped = text
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;');
  return escaped
    .replace(/`([^`\n]+)`/g, '<code>$1</code>')
    .replace(/\*\*([^*\n]+)\*\*/g, '<b>$1</b>')
    .replace(/(^|[\s(])\*([^*\n]+)\*(?=$|[\s).,!?:;])/gm, '$1<i>$2</i>');
}

function resolveMediaMimeType(
  headerMime: string | null | undefined,
  filePathOrName: string | undefined,
  fallbackMime: string
): string {
  const cleanHeader = (headerMime ?? '').split(';')[0].trim().toLowerCase();
  if (
    cleanHeader &&
    cleanHeader !== 'application/octet-stream' &&
    cleanHeader !== 'binary/octet-stream'
  ) {
    return cleanHeader;
  }
  const lowerPath = (filePathOrName ?? '').toLowerCase();
  if (lowerPath.endsWith('.jpg') || lowerPath.endsWith('.jpeg')) return 'image/jpeg';
  if (lowerPath.endsWith('.png')) return 'image/png';
  if (lowerPath.endsWith('.webp')) return 'image/webp';
  if (lowerPath.endsWith('.gif')) return 'image/gif';
  if (lowerPath.endsWith('.pdf')) return 'application/pdf';
  if (lowerPath.endsWith('.ogg') || lowerPath.endsWith('.oga') || lowerPath.endsWith('.opus')) {
    return 'audio/ogg';
  }
  if (lowerPath.endsWith('.mp3')) return 'audio/mpeg';
  if (lowerPath.endsWith('.wav')) return 'audio/wav';
  if (lowerPath.endsWith('.m4a')) return 'audio/mp4';
  return fallbackMime && fallbackMime !== 'application/octet-stream'
    ? fallbackMime
    : 'image/jpeg';
}

async function telegramFetchWithRetry(
  url: string,
  init?: RequestInit,
  maxRetries = 2
): Promise<Response> {
  let lastErr: unknown;
  for (let attempt = 0; attempt <= maxRetries; attempt++) {
    try {
      const res = await fetch(url, {
        ...init,
        signal: init?.signal ?? AbortSignal.timeout(12_000),
      });
      if (res.status >= 500 && attempt < maxRetries) {
        await new Promise((r) => setTimeout(r, 350 * (attempt + 1)));
        continue;
      }
      return res;
    } catch (err) {
      lastErr = err;
      if (attempt < maxRetries) {
        await new Promise((r) => setTimeout(r, 350 * (attempt + 1)));
        continue;
      }
    }
  }
  throw lastErr;
}

export class TelegramClient {
  private cachedUsername: string | null = null;

  constructor(private token = config.TELEGRAM_BOT_TOKEN) {}

  isConfigured(): boolean {
    return Boolean(this.token.trim());
  }

  async getBotUsername(): Promise<string | null> {
    if (this.cachedUsername) return this.cachedUsername;
    if (!this.isConfigured()) return null;
    try {
      const res = await telegramFetchWithRetry(`https://api.telegram.org/bot${this.token}/getMe`);
      if (!res.ok) return null;
      const data = (await res.json()) as { ok?: boolean; result?: { username?: string } };
      if (data.ok && data.result?.username) {
        this.cachedUsername = data.result.username;
        return this.cachedUsername;
      }
    } catch {
      // non-fatal
    }
    return null;
  }

  async sendMessage(chatId: string, text: string): Promise<boolean> {
    if (!this.isConfigured()) return false;
    const url = `https://api.telegram.org/bot${this.token}/sendMessage`;
    const html = markdownToTelegramHtml(text).slice(0, 4096);
    const res = await telegramFetchWithRetry(url, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        chat_id: chatId,
        text: html,
        parse_mode: 'HTML',
      }),
    });
    if (!res.ok) {
      // Fallback to plain text if Telegram rejects HTML entities
      const fallback = await telegramFetchWithRetry(url, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          chat_id: chatId,
          text: text.slice(0, 4096),
        }),
      });
      if (!fallback.ok) {
        console.error('[TelegramClient] sendMessage failed:', fallback.status, await fallback.text());
        return false;
      }
    }
    return true;
  }

  async sendInteractiveReminder(chatId: string, text: string, reminderId: string): Promise<boolean> {
    if (!this.isConfigured()) return false;
    const url = `https://api.telegram.org/bot${this.token}/sendMessage`;
    const html = markdownToTelegramHtml(text).slice(0, 4096);
    const res = await telegramFetchWithRetry(url, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        chat_id: chatId,
        text: html,
        parse_mode: 'HTML',
        reply_markup: buildTelegramReminderKeyboard(reminderId),
      }),
    });
    if (!res.ok) {
      const fallback = await telegramFetchWithRetry(url, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          chat_id: chatId,
          text: text.slice(0, 4096),
          reply_markup: buildTelegramReminderKeyboard(reminderId),
        }),
      });
      if (!fallback.ok) {
        console.error('[TelegramClient] sendInteractiveReminder failed:', fallback.status, await fallback.text());
        return false;
      }
    }
    return true;
  }

  async sendUpgradePrompt(chatId: string, text: string): Promise<boolean> {
    if (!this.isConfigured()) return false;
    const buttons: Array<{ text: string; url: string }> = [];
    if (config.GOOGLE_PLAY_APP_URL) {
      buttons.push({ text: '📱 Get on Google Play', url: config.GOOGLE_PLAY_APP_URL });
    }
    if (config.APPLE_APP_STORE_URL) {
      buttons.push({ text: '🍎 Get on App Store', url: config.APPLE_APP_STORE_URL });
    }
    const url = `https://api.telegram.org/bot${this.token}/sendMessage`;
    const res = await telegramFetchWithRetry(url, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        chat_id: chatId,
        text: markdownToTelegramHtml(text.slice(0, 4096)),
        parse_mode: 'HTML',
        ...(buttons.length > 0 ? { reply_markup: { inline_keyboard: [buttons] } } : {}),
      }),
    });
    if (!res.ok) {
      console.error('[TelegramClient] sendUpgradePrompt failed:', res.status, await res.text());
      return this.sendMessage(chatId, text);
    }
    return true;
  }

  async answerCallbackQuery(callbackQueryId: string, text: string): Promise<boolean> {
    if (!this.isConfigured() || !callbackQueryId) return false;
    const url = `https://api.telegram.org/bot${this.token}/answerCallbackQuery`;
    const res = await telegramFetchWithRetry(url, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        callback_query_id: callbackQueryId,
        text: text.slice(0, 200),
      }),
    });
    return res.ok;
  }

  async sendPhoto(chatId: string, photoUrl: string, caption?: string): Promise<boolean> {
    if (!this.isConfigured()) return false;
    const url = `https://api.telegram.org/bot${this.token}/sendPhoto`;
    const res = await telegramFetchWithRetry(url, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        chat_id: chatId,
        photo: photoUrl,
        ...(caption ? { caption: caption.slice(0, 1024) } : {}),
      }),
    });
    if (!res.ok) {
      console.error('[TelegramClient] sendPhoto failed:', res.status, await res.text());
      return false;
    }
    return true;
  }

  async sendDocument(chatId: string, documentUrl: string, caption?: string): Promise<boolean> {
    if (!this.isConfigured()) return false;
    const url = `https://api.telegram.org/bot${this.token}/sendDocument`;
    const res = await telegramFetchWithRetry(url, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        chat_id: chatId,
        document: documentUrl,
        ...(caption ? { caption: caption.slice(0, 1024) } : {}),
      }),
    });
    if (!res.ok) {
      console.error('[TelegramClient] sendDocument failed:', res.status, await res.text());
      return false;
    }
    return true;
  }

  async sendAudio(chatId: string, audioUrl: string, caption?: string): Promise<boolean> {
    if (!this.isConfigured()) return false;
    const url = `https://api.telegram.org/bot${this.token}/sendAudio`;
    const res = await telegramFetchWithRetry(url, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        chat_id: chatId,
        audio: audioUrl,
        ...(caption ? { caption: caption.slice(0, 1024) } : {}),
      }),
    });
    if (!res.ok) {
      console.error('[TelegramClient] sendAudio failed:', res.status, await res.text());
      return false;
    }
    return true;
  }

  async downloadFile(
    fileId: string,
    fallbackMimeType = 'application/octet-stream',
    filename?: string
  ): Promise<MediaAttachment | null> {
    if (!this.isConfigured()) return null;
    const metaRes = await telegramFetchWithRetry(
      `https://api.telegram.org/bot${this.token}/getFile?file_id=${encodeURIComponent(fileId)}`
    );
    if (!metaRes.ok) return null;
    const meta = (await metaRes.json()) as { ok?: boolean; result?: { file_path?: string } };
    const filePath = meta.result?.file_path;
    if (!meta.ok || !filePath) return null;

    const fileRes = await telegramFetchWithRetry(
      `https://api.telegram.org/file/bot${this.token}/${filePath}`
    );
    if (!fileRes.ok) return null;
    const buf = Buffer.from(await fileRes.arrayBuffer());
    const resolvedName = filename ?? filePath.split('/').pop();
    const mimeType = resolveMediaMimeType(
      fileRes.headers.get('content-type'),
      filePath || resolvedName,
      fallbackMimeType
    );
    return {
      kind: inferAttachmentKind(mimeType),
      mimeType,
      dataBase64: buf.toString('base64'),
      filename: resolvedName,
    };
  }
}

export class WhatsAppClient {
  constructor(
    private accessToken = config.WHATSAPP_ACCESS_TOKEN,
    private phoneNumberId = config.WHATSAPP_PHONE_NUMBER_ID,
    private apiVersion = config.WHATSAPP_API_VERSION
  ) {}

  isConfigured(): boolean {
    return Boolean(this.accessToken.trim() && this.phoneNumberId.trim());
  }

  async sendMessage(toPhone: string, text: string): Promise<boolean> {
    if (!this.isConfigured()) return false;
    const url = `https://graph.facebook.com/${this.apiVersion}/${this.phoneNumberId}/messages`;
    const res = await fetch(url, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${this.accessToken}`,
      },
      body: JSON.stringify({
        messaging_product: 'whatsapp',
        to: toPhone,
        type: 'text',
        text: { body: text.slice(0, 4096) },
      }),
    });
    if (!res.ok) {
      console.error('[WhatsAppClient] sendMessage failed:', res.status, await res.text());
      return false;
    }
    return true;
  }

  async sendInteractiveReminder(toPhone: string, text: string, reminderId: string): Promise<boolean> {
    if (!this.isConfigured()) return false;
    const url = `https://graph.facebook.com/${this.apiVersion}/${this.phoneNumberId}/messages`;
    const res = await fetch(url, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${this.accessToken}`,
      },
      body: JSON.stringify(buildWhatsAppInteractiveReminderPayload(toPhone, text, reminderId)),
    });
    if (!res.ok) {
      console.error('[WhatsAppClient] sendInteractiveReminder failed:', res.status, await res.text());
      return false;
    }
    return true;
  }

  async downloadMedia(
    mediaId: string,
    fallbackMimeType = 'application/octet-stream',
    filename?: string
  ): Promise<MediaAttachment | null> {
    if (!this.isConfigured()) return null;
    const metaRes = await fetch(
      `https://graph.facebook.com/${this.apiVersion}/${encodeURIComponent(mediaId)}`,
      { headers: { Authorization: `Bearer ${this.accessToken}` } }
    );
    if (!metaRes.ok) return null;
    const meta = (await metaRes.json()) as { url?: string; mime_type?: string };
    if (!meta.url) return null;

    const mediaRes = await fetch(meta.url, {
      headers: { Authorization: `Bearer ${this.accessToken}` },
    });
    if (!mediaRes.ok) return null;
    const buf = Buffer.from(await mediaRes.arrayBuffer());
    const mimeType = meta.mime_type || mediaRes.headers.get('content-type') || fallbackMimeType;
    return {
      kind: inferAttachmentKind(mimeType),
      mimeType,
      dataBase64: buf.toString('base64'),
      filename,
    };
  }
}

export class UnifiedChannelOrchestrator {
  constructor(
    private deps: {
      store: IMemoryStore;
      router: LLMRouter;
      retrieval: MemoryRetrievalService;
      worker: AsyncMemoryWorker;
      multimodal: MultimodalProcessor;
      scheduler: ReminderSchedulerService;
      telegram: TelegramClient;
      whatsapp: WhatsAppClient;
      vault?: CloudflareR2VaultService;
      cache?: SemanticMemoryCache;
      billing?: BillingService;
    }
  ) {}

  async resolveOrProvisionUser(
    platform: 'telegram' | 'whatsapp',
    externalId: string,
    displayName?: string
  ) {
    const { store } = this.deps;
    const existingLink = await store.getChannelLink(platform, externalId);
    if (existingLink) {
      const user = await store.getUser(existingLink.userId);
      if (user) return user;
    }

    const safeId = externalId.replace(/[^a-zA-Z0-9_-]/g, '');
    const syntheticEmail = `${platform}_${safeId}@channels.memokernel.local`;
    let user = (await store.getUserByEmail(syntheticEmail)) ?? null;
    if (!user) {
      const passwordHash = await bcrypt.hash(crypto.randomBytes(24).toString('hex'), 8);
      const created = await store.createUser({
        email: syntheticEmail,
        passwordHash,
        name: displayName?.trim() || `${platform === 'telegram' ? 'Telegram' : 'WhatsApp'} User`,
        bio: `Connected via ${platform}`,
      });
      await store.upsertChannelLink({
        userId: created.id,
        platform,
        externalId,
        displayName: created.name,
      });
      return created;
    }

    await store.upsertChannelLink({
      userId: user.id,
      platform,
      externalId,
      displayName: displayName || user.name,
    });
    const { passwordHash: _ph, ...pub } = user;
    return pub;
  }

  async sendPlatformMessage(
    platform: 'telegram' | 'whatsapp',
    externalId: string,
    text: string
  ): Promise<boolean> {
    if (platform === 'telegram') {
      return this.deps.telegram.sendMessage(externalId, text);
    }
    return this.deps.whatsapp.sendMessage(externalId, text);
  }

  async deliverReminder(reminder: Reminder, opts: { isFollowUp: boolean }): Promise<void> {
    const prefix = opts.isFollowUp ? '⏰ Follow-up Nudge' : '🔔 Reminder';
    const body = [
      `${prefix}: ${reminder.title}`,
      reminder.notes ? `📝 ${reminder.notes}` : '',
      reminder.recurrence !== 'none' ? `🔁 Repeats: ${reminder.recurrence}` : '',
      `Tap a button below to mark Done or Snooze.`,
    ]
      .filter(Boolean)
      .join('\n');

    const sendInteractive = async (platform: 'telegram' | 'whatsapp', target: string) => {
      if (platform === 'telegram') {
        await this.deps.telegram.sendInteractiveReminder(target, body, reminder.id);
      } else {
        await this.deps.whatsapp.sendInteractiveReminder(target, body, reminder.id);
      }
    };

    if (
      (reminder.channel === 'telegram' || reminder.channel === 'whatsapp') &&
      reminder.channelTarget
    ) {
      await sendInteractive(reminder.channel, reminder.channelTarget);
      return;
    }

    // Fallback: deliver to any linked messaging channel for this user
    const links = await this.deps.store.listChannelLinks(reminder.userId);
    for (const link of links) {
      await sendInteractive(link.platform, link.externalId);
    }
  }

  async handleInteractiveAction(params: {
    platform: 'telegram' | 'whatsapp';
    externalId: string;
    actionPayload: string;
    callbackQueryId?: string;
  }): Promise<{ ok: boolean; action: string; replyText: string }> {
    const { platform, externalId, actionPayload, callbackQueryId } = params;
    const user = await this.resolveOrProvisionUser(platform, externalId);
    const parts = actionPayload.split(':');

    if (parts.length < 3 || parts[0] !== 'rem') {
      const replyText = 'Unknown interactive action.';
      if (platform === 'telegram' && callbackQueryId) {
        await this.deps.telegram.answerCallbackQuery(callbackQueryId, replyText);
      }
      return { ok: false, action: 'unknown', replyText };
    }

    const action = parts[1];
    const reminderId = parts.slice(2).join(':');
    let replyText = 'Reminder not found.';

    if (action === 'done') {
      const updated = await this.deps.scheduler.completeReminder(reminderId, user.id);
      if (updated) replyText = `✅ Completed: "${updated.title}"`;
    } else if (action === 'snooze60') {
      const updated = await this.deps.scheduler.snoozeReminder(reminderId, user.id, 60);
      if (updated) replyText = `⏰ Snoozed "${updated.title}" for 1 hour.`;
    } else if (action === 'snooze1440') {
      const updated = await this.deps.scheduler.snoozeReminder(reminderId, user.id, 1440);
      if (updated) replyText = `📅 Snoozed "${updated.title}" until tomorrow.`;
    } else if (action === 'cancel') {
      const updated = await this.deps.scheduler.cancelReminder(reminderId, user.id);
      if (updated) replyText = `❌ Cancelled: "${updated.title}"`;
    }

    if (platform === 'telegram' && callbackQueryId) {
      await this.deps.telegram.answerCallbackQuery(callbackQueryId, replyText);
    }
    await this.sendPlatformMessage(platform, externalId, replyText);
    return { ok: true, action, replyText };
  }

  async handleIncomingMessage(msg: IncomingChannelMessage): Promise<ChannelReplyResult> {
    const { store, router, retrieval, worker, multimodal, scheduler } = this.deps;
    const user = await this.resolveOrProvisionUser(msg.platform, msg.externalId, msg.displayName);

    const existingConvs = await store.listConversations(user.id);
    const channelTitle = `${msg.platform === 'telegram' ? 'Telegram' : 'WhatsApp'} Chat`;
    let conversation =
      existingConvs.find((c) => c.title === channelTitle) ?? existingConvs[0] ?? null;
    if (!conversation) {
      conversation = await store.createConversation(user.id, channelTitle);
    }

    const rawText = (msg.text ?? '').trim();

    // 1-Click Deep Link Account Linking: /start lk_<token>
    if (msg.platform === 'telegram' && rawText.startsWith('/start lk_')) {
      const code = rawText.slice('/start '.length).trim();
      const targetUserId = await this.deps.cache?.consumeEphemeralValue(`tg-link:${code}`);
      if (!targetUserId) {
        const replyText =
          '⚠️ This connect link has expired or was already used. Please click "Connect Telegram" again in MemoKernel.';
        const delivered = await this.sendPlatformMessage(msg.platform, msg.externalId, replyText);
        return { userId: user.id, conversationId: conversation.id, replyText, delivered };
      }

      const targetUser = await store.getUser(targetUserId);
      if (!targetUser) {
        const replyText = '⚠️ Target MemoKernel account was not found. Please sign in and try again.';
        const delivered = await this.sendPlatformMessage(msg.platform, msg.externalId, replyText);
        return { userId: user.id, conversationId: conversation.id, replyText, delivered };
      }

      const safeId = msg.externalId.replace(/[^a-zA-Z0-9_-]/g, '');
      const syntheticEmail = `telegram_${safeId}@channels.memokernel.local`;
      const syntheticUser = await store.getUserByEmail(syntheticEmail);
      if (syntheticUser && syntheticUser.id !== targetUser.id) {
        await store.mergeUserData(syntheticUser.id, targetUser.id);
        await this.deps.cache?.invalidateUser(syntheticUser.id);
      }

      await store.upsertChannelLink({
        userId: targetUser.id,
        platform: 'telegram',
        externalId: msg.externalId,
        displayName: msg.displayName || targetUser.name,
      });
      await this.deps.cache?.invalidateUser(targetUser.id);

      const targetConvs = await store.listConversations(targetUser.id);
      const linkedConv =
        targetConvs.find((c) => c.title === channelTitle) ??
        targetConvs[0] ??
        (await store.createConversation(targetUser.id, channelTitle));

      const replyText = [
        `✅ Connected to your MemoKernel account (${targetUser.name})!`,
        `Everything you send here — messages, voice notes, photos, PDFs, and reminders — now syncs automatically with your web workspace.`,
        `Commands: /reminders, /memories, /finance, /timezone, /done, /snooze 60`,
      ].join('\n\n');
      const delivered = await this.sendPlatformMessage(msg.platform, msg.externalId, replyText);
      return { userId: targetUser.id, conversationId: linkedConv.id, replyText, delivered };
    }

    // Quick slash commands (works even without LLM call)
    if (rawText.startsWith('/start') || rawText.startsWith('/help')) {
      const replyText = [
        `Welcome ${user.name}! I'm MemoKernel — your AI Second Brain & Reminder Assistant.`,
        `• Text or send a voice note naturally (e.g. "Remind me about the client call tomorrow at 9 AM").`,
        `• Send photos or PDFs (receipts, invoices, notes) to archive in your Vault & make them searchable.`,
        `• Commands: /reminders, /memories, /finance, /pro, /timezone Asia/Dhaka, /done, /snooze 60`,
      ].join('\n');
      const delivered = await this.sendPlatformMessage(msg.platform, msg.externalId, replyText);
      return { userId: user.id, conversationId: conversation.id, replyText, delivered };
    }

    if (rawText.startsWith('/pro') || rawText.startsWith('/upgrade')) {
      const replyText = [
        `✨ **Upgrade to MemoKernel Pro**`,
        `Download the MemoKernel mobile app from Google Play or the App Store, sign in (and tap "Connect Telegram" in Hub if not already linked), and unlock:`,
        `• Unlimited AI chat across Mobile, Web & Telegram\n• Unlimited persistent memories & reminders\n• 10 GB Encrypted Cloud Vault`,
        `Once you subscribe in the app, Pro activates automatically here in Telegram and on Web!`,
      ].join('\n\n');
      const delivered =
        msg.platform === 'telegram'
          ? await this.deps.telegram.sendUpgradePrompt(msg.externalId, replyText)
          : await this.sendPlatformMessage(msg.platform, msg.externalId, replyText);
      return { userId: user.id, conversationId: conversation.id, replyText, delivered };
    }

    if (rawText.startsWith('/timezone')) {
      const requestedTz = rawText.slice('/timezone'.length).trim();
      if (!requestedTz) {
        const currentTz = resolveTimezone(user.timezone);
        const replyText = `🌍 Your current timezone is: ${currentTz}\nTo change it, send: /timezone Asia/Dhaka (or America/New_York, Europe/London, etc.)`;
        const delivered = await this.sendPlatformMessage(msg.platform, msg.externalId, replyText);
        return { userId: user.id, conversationId: conversation.id, replyText, delivered };
      }
      if (!isValidTimezone(requestedTz)) {
        const replyText = `❌ Invalid timezone "${requestedTz}". Use a valid IANA timezone like Asia/Dhaka, Europe/Berlin, or America/New_York.`;
        const delivered = await this.sendPlatformMessage(msg.platform, msg.externalId, replyText);
        return { userId: user.id, conversationId: conversation.id, replyText, delivered };
      }
      await store.updateUserTimezone(user.id, requestedTz);
      const replyText = `✅ Timezone updated to ${requestedTz}. All your reminders will now use your local time!`;
      const delivered = await this.sendPlatformMessage(msg.platform, msg.externalId, replyText);
      return { userId: user.id, conversationId: conversation.id, replyText, delivered };
    }

    if (rawText === '/finance') {
      const txs = await store.listTransactions(user.id, 100);
      const s = computeFinanceSummary(txs);
      const replyText =
        txs.length === 0
          ? 'No transactions logged yet. Try texting: "Spent $18 on lunch" or "Lent Alex $50".'
          : [
              `💰 Finance Summary (${s.currency}):`,
              `• Total Expense: ${s.totalExpense} ${s.currency}`,
              `• Total Income: ${s.totalIncome} ${s.currency}`,
              `• Lent: ${s.totalLent} ${s.currency}`,
              `• Borrowed: ${s.totalBorrowed} ${s.currency}`,
              `• Net Balance: ${s.netBalance} ${s.currency}`,
            ].join('\n');
      const delivered = await this.sendPlatformMessage(msg.platform, msg.externalId, replyText);
      return { userId: user.id, conversationId: conversation.id, replyText, delivered };
    }

    if (rawText === '/reminders') {
      const reminders = await store.listReminders(user.id, false);
      const userTz = resolveTimezone(user.timezone);
      const replyText =
        reminders.length === 0
          ? 'No upcoming reminders. Send a text or voice note anytime to schedule one!'
          : `📌 Your Reminders:\n` +
            reminders
              .slice(0, 10)
              .map(
                (r, i) =>
                  `${i + 1}. ${r.title} — ${formatLocalTimeInTimezone(r.timezone || userTz, new Date(r.dueAt))} [${r.status}${r.recurrence !== 'none' ? `, ${r.recurrence}` : ''}]`
              )
              .join('\n');
      const delivered = await this.sendPlatformMessage(msg.platform, msg.externalId, replyText);
      return { userId: user.id, conversationId: conversation.id, replyText, delivered };
    }

    if (rawText === '/memories') {
      const memories = await store.listMemories(user.id, false);
      const replyText =
        memories.length === 0
          ? 'No persistent memories saved yet.'
          : `🧠 Your Saved Memories:\n` +
            memories
              .slice(0, 10)
              .map((m, i) => `${i + 1}. [${m.category}] ${m.content}`)
              .join('\n');
      const delivered = await this.sendPlatformMessage(msg.platform, msg.externalId, replyText);
      return { userId: user.id, conversationId: conversation.id, replyText, delivered };
    }

    if (rawText === '/done') {
      const reminders = await store.listReminders(user.id, false);
      const target = reminders.find((r) => r.status === 'sent') ?? reminders[0];
      const replyText = target
        ? ((await scheduler.completeReminder(target.id, user.id)),
          `✅ Completed: "${target.title}"`)
        : 'No active reminder found to mark as completed.';
      const delivered = await this.sendPlatformMessage(msg.platform, msg.externalId, replyText);
      return { userId: user.id, conversationId: conversation.id, replyText, delivered };
    }

    if (rawText.startsWith('/snooze')) {
      const parts = rawText.split(/\s+/);
      const minutes = Math.max(1, Number(parts[1]) || 60);
      const reminders = await store.listReminders(user.id, false);
      const target = reminders.find((r) => r.status === 'sent') ?? reminders[0];
      const replyText = target
        ? ((await scheduler.snoozeReminder(target.id, user.id, minutes)),
          `⏰ Snoozed "${target.title}" for ${minutes} minutes.`)
        : 'No active reminder found to snooze.';
      const delivered = await this.sendPlatformMessage(msg.platform, msg.externalId, replyText);
      return { userId: user.id, conversationId: conversation.id, replyText, delivered };
    }

    // Block suspended accounts before invoking AI
    if (user.isSuspended) {
      const replyText = '🚫 Your MemoKernel account has been suspended. Please contact support.';
      const delivered = await this.sendPlatformMessage(msg.platform, msg.externalId, replyText);
      return { userId: user.id, conversationId: conversation.id, replyText, delivered };
    }

    // Enforce daily AI message quota for Free plan before invoking Gemini/multimodal
    if (this.deps.billing) {
      const quota = await this.deps.billing.checkQuota(user.id, 'messages');
      if (!quota.allowed) {
        const replyText = [
          `⚡ You've used all **${quota.limit} free AI messages** for today.`,
          `Download the **MemoKernel** app below and upgrade to **Pro** — your subscription syncs instantly across Mobile, Web & Telegram!`,
        ].join('\n\n');
        const delivered =
          msg.platform === 'telegram'
            ? await this.deps.telegram.sendUpgradePrompt(msg.externalId, replyText)
            : await this.sendPlatformMessage(msg.platform, msg.externalId, replyText);
        return { userId: user.id, conversationId: conversation.id, replyText, delivered };
      }
    }

    // Process multimodal attachments (voice notes, photos, PDFs) & archive originals to R2 Vault
    let enrichedText = rawText;
    if (msg.attachments && msg.attachments.length > 0) {
      const processed = await multimodal.processMany(msg.attachments);
      if (this.deps.vault) {
        for (let i = 0; i < msg.attachments.length; i++) {
          const att = msg.attachments[i];
          const proc = processed[i];
          await this.deps.vault
            .uploadBase64({
              userId: user.id,
              filename: att.filename || `${msg.platform}-media-${i + 1}`,
              mimeType: att.mimeType,
              dataBase64: att.dataBase64,
              extractedSummary: proc?.extractedText ?? '',
            })
            .catch(() => undefined);
        }
      }
      enrichedText = mergeMessageWithAttachments(rawText, processed);
    }

    if (!enrichedText) {
      const replyText = 'Sorry, your message was empty. Please send text, a voice note, an image, or a PDF.';
      const delivered = await this.sendPlatformMessage(msg.platform, msg.externalId, replyText);
      return { userId: user.id, conversationId: conversation.id, replyText, delivered };
    }

    const startedAt = Date.now();
    const recentHistory = await store.getMessages(conversation.id, user.id, 12);
    const retrievalRes = await retrieval.retrieveWithContext(user.id, enrichedText, { topK: 6 });
    const activeReminders = await store.listReminders(user.id, false);
    const storedFiles = await store.listStoredFiles(user.id);

    await store.addMessage({
      conversationId: conversation.id,
      userId: user.id,
      role: 'user',
      content: enrichedText,
    });

    const userTz = resolveTimezone(user.timezone);
    const llmMessages = buildChatMessages({
      user,
      retrievedMemories: retrievalRes.memories,
      retrievedEntities: retrievalRes.entities,
      activeReminders,
      storedFiles,
      recentHistory,
      rollingSummary: conversation.rollingSummary,
      currentUserMessage: enrichedText,
      timezone: userTz,
    });

    const result = await router.generate({
      provider: 'gemini',
      messages: llmMessages,
    });
    const latencyMs = Date.now() - startedAt;

    await store.addMessage({
      conversationId: conversation.id,
      userId: user.id,
      role: 'assistant',
      content: result.text,
      provider: result.providerUsed,
      latencyMs,
      retrievedMemoryIds: retrievalRes.memories.map((r) => r.memory.id),
    });

    const extractionJob = {
      userId: user.id,
      conversationId: conversation.id,
      userMessage: enrichedText,
      assistantMessage: result.text,
      provider: 'gemini' as const,
      channel: msg.platform,
      channelTarget: msg.externalId,
      timezone: userTz,
    };

    if (process.env.VERCEL) {
      await worker.processImmediately(extractionJob);
    } else {
      worker.enqueue(extractionJob);
    }

    const requestedFileIds = extractVaultFileIds(result.text);
    const cleanReplyText = stripVaultFileTags(result.text);
    const delivered = cleanReplyText
      ? await this.sendPlatformMessage(msg.platform, msg.externalId, cleanReplyText)
      : true;

    // Deliver any requested Vault photos / PDFs / voice notes directly in Telegram
    if (requestedFileIds.length > 0 && this.deps.vault) {
      for (const fileId of requestedFileIds.slice(0, 3)) {
        const file = storedFiles.find((f) => f.id === fileId);
        if (!file) continue;
        const downloadUrl = await this.deps.vault.getDownloadUrl(file);
        if (!downloadUrl.startsWith('http')) continue;
        if (msg.platform === 'telegram') {
          if (file.kind === 'image') {
            await this.deps.telegram.sendPhoto(msg.externalId, downloadUrl, file.filename);
          } else if (file.kind === 'audio') {
            await this.deps.telegram.sendAudio(msg.externalId, downloadUrl, file.filename);
          } else {
            await this.deps.telegram.sendDocument(msg.externalId, downloadUrl, file.filename);
          }
        } else {
          await this.sendPlatformMessage(
            msg.platform,
            msg.externalId,
            `📎 ${file.filename}\n${downloadUrl}`
          );
        }
      }
    }

    return {
      userId: user.id,
      conversationId: conversation.id,
      replyText: cleanReplyText || result.text,
      delivered,
    };
  }
}
