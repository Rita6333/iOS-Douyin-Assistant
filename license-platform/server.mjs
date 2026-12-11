import { createServer } from 'node:http';
import { readFileSync } from 'node:fs';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { dirname, join, resolve } from 'node:path';
import { createPublicKey } from 'node:crypto';
import { Store } from './store.mjs';
import { PRODUCT, checkPassword, hashPassword, randomToken, sha256, signReceipt, validDevice, validNonce, RateLimiter } from './security.mjs';
import { RuntimeConfigError, configFields, configVersion } from './runtime-config.mjs';

const directory = dirname(fileURLToPath(import.meta.url));
const messageFor = { active: '授权有效', invalid: '激活凭证无效', disabled: '卡密已停用', expired: '卡密已到期', revoked: '设备授权已解除' };
export class HttpError extends Error { constructor(status, message) { super(message); this.status = status; } }
function integer(value, min, max, name) {
  if (!Number.isSafeInteger(value) || value < min || value > max) throw new HttpError(400, `${name}必须是 ${min}–${max} 的整数`);
  return value;
}
function text(value, max, name, required = false) {
  if (typeof value !== 'string' || value.length > max || (required && !value.trim())) throw new HttpError(400, `${name}填写有误`);
  return value.trim();
}
async function body(req, maximum = 8192) {
  if (!String(req.headers['content-type']).startsWith('application/json')) throw new HttpError(415, '请使用 JSON 请求');
  let size = 0;
  const chunks = [];
  for await (const chunk of req) {
    size += chunk.length;
    if (size > maximum) throw new HttpError(413, '请求内容过大');
    chunks.push(chunk);
  }
  try {
    const value = JSON.parse(Buffer.concat(chunks).toString('utf8'));
    if (!value || typeof value !== 'object' || Array.isArray(value)) throw new Error();
    return value;
  } catch { throw new HttpError(400, 'JSON 格式有误'); }
}
function send(res, status, value) {
  res.writeHead(status, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' });
  res.end(JSON.stringify(value));
}
export function createApplication({ store, privateKey, publicUrl, trustProxy = false, secureCookies = true, leaseSeconds = 900, now = () => Math.floor(Date.now() / 1000) }) {
  const origin = new URL(publicUrl).origin;
  const loginLimiter = new RateLimiter({ limit: 8, windowMs: 15 * 60000 });
  const publicLimiter = new RateLimiter({ limit: 90 });
  const publicKey = createPublicKey(privateKey).export({ type: 'pkcs1', format: 'der' }).toString('base64');
  const staticFiles = new Map([
    ['/', ['index.html', 'text/html; charset=utf-8']],
    ['/app.js', ['app.js', 'text/javascript; charset=utf-8']],
    ['/style.css', ['style.css', 'text/css; charset=utf-8']],
    ['/icon.svg', ['icon.svg', 'image/svg+xml']],
    ['/icon.png', ['icon.png', 'image/png']],
  ]);
  const files = new Map([...staticFiles].map(([url, [path, type]]) => [url, { content: readFileSync(join(directory, 'public', path)), type }]));
  function ipFor(req) {
    const direct = req.socket.remoteAddress ?? '';
    return trustProxy && ['127.0.0.1', '::1', '::ffff:127.0.0.1'].includes(direct) ? String(req.headers['x-real-ip'] ?? direct).slice(0, 80) : direct;
  }
  function sameOrigin(req) {
    if (req.headers.origin !== origin) throw new HttpError(403, '请求来源不被允许');
  }
  function session(req) {
    const token = /(?:^|;\s*)dykiller_session=([A-Za-z0-9_-]{43})(?:;|$)/.exec(req.headers.cookie ?? '')?.[1];
    if (!token) throw new HttpError(401, '请先登录');
    const value = store.db.prepare('SELECT * FROM sessions WHERE hash=? AND expires_at>?').get(sha256(token), now());
    if (!value) throw new HttpError(401, '登录已过期，请重新登录');
    return value;
  }
  function setCookie(res, value, maxAge) {
    res.setHeader('Set-Cookie', `dykiller_session=${value}; Path=/; HttpOnly; SameSite=Strict; Max-Age=${maxAge}${secureCookies ? '; Secure' : ''}`);
  }
  function receipt(result, input) {
    const issued = now();
    const payload = { v: 1, product: PRODUCT, status: result.status, device: input.device, nonce: input.nonce,
      issued_at: issued, valid_until: result.status === 'active' ? Math.min(result.card.expires_at ?? issued + leaseSeconds, issued + leaseSeconds) : issued,
      expires_at: result.card?.expires_at ?? 0, license_id: result.card?.id ?? '', activation_id: result.activation?.id ?? '',
      plan: result.card?.plan ?? '', message: result.message ?? messageFor[result.status] ?? '授权不可用' };
    return { ok: result.status === 'active', receipt: signReceipt(payload, privateKey), ...(result.token ? { activation_token: result.token } : {}) };
  }
  const server = createServer(async (req, res) => {
    res.setHeader('X-Content-Type-Options', 'nosniff');
    res.setHeader('Referrer-Policy', 'no-referrer');
    res.setHeader('X-Frame-Options', 'DENY');
    res.setHeader('Content-Security-Policy', "default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data:; connect-src 'self'; object-src 'none'; base-uri 'none'; frame-ancestors 'none'; form-action 'self'");
    try {
      const url = new URL(req.url, 'http://localhost');
      const path = url.pathname;
      const ip = ipFor(req);
      if (req.method === 'GET' && path === '/api/health') return send(res, 200, { ok: true, product: PRODUCT, version: '1.0.0' });
      if (req.method === 'GET' && path === '/api/v1/config') return send(res, 200, { product: PRODUCT, public_key: publicKey, heartbeat_seconds: 300, lease_seconds: leaseSeconds });
      if (req.method === 'POST' && path === '/api/v1/runtime-config') {
        if (!publicLimiter.allow(ip)) { res.setHeader('Retry-After', '60'); throw new HttpError(429, '请求过于频繁，请稍后再试'); }
        const input = await body(req, 256);
        configFields(input, ['version'], '配置请求'); configVersion(input.version);
        return send(res, 200, { manifest: store.currentRuntimeConfig()?.manifest ?? null });
      }
      if (req.method === 'POST' && ['/api/v1/activate', '/api/v1/verify'].includes(path)) {
        if (!publicLimiter.allow(ip)) { res.setHeader('Retry-After', '60'); throw new HttpError(429, '请求过于频繁，请稍后再试'); }
        const input = await body(req);
        if (!validDevice(input.device) || !validNonce(input.nonce)) throw new HttpError(400, '设备码或请求随机数格式有误');
        let result;
        if (path.endsWith('/activate')) {
          const code = text(input.card, 80, '卡密', true);
          if (!/^(?:RITA|DYK)-(?:[A-Fa-f0-9]{8}-){3}[A-Fa-f0-9]{8}$/i.test(code)) throw new HttpError(400, '卡密格式有误');
          result = store.activate(code, input.device, text(input.label ?? 'iOS 设备', 80, '设备名称'), ip);
        } else {
          const token = /^Bearer ([A-Za-z0-9_-]{43})$/.exec(req.headers.authorization ?? '')?.[1];
          result = token ? store.verify(token, input.device, ip) : { status: 'invalid', message: '缺少有效的激活凭证' };
        }
        if (result.status !== 'active') store.log('license', result.status, { ip, device: input.device });
        return send(res, 200, receipt(result, input));
      }
      if (path === '/api/admin/login' && req.method === 'POST') {
        sameOrigin(req);
        if (!loginLimiter.allow(ip)) { res.setHeader('Retry-After', '900'); throw new HttpError(429, '登录尝试过多，请 15 分钟后重试'); }
        const input = await body(req);
        const username = text(input.username, 64, '用户名', true);
        const admin = store.db.prepare('SELECT * FROM admins WHERE username=?').get(username);
        // Use a real scrypt hash for unknown users to avoid a fast user-enumeration path.
        const dummy = 'scrypt:00000000000000000000000000000000:2bcac00a3866326a5810be478d6b17685bb52b91818e966cf19db541a10119599c674149c7bfcbf11d6016c4a712de2fe97075c486c2655d42f950b5fb33981f';
        const valid = checkPassword(input.password, admin?.password_hash ?? dummy);
        if (!admin || !valid) { store.log('admin', 'login_failed', { ip }); throw new HttpError(401, '用户名或密码错误'); }
        const token = randomToken(), csrf = randomToken();
        store.db.prepare('INSERT INTO sessions(hash,username,csrf,expires_at) VALUES(?,?,?,?)').run(sha256(token), username, csrf, now() + 28800);
        store.log('admin', 'login', { ip, detail: username });
        setCookie(res, token, 28800);
        return send(res, 200, { ok: true, username, csrf });
      }
      if (path.startsWith('/api/admin/')) {
        const user = session(req);
        if (req.method !== 'GET') {
          sameOrigin(req);
          if (req.headers['x-csrf-token'] !== user.csrf) throw new HttpError(403, '安全令牌已过期，请刷新页面');
        }
        if (path === '/api/admin/session' && req.method === 'GET') return send(res, 200, { username: user.username, csrf: user.csrf });
        if (path === '/api/admin/logout' && req.method === 'POST') {
          store.db.prepare('DELETE FROM sessions WHERE hash=?').run(user.hash); setCookie(res, '', 0); return send(res, 200, { ok: true });
        }
        if (path === '/api/admin/password' && req.method === 'POST') {
          const input = await body(req);
          const admin = store.db.prepare('SELECT * FROM admins WHERE username=?').get(user.username);
          if (!checkPassword(input.currentPassword, admin.password_hash)) throw new HttpError(400, '当前密码有误');
          const next = text(input.newPassword, 128, '新密码', true);
          if (next.length < 12) throw new HttpError(400, '新密码至少需要 12 个字符');
          store.tx(() => {
            store.db.prepare('UPDATE admins SET password_hash=? WHERE username=?').run(hashPassword(next), user.username);
            store.db.prepare('DELETE FROM sessions WHERE username=?').run(user.username);
            store.log('admin', 'change_password', { ip });
          });
          setCookie(res, '', 0); return send(res, 200, { ok: true });
        }
        if (path === '/api/admin/stats' && req.method === 'GET') return send(res, 200, store.stats());
        if (path === '/api/admin/runtime-config' && req.method === 'GET') return send(res, 200, store.runtimeConfig());
        if (path === '/api/admin/runtime-config' && req.method === 'POST') {
          const input = await body(req, 12288);
          return send(res, 201, store.publishRuntimeConfig(input, privateKey, { username: user.username, ip }));
        }
        if (path === '/api/admin/runtime-config/rollback' && req.method === 'POST') {
          return send(res, 201, store.rollbackRuntimeConfig(await body(req), privateKey, { username: user.username, ip }));
        }
        const page = Math.max(1, Math.min(100000, Number.parseInt(url.searchParams.get('page'), 10) || 1));
        if (path === '/api/admin/cards' && req.method === 'GET') return send(res, 200, store.listCards({ q: (url.searchParams.get('q') ?? '').slice(0, 120), status: url.searchParams.get('status') ?? '', page }));
        if (path === '/api/admin/cards' && req.method === 'POST') {
          const input = await body(req);
          const options = { count: integer(input.count, 1, 100, '数量'), plan: text(input.plan, 40, '套餐名称', true),
            duration: integer(input.days, 0, 36500, '有效天数') * 86400, maxDevices: integer(input.maxDevices, 1, 20, '设备数'), notes: text(input.notes ?? '', 200, '备注') };
          return send(res, 201, { items: store.createCards(options, ip) });
        }
        const cardAction = /^\/api\/admin\/cards\/([a-f0-9-]{36})\/(disable|enable|extend|reset_devices)$/.exec(path);
        if (cardAction && req.method === 'POST') {
          const input = await body(req);
          const days = cardAction[2] === 'extend' ? integer(input.days, 1, 36500, '续期天数') : 0;
          let card;
          try { card = store.changeCard(cardAction[1], cardAction[2], days, ip); }
          catch (error) { if (error.message === '永久卡无需续期') throw new HttpError(400, error.message); throw error; }
          if (!card) throw new HttpError(404, '卡密不存在');
          return send(res, 200, { ok: true, card });
        }
        const deleteCard = /^\/api\/admin\/cards\/([a-f0-9-]{36})\/delete$/.exec(path);
        if (deleteCard && req.method === 'POST') {
          if (!store.deleteCard(deleteCard[1], ip)) throw new HttpError(404, '卡密不存在');
          return send(res, 200, { ok: true });
        }
        if (path === '/api/admin/activations' && req.method === 'GET') return send(res, 200, { items: store.listActivations(url.searchParams.get('card') ?? '') });
        const activationAction = /^\/api\/admin\/activations\/([a-f0-9-]{36})\/revoke$/.exec(path);
        if (activationAction && req.method === 'POST') {
          if (!store.revokeActivation(activationAction[1], ip)) throw new HttpError(404, '设备不存在或已解绑');
          return send(res, 200, { ok: true });
        }
        if (path === '/api/admin/logs' && req.method === 'GET') return send(res, 200, store.logs({ page, kind: ['admin', 'license'].includes(url.searchParams.get('kind')) ? url.searchParams.get('kind') : '' }));
        if (path === '/api/admin/settings' && req.method === 'GET') return send(res, 200, { product: PRODUCT, publicUrl, heartbeatSeconds: 300, leaseSeconds, publicKey, username: user.username });
        throw new HttpError(404, '接口不存在');
      }
      const file = req.method === 'GET' ? files.get(path) : null;
      if (file) { res.writeHead(200, { 'Content-Type': file.type, 'Cache-Control': 'no-store' }); return res.end(file.content); }
      throw new HttpError(404, '页面不存在');
    } catch (error) {
      if (res.headersSent) { res.destroy(); return; }
      if (!(error instanceof HttpError) && !(error instanceof RuntimeConfigError)) console.error('Request failed:', error.message);
      send(res, error.status ?? 500, { ok: false, message: error.status ? error.message : '服务暂时不可用，请稍后重试' });
    }
  });
  server.requestTimeout = 15000; server.headersTimeout = 10000; server.keepAliveTimeout = 5000;
  return server;
}

export function start(configPath = process.env.LICENSE_CONFIG ?? join(directory, '.license-data', 'config.json')) {
  const config = JSON.parse(readFileSync(resolve(configPath), 'utf8'));
  const store = new Store(join(config.dataDir, 'license.sqlite'), { secret: readFileSync(join(config.dataDir, 'hash-secret'), 'utf8').trim() });
  const server = createApplication({ store, privateKey: readFileSync(join(config.dataDir, 'signing-private.pem'), 'utf8'), publicUrl: config.publicUrl,
    trustProxy: config.trustProxy ?? true, secureCookies: new URL(config.publicUrl).protocol === 'https:' });
  const timer = setInterval(() => { try { store.maintain(); } catch (error) { console.error('Maintenance failed:', error.message); } }, 60000);
  timer.unref();
  server.listen(config.port ?? 3210, config.host ?? '127.0.0.1', () => console.log(`License platform listening on ${config.host ?? '127.0.0.1'}:${config.port ?? 3210}`));
  function shutdown() { clearInterval(timer); server.close(() => { store.close(); process.exit(0); }); setTimeout(() => process.exit(1), 10000).unref(); }
  process.once('SIGTERM', shutdown); process.once('SIGINT', shutdown);
  return server;
}
if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) start();
