import { DatabaseSync } from 'node:sqlite';
import { randomUUID, randomBytes } from 'node:crypto';
import { mkdirSync } from 'node:fs';
import { dirname } from 'node:path';
import { cardHash, normalizeCard, randomToken, sha256 } from './security.mjs';
import { CONFIG_PRODUCT, RuntimeConfigError, configFields, configInteger, normalizeConfigPublication, signConfigManifest } from './runtime-config.mjs';

export class Store {
  constructor(path, { secret, now = () => Math.floor(Date.now() / 1000) }) {
    if (path !== ':memory:') mkdirSync(dirname(path), { recursive: true, mode: 0o700 });
    this.db = new DatabaseSync(path);
    this.secret = secret;
    this.now = now;
    this.db.exec(`PRAGMA journal_mode=WAL; PRAGMA foreign_keys=ON; PRAGMA busy_timeout=5000;
      CREATE TABLE IF NOT EXISTS admins (username TEXT PRIMARY KEY, password_hash TEXT NOT NULL, created_at INTEGER NOT NULL);
      CREATE TABLE IF NOT EXISTS sessions (hash TEXT PRIMARY KEY, username TEXT NOT NULL REFERENCES admins(username), csrf TEXT NOT NULL, expires_at INTEGER NOT NULL);
      CREATE TABLE IF NOT EXISTS cards (id TEXT PRIMARY KEY, hash TEXT UNIQUE NOT NULL, prefix TEXT NOT NULL, last4 TEXT NOT NULL,
        plan TEXT NOT NULL, duration INTEGER NOT NULL, max_devices INTEGER NOT NULL, notes TEXT NOT NULL DEFAULT '',
        created_at INTEGER NOT NULL, activated_at INTEGER, expires_at INTEGER, disabled_at INTEGER);
      CREATE TABLE IF NOT EXISTS activations (id TEXT PRIMARY KEY, card_id TEXT NOT NULL REFERENCES cards(id), device TEXT NOT NULL,
        label TEXT NOT NULL, token_hash TEXT UNIQUE NOT NULL, created_at INTEGER NOT NULL, last_seen_at INTEGER NOT NULL, revoked_at INTEGER);
      CREATE UNIQUE INDEX IF NOT EXISTS one_active_device ON activations(card_id, device) WHERE revoked_at IS NULL;
      CREATE INDEX IF NOT EXISTS activation_card ON activations(card_id);
      CREATE TABLE IF NOT EXISTS logs (id INTEGER PRIMARY KEY, kind TEXT NOT NULL, action TEXT NOT NULL, card_id TEXT,
        device TEXT, ip TEXT NOT NULL DEFAULT '', detail TEXT NOT NULL DEFAULT '', created_at INTEGER NOT NULL);
      CREATE INDEX IF NOT EXISTS logs_created ON logs(created_at);
      CREATE TABLE IF NOT EXISTS runtime_config_releases (revision INTEGER PRIMARY KEY, payload_json TEXT NOT NULL,
        manifest TEXT NOT NULL, note TEXT NOT NULL, created_by TEXT NOT NULL, rollback_from INTEGER);
      PRAGMA user_version=2;`);
  }
  close() { this.db.close(); }
  runtimeConfigRelease(row) {
    return row ? { ...JSON.parse(row.payload_json), manifest: row.manifest, note: row.note,
      created_by: row.created_by, rollback_from: row.rollback_from } : null;
  }
  runtimeConfig() {
    const history = this.db.prepare('SELECT * FROM runtime_config_releases ORDER BY revision DESC').all().map((row) => this.runtimeConfigRelease(row));
    return { current: history[0] ?? null, history };
  }
  currentRuntimeConfig() {
    return this.runtimeConfigRelease(this.db.prepare('SELECT * FROM runtime_config_releases ORDER BY revision DESC LIMIT 1').get());
  }
  publishRuntimeConfig(input, privateKey, { username = '', ip = '' } = {}) {
    const publication = normalizeConfigPublication(input);
    return this.tx(() => this.insertRuntimeConfig(publication, privateKey, { username, ip }));
  }
  insertRuntimeConfig(publication, privateKey, { username, ip }, rollbackFrom = null) {
    const current = this.currentRuntimeConfig();
    if ((current?.revision ?? 0) !== publication.expected_revision) throw new RuntimeConfigError('配置已有新版本，请刷新后核对再发布', 409);
    const revision = configInteger((current?.revision ?? 0) + 1, 1, Number.MAX_SAFE_INTEGER, '版本序号');
    const issued = this.now();
    const payload = { v: 1, product: CONFIG_PRODUCT, revision, issued_at: issued, expires_at: issued + publication.ttl_days * 86400,
      min_version: publication.min_version, max_version: publication.max_version, content: publication.content };
    const manifest = signConfigManifest(payload, privateKey);
    this.db.prepare('INSERT INTO runtime_config_releases(revision,payload_json,manifest,note,created_by,rollback_from) VALUES(?,?,?,?,?,?)')
      .run(revision, JSON.stringify(payload), manifest, publication.note, username, rollbackFrom);
    this.log('admin', rollbackFrom === null ? 'runtime_config_publish' : 'runtime_config_rollback',
      { ip, detail: `版本 ${revision}${rollbackFrom === null ? '' : ` ← ${rollbackFrom}`} · ${username} · ${publication.note}` });
    return this.runtimeConfig();
  }
  rollbackRuntimeConfig(input, privateKey, { username = '', ip = '' } = {}) {
    configFields(input, ['revision', 'expected_revision'], '回滚请求');
    configInteger(input.revision, 1, Number.MAX_SAFE_INTEGER, '历史版本序号');
    configInteger(input.expected_revision, 0, Number.MAX_SAFE_INTEGER, '预期版本序号');
    return this.tx(() => {
      const previous = this.runtimeConfigRelease(this.db.prepare('SELECT * FROM runtime_config_releases WHERE revision=?').get(input.revision));
      if (!previous) throw new RuntimeConfigError('历史配置不存在', 404);
      const publication = normalizeConfigPublication({ content: previous.content, min_version: previous.min_version,
        max_version: previous.max_version, ttl_days: (previous.expires_at - previous.issued_at) / 86400,
        expected_revision: input.expected_revision, note: `回滚至版本 ${input.revision}` });
      return this.insertRuntimeConfig(publication, privateKey, { username, ip }, input.revision);
    });
  }
  tx(callback) {
    this.db.exec('BEGIN IMMEDIATE');
    try { const result = callback(); this.db.exec('COMMIT'); return result; }
    catch (error) { this.db.exec('ROLLBACK'); throw error; }
  }
  log(kind, action, { cardId = null, device = null, ip = '', detail = '' } = {}) {
    this.db.prepare('INSERT INTO logs(kind,action,card_id,device,ip,detail,created_at) VALUES(?,?,?,?,?,?,?)')
      .run(kind, action, cardId, device, ip, detail.slice(0, 240), this.now());
  }
  status(card) {
    if (card.disabled_at !== null) return 'disabled';
    if (card.activated_at === null) return 'unused';
    if (card.expires_at && card.expires_at <= this.now()) return 'expired';
    return 'active';
  }
  publicCard(card) {
    const { hash, ...safe } = card;
    return { ...safe, status: this.status(card), masked_key: `${card.prefix}-••••-••••-${card.last4}` };
  }
  createCards({ count, plan, duration, maxDevices, notes = '' }, ip = '') {
    return this.tx(() => {
      const cards = [];
      for (let i = 0; i < count; i++) {
        const code = `RITA-${Array.from({ length: 4 }, () => randomBytes(4).toString('hex').toUpperCase()).join('-')}`;
        const id = randomUUID();
        this.db.prepare('INSERT INTO cards(id,hash,prefix,last4,plan,duration,max_devices,notes,created_at) VALUES(?,?,?,?,?,?,?,?,?)')
          .run(id, cardHash(code, this.secret), 'RITA', code.slice(-4), plan, duration, maxDevices, notes, this.now());
        cards.push({ ...this.publicCard(this.db.prepare('SELECT * FROM cards WHERE id=?').get(id)), code });
      }
      this.log('admin', 'create_cards', { ip, detail: `${count} 张 · ${plan}` });
      return cards;
    });
  }
  listCards({ q = '', status = '', page = 1, limit = 30 } = {}) {
    const where = ["(c.id LIKE ? ESCAPE '\\' OR c.last4 LIKE ? ESCAPE '\\' OR c.plan LIKE ? ESCAPE '\\' OR c.notes LIKE ? ESCAPE '\\')"];
    const search = `%${q.replace(/[\\%_]/g, '\\$&')}%`;
    const params = [search, search, search, search];
    if (status === 'disabled') where.push('c.disabled_at IS NOT NULL');
    else if (status === 'unused') where.push('c.disabled_at IS NULL AND c.activated_at IS NULL');
    else if (status === 'expired') { where.push('c.disabled_at IS NULL AND c.expires_at IS NOT NULL AND c.expires_at<=?'); params.push(this.now()); }
    else if (status === 'active') { where.push('c.disabled_at IS NULL AND c.activated_at IS NOT NULL AND (c.expires_at IS NULL OR c.expires_at>?)'); params.push(this.now()); }
    const clause = where.join(' AND ');
    const total = this.db.prepare(`SELECT count(*) n FROM cards c WHERE ${clause}`).get(...params).n;
    const items = this.db.prepare(`SELECT c.*, (SELECT count(*) FROM activations a WHERE a.card_id=c.id AND a.revoked_at IS NULL) devices
      FROM cards c WHERE ${clause} ORDER BY c.created_at DESC,c.rowid DESC LIMIT ? OFFSET ?`).all(...params, limit, (page - 1) * limit).map((card) => this.publicCard(card));
    return { items, total, page, limit };
  }
  activate(code, device, label, ip = '') {
    return this.tx(() => {
      let card = this.db.prepare('SELECT * FROM cards WHERE hash=?').get(cardHash(normalizeCard(code), this.secret));
      if (!card) return { status: 'invalid', message: '卡密不存在或输入有误' };
      const status = this.status(card);
      if (status === 'disabled' || status === 'expired') return { status, message: status === 'disabled' ? '此卡密已停用' : '此卡密已到期' };
      let activation = this.db.prepare('SELECT * FROM activations WHERE card_id=? AND device=? AND revoked_at IS NULL').get(card.id, device);
      const count = this.db.prepare('SELECT count(*) n FROM activations WHERE card_id=? AND revoked_at IS NULL').get(card.id).n;
      if (!activation && count >= card.max_devices) return { status: 'device_limit', message: '绑定设备已满，请联系管理员解绑' };
      const now = this.now();
      if (!card.activated_at) {
        this.db.prepare('UPDATE cards SET activated_at=?,expires_at=? WHERE id=?').run(now, card.duration ? now + card.duration : null, card.id);
        card = this.db.prepare('SELECT * FROM cards WHERE id=?').get(card.id);
      }
      const token = randomToken();
      if (activation) {
        this.db.prepare('UPDATE activations SET token_hash=?,last_seen_at=?,label=? WHERE id=?').run(sha256(token), now, label, activation.id);
      } else {
        const id = randomUUID();
        this.db.prepare('INSERT INTO activations(id,card_id,device,label,token_hash,created_at,last_seen_at) VALUES(?,?,?,?,?,?,?)')
          .run(id, card.id, device, label, sha256(token), now, now);
        activation = this.db.prepare('SELECT * FROM activations WHERE id=?').get(id);
      }
      this.log('license', 'activate', { cardId: card.id, device, ip, detail: card.plan });
      return { status: 'active', card, activation, token };
    });
  }
  verify(token, device, ip = '') {
    const activation = this.db.prepare('SELECT * FROM activations WHERE token_hash=?').get(sha256(token));
    if (!activation || activation.device !== device) return { status: 'invalid', message: '激活凭证无效，请重新激活' };
    const card = this.db.prepare('SELECT * FROM cards WHERE id=?').get(activation.card_id);
    if (activation.revoked_at !== null) return { status: 'revoked', message: '此设备授权已解除，请联系管理员' };
    const status = this.status(card);
    if (status !== 'active') return { status, message: status === 'expired' ? '卡密已到期，请续期' : '卡密已停用，请联系管理员' };
    this.db.prepare('UPDATE activations SET last_seen_at=? WHERE id=?').run(this.now(), activation.id);
    this.log('license', 'verify', { cardId: card.id, device, ip });
    return { status: 'active', card, activation };
  }
  changeCard(id, action, days, ip = '') {
    return this.tx(() => {
      const card = this.db.prepare('SELECT * FROM cards WHERE id=?').get(id);
      if (!card) return null;
      if (action === 'disable') this.db.prepare('UPDATE cards SET disabled_at=? WHERE id=?').run(this.now(), id);
      if (action === 'enable') this.db.prepare('UPDATE cards SET disabled_at=NULL WHERE id=?').run(id);
      if (action === 'extend') {
        if (card.duration === 0) throw new Error('永久卡无需续期');
        if (card.activated_at === null) this.db.prepare('UPDATE cards SET duration=duration+? WHERE id=?').run(days * 86400, id);
        else this.db.prepare('UPDATE cards SET expires_at=? WHERE id=?').run(Math.max(card.expires_at, this.now()) + days * 86400, id);
      }
      if (action === 'reset_devices') this.db.prepare('UPDATE activations SET revoked_at=? WHERE card_id=? AND revoked_at IS NULL').run(this.now(), id);
      this.log('admin', action, { cardId: id, ip, detail: action === 'extend' ? `${days} 天` : '' });
      return this.publicCard(this.db.prepare('SELECT * FROM cards WHERE id=?').get(id));
    });
  }
  deleteCard(id, ip = '') {
    return this.tx(() => {
      const card = this.db.prepare('SELECT id,prefix,last4,plan FROM cards WHERE id=?').get(id);
      if (!card) return false;
      this.db.prepare('DELETE FROM activations WHERE card_id=?').run(id);
      this.db.prepare('DELETE FROM cards WHERE id=?').run(id);
      this.log('admin', 'delete_card', { cardId: id, ip, detail: `${card.prefix}-••••-••••-${card.last4} · ${card.plan}` });
      return true;
    });
  }
  listActivations(cardId = '') {
    return this.db.prepare(`SELECT a.id,a.card_id,a.device,a.label,a.created_at,a.last_seen_at,a.revoked_at,c.plan,c.last4,c.disabled_at,c.expires_at
      FROM activations a JOIN cards c ON c.id=a.card_id ${cardId ? 'WHERE a.card_id=?' : ''} ORDER BY a.last_seen_at DESC LIMIT 200`).all(...(cardId ? [cardId] : []));
  }
  revokeActivation(id, ip = '') {
    const result = this.db.prepare('UPDATE activations SET revoked_at=? WHERE id=? AND revoked_at IS NULL').run(this.now(), id);
    if (result.changes) this.log('admin', 'unbind_device', { ip, detail: id });
    return result.changes > 0;
  }
  stats() {
    const now = this.now();
    const cards = this.db.prepare(`SELECT count(*) total,
      coalesce(sum(disabled_at IS NULL AND activated_at IS NULL),0) unused,
      coalesce(sum(disabled_at IS NULL AND activated_at IS NOT NULL AND (expires_at IS NULL OR expires_at>?)),0) active,
      coalesce(sum(disabled_at IS NULL AND expires_at IS NOT NULL AND expires_at<=?),0) expired,
      coalesce(sum(disabled_at IS NOT NULL),0) disabled FROM cards`).get(now, now);
    const devices = this.db.prepare('SELECT count(*) n FROM activations WHERE revoked_at IS NULL').get().n;
    const today = this.db.prepare("SELECT count(*) n FROM logs WHERE action='activate' AND created_at>=?").get(now - 86400).n;
    const activity = this.db.prepare(`SELECT strftime('%Y-%m-%d',created_at,'unixepoch','+8 hours') day, count(*) count
      FROM logs WHERE action='activate' AND created_at>=? GROUP BY day ORDER BY day`).all(now - 13 * 86400);
    return { ...cards, devices, today, activity, recent: this.logs({ limit: 8 }).items };
  }
  logs({ page = 1, limit = 30, kind = '' } = {}) {
    const where = kind ? 'WHERE kind=?' : '';
    const params = kind ? [kind] : [];
    return { items: this.db.prepare(`SELECT * FROM logs ${where} ORDER BY id DESC LIMIT ? OFFSET ?`).all(...params, limit, (page - 1) * limit),
      total: this.db.prepare(`SELECT count(*) n FROM logs ${where}`).get(...params).n, page, limit };
  }
  maintain() {
    this.db.prepare('DELETE FROM sessions WHERE expires_at<=?').run(this.now());
    this.db.exec('DELETE FROM logs WHERE id < (SELECT id FROM logs ORDER BY id DESC LIMIT 1 OFFSET 9999)');
  }
}
