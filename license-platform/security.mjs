import { randomBytes, createHash, createHmac, scryptSync, timingSafeEqual, sign, verify } from 'node:crypto';

export const PRODUCT = 'Douyin-Assistant';
export const randomToken = (size = 32) => randomBytes(size).toString('base64url');
export const sha256 = (value) => createHash('sha256').update(value).digest('hex');
export const cardHash = (value, secret) => createHmac('sha256', secret).update(value).digest('hex');
export const normalizeCard = (value) => typeof value === 'string' ? value.trim().toUpperCase() : '';
export const validDevice = (value) => typeof value === 'string' && /^[a-f0-9]{64}$/.test(value);
export const validNonce = (value) => typeof value === 'string' && /^[a-f0-9]{32,64}$/.test(value);
export function hashPassword(password, salt = randomBytes(16).toString('hex')) {
  return `scrypt:${salt}:${scryptSync(password, salt, 64).toString('hex')}`;
}
export function checkPassword(password, encoded) {
  const [algorithm, salt, expected] = String(encoded).split(':');
  if (algorithm !== 'scrypt' || !salt || !/^[a-f0-9]{128}$/.test(expected ?? '') || typeof password !== 'string' || password.length > 256) return false;
  return timingSafeEqual(Buffer.from(expected, 'hex'), scryptSync(password, salt, 64));
}
export function signReceipt(payload, privateKey) {
  const message = `DK1.${Buffer.from(JSON.stringify(payload)).toString('base64url')}`;
  return `${message}.${sign('RSA-SHA256', Buffer.from(message), privateKey).toString('base64url')}`;
}
export function verifyReceipt(receipt, publicKey) {
  if (typeof receipt !== 'string' || receipt.length > 16384) throw new Error('Invalid receipt');
  const parts = receipt.split('.');
  if (parts.length !== 3 || parts[0] !== 'DK1' || !parts.slice(1).every((part) => /^[A-Za-z0-9_-]+$/.test(part))) throw new Error('Invalid receipt');
  if (!verify('RSA-SHA256', Buffer.from(parts.slice(0, 2).join('.')), publicKey, Buffer.from(parts[2], 'base64url'))) throw new Error('Invalid signature');
  return JSON.parse(Buffer.from(parts[1], 'base64url').toString('utf8'));
}

export class RateLimiter {
  constructor({ limit = 20, windowMs = 60000, maxKeys = 10000, now = Date.now } = {}) {
    Object.assign(this, { limit, windowMs, maxKeys, now });
    this.entries = new Map();
  }
  allow(key) {
    const now = this.now();
    let entry = this.entries.get(key);
    if (!entry || now >= entry.reset) {
      if (this.entries.size >= this.maxKeys) {
        for (const [id, item] of this.entries) if (item.reset <= now) this.entries.delete(id);
        if (this.entries.size >= this.maxKeys) return false;
      }
      entry = { count: 0, reset: now + this.windowMs };
      this.entries.set(key, entry);
    }
    return ++entry.count <= this.limit;
  }
}
