import { generateKeyPairSync, sign } from 'node:crypto';
import { mkdirSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
const out = process.argv[2];
mkdirSync(out, { recursive: true });
const { privateKey, publicKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
const now = Math.floor(Date.now() / 1000);
const content = { texts: { 'quick_menu.title': '在线工具' }, defaults: { 'quick_menu.dimmer': 0.6 }, rules: { 'filter.keywords': ['测试词'] } };
const base = { v: 1, product: 'Douyin-Assistant.config', revision: 7, issued_at: now - 30, expires_at: now + 86400, min_version: '0.8.18', max_version: '', content };
const encode = (payload, prefix = 'DKC1') => {
  const message = `${prefix}.${Buffer.from(JSON.stringify(payload)).toString('base64url')}`;
  return `${message}.${sign('RSA-SHA256', Buffer.from(message), privateKey).toString('base64url')}`;
};
writeFileSync(join(out, 'public-key.txt'), publicKey.export({ type: 'pkcs1', format: 'der' }).toString('base64'));
writeFileSync(join(out, 'now.txt'), String(now));
for (const [name, changes] of Object.entries({
  valid: {}, higher: { revision: 8 }, same_revision_changed: { content: { ...content, texts: { 'quick_menu.title': '变更' } } },
  incompatible: { revision: 99, min_version: '99.0.0' }, old_minimum: { min_version: '0.8.17' },
  expired: { expires_at: now }, future: { issued_at: now + 121 }, long_life: { expires_at: now + 30 * 86400 },
  extra_payload: { unknown: true }, wrong_product: { product: 'Douyin-Assistant' }, revision_bool: { revision: true }, revision_unsafe: { revision: 9007199254740992 },
  extra_content: { content: { ...content, url: 'https://example.com' } },
  wrong_type: { content: { ...content, defaults: { 'quick_menu.dimmer': true } } },
  out_of_range: { content: { ...content, defaults: { 'comment.surface_clear': 0.86 } } },
  unknown_default: { content: { ...content, defaults: { 'arbitrary.preference': 1 } } },
  unknown_text: { content: { ...content, texts: { 'license.message': 'bad' } } },
  control_text: { content: { ...content, texts: { 'quick_menu.title': 'a\nb' } } },
  padded_text: { content: { ...content, texts: { 'quick_menu.title': ' padded ' } } },
  long_text: { content: { ...content, texts: { 'quick_menu.title': 'a'.repeat(81) } } },
  many_tokens: { content: { ...content, rules: { 'filter.keywords': Array(51).fill('a') } } },
  long_token: { content: { ...content, rules: { 'filter.keywords': ['a'.repeat(41)] } } },
  empty_token: { content: { ...content, rules: { 'filter.keywords': [''] } } },
  wrong_rules: { content: { ...content, rules: { 'filter.keywords': 'text' } } },
  empty: { revision: 9, content: { texts: {}, defaults: {}, rules: {} } },
  reversed_version: { min_version: '0.9.0', max_version: '0.8.18' }, invalid_version: { min_version: '0.8' }
})) writeFileSync(join(out, `${name}.txt`), encode({ ...base, ...changes }));
writeFileSync(join(out, 'wrong_prefix.txt'), encode(base, 'DK1'));
writeFileSync(join(out, 'no-release.json'), JSON.stringify({ manifest: null }));
