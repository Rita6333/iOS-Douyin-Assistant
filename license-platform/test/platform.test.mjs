import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { generateKeyPairSync, randomUUID } from 'node:crypto';
import { mkdtempSync, rmSync, readFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { Store } from '../store.mjs';
import { createApplication } from '../server.mjs';
import { cardHash, hashPassword, checkPassword, randomToken, verifyReceipt, RateLimiter } from '../security.mjs';

const { privateKey, publicKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
const device = 'a'.repeat(64), otherDevice = 'b'.repeat(64), nonce = 'c'.repeat(64);
let now = 1800000000;
const store = new Store(':memory:', { secret: randomToken(), now: () => now });
let server, base;
const origin = 'https://license.example.test';
before(async () => {
  store.db.prepare('INSERT INTO admins VALUES(?,?,?)').run('admin', hashPassword('test-password-12345'), now);
  server = createApplication({ store, privateKey, publicUrl: origin, secureCookies: false, now: () => now });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  base = `http://127.0.0.1:${server.address().port}`;
});
after(async () => { await new Promise((resolve) => server.close(resolve)); store.close(); });
async function request(path, data, headers = {}) {
  const response = await fetch(base + path, { method: data === undefined ? 'GET' : 'POST', headers: { 'Content-Type': 'application/json', Origin: origin, ...headers }, ...(data === undefined ? {} : { body: JSON.stringify(data) }) });
  return { status: response.status, body: await response.json(), cookie: response.headers.get('set-cookie') };
}
let auth;
test('admin API requires login and origin, and never has a default password', async () => {
  assert.equal((await request('/api/admin/cards')).status, 401);
  assert.equal((await request('/api/admin/login', { username: 'admin', password: 'admin' })).status, 401);
  assert.equal((await request('/api/admin/login', { username: 'admin', password: 'test-password-12345' }, { Origin: 'https://evil.test' })).status, 403);
  const login = await request('/api/admin/login', { username: 'admin', password: 'test-password-12345' });
  assert.equal(login.status, 200); assert.match(login.cookie, /HttpOnly; SameSite=Strict/);
  auth = { Cookie: login.cookie.split(';')[0], 'X-CSRF-Token': login.body.csrf };
  assert.equal((await request('/api/admin/cards', { count: 1, plan: '月卡', days: 30, maxDevices: 1 }, { Cookie: auth.Cookie })).status, 403);
});
let code, cardId, activationToken;
test('batch generation validates inputs and stores no plaintext codes', async () => {
  assert.equal((await request('/api/admin/cards', { count: 0, plan: '月卡', days: 30, maxDevices: 1 }, auth)).status, 400);
  assert.equal((await request('/api/admin/cards', { count: 101, plan: '月卡', days: 30, maxDevices: 1 }, auth)).status, 400);
  const result = await request('/api/admin/cards', { count: 2, plan: '月卡', days: 30, maxDevices: 1, notes: '<script>alert(1)</script>' }, auth);
  assert.equal(result.status, 201); assert.equal(result.body.items.length, 2);
  code = result.body.items[0].code; cardId = result.body.items[0].id;
  assert.match(code, /^RITA-(?:[A-F0-9]{8}-){3}[A-F0-9]{8}$/);
  assert.equal(result.body.items[0].status, 'unused');
  const list = await request('/api/admin/cards', undefined, auth);
  assert.equal(JSON.stringify(list.body).includes(code), false);
  assert.equal(JSON.stringify(list.body).includes('"hash"'), false);
  assert.equal(JSON.stringify(store.db.prepare('SELECT * FROM cards').all()).includes(code), false);
});
test('activation returns a device-bound nonce-bound signed receipt', async () => {
  const response = await request('/api/v1/activate', { card: code.toLowerCase(), device, nonce, label: 'iPhone' });
  assert.equal(response.body.ok, true); activationToken = response.body.activation_token;
  const receipt = verifyReceipt(response.body.receipt, publicKey);
  assert.equal(receipt.device, device); assert.equal(receipt.nonce, nonce);
  assert.equal(receipt.product, 'Douyin-Assistant'); assert.equal(receipt.status, 'active');
  assert.equal(receipt.expires_at, now + 30 * 86400); assert.equal(receipt.valid_until, now + 900);
  const parts = response.body.receipt.split('.'); parts[1] = Buffer.from('{}').toString('base64url');
  assert.throws(() => verifyReceipt(parts.join('.'), publicKey), /signature/);
});
test('legacy DYK cards remain compatible', async () => {
  const legacyCode = 'DYK-11223344-55667788-99AABBCC-DDEEFF00';
  const legacyId = randomUUID();
  store.db.prepare('INSERT INTO cards(id,hash,prefix,last4,plan,duration,max_devices,notes,created_at) VALUES(?,?,?,?,?,?,?,?,?)')
    .run(legacyId, cardHash(legacyCode, store.secret), 'DYK', legacyCode.slice(-4), '旧版月卡', 86400, 1, '', now);
  const result = await request('/api/v1/activate', { card: legacyCode.toLowerCase(), device: 'd'.repeat(64), nonce: 'e'.repeat(64) });
  assert.equal(result.body.ok, true);
});
test('another device cannot use a full card or another device token', async () => {
  const result = await request('/api/v1/activate', { card: code, device: otherDevice, nonce });
  assert.equal(verifyReceipt(result.body.receipt, publicKey).status, 'device_limit');
  const bad = await request('/api/v1/verify', { device: otherDevice, nonce }, { Authorization: `Bearer ${activationToken}` });
  assert.equal(verifyReceipt(bad.body.receipt, publicKey).status, 'invalid');
});
test('repeat activation rotates credentials without consuming another slot or extending expiry', async () => {
  const expiry = store.db.prepare('SELECT expires_at FROM cards WHERE id=?').get(cardId).expires_at;
  now += 120;
  const result = await request('/api/v1/activate', { card: code, device, nonce });
  assert.equal(result.body.ok, true);
  const stale = await request('/api/v1/verify', { device, nonce }, { Authorization: `Bearer ${activationToken}` });
  assert.equal(stale.body.ok, false);
  activationToken = result.body.activation_token;
  assert.equal(verifyReceipt(result.body.receipt, publicKey).expires_at, expiry);
  assert.equal(store.listActivations(cardId).length, 1);
});
test('disable, enable, expiry and renewal affect verification', async () => {
  await request(`/api/admin/cards/${cardId}/disable`, {}, auth);
  let result = await request('/api/v1/verify', { device, nonce }, { Authorization: `Bearer ${activationToken}` });
  assert.equal(verifyReceipt(result.body.receipt, publicKey).status, 'disabled');
  await request(`/api/admin/cards/${cardId}/enable`, {}, auth);
  now += 31 * 86400;
  result = await request('/api/v1/verify', { device, nonce }, { Authorization: `Bearer ${activationToken}` });
  assert.equal(verifyReceipt(result.body.receipt, publicKey).status, 'expired');
  auth = null;
  const login = await request('/api/admin/login', { username: 'admin', password: 'test-password-12345' });
  auth = { Cookie: login.cookie.split(';')[0], 'X-CSRF-Token': login.body.csrf };
  assert.equal((await request(`/api/admin/cards/${cardId}/extend`, { days: 7 }, auth)).status, 200);
  result = await request('/api/v1/verify', { device, nonce }, { Authorization: `Bearer ${activationToken}` });
  assert.equal(verifyReceipt(result.body.receipt, publicKey).expires_at, now + 7 * 86400);
});
test('unbinding frees slots and permanently invalidates old activation credentials', async () => {
  await request(`/api/admin/cards/${cardId}/reset_devices`, {}, auth);
  const old = await request('/api/v1/verify', { device, nonce }, { Authorization: `Bearer ${activationToken}` });
  assert.equal(verifyReceipt(old.body.receipt, publicKey).status, 'revoked');
  const result = await request('/api/v1/activate', { card: code, device: otherDevice, nonce });
  assert.equal(result.body.ok, true);
});
test('permanent cards, shared expiry, lease cap and literal search work', () => {
  const cards = store.createCards({ count: 1, plan: '100%_safe', duration: 0, maxDevices: 2, notes: '' });
  assert.equal(store.listCards({ q: '100%' }).total, 1);
  assert.equal(store.listCards({ q: "' OR 1=1 --" }).total, 0);
  const a = store.activate(cards[0].code, device, 'device'); now += 60;
  const b = store.activate(cards[0].code, otherDevice, 'other');
  assert.equal(a.card.expires_at, null); assert.equal(b.card.expires_at, null);
  assert.throws(() => store.changeCard(cards[0].id, 'extend', 1), /永久卡/);
  const timed = store.createCards({ count: 1, plan: '1 second', duration: 1, maxDevices: 1 });
  const result = store.activate(timed[0].code, device, 'phone'); now += 1;
  assert.equal(store.verify(result.token, device).status, 'expired');
});
test('invalid input, large requests, password rotation and rate limiting', async () => {
  assert.equal((await request('/api/v1/activate', { card: code, device: 'bad', nonce })).status, 400);
  assert.equal((await request('/api/v1/activate', { card: 'bad', device, nonce })).status, 400);
  assert.equal((await request('/api/admin/cards', { notes: 'x'.repeat(9000) }, auth)).status, 413);
  const limiter = new RateLimiter({ limit: 2, now: () => now * 1000 });
  assert.equal(limiter.allow('ip'), true); assert.equal(limiter.allow('ip'), true); assert.equal(limiter.allow('ip'), false);
  now += 61; assert.equal(limiter.allow('ip'), true);
  assert.equal(checkPassword('test-password-12345', hashPassword('test-password-12345')), true);
  assert.equal(checkPassword('wrong', hashPassword('right')), false);
  assert.equal((await request('/api/admin/password', { currentPassword: 'test-password-12345', newPassword: 'new-password-54321' }, auth)).status, 200);
  assert.equal((await request('/api/admin/session', undefined, auth)).status, 401);
});
test('SQLite survives restart and transaction rollback is atomic', () => {
  const dir = mkdtempSync(join(tmpdir(), 'dykiller-license-test-')), path = join(dir, 'license.sqlite');
  try {
    let db = new Store(path, { secret: 'persistent-secret' });
    const [card] = db.createCards({ count: 1, plan: '月卡', duration: 30 * 86400, maxDevices: 1 });
    db.activate(card.code, device, 'iPhone');
    assert.throws(() => db.tx(() => { db.db.prepare('DELETE FROM logs').run(); throw new Error('rollback'); }));
    assert.ok(db.logs().total > 0); db.close();
    db = new Store(path, { secret: 'persistent-secret' }); assert.equal(db.listCards().total, 1); assert.equal(db.listActivations().length, 1); db.close();
    assert.equal(readFileSync(path).includes(Buffer.from(card.code)), false);
  } finally { rmSync(dir, { recursive: true, force: true }); }
});
test('deleting a card removes it from management and blocks activation', async () => {
  const login = await request('/api/admin/login', { username: 'admin', password: 'new-password-54321' });
  assert.equal(login.status, 200);
  auth = { Cookie: login.cookie.split(';')[0], 'X-CSRF-Token': login.body.csrf };
  const result = await request('/api/admin/cards', { count: 1, plan: '待删除', days: 30, maxDevices: 1 }, auth);
  assert.equal(result.status, 201);
  const item = result.body.items[0];
  const active = await request('/api/v1/activate', { card: item.code, device, nonce });
  assert.equal(active.body.ok, true);
  assert.equal(store.listActivations(item.id).length, 1);
  assert.equal((await request(`/api/admin/cards/${item.id}/delete`, {}, { Cookie: auth.Cookie })).status, 403);
  assert.equal(store.listActivations(item.id).length, 1);
  assert.equal((await request(`/api/admin/cards/${item.id}/delete`, {}, auth)).status, 200);
  const list = await request('/api/admin/cards', undefined, auth);
  assert.equal(list.body.items.some((card) => card.id === item.id), false);
  const activation = await request('/api/v1/activate', { card: item.code, device, nonce });
  assert.equal(activation.body.ok, false);
  assert.equal(verifyReceipt(activation.body.receipt, publicKey).status, 'invalid');
  assert.equal(store.listActivations(item.id).length, 0);
  const verification = await request('/api/v1/verify', { device, nonce }, { Authorization: `Bearer ${active.body.activation_token}` });
  assert.equal(verifyReceipt(verification.body.receipt, publicKey).status, 'invalid');
  assert.equal((await request(`/api/admin/cards/${item.id}/delete`, {}, auth)).status, 404);
  const deletionLogs = store.logs({ kind: 'admin' }).items.filter((entry) => entry.action === 'delete_card' && entry.card_id === item.id);
  assert.equal(deletionLogs.length, 1);
  assert.match(deletionLogs[0].detail, /^RITA-/);
  assert.equal(JSON.stringify(deletionLogs).includes(item.code), false);
});
