import { sign, verify } from 'node:crypto';

export const CONFIG_PRODUCT = 'Douyin-Assistant.config';
export const CONFIG_TEXT_KEYS = ['quick_menu.title', 'quick_menu.subtitle', 'quick_menu.unavailable'];
export const CONFIG_NUMBER_RANGES = Object.freeze({
  'quick_menu.dimmer': [0.40, 0.75],
  'quick_menu.surface_dark': [0.85, 1.0],
  'quick_menu.surface_light': [0.85, 1.0],
  'comment.surface_regular': [0.65, 0.95],
  'comment.surface_clear': [0.45, 0.85],
});
export class RuntimeConfigError extends Error {
  constructor(message, status = 400) { super(message); this.status = status; }
}
const invalid = (message) => { throw new RuntimeConfigError(message); };
function record(value, name) {
  if (!value || typeof value !== 'object' || Array.isArray(value) ||
      ![Object.prototype, null].includes(Object.getPrototypeOf(value))) invalid(`${name}必须是对象`);
  return value;
}
export function configFields(value, keys, name) {
  record(value, name);
  if (Object.keys(value).some((key) => !keys.includes(key))) invalid(`${name}含有不支持的字段`);
  return value;
}
function exact(value, keys, name) {
  configFields(value, keys, name);
  if (Object.keys(value).length !== keys.length) invalid(`${name}缺少必要字段`);
}
export function configInteger(value, min, max, name) {
  if (!Number.isSafeInteger(value) || value < min || value > max) invalid(`${name}必须是 ${min}–${max} 的整数`);
  return value;
}
function inlineText(value, maximum, name) {
  if (typeof value !== 'string' || !value.length || value.length > maximum || value !== value.trim() ||
      /[\p{Cc}\p{Cf}\u2028\u2029]/u.test(value)) invalid(`${name}需为已去除首尾空白的单行文字，最多 ${maximum} 字`);
  return value;
}
export function configVersion(value, allowEmpty = false) {
  if (allowEmpty && value === '') return value;
  if (typeof value !== 'string' || !/^(?:0|[1-9]\d{0,3})\.(?:0|[1-9]\d{0,3})\.(?:0|[1-9]\d{0,3})$/.test(value)) invalid('版本号需为三段数字且不能有前导零，例如 0.8.18');
  return value;
}
export function compareConfigVersions(left, right) {
  const a = configVersion(left).split('.').map(Number), b = configVersion(right).split('.').map(Number);
  for (let i = 0; i < 3; i++) if (a[i] !== b[i]) return Math.sign(a[i] - b[i]);
  return 0;
}
export function validateConfigContent(content) {
  exact(content, ['texts', 'defaults', 'rules'], '配置内容');
  configFields(content.texts, CONFIG_TEXT_KEYS, '界面文字');
  configFields(content.defaults, Object.keys(CONFIG_NUMBER_RANGES), '界面参数');
  configFields(content.rules, ['filter.keywords'], '过滤规则');
  for (const [key, value] of Object.entries(content.texts)) inlineText(value, 80, key);
  for (const [key, value] of Object.entries(content.defaults)) {
    const [min, max] = CONFIG_NUMBER_RANGES[key];
    if (typeof value !== 'number' || !Number.isFinite(value) || value < min || value > max) invalid(`${key}必须为 ${min}–${max} 的数字`);
  }
  for (const value of Object.values(content.rules)) {
    if (!Array.isArray(value) || value.length > 50) invalid('关键词需为最多 50 项的文字列表');
    value.forEach((token) => inlineText(token, 40, '关键词'));
  }
  if (Buffer.byteLength(JSON.stringify(content), 'utf8') > 6144) invalid('配置内容不能超过 6144 字节');
  return JSON.parse(JSON.stringify(content));
}
export function validateConfigPayload(payload) {
  exact(payload, ['v', 'product', 'revision', 'issued_at', 'expires_at', 'min_version', 'max_version', 'content'], '配置凭证');
  if (payload.v !== 1 || payload.product !== CONFIG_PRODUCT) invalid('配置凭证类型有误');
  configInteger(payload.revision, 1, Number.MAX_SAFE_INTEGER, '版本序号');
  configInteger(payload.issued_at, 1, 253402300799, '发布时间');
  configInteger(payload.expires_at, 1, 253402300799, '到期时间');
  if (payload.expires_at <= payload.issued_at || payload.expires_at - payload.issued_at > 30 * 86400) invalid('配置有效期必须大于零且不超过 30 天');
  configVersion(payload.min_version); configVersion(payload.max_version, true);
  if (compareConfigVersions(payload.min_version, '0.8.18') < 0 ||
      (payload.max_version && compareConfigVersions(payload.max_version, payload.min_version) < 0)) invalid('适用版本范围有误');
  validateConfigContent(payload.content);
  return payload;
}
export function normalizeConfigPublication(input) {
  exact(input, ['content', 'min_version', 'max_version', 'ttl_days', 'expected_revision', 'note'], '发布请求');
  configInteger(input.expected_revision, 0, Number.MAX_SAFE_INTEGER, '预期版本序号');
  configInteger(input.ttl_days, 1, 30, '有效天数');
  configVersion(input.min_version); configVersion(input.max_version, true);
  if (compareConfigVersions(input.min_version, '0.8.18') < 0 ||
      (input.max_version && compareConfigVersions(input.max_version, input.min_version) < 0)) invalid('适用版本范围有误');
  if (typeof input.note !== 'string' || input.note.length > 200 || /[\u0000-\u001f\u007f-\u009f]/u.test(input.note)) invalid('发布说明最多 200 字且不能包含控制字符');
  return { ...input, content: validateConfigContent(input.content), note: input.note.trim() };
}
export function signConfigManifest(payload, privateKey) {
  validateConfigPayload(payload);
  const message = `DKC1.${Buffer.from(JSON.stringify(payload)).toString('base64url')}`;
  const manifest = `${message}.${sign('RSA-SHA256', Buffer.from(message), privateKey).toString('base64url')}`;
  if (manifest.length > 12288) invalid('配置签名内容过大');
  return manifest;
}
export function verifyConfigManifest(manifest, publicKey) {
  if (typeof manifest !== 'string' || manifest.length > 12288) invalid('配置签名格式有误');
  const parts = manifest.split('.');
  if (parts.length !== 3 || parts[0] !== 'DKC1' || !parts.slice(1).every((part) => /^[A-Za-z0-9_-]+$/.test(part))) invalid('配置签名格式有误');
  if (!verify('RSA-SHA256', Buffer.from(parts.slice(0, 2).join('.')), publicKey, Buffer.from(parts[2], 'base64url'))) invalid('配置 signature 无效');
  let payload;
  try { payload = JSON.parse(Buffer.from(parts[1], 'base64url').toString('utf8')); } catch { invalid('配置 JSON 格式有误'); }
  return validateConfigPayload(payload);
}
