import { generateKeyPairSync } from 'node:crypto';
import { mkdirSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { signReceipt } from '../../license-platform/security.mjs';
const out = process.argv[2];
mkdirSync(out, { recursive: true });
const { privateKey, publicKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
const base = { v: 1, product: 'Douyin-Assistant', status: 'active', device: 'a'.repeat(64), nonce: 'b'.repeat(64), issued_at: 1800000000, valid_until: 1800000900,
  expires_at: 1800086400, license_id: 'fixture', activation_id: 'fixture-device', plan: '月卡', message: '授权有效' };
writeFileSync(join(out, 'public-key.txt'), publicKey.export({ type: 'pkcs1', format: 'der' }).toString('base64'));
for (const [name, changes] of Object.entries({ valid: {}, wrong_product: { product: 'Other' }, too_long: { valid_until: 1800000901 }, invalid_schema: { issued_at: true }, expired: { status: 'expired', valid_until: 1800000000 } }))
  writeFileSync(join(out, `${name}.txt`), signReceipt({ ...base, ...changes }, privateKey));
