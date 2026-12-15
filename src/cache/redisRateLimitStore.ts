import type { ClientRateLimitInfo, Options, Store } from 'express-rate-limit';
import { Redis } from 'ioredis';

/**
 * Lightweight Redis-backed store for express-rate-limit using ioredis.
 * Enables consistent rate limiting across multiple API instances at 60k+ user scale.
 */
export class RedisRateLimitStore implements Store {
  private redis: Redis;
  private windowMs = 60_000;
  readonly prefix: string;

  constructor(redisUrl: string, prefix = 'memokernel:rl:') {
    this.prefix = prefix;
    this.redis = new Redis(redisUrl, {
      maxRetriesPerRequest: 2,
      enableReadyCheck: true,
      lazyConnect: true,
    });
    this.redis.on('error', (err: Error) => {
      console.warn('[RedisRateLimitStore] Redis error:', err.message);
    });
  }

  init(options: Options): void {
    this.windowMs = options.windowMs;
  }

  async increment(key: string): Promise<ClientRateLimitInfo> {
    const redisKey = `${this.prefix}${key}`;
    try {
      const totalHits = await this.redis.incr(redisKey);
      if (totalHits === 1) {
        await this.redis.pexpire(redisKey, this.windowMs);
      }
      const pttl = await this.redis.pttl(redisKey);
      const resetTime = new Date(Date.now() + (pttl > 0 ? pttl : this.windowMs));
      return { totalHits, resetTime };
    } catch {
      // Fail-open on transient Redis error so legitimate traffic is not blocked
      return { totalHits: 1, resetTime: new Date(Date.now() + this.windowMs) };
    }
  }

  async decrement(key: string): Promise<void> {
    try {
      await this.redis.decr(`${this.prefix}${key}`);
    } catch {
      // non-fatal
    }
  }

  async resetKey(key: string): Promise<void> {
    try {
      await this.redis.del(`${this.prefix}${key}`);
    } catch {
      // non-fatal
    }
  }

  async close(): Promise<void> {
    await this.redis.quit().catch(() => undefined);
  }
}
