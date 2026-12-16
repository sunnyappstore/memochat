import bcrypt from 'bcryptjs';
import { Router } from 'express';
import { z } from 'zod';
import { IMemoryStore } from '../db/store.js';
import { SemanticMemoryCache } from '../cache/memoryCache.js';
import { isAdminEmail } from '../config.js';
import { requireAuth, signAccessToken } from '../middleware/auth.js';
import { isValidTimezone } from '../reminders/timezone.js';

const RegisterSchema = z.object({
  email: z.string().email().max(120),
  password: z.string().min(8).max(128),
  name: z.string().max(80).optional(),
  bio: z.string().max(240).optional().default(''),
  timezone: z.string().max(64).optional(),
});

const UpdateProfileSchema = z.object({
  name: z.string().trim().min(2).max(80).optional(),
  bio: z.string().trim().max(240).optional(),
});

function generateDefaultDisplayName(email: string): string {
  const localPart = email.split('@')[0] ?? '';
  const cleaned = localPart
    .replace(/[._-]+/g, ' ')
    .replace(/[^a-zA-Z\s]/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
  if (cleaned.length >= 2) {
    return cleaned
      .split(' ')
      .slice(0, 3)
      .map((part) => part.charAt(0).toUpperCase() + part.slice(1).toLowerCase())
      .join(' ')
      .slice(0, 40);
  }
  const suffix = Math.floor(1000 + Math.random() * 9000);
  return `MemoUser ${suffix}`;
}

const LoginSchema = z.object({
  email: z.string().email(),
  password: z.string().min(1),
  timezone: z.string().max(64).optional(),
});

const UpdateTimezoneSchema = z.object({
  timezone: z.string().min(2).max(64),
});

export function createAuthRouter(deps: {
  store: IMemoryStore;
  cache: SemanticMemoryCache;
}) {
  const api = Router();
  const { store, cache } = deps;

  api.post('/auth/register', async (req, res) => {
    const parsed = RegisterSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({ error: 'Invalid registration payload', details: parsed.error.flatten() });
    }

    const { email, password, name, bio, timezone } = parsed.data;
    const resolvedName =
      name && name.trim().length >= 2 ? name.trim() : generateDefaultDisplayName(email);
    const existing = await store.getUserByEmail(email);
    if (existing) {
      return res.status(409).json({ error: 'An account with this email already exists', code: 'EMAIL_EXISTS' });
    }

    const passwordHash = await bcrypt.hash(password, 10);
    const user = await store.createUser({
      email,
      passwordHash,
      name: resolvedName,
      role: isAdminEmail(email) ? 'admin' : 'user',
      bio,
      avatarColor: '#15803d',
      timezone: isValidTimezone(timezone) ? timezone.trim() : 'UTC',
    });

    const token = signAccessToken(user);
    return res.status(201).json({ token, user });
  });

  api.post('/auth/login', async (req, res) => {
    const parsed = LoginSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({ error: 'Invalid login payload', details: parsed.error.flatten() });
    }

    const { email, password, timezone } = parsed.data;
    const userRecord = await store.getUserByEmail(email);
    if (!userRecord || !userRecord.passwordHash) {
      return res.status(401).json({ error: 'Invalid email or password', code: 'INVALID_CREDENTIALS' });
    }

    const valid = await bcrypt.compare(password, userRecord.passwordHash);
    if (!valid) {
      return res.status(401).json({ error: 'Invalid email or password', code: 'INVALID_CREDENTIALS' });
    }
    if (userRecord.isSuspended) {
      return res.status(403).json({
        error: 'This account has been suspended. Please contact support.',
        code: 'ACCOUNT_SUSPENDED',
      });
    }

    if (isValidTimezone(timezone) && timezone.trim() !== userRecord.timezone) {
      await store.updateUserTimezone(userRecord.id, timezone.trim());
      userRecord.timezone = timezone.trim();
    }

    const { passwordHash: _ph, ...rawUser } = userRecord;
    const user = isAdminEmail(rawUser.email) ? { ...rawUser, role: 'admin' as const } : rawUser;
    const token = signAccessToken(user);
    return res.json({ token, user });
  });

  api.get('/auth/me', requireAuth, async (req, res) => {
    const user = await store.getUser(req.authUser!.sub);
    if (!user) {
      return res.status(404).json({ error: 'User not found' });
    }
    return res.json({ user });
  });

  api.patch('/auth/me', requireAuth, async (req, res) => {
    const parsed = UpdateProfileSchema.safeParse(req.body);
    if (!parsed.success || (parsed.data.name === undefined && parsed.data.bio === undefined)) {
      return res.status(400).json({
        error: 'Provide a valid name (2-80 chars) or bio (max 240 chars)',
        details: parsed.success ? undefined : parsed.error.flatten(),
      });
    }
    const updated = await store.updateUserProfile(req.authUser!.sub, parsed.data);
    if (!updated) {
      return res.status(404).json({ error: 'User not found' });
    }
    return res.json({ user: updated });
  });

  api.patch('/auth/me/timezone', requireAuth, async (req, res) => {
    const parsed = UpdateTimezoneSchema.safeParse(req.body);
    if (!parsed.success || !isValidTimezone(parsed.data.timezone)) {
      return res.status(400).json({ error: 'Invalid IANA timezone (e.g. Asia/Dhaka, America/New_York)' });
    }
    const tz = parsed.data.timezone.trim();
    await store.updateUserTimezone(req.authUser!.sub, tz);
    return res.json({ timezone: tz });
  });

  /**
   * GDPR / CCPA "Right to be Forgotten"
   * Permanently purges user profile, conversations, messages, vector memories, entities, audit logs, and Redis cache.
   */
  api.delete('/auth/me', requireAuth, async (req, res) => {
    const userId = req.authUser!.sub;
    const purged = await store.purgeUserData(userId);
    await cache.invalidateUser(userId);
    if (!purged) {
      return res.status(404).json({ error: 'User not found' });
    }
    return res.json({
      purged: true,
      userId,
      compliance: 'GDPR_ARTICLE_17_ERASURE_COMPLETE',
      timestamp: new Date().toISOString(),
    });
  });

  return api;
}
