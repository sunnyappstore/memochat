import crypto from 'node:crypto';
import { Router, Request } from 'express';
import { z } from 'zod';
import { SemanticMemoryCache } from '../cache/memoryCache.js';
import {
  TelegramClient,
  UnifiedChannelOrchestrator,
  WhatsAppClient,
} from '../channels/messaging.js';
import { config } from '../config.js';
import { IMemoryStore } from '../db/store.js';
import { requireAuth, requireTenantAccess } from '../middleware/auth.js';
import { verifyWhatsAppSignature } from '../security/crypto.js';
import { MediaAttachment } from '../types/index.js';

const LinkChannelSchema = z.object({
  platform: z.enum(['telegram', 'whatsapp']),
  externalId: z.string().min(2).max(120),
  displayName: z.string().max(120).optional(),
});

export function createWebhooksRouter(deps: {
  store: IMemoryStore;
  orchestrator: UnifiedChannelOrchestrator;
  telegram: TelegramClient;
  whatsapp: WhatsAppClient;
  cache?: SemanticMemoryCache;
}) {
  const api = Router();
  const { store, orchestrator, telegram, whatsapp, cache } = deps;

  // Multi-platform channel linking (sync WhatsApp & Telegram to one MemoKernel user)
  api.get('/users/:userId/channels', requireAuth, requireTenantAccess, async (req, res) => {
    const channels = await store.listChannelLinks(req.params.userId);
    res.json({ channels });
  });

  api.delete(
    '/users/:userId/channels/:platform',
    requireAuth,
    requireTenantAccess,
    async (req, res) => {
      const platform = req.params.platform;
      if (platform !== 'telegram' && platform !== 'whatsapp') {
        return res.status(400).json({ error: 'Unsupported platform' });
      }
      const removed = await store.deleteChannelLinksByPlatform(req.params.userId, platform);
      await cache?.invalidateUser(req.params.userId);
      return res.json({ disconnected: true, removed });
    }
  );

  api.post('/users/:userId/channels/link', requireAuth, requireTenantAccess, async (req, res) => {
    const parsed = LinkChannelSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({ error: 'Invalid channel link payload', details: parsed.error.flatten() });
    }
    const targetUserId = req.params.userId;
    const { platform, externalId, displayName } = parsed.data;

    // Auto-merge any earlier synthetic channel-only account (e.g. user chatted on Telegram before linking on web)
    const safeId = externalId.replace(/[^a-zA-Z0-9_-]/g, '');
    const syntheticEmail = `${platform}_${safeId}@channels.memokernel.local`;
    const syntheticUser = await store.getUserByEmail(syntheticEmail);
    let mergedFromUserId: string | null = null;
    if (syntheticUser && syntheticUser.id !== targetUserId) {
      await store.mergeUserData(syntheticUser.id, targetUserId);
      mergedFromUserId = syntheticUser.id;
      await cache?.invalidateUser(targetUserId);
      await cache?.invalidateUser(syntheticUser.id);
    }

    const link = await store.upsertChannelLink({
      userId: targetUserId,
      platform,
      externalId,
      displayName,
    });
    return res.status(201).json({ channel: link, mergedFromUserId });
  });

  // 1-Click Telegram Deep Link Connect (t.me/<bot>?start=lk_<token>)
  api.post(
    '/users/:userId/channels/telegram/connect-link',
    requireAuth,
    requireTenantAccess,
    async (req, res) => {
      if (!telegram.isConfigured()) {
        return res.status(503).json({
          error: 'Telegram Bot is not configured on this server.',
          code: 'TELEGRAM_NOT_CONFIGURED',
        });
      }
      const botUsername = await telegram.getBotUsername();
      if (!botUsername) {
        return res.status(503).json({
          error: 'Unable to resolve Telegram bot username. Please retry shortly.',
          code: 'TELEGRAM_UNAVAILABLE',
        });
      }
      const code = `lk_${crypto.randomBytes(12).toString('base64url')}`;
      await cache?.setEphemeralValue(`tg-link:${code}`, req.params.userId, 600);
      return res.json({
        deepLink: `https://t.me/${botUsername}?start=${code}`,
        botUsername,
        expiresInSeconds: 600,
      });
    }
  );

  // Telegram Bot Webhook
  api.post('/webhooks/telegram', async (req, res) => {
    if (config.TELEGRAM_WEBHOOK_SECRET) {
      const headerSecret = req.headers['x-telegram-bot-api-secret-token'];
      if (headerSecret !== config.TELEGRAM_WEBHOOK_SECRET) {
        return res.status(401).json({ error: 'Invalid Telegram webhook secret' });
      }
    }

    const update = req.body as {
      callback_query?: {
        id?: string;
        data?: string;
        message?: { chat?: { id?: number | string } };
        from?: { id?: number | string };
      };
      message?: {
        chat?: { id?: number | string };
        from?: { first_name?: string; last_name?: string; username?: string };
        text?: string;
        caption?: string;
        voice?: { file_id?: string; mime_type?: string };
        audio?: { file_id?: string; mime_type?: string; file_name?: string };
        photo?: Array<{ file_id?: string }>;
        document?: { file_id?: string; mime_type?: string; file_name?: string };
      };
    };

    // Handle Telegram inline keyboard button tap (✅ Done / ⏰ Snooze 1h / 📅 Tomorrow / ❌ Cancel)
    if (update?.callback_query?.data) {
      const chatId = String(
        update.callback_query.message?.chat?.id ?? update.callback_query.from?.id ?? ''
      );
      if (chatId) {
        const result = await orchestrator.handleInteractiveAction({
          platform: 'telegram',
          externalId: chatId,
          actionPayload: update.callback_query.data,
          callbackQueryId: update.callback_query.id,
        });
        return res.status(200).json(result);
      }
      return res.status(200).json({ ok: true, ignored: true });
    }

    const msg = update?.message;
    if (!msg?.chat?.id) {
      return res.status(200).json({ ok: true, ignored: true });
    }

    const chatId = String(msg.chat.id);
    const displayName = [msg.from?.first_name, msg.from?.last_name].filter(Boolean).join(' ') || msg.from?.username;
    const text = msg.text ?? msg.caption ?? '';
    const attachments: MediaAttachment[] = [];

    try {
      if (msg.voice?.file_id) {
        const att = await telegram.downloadFile(msg.voice.file_id, msg.voice.mime_type ?? 'audio/ogg', 'voice.ogg');
        if (att) attachments.push(att);
      }
      if (msg.audio?.file_id) {
        const att = await telegram.downloadFile(msg.audio.file_id, msg.audio.mime_type ?? 'audio/mpeg', msg.audio.file_name);
        if (att) attachments.push(att);
      }
      if (msg.photo && msg.photo.length > 0) {
        const largest = msg.photo[msg.photo.length - 1];
        if (largest?.file_id) {
          const att = await telegram.downloadFile(largest.file_id, 'image/jpeg', 'photo.jpg');
          if (att) attachments.push(att);
        }
      }
      if (msg.document?.file_id) {
        const att = await telegram.downloadFile(
          msg.document.file_id,
          msg.document.mime_type ?? 'application/pdf',
          msg.document.file_name
        );
        if (att) attachments.push(att);
      }

      const result = await orchestrator.handleIncomingMessage({
        platform: 'telegram',
        externalId: chatId,
        displayName,
        text,
        attachments,
      });

      return res.status(200).json({ ok: true, ...result });
    } catch (err) {
      console.error('[TelegramWebhook] Processing error:', err);
      return res.status(200).json({
        ok: false,
        error: err instanceof Error ? err.message : 'Telegram processing failed',
      });
    }
  });

  // WhatsApp Cloud API Webhook Verification (GET)
  api.get('/webhooks/whatsapp', (req, res) => {
    const mode = req.query['hub.mode'];
    const token = req.query['hub.verify_token'];
    const challenge = req.query['hub.challenge'];

    if (mode === 'subscribe' && token === config.WHATSAPP_VERIFY_TOKEN) {
      return res.status(200).send(String(challenge ?? ''));
    }
    return res.status(403).json({ error: 'WhatsApp webhook verification failed' });
  });

  // WhatsApp Cloud API Incoming Messages (POST)
  api.post('/webhooks/whatsapp', async (req, res) => {
    if (config.WHATSAPP_APP_SECRET) {
      const signature = req.headers['x-hub-signature-256'];
      const sigHeader = Array.isArray(signature) ? signature[0] : signature;
      const rawBody =
        (req as Request & { rawBody?: Buffer }).rawBody ?? JSON.stringify(req.body ?? {});
      if (!verifyWhatsAppSignature(rawBody, sigHeader, config.WHATSAPP_APP_SECRET)) {
        return res.status(401).json({
          error: 'Invalid WhatsApp webhook signature',
          code: 'INVALID_WHATSAPP_SIGNATURE',
        });
      }
    }

    const body = req.body as {
      entry?: Array<{
        changes?: Array<{
          value?: {
            contacts?: Array<{ wa_id?: string; profile?: { name?: string } }>;
            messages?: Array<{
              from?: string;
              type?: string;
              text?: { body?: string };
              interactive?: {
                type?: string;
                button_reply?: { id?: string; title?: string };
                list_reply?: { id?: string; title?: string };
              };
              audio?: { id?: string; mime_type?: string };
              image?: { id?: string; mime_type?: string; caption?: string };
              document?: { id?: string; mime_type?: string; filename?: string; caption?: string };
            }>;
          };
        }>;
      }>;
    };

    const results = [];
    for (const entry of body?.entry ?? []) {
      for (const change of entry.changes ?? []) {
        const value = change.value;
        const contacts = value?.contacts ?? [];
        for (const msg of value?.messages ?? []) {
          if (!msg.from) continue;

          // Handle WhatsApp interactive button reply (✅ Done / ⏰ Snooze 1h / 📅 Tomorrow)
          const buttonId = msg.interactive?.button_reply?.id ?? msg.interactive?.list_reply?.id;
          if (msg.type === 'interactive' && buttonId) {
            try {
              const actionRes = await orchestrator.handleInteractiveAction({
                platform: 'whatsapp',
                externalId: msg.from,
                actionPayload: buttonId,
              });
              results.push(actionRes);
            } catch (err) {
              console.error('[WhatsAppWebhook] Interactive button error:', err);
            }
            continue;
          }
          const contact = contacts.find((c) => c.wa_id === msg.from);
          const displayName = contact?.profile?.name;
          const text = msg.text?.body ?? msg.image?.caption ?? msg.document?.caption ?? '';
          const attachments: MediaAttachment[] = [];

          try {
            if (msg.audio?.id) {
              const att = await whatsapp.downloadMedia(msg.audio.id, msg.audio.mime_type ?? 'audio/ogg', 'voice.ogg');
              if (att) attachments.push(att);
            }
            if (msg.image?.id) {
              const att = await whatsapp.downloadMedia(msg.image.id, msg.image.mime_type ?? 'image/jpeg', 'image.jpg');
              if (att) attachments.push(att);
            }
            if (msg.document?.id) {
              const att = await whatsapp.downloadMedia(
                msg.document.id,
                msg.document.mime_type ?? 'application/pdf',
                msg.document.filename
              );
              if (att) attachments.push(att);
            }

            const reply = await orchestrator.handleIncomingMessage({
              platform: 'whatsapp',
              externalId: msg.from,
              displayName,
              text,
              attachments,
            });
            results.push(reply);
          } catch (err) {
            console.error('[WhatsAppWebhook] Processing error:', err);
          }
        }
      }
    }

    return res.status(200).json({ ok: true, processed: results.length, results });
  });

  return api;
}
