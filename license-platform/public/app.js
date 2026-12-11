const app = document.querySelector('#app');
const modalRoot = document.querySelector('#modal-root');
const state = { user: null, csrf: '', page: 'overview', query: '', filter: '', listPage: 1, logKind: '', revision: 0, runtimeConfig: null };
const titles = { overview: ['总览', '掌握每一份授权的状态'], cards: ['卡密管理', '从生成到续期，管理卡密的完整生命周期'], devices: ['设备管理', '查看设备绑定和最近验证记录'], logs: ['操作日志', '每一次激活与管理操作，都有据可查'], runtime: ['配置热更新', '发布界面文字、显示参数和可选关键词规则'], settings: ['系统设置', '服务连接与管理员账户'] };
const labels = { active: '使用中', unused: '待激活', expired: '已到期', disabled: '已停用', revoked: '已解绑', invalid: '无效凭证', device_limit: '设备数已满' };
const actions = { create_cards: '生成卡密', activate: '激活成功', verify: '验证成功', disable: '停用卡密', enable: '启用卡密', extend: '卡密续期', reset_devices: '重置绑定', delete_card: '删除卡密', unbind_device: '解绑设备', login: '管理员登录', login_failed: '登录失败', change_password: '修改密码', expired: '授权到期', disabled: '卡密已停用', revoked: '设备已解绑', invalid: '验证失败', device_limit: '设备数已满' };
actions.runtime_config_publish = '发布配置'; actions.runtime_config_rollback = '回滚配置';
const paths = {
  grid: '<rect x="3" y="3" width="7" height="7" rx="2"/><rect x="14" y="3" width="7" height="7" rx="2"/><rect x="3" y="14" width="7" height="7" rx="2"/><rect x="14" y="14" width="7" height="7" rx="2"/>',
  key: '<circle cx="8" cy="9" r="5"/><path d="m12 13 9 9m-5-5 3-3m-6 0 3-3"/>',
  device: '<rect x="6" y="2" width="12" height="20" rx="3"/><path d="M10 18h4"/>',
  log: '<path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8zM14 2v6h6M8 13h8M8 17h6"/>',
  settings: '<path d="M12 3v3m0 12v3M3 12h3m12 0h3M5.6 5.6l2.1 2.1m8.6 8.6 2.1 2.1M5.6 18.4l2.1-2.1m8.6-8.6 2.1-2.1"/><circle cx="12" cy="12" r="6"/><circle cx="12" cy="12" r="2"/>',
  plus: '<path d="M12 5v14M5 12h14"/>', check: '<path d="m5 12 4 4L19 6"/>',
  arrow: '<path d="M5 12h14m-5-5 5 5-5 5"/>', refresh: '<path d="M20 7v5h-5M4 17v-5h5"/><path d="M6 6a8 8 0 0 1 14 6M4 12a8 8 0 0 0 14 6"/>',
  shield: '<path d="m12 2 8 4v6c0 5-8 10-8 10S4 17 4 12V6z"/><path d="m8 12 3 3 5-6"/>',
  copy: '<rect x="8" y="8" width="13" height="13" rx="2"/><path d="M16 8V5a2 2 0 0 0-2-2H5a2 2 0 0 0-2 2v9a2 2 0 0 0 2 2h3"/>',
  search: '<circle cx="10.5" cy="10.5" r="6.5"/><path d="m16 16 5 5"/>',
  download: '<path d="M12 3v12m-5-5 5 5 5-5M4 16v5h16v-5"/>',
  exit: '<path d="M9 3H4v18h5m5-14 5 5-5 5M8 12h11"/>',
  more: '<circle cx="5" cy="12" r="1"/><circle cx="12" cy="12" r="1"/><circle cx="19" cy="12" r="1"/>',
  close: '<path d="m6 6 12 12M6 18 18 6"/>',
};
const icon = (name, cls = '') => `<svg class="icon ${cls}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${paths[name] ?? paths.grid}</svg>`;
const esc = (value) => String(value ?? '').replace(/[&<>"']/g, (char) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[char]);
const date = (time, full = false) => time ? new Date(time * 1000).toLocaleString('zh-CN', { timeZone: 'Asia/Shanghai', month: '2-digit', day: '2-digit', ...(full ? { year: 'numeric', hour: '2-digit', minute: '2-digit' } : { hour: '2-digit', minute: '2-digit' }) }) : '—';
const badge = (status) => `<span class="badge ${esc(status)}"><span></span>${esc(labels[status] ?? status)}</span>`;
function toast(message, failure = false) {
  const box = document.querySelector('#toast'); box.textContent = message; box.className = `visible ${failure ? 'failure' : ''}`;
  clearTimeout(toast.timer); toast.timer = setTimeout(() => { box.className = ''; }, 4000);
}
async function api(path, data, method) {
  const response = await fetch(`/api/admin/${path}`, { method: method ?? (data === undefined ? 'GET' : 'POST'), credentials: 'same-origin',
    headers: { 'Content-Type': 'application/json', ...(state.csrf ? { 'X-CSRF-Token': state.csrf } : {}) }, ...(data === undefined ? {} : { body: JSON.stringify(data) }) });
  const result = await response.json();
  if (!response.ok) {
    if (response.status === 401 && state.user) { state.user = null; state.csrf = ''; closeModal(); renderLogin(); }
    throw new Error(result.message ?? '请求失败，请稍后重试');
  }
  return result;
}
function renderLogin() {
  app.innerHTML = `<main class="login-shell"><section class="login-story"><div class="brand"><img src="/icon.png" alt=""><div><strong>抖音助手</strong><small>授权管理</small></div></div><div class="login-story-body"><span class="eyebrow">每一份授权，都在掌握</span><h1>让好的体验，<br>连接每一位用户。</h1><p>从一张卡密开始，管理授权、连接设备。<br>为抖音助手提供可靠的使用保障。</p><div class="login-pills"><span>${icon('shield')} 在线验证</span><span>${icon('device')} 设备绑定</span><span>${icon('log')} 操作追踪</span></div></div><div class="login-footer">抖音助手 <span>授权服务 · 管理控制台</span></div></section><section class="login-form-wrap"><form id="login" class="login-form"><span class="eyebrow">WELCOME BACK</span><h2>登录管理控制台</h2><p>使用管理员账户继续管理授权。</p><label>用户名<input name="username" autocomplete="username" required maxlength="64" placeholder="输入管理员用户名"></label><label>密码<input type="password" name="password" autocomplete="current-password" required maxlength="256" placeholder="输入登录密码"></label><div class="form-error" role="alert"></div><button class="button primary wide" type="submit">登录控制台 ${icon('arrow')}</button><div class="login-hint">${icon('shield')} 仅限授权管理员访问</div></form></section></main>`;
  document.querySelector('#login').addEventListener('submit', async (event) => {
    event.preventDefault(); const form = event.currentTarget; const button = form.querySelector('button'); button.disabled = true;
    form.querySelector('.form-error').textContent = '';
    try { const result = await api('login', Object.fromEntries(new FormData(form))); state.user = result.username; state.csrf = result.csrf; renderShell(); await load(); }
    catch (error) { form.querySelector('.form-error').textContent = error.message; }
    finally { button.disabled = false; }
  });
}
function renderShell() {
  app.innerHTML = `<div class="shell"><aside class="sidebar"><div class="brand"><img src="/icon.png" alt=""><div><strong>抖音助手</strong><small>授权管理平台</small></div></div><div class="workspace"><img class="workspace-icon" src="/icon.png" alt=""><div><strong>抖音助手</strong><small>应用工作空间</small></div><span class="version">V1</span></div><p class="nav-label">工作空间</p><nav>${[['overview', 'grid'], ['cards', 'key'], ['devices', 'device'], ['runtime', 'refresh'], ['logs', 'log']].map(([page, name]) => `<button class="nav-item" data-page="${page}">${icon(name)}${titles[page][0]}${page === 'overview' ? '<span class="nav-dot"></span>' : ''}</button>`).join('')}</nav><p class="nav-label secondary-label">管理</p><nav><button class="nav-item" data-page="settings">${icon('settings')}系统设置</button></nav><div class="sidebar-bottom"><div class="sidebar-status"><span class="status-dot"></span><div><strong>授权服务运行中</strong><small>数据由当前服务实时提供</small></div></div><button class="account" id="logout"><img class="avatar" src="/icon.png" alt=""><span><strong>${esc(state.user)}</strong><small>管理员</small></span>${icon('exit')}</button></div></aside><div class="main"><header class="topbar"><div class="breadcrumb">工作空间 <span>/</span> <strong id="breadcrumb-title">总览</strong></div><div class="topbar-right"><span class="live-label"><i></i> 服务在线</span><span class="topbar-divider"></span><img class="avatar small" src="/icon.png" alt=""><span>${esc(state.user)}</span></div></header><main class="content"><div class="page-heading"><div><div class="eyebrow">LICENSE CONSOLE</div><h1 id="page-title"></h1><p id="page-subtitle"></p></div><div class="heading-actions"><button class="button" id="refresh">${icon('refresh')} 刷新</button><button class="button primary" id="create">${icon('plus')} 生成卡密</button></div></div><div id="page-body"></div><footer class="content-footer"><span>抖音助手 授权管理平台</span><span id="updated">数据加载中</span></footer></main></div></div>`;
  document.querySelectorAll('[data-page]').forEach((button) => button.addEventListener('click', () => navigate(button.dataset.page)));
  document.querySelector('#refresh').addEventListener('click', () => load());
  document.querySelector('#create').addEventListener('click', () => createDialog());
  document.querySelector('#logout').addEventListener('click', async () => { try { await api('logout', {}); state.user = null; state.csrf = ''; renderLogin(); } catch (error) { toast(error.message, true); } });
}
function navigate(page) { state.page = page; state.listPage = 1; state.query = ''; state.filter = ''; load(); }
function empty(title, subtitle, action = '') { return `<div class="empty">${icon('key')}<strong>${title}</strong><p>${subtitle}</p>${action}</div>`; }
async function load() {
  if (!state.user) return;
  const revision = ++state.revision;
  document.querySelectorAll('[data-page]').forEach((button) => { button.classList.toggle('selected', button.dataset.page === state.page); button.setAttribute('aria-current', button.dataset.page === state.page ? 'page' : 'false'); });
  document.querySelector('#page-title').textContent = titles[state.page][0]; document.querySelector('#page-subtitle').textContent = titles[state.page][1]; document.querySelector('#breadcrumb-title').textContent = titles[state.page][0];
  const target = document.querySelector('#page-body');
  if (!target.children.length) target.innerHTML = '<div class="loading">正在加载数据…</div>';
  const refresh = document.querySelector('#refresh'); refresh.disabled = true;
  try {
    let html;
    if (state.page === 'overview') { const [stats, cards] = await Promise.all([api('stats'), api('cards')]); html = overview(stats, cards); }
    else if (state.page === 'cards') { const result = await api(`cards?q=${encodeURIComponent(state.query)}&status=${state.filter}&page=${state.listPage}`); html = cardsPage(result); }
    else if (state.page === 'devices') html = devicesPage(await api('activations'));
    else if (state.page === 'runtime') { const result = await api('runtime-config'); if (revision !== state.revision) return; state.runtimeConfig = result; html = runtimeConfigPage(result); }
    else if (state.page === 'logs') html = logsPage(await api(`logs?page=${state.listPage}&kind=${state.logKind}`));
    else html = settingsPage(await api('settings'));
    if (revision !== state.revision || !state.user) return;
    target.innerHTML = html; bindPage();
    document.querySelector('#updated').textContent = `更新于 ${new Date().toLocaleTimeString('zh-CN', { hour12: false })}`;
  } catch (error) { if (revision === state.revision && state.user) { target.innerHTML = `<div class="error-state"><strong>暂时无法加载</strong><p>${esc(error.message)}</p><button class="button" id="retry">重新加载</button></div>`; document.querySelector('#retry').onclick = load; } }
  finally { if (refresh.isConnected) refresh.disabled = false; }
}
function overview(stats, cards) {
  const days = Array.from({ length: 14 }, (_, index) => new Date(Date.now() + (8 * 3600 - (13 - index) * 86400) * 1000).toISOString().slice(0, 10));
  const counts = days.map((day) => stats.activity.find((item) => item.day === day)?.count ?? 0), max = Math.max(1, ...counts);
  return `<section class="welcome-banner"><div><span class="eyebrow">抖音助手</span><h2>授权状态，尽在掌握。</h2><p>连接每一个设备，守护每一份体验。</p><button class="button dark" data-create>创建第一份授权 ${icon('arrow')}</button></div><div class="banner-mark" aria-hidden="true"><img src="/icon.png" alt=""></div><span class="banner-note"><i></i> 授权服务在线</span></section><div class="stats-grid">${[
    ['卡密总数', stats.total, 'key', '所有已生成的卡密', ''], ['有效授权', stats.active, 'shield', '当前处于有效期内', 'green'], ['待激活卡密', stats.unused, 'log', '等待首次激活使用', 'amber'], ['已绑定设备', stats.devices, 'device', '尚未解除绑定的设备', 'blue'],
  ].map(([title, value, symbol, note, cls]) => `<article class="stat-card"><div><span>${title}</span><span class="stat-icon ${cls}">${icon(symbol)}</span></div><strong>${value.toLocaleString()}</strong><small>${note}</small></article>`).join('')}</div><div class="overview-middle"><section class="panel activity-panel"><div class="panel-heading"><div><h2>激活趋势</h2><p>最近 14 天的激活次数</p></div><span class="period-label">最近 14 天</span></div><div class="chart"><div class="chart-lines"><span>${max}</span><span>${Math.floor(max / 2)}</span><span>0</span></div><div class="bars">${counts.map((count, index) => `<div class="bar-column" title="${days[index]}：${count} 次激活"><div class="bar" style="height:${count ? Math.max(3, count / max * 100) : 1}%" data-empty="${!count}"><span>${count}</span></div><small>${[0, 3, 6, 9, 13].includes(index) ? days[index].slice(5).replace('-', '/') : ''}</small></div>`).join('')}</div>${counts.every((count) => count === 0) ? '<span class="chart-empty">还没有激活记录，生成卡密后即可开始</span>' : ''}</div><div class="chart-summary"><span><i></i> 设备激活</span><span>24 小时内 <strong>${stats.today}</strong> 次激活</span></div></section><section class="panel service-panel"><div class="panel-heading"><div><h2>服务概况</h2><p>应用授权与验证服务</p></div><span class="service-symbol">${icon('shield')}</span></div><div class="service-state"><span class="status-dot"></span><strong>运行正常</strong><small>在线激活与授权验证已就绪</small></div><dl class="service-details"><div><dt>应用名称</dt><dd>抖音助手</dd></div><div><dt>验证方式</dt><dd>在线验证 · 签名凭证</dd></div><div><dt>设备绑定</dt><dd>按卡密配置限制</dd></div><div><dt>已到期 / 停用</dt><dd>${stats.expired} / ${stats.disabled}</dd></div></dl><button class="text-link" data-navigate="settings">查看系统设置 ${icon('arrow')}</button></section></div><section class="panel"><div class="panel-heading"><div><h2>最近生成的卡密</h2><p>新生成的卡密与最新使用状态</p></div><button class="text-link" data-navigate="cards">查看全部 ${icon('arrow')}</button></div>${cardTable(cards.items.slice(0, 5), false)}</section><section class="panel recent-panel"><div class="panel-heading"><div><h2>最近动态</h2><p>授权服务中的最新操作</p></div><button class="text-link" data-navigate="logs">全部日志 ${icon('arrow')}</button></div>${stats.recent.length ? `<div class="activity-list">${stats.recent.slice(0, 5).map((item) => `<div class="activity-item"><span class="activity-icon">${icon(item.kind === 'admin' ? 'log' : 'shield')}</span><div><strong>${esc(actions[item.action] ?? item.action)}</strong><small>${esc(item.detail || (item.device ? `设备 ${item.device.slice(0, 12)}…` : '管理控制台'))}</small></div><time>${date(item.created_at)}</time></div>`).join('')}</div>` : empty('暂无操作记录', '管理与授权事件会显示在这里。')}</section>`;
}
function cardTable(items, full = true) {
  if (!items.length) return empty('还没有卡密', '创建一批卡密，开始管理你的应用授权。', '<button class="button primary" data-create>生成卡密</button>');
  return `<div class="table-wrap"><table class="${full ? 'card-table' : ''}"><thead><tr><th>卡密</th><th>套餐</th><th>状态</th><th>绑定设备</th><th>到期时间</th>${full ? '<th>备注</th>' : ''}<th>创建时间</th>${full ? '<th class="right">操作</th>' : ''}</tr></thead><tbody>${items.map((card) => `<tr>
    <td><div class="table-key">${icon('key')}<span><strong class="mono card-code">${esc(card.masked_key)}</strong><small class="mono">编号 ${esc(card.id.slice(0, 8))}</small></span></div></td>
    <td><strong>${esc(card.plan)}</strong><small>${card.duration ? `${card.duration / 86400} 天` : '永久有效'}</small></td>
    <td>${badge(card.status)}</td><td><span class="device-count">${icon('device')} ${card.devices ?? 0}<span> / ${card.max_devices}</span></span></td>
    <td>${card.activated_at ? (card.expires_at ? date(card.expires_at, true) : '<span class="permanent">永久有效</span>') : '<span class="muted">首次激活后开始计时</span>'}</td>
    ${full ? `<td class="note-cell" title="${esc(card.notes)}">${esc(card.notes || '—')}</td>` : ''}<td class="muted">${date(card.created_at, true)}</td>
    ${full ? `<td class="right"><div class="card-actions"><button class="button compact" data-card-manage="${card.id}" data-key="${esc(card.masked_key)}" data-disabled="${card.disabled_at !== null}" data-timed="${Boolean(card.duration)}" aria-label="管理卡密 ${esc(card.masked_key)}">管理</button><button class="button compact danger-outline" data-card-action="delete" data-id="${card.id}" data-key="${esc(card.masked_key)}" aria-label="删除卡密 ${esc(card.masked_key)}">删除</button></div></td>` : ''}
  </tr>`).join('')}</tbody></table></div>`;
}
function pagination(result) { const pages = Math.max(1, Math.ceil(result.total / result.limit)); return `<div class="pagination"><span>共 ${result.total} 条记录 · 第 ${result.page} / ${pages} 页</span><div><button class="button compact" data-paginate="-1" ${result.page <= 1 ? 'disabled' : ''}>上一页</button><button class="button compact" data-paginate="1" ${result.page >= pages ? 'disabled' : ''}>下一页</button></div></div>`; }
function cardsPage(result) { return `<section class="panel"><div class="list-toolbar"><div class="tabs">${[['', '全部卡密'], ['unused', '待激活'], ['active', '使用中'], ['expired', '已到期'], ['disabled', '已停用']].map(([value, label]) => `<button data-filter="${value}" class="${state.filter === value ? 'active' : ''}">${label}</button>`).join('')}</div><form id="search-form" class="search-field">${icon('search')}<input name="query" value="${esc(state.query)}" placeholder="搜索尾号、套餐、备注…" aria-label="搜索卡密"><button type="submit" class="sr-only">搜索</button></form></div>${cardTable(result.items)}${pagination(result)}</section><div class="info-note">${icon('shield')} 完整卡密仅在生成时展示。请及时复制或导出；平台仅保存卡密哈希。</div>`; }
function devicesPage(result) {
  return `<section class="panel"><div class="panel-heading"><div><h2>绑定设备</h2><p>最近 200 个设备绑定，已解绑设备保留记录</p></div><span class="period-label">${result.items.length} 个记录</span></div>${result.items.length ? `<div class="table-wrap"><table><thead><tr><th>设备</th><th>绑定卡密</th><th>状态</th><th>首次绑定</th><th>最近验证</th><th class="right">操作</th></tr></thead><tbody>${result.items.map((item) => `<tr><td><div class="table-key">${icon('device')}<span><strong>${esc(item.label || 'iOS 设备')}</strong><small class="mono">${esc(item.device.slice(0, 20))}…</small></span></div></td><td><strong>${esc(item.plan)}</strong><small class="mono">尾号 ${esc(item.last4)}</small></td><td>${badge(item.revoked_at !== null ? 'revoked' : item.disabled_at !== null ? 'disabled' : item.expires_at && item.expires_at <= Date.now() / 1000 ? 'expired' : 'active')}</td><td class="muted">${date(item.created_at, true)}</td><td>${date(item.last_seen_at, true)}</td><td class="right">${item.revoked_at === null ? `<button class="button compact danger-outline" data-revoke="${item.id}">解绑</button>` : '<span class="muted">—</span>'}</td></tr>`).join('')}</tbody></table></div>` : empty('还没有绑定设备', '用户使用卡密激活后，设备记录会显示在这里。')}</section><div class="info-note">${icon('shield')} 解绑后，旧凭证在下次在线复验时失效；断网缓存最长保留 15 分钟。</div>`;
}
function logsPage(result) {
  return `<section class="panel"><div class="list-toolbar"><div class="tabs">${[['', '全部日志'], ['license', '激活与验证'], ['admin', '管理操作']].map(([value, label]) => `<button class="${state.logKind === value ? 'active' : ''}" data-log-kind="${value}">${label}</button>`).join('')}</div><span class="muted">保留最近 10,000 条记录</span></div>${result.items.length ? `<div class="table-wrap"><table><thead><tr><th>事件</th><th>类型</th><th>关联信息</th><th>来源 IP</th><th>时间</th></tr></thead><tbody>${result.items.map((item) => `<tr><td><span class="event-name">${icon(item.kind === 'admin' ? 'log' : 'shield')}${esc(actions[item.action] ?? item.action)}</span></td><td><span class="type-label">${item.kind === 'admin' ? '管理操作' : '授权验证'}</span></td><td><strong>${esc(item.detail || '—')}</strong>${item.device ? `<small class="mono">设备 ${esc(item.device.slice(0, 16))}…</small>` : item.card_id ? `<small class="mono">卡密 ${esc(item.card_id.slice(0, 8))}</small>` : ''}</td><td class="mono muted">${esc(item.ip || '本机')}</td><td class="muted">${date(item.created_at, true)}</td></tr>`).join('')}</tbody></table></div>` : empty('暂无日志', '操作与验证记录会显示在这里。')}${pagination(result)}</section>`;
}
function settingsPage(config) {
  return `<div class="settings-grid"><section class="panel"><div class="panel-heading"><div><h2>服务连接</h2><p>插件与验证服务的连接信息</p></div>${icon('shield')}</div><dl class="settings-details"><div><dt>应用</dt><dd>${esc(config.product)}</dd></div><div><dt>平台地址</dt><dd class="mono">${esc(config.publicUrl)}</dd></div><div><dt>激活接口</dt><dd class="mono">POST /api/v1/activate</dd></div><div><dt>验证接口</dt><dd class="mono">POST /api/v1/verify</dd></div><div><dt>在线复验间隔</dt><dd>${config.heartbeatSeconds / 60} 分钟</dd></div><div><dt>断网缓存上限</dt><dd>${config.leaseSeconds / 60} 分钟，且不超过卡密到期时间</dd></div><div><dt>签名算法</dt><dd>RSA-2048 / SHA-256</dd></div><div><dt>数据存储</dt><dd>SQLite · 持久化存储</dd></div></dl><div class="settings-footer">${icon('check')} 验证凭证包含设备码、随机数与有效期</div></section><section class="panel"><div class="panel-heading"><div><h2>管理员账户</h2><p>当前登录：${esc(config.username)}</p></div>${icon('settings')}</div><form id="password-form" class="settings-form"><label>当前密码<input type="password" name="currentPassword" autocomplete="current-password" required></label><label>新密码<input type="password" name="newPassword" autocomplete="new-password" minlength="12" maxlength="128" required placeholder="至少 12 个字符"></label><label>确认新密码<input type="password" name="confirmPassword" autocomplete="new-password" minlength="12" maxlength="128" required></label><div class="form-error" role="alert"></div><button class="button primary" type="submit">更新密码</button><p class="muted">密码更新后，所有管理员会话将退出。</p></form></section></div>`;
}
function bindPage() {
  document.querySelector('#runtime-config-form')?.addEventListener('submit', publishRuntimeConfig);
  document.querySelectorAll('[data-config-rollback]').forEach((button) => button.onclick = () => {
    const revision = Number(button.dataset.configRollback), expected = state.runtimeConfig?.current?.revision ?? 0;
    confirmDialog('回滚配置', `将历史版本 ${revision} 的内容重新发布为版本 ${expected + 1}，保留原历史记录并重新计算有效期。`, async () => {
      await api('runtime-config/rollback', { revision, expected_revision: expected }); toast('回滚已发布为新版本'); await load();
    });
  });
  document.querySelectorAll('[data-config-inspect]').forEach((button) => button.onclick = () => {
    const item = state.runtimeConfig?.history.find((entry) => entry.revision === Number(button.dataset.configInspect));
    if (!item) return;
    modal(`配置版本 ${item.revision}`, `${item.min_version} 至 ${item.max_version || '后续兼容版本'} · ${date(item.issued_at, true)}`, `<div class="runtime-inspect">${runtimeSummary(item.content)}</div><div class="modal-actions"><button class="button" data-cancel>关闭</button></div>`);
  });
  document.querySelectorAll('[data-create]').forEach((button) => button.onclick = createDialog);
  document.querySelectorAll('[data-navigate]').forEach((button) => button.onclick = () => navigate(button.dataset.navigate));
  document.querySelectorAll('[data-filter]').forEach((button) => button.onclick = () => { state.filter = button.dataset.filter; state.listPage = 1; load(); });
  document.querySelectorAll('[data-log-kind]').forEach((button) => button.onclick = () => { state.logKind = button.dataset.logKind; state.listPage = 1; load(); });
  document.querySelectorAll('[data-paginate]').forEach((button) => button.onclick = () => { state.listPage += Number(button.dataset.paginate); load(); });
  document.querySelector('#search-form')?.addEventListener('submit', (event) => { event.preventDefault(); state.query = new FormData(event.currentTarget).get('query'); state.listPage = 1; load(); });
  document.querySelectorAll('[data-card-manage]').forEach((button) => button.onclick = () => cardManageDialog(button.dataset));
  document.querySelectorAll('[data-card-action]').forEach((button) => button.onclick = () => cardActionDialog(button.dataset.id, button.dataset.cardAction, button.dataset.key));
  document.querySelectorAll('[data-revoke]').forEach((button) => button.onclick = () => confirmDialog('解除设备绑定', '解绑后，此设备的旧激活凭证将失效，同时释放一个设备名额。', async () => { await api(`activations/${button.dataset.revoke}/revoke`, {}); toast('设备已解绑'); load(); }));
  document.querySelector('#password-form')?.addEventListener('submit', async (event) => {
    event.preventDefault(); const form = event.currentTarget, input = Object.fromEntries(new FormData(form));
    if (input.newPassword !== input.confirmPassword) { form.querySelector('.form-error').textContent = '两次输入的新密码不一致'; return; }
    const button = form.querySelector('button'); button.disabled = true;
    try { await api('password', input); state.user = null; state.csrf = ''; renderLogin(); toast('密码已修改，请重新登录'); }
    catch (error) { form.querySelector('.form-error').textContent = error.message; }
    finally { button.disabled = false; }
  });
}
const runtimeTexts = [
  ['quick_menu.title', '作品工具标题', '作品工具'],
  ['quick_menu.subtitle', '作品工具副标题', '选择操作'],
  ['quick_menu.unavailable', '无作品提示', '当前页面没有可操作的作品'],
];
const runtimeNumbers = [
  ['quick_menu.dimmer', '作品工具背景遮罩', 0.40, 0.75, 0.52],
  ['quick_menu.surface_dark', '作品工具深色底色', 0.85, 1.0, 0.94],
  ['quick_menu.surface_light', '作品工具浅色底色', 0.85, 1.0, 0.96],
  ['comment.surface_regular', '评论区模糊玻璃底色', 0.65, 0.95, 0.80],
  ['comment.surface_clear', '评论区清透玻璃底色', 0.45, 0.85, 0.68],
];
function runtimeSummary(content) {
  const rows = [...runtimeTexts.map(([key, label]) => [label, content.texts[key] ?? '使用插件内置文字']),
    ...runtimeNumbers.map(([key, label]) => [label, content.defaults[key] ?? '使用插件内置参数']),
    ['过滤关键词', content.rules['filter.keywords']?.join('、') || '无附加关键词']];
  return `<dl class="settings-details">${rows.map(([label, value]) => `<div><dt>${esc(label)}</dt><dd>${esc(value)}</dd></div>`).join('')}</dl>`;
}
function runtimeConfigPage({ current, history }) {
  const content = current?.content ?? { texts: {}, defaults: {}, rules: {} };
  const expired = current && current.expires_at <= Date.now() / 1000;
  return `<section class="panel"><div class="panel-heading"><div><h2>${current ? `当前发布 · 版本 ${current.revision}` : '尚未发布配置'}</h2><p>${current ? `${expired ? '已到期，客户端使用内置配置' : '有效至 ' + date(current.expires_at, true)} · 最低插件版本 ${esc(current.min_version)}` : '客户端继续使用内置配置，填写并发布后才会有可获取的版本。'}</p></div><span class="period-label">${current ? expired ? '已到期' : '已签名' : '未发布'}</span></div><div class="runtime-note">配置仅对主动开启热更新的有效授权客户端生效。过滤关键词还需要用户单独启用规则。留空文字或参数使用内置值；空关键词列表清除附加规则。</div></section>
  <section class="panel"><div class="panel-heading"><div><h2>编辑下一版本</h2><p>仅支持以下字段，发布不会修改插件代码、账号或任意偏好设置。</p></div></div><form id="runtime-config-form" class="settings-form runtime-form"><fieldset><legend>界面文字</legend><div class="form-grid">${runtimeTexts.map(([key, label, fallback]) => `<label>${label}<input name="text:${key}" maxlength="80" value="${esc(content.texts[key] ?? '')}" placeholder="内置：${esc(fallback)}"></label>`).join('')}</div></fieldset><fieldset><legend>显示参数</legend><div class="form-grid">${runtimeNumbers.map(([key, label, min, max, fallback]) => `<label>${label}<input name="number:${key}" type="number" step="0.01" min="${min}" max="${max}" value="${esc(content.defaults[key] ?? '')}" placeholder="内置 ${fallback} · 范围 ${min}–${max}"><small>范围 ${min}–${max}，越大越不透明</small></label>`).join('')}</div></fieldset><fieldset><legend>可选过滤规则</legend><label>关键词，每行一项<textarea name="keywords" rows="5" maxlength="2050" placeholder="最多 50 项，每项最多 40 字">${esc((content.rules['filter.keywords'] ?? []).join('\n'))}</textarea></label><small>不会代替用户开启过滤规则；不填写表示清除本次附加关键词。</small></fieldset><fieldset><legend>发布范围与有效期</legend><div class="form-grid"><label>最低插件版本<input name="min_version" value="${esc(current?.min_version ?? '0.8.18')}" pattern="[0-9]{1,4}\\.[0-9]{1,4}\\.[0-9]{1,4}" required></label><label>最高插件版本（选填）<input name="max_version" value="${esc(current?.max_version ?? '')}" placeholder="留空表示无上限"></label><label>有效天数<input name="ttl_days" type="number" min="1" max="30" value="${current ? (current.expires_at - current.issued_at) / 86400 : 7}" required></label><label>发布说明<input name="note" maxlength="200" placeholder="例如：提高浅色视频下的文字可读性"></label></div></fieldset><div class="form-error" role="alert"></div><button class="button primary" type="submit">${icon('check')} 发布版本 ${(current?.revision ?? 0) + 1}</button><span class="runtime-expected">基于版本 ${current?.revision ?? 0}；发布冲突时需刷新核对。</span></form></section>
  <section class="panel"><div class="panel-heading"><div><h2>发布历史</h2><p>历史内容保持不变；回滚会发布新的更高序号。</p></div></div>${history.length ? `<div class="table-wrap"><table><thead><tr><th>版本</th><th>发布 / 到期</th><th>适用插件版本</th><th>发布说明</th><th>操作</th></tr></thead><tbody>${history.map((item) => `<tr><td><strong>版本 ${item.revision}</strong><small>${esc(item.created_by)}${item.rollback_from ? ` · 来自 ${item.rollback_from}` : ''}</small></td><td>${date(item.issued_at, true)}<small>至 ${date(item.expires_at, true)}</small></td><td>${esc(item.min_version)} – ${esc(item.max_version || '不限')}</td><td class="note-cell">${esc(item.note || '—')}</td><td><div class="card-actions"><button class="button compact" data-config-inspect="${item.revision}">查看内容</button><button class="button compact" data-config-rollback="${item.revision}">回滚为新版本</button></div></td></tr>`).join('')}</tbody></table></div>` : empty('暂无发布历史', '发布后可在这里查看内容并回滚。')}</section>`;
}
async function publishRuntimeConfig(event) {
  event.preventDefault();
  const form = event.currentTarget, fields = new FormData(form), error = form.querySelector('.form-error');
  const content = { texts: {}, defaults: {}, rules: {} };
  for (const [key] of runtimeTexts) { const value = fields.get(`text:${key}`).trim(); if (value) content.texts[key] = value; }
  for (const [key] of runtimeNumbers) { const value = fields.get(`number:${key}`).trim(); if (value) content.defaults[key] = Number(value); }
  content.rules['filter.keywords'] = fields.get('keywords').split(/\r?\n/).map((value) => value.trim()).filter(Boolean);
  const input = { content, min_version: fields.get('min_version').trim(), max_version: fields.get('max_version').trim(),
    ttl_days: Number(fields.get('ttl_days')), expected_revision: state.runtimeConfig?.current?.revision ?? 0, note: fields.get('note').trim() };
  const button = form.querySelector('[type=submit]'); button.disabled = true; error.textContent = '';
  try { await api('runtime-config', input); toast('配置已签名并发布'); await load(); }
  catch (failure) { error.textContent = failure.message; }
  finally { button.disabled = false; }
}
function closeModal() { modalRoot.innerHTML = ''; document.body.style.overflow = ''; document.removeEventListener('keydown', modalKey); if (modalRoot.returnFocus?.isConnected) modalRoot.returnFocus.focus(); }
function modalKey(event) {
  if (event.key === 'Escape' && !modalRoot.querySelector('[data-pending]')) closeModal();
  if (event.key === 'Tab') {
    const focusable = [...modalRoot.querySelectorAll('button:not(:disabled),input,select,textarea,a[href]')].filter((item) => item.offsetParent !== null);
    const first = focusable[0], last = focusable.at(-1);
    if (event.shiftKey && document.activeElement === first) { event.preventDefault(); last?.focus(); }
    else if (!event.shiftKey && document.activeElement === last) { event.preventDefault(); first?.focus(); }
  }
}
function modal(title, subtitle, content) {
  modalRoot.returnFocus = document.activeElement;
  modalRoot.innerHTML = `<div class="modal-backdrop"><section class="modal" role="dialog" aria-modal="true" aria-labelledby="modal-title"><div class="modal-heading"><div><h2 id="modal-title">${esc(title)}</h2><p>${esc(subtitle)}</p></div><button class="icon-button" data-close aria-label="关闭">${icon('close')}</button></div>${content}</section></div>`;
  document.body.style.overflow = 'hidden'; document.addEventListener('keydown', modalKey);
  modalRoot.querySelector('[data-close]').onclick = () => { if (!modalRoot.querySelector('[data-pending]')) closeModal(); };
  modalRoot.querySelectorAll('[data-cancel]').forEach((button) => button.onclick = closeModal);
  modalRoot.querySelector('input,button')?.focus();
}
function createDialog() {
  modal('生成卡密', '卡密将在首次激活时开始计算有效期。', `<form id="create-form" class="modal-form"><label>套餐<select name="preset"><option value="30">月卡 · 30 天</option><option value="7">周卡 · 7 天</option><option value="90">季卡 · 90 天</option><option value="365">年卡 · 365 天</option><option value="0">永久卡</option><option value="custom">自定义套餐</option></select></label><div class="form-grid"><label>套餐名称<input name="plan" value="月卡" required maxlength="40"></label><label>有效天数 <span class="muted">0 为永久</span><input name="days" type="number" value="30" min="0" max="36500" required></label><label>生成数量<input name="count" type="number" min="1" max="100" value="10" required></label><label>每张卡可绑定设备<input name="maxDevices" type="number" min="1" max="20" value="1" required></label></div><label>备注 <span class="muted">选填</span><input name="notes" maxlength="200" placeholder="例如：十二月用户续费"></label><div class="form-error" role="alert"></div><div class="modal-actions"><button class="button" type="button" data-cancel>取消</button><button class="button primary" type="submit">${icon('plus')} 生成卡密</button></div></form>`);
  const form = document.querySelector('#create-form');
  form.elements.preset.onchange = (event) => { const value = event.target.value; if (value === 'custom') return; form.elements.days.value = value; form.elements.plan.value = ({ 0: '永久卡', 7: '周卡', 30: '月卡', 90: '季卡', 365: '年卡' })[value]; };
  form.onsubmit = async (event) => {
    event.preventDefault(); const button = form.querySelector('[type=submit]'); button.disabled = true; button.dataset.pending = 'true';
    const input = Object.fromEntries(new FormData(form)); ['days', 'count', 'maxDevices'].forEach((key) => input[key] = Number(input[key])); delete input.preset;
    try { const result = await api('cards', input); generatedDialog(result.items); load(); }
    catch (error) { form.querySelector('.form-error').textContent = error.message; }
    finally { button.disabled = false; delete button.dataset.pending; }
  };
}
async function copyText(text) {
  if (navigator.clipboard && window.isSecureContext) { await navigator.clipboard.writeText(text); return; }
  const input = document.createElement('textarea'); input.value = text; input.style.position = 'fixed'; input.style.opacity = '0'; document.body.append(input); input.select();
  const copied = document.execCommand('copy'); input.remove(); if (!copied) throw new Error('复制失败，请手动选择文本复制');
}
function generatedDialog(items) {
  modal('卡密已生成', `共 ${items.length} 张。完整卡密仅在此展示，请及时保存。`, `<div class="generated-note">${icon('shield')} 关闭窗口后将无法再次查看完整卡密。</div><textarea class="generated-codes mono" aria-label="生成的卡密" readonly>${items.map((item) => esc(item.code)).join('\n')}</textarea><div class="modal-actions"><button class="button" id="download-cards">${icon('download')} 导出 CSV</button><button class="button primary" id="copy-cards">${icon('copy')} 复制全部卡密</button></div>`);
  document.querySelector('#copy-cards').onclick = async () => { try { await copyText(items.map((item) => item.code).join('\n')); toast('卡密已复制'); } catch (error) { toast(error.message, true); } };
  document.querySelector('#download-cards').onclick = () => {
    const cell = (value) => `"${String(value ?? '').replace(/^[=+\-@]/, "'$&").replaceAll('"', '""')}"`;
    const csv = '\uFEFF' + [['卡密', '套餐', '有效天数', '设备数'], ...items.map((item) => [item.code, item.plan, item.duration / 86400 || '永久', item.max_devices])].map((row) => row.map(cell).join(',')).join('\r\n');
    const url = URL.createObjectURL(new Blob([csv], { type: 'text/csv;charset=utf-8' })); const link = document.createElement('a'); link.href = url; link.download = `抖音助手-卡密-${new Date().toISOString().slice(0, 10)}.csv`; link.click(); setTimeout(() => URL.revokeObjectURL(url), 1000); toast('卡密已导出');
  };
}
function confirmDialog(title, subtitle, callback, field = '', danger = false) {
  modal(title, subtitle, `<form id="confirm-form" class="modal-form">${field}<div class="form-error" role="alert"></div><div class="modal-actions"><button class="button" type="button" data-cancel>取消</button><button class="button ${danger ? 'danger' : 'primary'}" type="submit">确认${esc(title)}</button></div></form>`);
  document.querySelector('#confirm-form').onsubmit = async (event) => {
    event.preventDefault(); const form = event.currentTarget, button = form.querySelector('[type=submit]'); button.disabled = true; button.dataset.pending = 'true';
    try { await callback(Object.fromEntries(new FormData(form))); closeModal(); }
    catch (error) { form.querySelector('.form-error').textContent = error.message; }
    finally { button.disabled = false; delete button.dataset.pending; }
  };
}
function cardManageDialog({ cardManage: id, key, disabled, timed }) {
  const options = [[disabled === 'true' ? 'enable' : 'disable', disabled === 'true' ? '启用卡密' : '停用卡密', disabled === 'true' ? '恢复激活与在线验证' : '暂停此卡密的激活与验证']];
  if (timed === 'true') options.push(['extend', '卡密续期', '延长此卡密的可用时间']);
  options.push(['reset_devices', '重置设备绑定', '解除全部绑定，释放设备名额']);
  modal('管理卡密', key, `<div class="card-management">${options.map(([action, title, description]) => `<button class="card-management-action" data-manage-action="${action}"><strong>${title}</strong><small>${description}</small></button>`).join('')}</div>`);
  modalRoot.querySelectorAll('[data-manage-action]').forEach((button) => button.onclick = () => { closeModal(); cardActionDialog(id, button.dataset.manageAction, key); });
}
function cardActionDialog(id, action, key = '') {
  const messages = { disable: ['停用卡密', '停用后，卡密无法激活，已有设备将在下次在线复验时停用。'], enable: ['启用卡密', '恢复此卡密的激活与验证，原有效期保持不变。'], reset_devices: ['重置设备绑定', '解除此卡密的全部设备绑定，用户需要重新输入卡密激活。'], extend: ['卡密续期', '使用中的卡密从到期时间或当前时间延长；待激活卡密增加可用天数。'], delete: ['删除卡密', '卡密及设备绑定将永久删除，无法恢复。已激活设备在下次联网复验时失效，离线凭证最多保留 15 分钟。'] };
  const field = (key ? `<div class="confirmation-card mono">${esc(key)}</div>` : '') + (action === 'extend' ? '<label>续期天数<input type="number" name="days" value="30" min="1" max="36500" required></label>' : '');
  confirmDialog(...messages[action], async (input) => {
    await api(`cards/${id}/${action}`, action === 'extend' ? { days: Number(input.days) } : {});
    if (action === 'delete' && document.querySelectorAll('[data-card-manage]').length === 1 && state.listPage > 1) state.listPage -= 1;
    toast(action === 'delete' ? '卡密已删除' : '操作已完成'); await load();
  }, field, action === 'delete');
}
try { const session = await api('session'); state.user = session.username; state.csrf = session.csrf; renderShell(); await load(); }
catch { renderLogin(); }
