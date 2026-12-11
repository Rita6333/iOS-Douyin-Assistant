import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { generateKeyPairSync, sign } from 'node:crypto';
import { mkdtempSync, rmSync, readFileSync } from 'node:fs';
import { runInNewContext } from 'node:vm';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { Store } from '../store.mjs';
import { createApplication } from '../server.mjs';
import { hashPassword, randomToken, signReceipt, verifyReceipt } from '../security.mjs';
import { CONFIG_PRODUCT, normalizeConfigPublication, validateConfigContent, validateConfigPayload, signConfigManifest, verifyConfigManifest } from '../runtime-config.mjs';

const { privateKey, publicKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
let now = 1800000000;
const empty = () => ({ texts: {}, defaults: {}, rules: {} });
const content = () => ({ texts: { 'quick_menu.title': '作品工具' }, defaults: { 'quick_menu.dimmer': 0.60 }, rules: { 'filter.keywords': ['测试', '优惠'] } });
const publication = (expected = 0, overrides = {}) => ({ content: content(), min_version: '0.8.18', max_version: '', ttl_days: 7, expected_revision: expected, note: '可读性调整', ...overrides });
const payload = (overrides = {}) => ({ v: 1, product: CONFIG_PRODUCT, revision: 1, issued_at: now, expires_at: now + 86400,
  min_version: '0.8.18', max_version: '', content: content(), ...overrides });
const store = new Store(':memory:', { secret: randomToken(), now: () => now });
let server, base, auth;
const origin = 'https://runtime.example.test';
before(async () => {
  store.db.prepare('INSERT INTO admins VALUES(?,?,?)').run('config-admin', hashPassword('config-password-12345'), now);
  server = createApplication({ store, privateKey, publicUrl: origin, secureCookies: false, now: () => now });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  base = `http://127.0.0.1:${server.address().port}`;
});
after(async () => { await new Promise((resolve) => server.close(resolve)); store.close(); });
async function request(path, data, headers = {}) {
  const response = await fetch(base + path, { method: data === undefined ? 'GET' : 'POST', headers: { 'Content-Type': 'application/json', Origin: origin, ...headers },
    ...(data === undefined ? {} : { body: JSON.stringify(data) }) });
  return { status: response.status, body: await response.json(), cookie: response.headers.get('set-cookie') };
}

test('content schema rejects unknown fields, coercions, controls, long text and oversized UTF-8', () => {
  assert.deepEqual(validateConfigContent(empty()), empty());
  assert.deepEqual(validateConfigContent({ texts: {}, defaults: {}, rules: { 'filter.keywords': [] } }).rules, { 'filter.keywords': [] });
  const invalid = [null, [], {}, { ...empty(), extra: {} }, { ...empty(), texts: { unknown: 'x' } },
    { ...empty(), defaults: { enabled: 1 } }, { ...empty(), defaults: { 'quick_menu.dimmer': true } },
    { ...empty(), defaults: { 'quick_menu.dimmer': '0.6' } }, { ...empty(), defaults: { 'quick_menu.dimmer': NaN } },
    { ...empty(), defaults: { 'quick_menu.dimmer': Infinity } }, { ...empty(), defaults: { 'quick_menu.dimmer': 0.39 } },
    { ...empty(), texts: { 'quick_menu.title': '' } }, { ...empty(), texts: { 'quick_menu.title': ' x' } },
    { ...empty(), texts: { 'quick_menu.title': 'x\ny' } }, { ...empty(), texts: { 'quick_menu.title': 'x\u0085y' } },
    { ...empty(), texts: { 'quick_menu.title': 'x\u200by' } },
    { ...empty(), texts: { 'quick_menu.title': '🔥'.repeat(41) } }, { ...empty(), rules: { 'filter.keywords': 'a' } },
    { ...empty(), rules: { 'filter.keywords': Array(51).fill('a') } }, { ...empty(), rules: { 'filter.keywords': [''] } },
    { ...empty(), rules: { 'filter.keywords': ['a\u2028b'] } }, { ...empty(), rules: { unknown: [] } }];
  for (const input of invalid) assert.throws(() => validateConfigContent(input));
  const large = { texts: { 'quick_menu.title': '中'.repeat(80), 'quick_menu.subtitle': '中'.repeat(80), 'quick_menu.unavailable': '中'.repeat(80) },
    defaults: {}, rules: { 'filter.keywords': Array(50).fill('中'.repeat(40)) } };
  assert.throws(() => validateConfigContent(large), /6144/);
});
test('manifest schema validates exact fields, numeric bounds, expiry and version range', () => {
  assert.equal(validateConfigPayload(payload()).revision, 1);
  for (const overrides of [{ v: true }, { product: 'Douyin-Assistant' }, { revision: 0 }, { revision: 1.2 }, { revision: Number.MAX_SAFE_INTEGER + 1 },
    { issued_at: 0 }, { expires_at: now }, { expires_at: now - 1 }, { expires_at: now + 30 * 86400 + 1 },
    { min_version: '0.8.17' }, { min_version: '0.08.18' }, { min_version: '0.8.18.1' }, { max_version: '10000.0.0' },
    { min_version: '0.8.19', max_version: '0.8.18' }, { extra: 'x' }]) assert.throws(() => validateConfigPayload(payload(overrides)));
  assert.throws(() => normalizeConfigPublication(publication(0, { ttl_days: 31 })));
  assert.throws(() => normalizeConfigPublication(publication(0, { expected_revision: false })));
  assert.throws(() => normalizeConfigPublication(publication(0, { note: 'x'.repeat(201) })));
  assert.throws(() => normalizeConfigPublication(publication(0, { code: 'anything' })));
});
test('DKC1 signatures reject tampering, different key and license/config domain substitution', () => {
  const manifest = signConfigManifest(payload(), privateKey);
  assert.deepEqual(verifyConfigManifest(manifest, publicKey), payload());
  assert.throws(() => verifyReceipt(manifest, publicKey));
  assert.throws(() => verifyConfigManifest(signReceipt(payload(), privateKey), publicKey));
  const segments = manifest.split('.'); segments[1] = Buffer.from(JSON.stringify(payload({ revision: 2 }))).toString('base64url');
  assert.throws(() => verifyConfigManifest(segments.join('.'), publicKey), /signature/);
  const other = generateKeyPairSync('rsa', { modulusLength: 2048 });
  assert.throws(() => verifyConfigManifest(manifest, other.publicKey), /signature/);
  const message = `DKC1.${Buffer.from(JSON.stringify(payload({ extra: true }))).toString('base64url')}`;
  assert.throws(() => verifyConfigManifest(`${message}.${sign('RSA-SHA256', Buffer.from(message), privateKey).toString('base64url')}`, publicKey), /字段/);
});
test('new service publishes nothing; config request contains only version and public response is bounded', async () => {
  assert.deepEqual((await request('/api/v1/runtime-config', { version: '0.8.18' })).body, { manifest: null });
  assert.equal((await request('/api/v1/runtime-config', { version: '0.8.18', device: 'a'.repeat(64) })).status, 400);
  assert.equal((await request('/api/v1/runtime-config', {})).status, 400);
  assert.equal((await request('/api/v1/runtime-config', { version: 'x'.repeat(300) })).status, 413);
  assert.deepEqual(store.runtimeConfig(), { current: null, history: [] });
});
test('runtime admin routes enforce session, Origin and CSRF before publishing or rollback', async () => {
  assert.equal((await request('/api/admin/runtime-config')).status, 401);
  const login = await request('/api/admin/login', { username: 'config-admin', password: 'config-password-12345' });
  auth = { Cookie: login.cookie.split(';')[0], 'X-CSRF-Token': login.body.csrf };
  assert.equal((await request('/api/admin/runtime-config', publication(), { Cookie: auth.Cookie })).status, 403);
  assert.equal((await request('/api/admin/runtime-config', publication(), { ...auth, Origin: 'https://evil.test' })).status, 403);
  assert.equal((await request('/api/admin/runtime-config/rollback', { revision: 1, expected_revision: 0 }, { Cookie: auth.Cookie })).status, 403);
  assert.equal(store.runtimeConfig().history.length, 0);
});
test('publish validates content and version, creates a persistent signed release and audit', async () => {
  assert.equal((await request('/api/admin/runtime-config', publication(0, { content: { ...empty(), rules: { preferences: [] } } }), auth)).status, 400);
  assert.equal((await request('/api/admin/runtime-config', publication(0, { min_version: '0.8.19', max_version: '0.8.18' }), auth)).status, 400);
  const published = await request('/api/admin/runtime-config', publication(), auth);
  assert.equal(published.status, 201); assert.equal(published.body.current.revision, 1); assert.equal(published.body.history.length, 1);
  assert.equal(published.body.current.created_by, 'config-admin');
  const remote = await request('/api/v1/runtime-config', { version: '0.8.18' });
  assert.deepEqual(verifyConfigManifest(remote.body.manifest, publicKey), payload({ expires_at: now + 7 * 86400 }));
  assert.ok(JSON.stringify(remote.body).length < 16384);
  const audit = store.logs({ kind: 'admin' }).items.find((entry) => entry.action === 'runtime_config_publish');
  assert.match(audit.detail, /版本 1/);
  assert.deepEqual((await request('/api/admin/runtime-config', undefined, auth)).body.current, published.body.current);
});
test('competing publications share an optimistic revision and only one commits', async () => {
  const responses = await Promise.all([
    request('/api/admin/runtime-config', publication(1, { note: 'A' }), auth),
    request('/api/admin/runtime-config', publication(1, { note: 'B' }), auth),
  ]);
  assert.deepEqual(responses.map((result) => result.status).sort(), [201, 409]);
  assert.equal(store.runtimeConfig().current.revision, 2); assert.equal(store.runtimeConfig().history.length, 2);
  assert.equal((await request('/api/admin/runtime-config', publication(1), auth)).status, 409);
});
test('rollback republishes historical content with fresh times as a monotonic new revision', async () => {
  const first = store.runtimeConfig().history.find((item) => item.revision === 1);
  now += 300;
  const cleared = await request('/api/admin/runtime-config', publication(2, { content: empty(), ttl_days: 1 }), auth);
  assert.equal(cleared.body.current.revision, 3); assert.deepEqual(cleared.body.current.content, empty());
  const result = await request('/api/admin/runtime-config/rollback', { revision: 1, expected_revision: 3 }, auth);
  assert.equal(result.status, 201); assert.equal(result.body.current.revision, 4); assert.equal(result.body.current.rollback_from, 1);
  assert.equal(result.body.current.issued_at, now); assert.equal(result.body.current.expires_at, now + 7 * 86400);
  assert.deepEqual(result.body.current.content, first.content);
  assert.deepEqual(result.body.history.find((item) => item.revision === 1), first);
  assert.equal((await request('/api/admin/runtime-config/rollback', { revision: 1, expected_revision: 3 }, auth)).status, 409);
  assert.equal((await request('/api/admin/runtime-config/rollback', { revision: 9999, expected_revision: 4 }, auth)).status, 404);
  const raced = await Promise.all([
    request('/api/admin/runtime-config/rollback', { revision: 1, expected_revision: 4 }, auth),
    request('/api/admin/runtime-config', publication(4), auth),
  ]);
  assert.deepEqual(raced.map((item) => item.status).sort(), [201, 409]);
  assert.equal(store.runtimeConfig().current.revision, 5);
});
test('expiry does not mutate or silently refresh signed releases', async () => {
  const release = store.currentRuntimeConfig(); now = release.expires_at + 1;
  const response = await request('/api/v1/runtime-config', { version: '0.8.18' });
  assert.equal(response.body.manifest, release.manifest);
  assert.equal(verifyConfigManifest(response.body.manifest, publicKey).expires_at, release.expires_at);
  assert.equal(store.currentRuntimeConfig().revision, release.revision);
});
test('SQLite history survives restart, failed signing rolls back and independent stores enforce expected revision', () => {
  const directory = mkdtempSync(join(tmpdir(), 'runtime-config-')), path = join(directory, 'config.sqlite');
  let a, b;
  try {
    a = new Store(path, { secret: 'runtime-test', now: () => now });
    assert.throws(() => a.publishRuntimeConfig(publication(), 'invalid-key'));
    assert.equal(a.runtimeConfig().history.length, 0);
    const one = a.publishRuntimeConfig(publication(), privateKey); a.close();
    a = new Store(path, { secret: 'runtime-test', now: () => now }); b = new Store(path, { secret: 'runtime-test', now: () => now });
    assert.equal(a.currentRuntimeConfig().manifest, one.current.manifest);
    assert.equal(a.publishRuntimeConfig(publication(1), privateKey).current.revision, 2);
    assert.throws(() => b.publishRuntimeConfig(publication(1), privateKey), (error) => error.status === 409);
    assert.throws(() => b.rollbackRuntimeConfig({ revision: 1, expected_revision: 1 }, privateKey), (error) => error.status === 409);
    assert.equal(b.rollbackRuntimeConfig({ revision: 1, expected_revision: 2 }, privateKey).current.revision, 3);
    assert.equal(a.runtimeConfig().history.length, 3);
  } finally { a?.close(); b?.close(); rmSync(directory, { recursive: true, force: true }); }
});
test('admin form renders bounded fields, escapes history and publishes normalized content', async () => {
  const script = readFileSync(new URL('../public/app.js', import.meta.url), 'utf8');
  const requests = [];
  const context = { document: { querySelector: () => ({}) }, Date, FormData: class {
    constructor(form) { this.values = form.values; }
    get(key) { return this.values[key] ?? ''; }
  }, fetch: async (path, options) => { requests.push({ path, input: JSON.parse(options.body) }); return { ok: true, json: async () => ({}) }; } };
  runInNewContext(script.slice(0, script.indexOf('try { const session = await api(')) +
    '\nglobalThis.runtimeTest = { runtimeConfigPage, publishRuntimeConfig, state, setQuiet: () => { load = async () => {}; toast = () => {}; } };', context);
  const ui = context.runtimeTest;
  const item = { ...payload(), note: '<script>alert(1)</script>', created_by: '<admin>', manifest: 'unused' };
  item.content.texts['quick_menu.title'] = '"><img src=x onerror=alert(1)>';
  const html = ui.runtimeConfigPage({ current: item, history: [item] });
  assert.ok(html.includes('配置仅对主动开启热更新'));
  assert.ok(html.includes('name="number:quick_menu.dimmer" type="number" step="0.01" min="0.4" max="0.75"'));
  assert.ok(html.includes('data-config-rollback="1"'));
  assert.ok(html.includes('&lt;script&gt;')); assert.ok(!html.includes('<script>alert'));
  assert.ok(!html.includes('<img src=x'));
  const versionPattern = html.match(/name="min_version"[^>]*pattern="([^"]+)"/)[1];
  assert.ok(new RegExp(`^(?:${versionPattern})$`).test('0.8.18'));
  assert.ok(!new RegExp(`^(?:${versionPattern})$`).test('0x8x18'));
  assert.ok(script.includes("['runtime', 'refresh']"));
  ui.state.runtimeConfig = { current: { revision: 7 } }; ui.setQuiet();
  const button = { disabled: false }, error = { textContent: '' };
  const form = { values: { 'text:quick_menu.title': ' 新标题 ', 'number:quick_menu.dimmer': '0.61', keywords: ' 测试 \n\n优惠 ',
    min_version: '0.8.18', max_version: '', ttl_days: '7', note: '界面更新' }, querySelector: (selector) => selector === '.form-error' ? error : button };
  await ui.publishRuntimeConfig({ preventDefault() {}, currentTarget: form });
  assert.equal(requests[0].path, '/api/admin/runtime-config');
  assert.equal(requests[0].input.expected_revision, 7); assert.equal(requests[0].input.content.texts['quick_menu.title'], '新标题');
  assert.equal(requests[0].input.content.defaults['quick_menu.dimmer'], 0.61);
  assert.deepEqual(requests[0].input.content.rules['filter.keywords'], ['测试', '优惠']);
  assert.equal(button.disabled, false); assert.equal(error.textContent, '');
});
