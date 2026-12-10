import { generateKeyPairSync, createPublicKey } from 'node:crypto';
import { mkdirSync, writeFileSync, readFileSync, existsSync } from 'node:fs';
import { dirname, resolve, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { parseArgs } from 'node:util';
import { Store } from '../store.mjs';
import { hashPassword, randomToken } from '../security.mjs';

const { values } = parseArgs({ options: {
  'data-dir': { type: 'string', default: resolve(dirname(fileURLToPath(import.meta.url)), '../.license-data') },
  url: { type: 'string', default: 'http://127.0.0.1:3210' }, host: { type: 'string', default: '127.0.0.1' },
  port: { type: 'string', default: '3210' }, username: { type: 'string', default: 'admin' },
  header: { type: 'string' }, 'password-file': { type: 'string' },
} });
const dataDir = resolve(values['data-dir']);
const url = new URL(values.url);
if (!['http:', 'https:'].includes(url.protocol) || url.username || url.password || url.pathname !== '/' || url.search || url.hash) throw new Error('URL must be an HTTP(S) origin');
if (!Number.isInteger(Number(values.port)) || Number(values.port) < 1024 || Number(values.port) > 65535) throw new Error('Invalid port');
mkdirSync(dataDir, { recursive: true, mode: 0o700 });
const secretPath = join(dataDir, 'hash-secret');
if (!existsSync(secretPath)) writeFileSync(secretPath, randomToken(48), { mode: 0o600, flag: 'wx' });
const keyPath = join(dataDir, 'signing-private.pem');
if (!existsSync(keyPath)) {
  const { privateKey } = generateKeyPairSync('rsa', { modulusLength: 2048, privateKeyEncoding: { type: 'pkcs8', format: 'pem' }, publicKeyEncoding: { type: 'pkcs1', format: 'pem' } });
  writeFileSync(keyPath, privateKey, { mode: 0o600, flag: 'wx' });
}
const key = createPublicKey(readFileSync(keyPath));
writeFileSync(join(dataDir, 'signing-public.pem'), key.export({ type: 'pkcs1', format: 'pem' }), { mode: 0o644 });
const store = new Store(join(dataDir, 'license.sqlite'), { secret: readFileSync(secretPath, 'utf8').trim() });
if (!store.db.prepare('SELECT username FROM admins LIMIT 1').get()) {
  const password = values['password-file'] ? readFileSync(resolve(values['password-file']), 'utf8').trim() : randomToken(24);
  if (password.length < 12) throw new Error('Administrator password needs at least 12 characters');
  store.db.prepare('INSERT INTO admins(username,password_hash,created_at) VALUES(?,?,?)').run(values.username, hashPassword(password), store.now());
  writeFileSync(join(dataDir, 'initial-admin.txt'), `地址：${url.origin}\n用户名：${values.username}\n密码：${password}\n首次登录后，请在系统设置中修改密码。\n`, { mode: 0o600, flag: 'wx' });
}
store.close();
writeFileSync(join(dataDir, 'config.json'), JSON.stringify({ dataDir, publicUrl: url.origin, host: values.host, port: Number(values.port), trustProxy: true }, null, 2) + '\n', { mode: 0o600 });
if (values.header) {
  const headerPath = resolve(values.header);
  mkdirSync(dirname(headerPath), { recursive: true });
  const base64 = key.export({ type: 'pkcs1', format: 'der' }).toString('base64');
  writeFileSync(headerPath, `// Public configuration only. Private keys stay on the license server.\n#ifndef DKLicenseConfig_h\n#define DKLicenseConfig_h\n#define DK_LICENSE_SERVER_URL @"${url.origin}"\n#define DK_LICENSE_PUBLIC_KEY @"${base64}"\n#endif\n`);
}
console.log(`Setup complete. Credentials: ${join(dataDir, 'initial-admin.txt')}`);
