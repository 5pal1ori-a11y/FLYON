// Picko 관리자 페이지 — 의존성 없는 바닐라 JS (ES module).
// API 에서 받은 문자열은 전부 textContent/TextNode 로만 DOM 에 넣는다(innerHTML 사용 안 함).

const API = '/api/v1';
const SVG_NS = 'http://www.w3.org/2000/svg';
const PAGE_SIZE = 50;

// ── DOM 도우미 ─────────────────────────────────────────────────────────
function append(parent, kids) {
  for (const kid of kids) {
    if (kid === null || kid === undefined || kid === false) continue;
    if (Array.isArray(kid)) append(parent, kid);
    else parent.append(kid instanceof Node ? kid : document.createTextNode(String(kid)));
  }
  return parent;
}

/** h('div', {class:'x', onclick: fn, dataset:{a:1}}, ...children) — 문자열 자식은 항상 텍스트 노드. */
function h(tag, props, ...kids) {
  const el = document.createElement(tag);
  for (const [key, value] of Object.entries(props || {})) {
    if (value === null || value === undefined || value === false) continue;
    if (key === 'class') el.className = value;
    else if (key === 'dataset') Object.assign(el.dataset, value);
    else if (key.startsWith('on')) el.addEventListener(key.slice(2), value);
    else if (key in el && key !== 'list' && key !== 'form') el[key] = value;
    else el.setAttribute(key, value === true ? '' : value);
  }
  return append(el, kids);
}

function svg(tag, attrs, ...kids) {
  const el = document.createElementNS(SVG_NS, tag);
  for (const [key, value] of Object.entries(attrs || {})) el.setAttribute(key, value);
  return append(el, kids);
}

const clear = (el) => { el.replaceChildren(); return el; };

// ── 포맷 ───────────────────────────────────────────────────────────────
const dateFmt = new Intl.DateTimeFormat('ko-KR', {
  timeZone: 'Asia/Seoul', year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', second: '2-digit', hour12: false,
});

function fmtDate(value) {
  if (!value) return '-';
  let text = String(value);
  if (/^\d{4}-\d{2}-\d{2}T[\d:.]+$/.test(text)) text += 'Z'; // 시간대 없는 값은 UTC 로 본다
  const date = new Date(text);
  if (Number.isNaN(date.getTime())) return String(value);
  const p = Object.fromEntries(dateFmt.formatToParts(date).map((x) => [x.type, x.value]));
  return `${p.year}-${p.month}-${p.day} ${p.hour === '24' ? '00' : p.hour}:${p.minute}:${p.second}`;
}
const fmtNum = (value) => (value === null || value === undefined ? '-' : Number(value).toLocaleString('ko-KR'));
const fmtMoney = (value) => (value === null || value === undefined ? '-' : `${Math.round(Number(value)).toLocaleString('ko-KR')}원`);
const fmtMs = (value) => (value === null || value === undefined ? '-' : `${fmtNum(value)}ms`);
const dash = (value) => (value === null || value === undefined || value === '' ? '-' : String(value));

// ── 세션·API ───────────────────────────────────────────────────────────
const session = {
  get access() { return sessionStorage.getItem('picko_admin_access'); },
  get refresh() { return sessionStorage.getItem('picko_admin_refresh'); },
  get user() { try { return JSON.parse(sessionStorage.getItem('picko_admin_user') || 'null'); } catch { return null; } },
  save(tokens) {
    sessionStorage.setItem('picko_admin_access', tokens.access_token);
    sessionStorage.setItem('picko_admin_refresh', tokens.refresh_token);
    if (tokens.user) sessionStorage.setItem('picko_admin_user', JSON.stringify(tokens.user));
  },
  clear() { ['access', 'refresh', 'user'].forEach((k) => sessionStorage.removeItem(`picko_admin_${k}`)); },
};

class ApiFailure extends Error {
  constructor(status, code, message) { super(message); this.status = status; this.code = code; }
}

async function rawRequest(method, path, body, token) {
  const headers = {};
  if (body !== undefined) headers['Content-Type'] = 'application/json';
  if (token) headers.Authorization = `Bearer ${token}`;
  let response;
  try {
    response = await fetch(API + path, { method, headers, body: body === undefined ? undefined : JSON.stringify(body) });
  } catch {
    throw new ApiFailure(0, 'network_error', '서버에 연결할 수 없어요. 네트워크 상태를 확인해 주세요.');
  }
  if (response.status === 204) return null;
  let data = null;
  try { data = await response.json(); } catch { /* 본문 없음 */ }
  if (!response.ok) {
    const err = data && data.error;
    throw new ApiFailure(response.status, (err && err.code) || 'http_error', (err && err.message) || `요청에 실패했어요. (HTTP ${response.status})`);
  }
  return data;
}

let refreshing = null; // refresh 토큰은 1회용이라 동시에 한 번만 갱신한다
function refreshTokens() {
  if (!refreshing) {
    const token = session.refresh;
    refreshing = (async () => {
      if (!token) return false;
      try {
        session.save(await rawRequest('POST', '/auth/refresh', { refresh_token: token }));
        return true;
      } catch {
        return false;
      }
    })().finally(() => { refreshing = null; });
  }
  return refreshing;
}

async function api(method, path, body) {
  try {
    return await rawRequest(method, path, body, session.access);
  } catch (err) {
    if (err.status !== 401) throw err;
    if (await refreshTokens()) return rawRequest(method, path, body, session.access);
    session.clear();
    renderLogin('로그인이 만료됐어요. 다시 로그인해 주세요.');
    throw new ApiFailure(401, 'session_expired', '로그인이 만료됐어요. 다시 로그인해 주세요.');
  }
}

function query(params) {
  const usp = new URLSearchParams();
  for (const [key, value] of Object.entries(params)) {
    if (value !== null && value !== undefined && value !== '' && value !== false) usp.set(key, value);
  }
  const text = usp.toString();
  return text ? `?${text}` : '';
}

// ── 토스트·대화상자 ────────────────────────────────────────────────────
function toast(message, kind) {
  const el = h('div', { class: `toast${kind === 'error' ? ' error' : ''}`, role: kind === 'error' ? 'alert' : 'status' }, message);
  document.getElementById('toasts').append(el);
  setTimeout(() => el.remove(), kind === 'error' ? 6000 : 3000);
}
const toastError = (err) => { if (err.code !== 'session_expired') toast(err.message || '요청에 실패했어요.', 'error'); };

function openDialog({ title, body, actions, narrow }) {
  const dialog = h('dialog', { class: narrow ? 'narrow' : '' });
  const close = () => { dialog.close(); };
  dialog.addEventListener('close', () => dialog.remove());
  append(dialog, [
    h('div', { class: 'dlg-head' }, title),
    h('div', { class: 'dlg-body' }, body),
    h('div', { class: 'dlg-foot' }, actions(close)),
  ]);
  document.body.append(dialog);
  dialog.showModal();
  return { dialog, close };
}

function confirmDialog(title, message, { confirmLabel = '확인', danger = false } = {}) {
  return new Promise((resolve) => {
    let answer = false;
    const { dialog } = openDialog({
      title, narrow: true, body: h('p', null, message),
      actions: (close) => [
        h('button', { class: 'btn secondary', type: 'button', onclick: close }, '취소'),
        h('button', { class: `btn${danger ? ' danger' : ''}`, type: 'button', dataset: { confirm: '1' }, onclick: () => { answer = true; close(); } }, confirmLabel),
      ],
    });
    dialog.addEventListener('close', () => resolve(answer));
  });
}

async function busy(button, fn) {
  button.disabled = true;
  try { return await fn(); } finally { button.disabled = false; }
}

// ── 공통 UI 조각 ───────────────────────────────────────────────────────
const badge = (text, kind) => h('span', { class: `badge ${kind || ''}` }, text);
const boolBadge = (value, yes = '예', no = '아니오') => badge(value ? yes : no, value ? 'ok' : '');

function stateBox(kind, message, onRetry) {
  return h('div', { class: `state ${kind}` }, h('div', null, message),
    onRetry ? h('button', { class: 'btn secondary small', type: 'button', onclick: onRetry }, '다시 시도') : null);
}

function switchInput(checked, onChange, label, disabled) {
  const input = h('input', { type: 'checkbox', checked: !!checked, disabled: !!disabled });
  if (onChange) input.addEventListener('change', () => onChange(input.checked, input));
  return { el: h('label', { class: 'switch' }, input, label ? h('span', null, label) : null), input };
}

function field(label, control, hint) {
  return h('div', { class: 'field' }, h('label', null, label, control.id ? null : null), control, hint ? h('div', { class: 'hint' }, hint) : null);
}
function textInput(value, props) {
  return h('input', { class: 'input', type: 'text', value: value === null || value === undefined ? '' : String(value), ...props });
}
function numberInput(value, props) {
  return h('input', { class: 'input', type: 'number', min: '0', step: '1', value: value === null || value === undefined ? '' : String(value), ...props });
}
function selectInput(options, value, props) {
  const el = h('select', { class: 'input', ...props }, options.map(([v, label]) => h('option', { value: String(v) }, label)));
  el.value = String(value === null || value === undefined ? '' : value);
  return el;
}
function readInt(input, label) {
  const value = Number(input.value);
  if (input.value.trim() === '' || !Number.isInteger(value) || value < 0) throw new Error(`${label}: 0 이상의 정수를 입력해 주세요.`);
  return value;
}

/** columns: [{title, cls, render(row) → Node|string}] */
function buildTable(columns, rows) {
  return h('table', null,
    h('thead', null, h('tr', null, columns.map((c) => h('th', { class: c.cls && c.cls.includes('num') ? 'num' : '' }, c.title)))),
    h('tbody', null, rows.map((row) => h('tr', null, columns.map((c) => h('td', { class: c.cls || '' }, c.render(row)))))));
}

/**
 * 로딩/빈/오류 상태와 limit·offset 페이지 이동을 갖춘 표.
 * load(limit, offset) → rows. API 가 전체 개수를 주지 않아서 "받은 행 수 == limit" 이면 다음 페이지가 있다고 본다.
 */
function dataTable({ load, columns, empty = '표시할 내용이 없어요.', paged = true, limit = PAGE_SIZE, free = false }) {
  const wrap = h('div', { class: `table-wrap${free ? ' free' : ''}` });
  const pager = h('div', { class: 'pager' });
  const el = h('div', null, wrap, pager);
  let offset = 0;
  let seq = 0;

  async function reload(resetOffset) {
    if (resetOffset) offset = 0;
    const mine = ++seq;
    clear(wrap).append(stateBox('loading', '불러오는 중…'));
    clear(pager);
    try {
      const rows = await load(limit, offset);
      if (mine !== seq) return;
      if (!rows.length && offset > 0) { offset = Math.max(0, offset - limit); return reload(); }
      clear(wrap).append(rows.length ? buildTable(columns, rows) : stateBox('empty', empty));
      if (paged && (offset > 0 || rows.length === limit)) {
        append(pager, [
          h('span', null, `${fmtNum(offset + 1)}–${fmtNum(offset + rows.length)}번째`),
          h('button', { class: 'btn secondary small', type: 'button', disabled: offset === 0, onclick: () => { offset = Math.max(0, offset - limit); reload(); } }, '이전'),
          h('button', { class: 'btn secondary small', type: 'button', disabled: rows.length < limit, onclick: () => { offset += limit; reload(); } }, '다음'),
        ]);
      }
    } catch (err) {
      if (mine !== seq || err.code === 'session_expired') return;
      clear(wrap).append(stateBox('error', err.message, () => reload()));
    }
    return undefined;
  }
  return { el, reload };
}

/** 한 번 불러와 그리는 영역(로딩/오류 상태 포함). render(data) → Node */
function asyncBlock(load, render) {
  const el = h('div');
  let seq = 0;
  async function reload() {
    const mine = ++seq;
    clear(el).append(stateBox('loading', '불러오는 중…'));
    try {
      const data = await load();
      if (mine !== seq) return;
      clear(el).append(render(data));
    } catch (err) {
      if (mine !== seq || err.code === 'session_expired') return;
      clear(el).append(stateBox('error', err.message, reload));
    }
  }
  return { el, reload };
}

function pageHead(title, desc, ...actions) {
  return h('div', { class: 'page-head' }, h('div', null, h('h1', null, title), desc ? h('p', { class: 'desc' }, desc) : null), h('div', { class: 'row' }, actions));
}
function section(title, ...kids) {
  return h('section', { class: 'section' }, h('div', { class: 'section-head' }, h('h2', null, title)), kids);
}
const refreshButton = (onClick) => h('button', { class: 'btn secondary', type: 'button', onclick: onClick }, '새로고침');

function debounce(fn, ms = 300) {
  let timer;
  return (...args) => { clearTimeout(timer); timer = setTimeout(() => fn(...args), ms); };
}

/** 세로 막대 차트(inline SVG). items: [{label, parts: [{value, color, name}]}] */
function barChart(items, { height = 200 } = {}) {
  const width = 720;
  const pad = { top: 24, bottom: 28, left: 8, right: 8 };
  const innerH = height - pad.top - pad.bottom;
  const max = Math.max(1, ...items.map((it) => it.parts.reduce((sum, p) => sum + p.value, 0)));
  const slot = (width - pad.left - pad.right) / Math.max(items.length, 1);
  const barW = Math.min(48, slot * 0.6);
  const root = svg('svg', { class: 'chart', viewBox: `0 0 ${width} ${height}`, role: 'img', 'aria-label': '막대 차트' });
  root.append(svg('line', { x1: pad.left, x2: width - pad.right, y1: height - pad.bottom + 0.5, y2: height - pad.bottom + 0.5, stroke: '#e4e4e4' }));
  items.forEach((item, index) => {
    const cx = pad.left + slot * index + slot / 2;
    const total = item.parts.reduce((sum, p) => sum + p.value, 0);
    let y = height - pad.bottom;
    for (const part of item.parts) {
      if (!part.value) continue;
      const barH = (part.value / max) * innerH;
      y -= barH;
      root.append(svg('rect', { x: cx - barW / 2, y, width: barW, height: Math.max(barH - 1, 1), rx: 2, fill: part.color },
        svg('title', null, `${item.label} ${part.name}: ${fmtNum(part.value)}`)));
    }
    root.append(svg('text', { x: cx, y: y - 6, 'text-anchor': 'middle', class: 'val' }, fmtNum(total)));
    if (items.length <= 16 || index % Math.ceil(items.length / 12) === 0) {
      root.append(svg('text', { x: cx, y: height - 8, 'text-anchor': 'middle' }, item.label));
    }
  });
  return root;
}
function legend(entries) {
  return h('div', { class: 'legend' }, entries.map(([name, color]) => h('span', null, h('i', { style: `background:${color}` }), name)));
}

// ── 1. 대시보드 ────────────────────────────────────────────────────────
const AI_KINDS = ['ai', 'voice', 'image'];

function lastDays(count) {
  const days = [];
  const now = Date.now();
  for (let i = count - 1; i >= 0; i -= 1) days.push(new Date(now - i * 86400000).toISOString().slice(0, 10));
  return days;
}

function viewDashboard(root) {
  const stat = (label, value, sub) => h('div', { class: 'card stat' }, h('div', { class: 'label' }, label), h('div', { class: 'value' }, value), sub ? h('div', { class: 'sub' }, sub) : null);
  const statusItem = (label, node) => h('div', { class: 'status-item' }, h('span', null, label), node);
  const conn = (value) => (value === 'connected' ? badge('연결됨', 'ok') : badge(value === 'not_configured' ? '미설정' : dash(value), 'warn'));

  const block = asyncBlock(() => api('GET', '/admin/dashboard'), (d) => {
    const dayKeys = [...new Set([...lastDays(7), ...d.searches_by_day.map((x) => x.day)])].sort();
    const items = dayKeys.map((day) => {
      const rows = d.searches_by_day.filter((x) => x.day === day);
      const ai = rows.filter((x) => AI_KINDS.includes(x.kind)).reduce((s, x) => s + x.count, 0);
      const normal = rows.filter((x) => !AI_KINDS.includes(x.kind)).reduce((s, x) => s + x.count, 0);
      return { label: day.slice(5), parts: [{ value: normal, color: '#111', name: '일반 검색' }, { value: ai, color: '#a8a8a8', name: 'AI 검색' }] };
    });
    const env = d.system.environment;
    return h('div', null,
      h('div', { class: 'cards' },
        stat('전체 사용자', fmtNum(d.users.total), `최근 24시간 신규 ${fmtNum(d.users.new_24h)}명`),
        stat('검색 (24시간)', fmtNum(d.searches.last_24h), `AI ${fmtNum(d.searches.ai_24h)}건 · 실패 ${fmtNum(d.searches.failed_24h)}건`),
        stat('저장된 상품', fmtNum(d.catalog.products), `판매처 가격 ${fmtNum(d.catalog.offers)}건`),
        stat('찜', fmtNum(d.wishlists)),
        stat('활성 가격 알림', fmtNum(d.active_alerts)),
        stat('제휴 클릭 (24시간)', fmtNum(d.clicks_24h)),
        stat('미해결 데이터 오류', fmtNum(d.open_issues))),
      section('시스템 상태', h('div', { class: 'status-list' },
        statusItem('실행 환경', badge(dash(env), env === 'production' ? 'ok' : 'plain')),
        statusItem('LLM', conn(d.system.llm)),
        statusItem('APNs 푸시', conn(d.system.apns)),
        statusItem('Mock 공급처', d.system.mock_provider ? badge('허용됨', 'warn') : badge('차단됨', 'ok')))),
      section('최근 7일 검색 수',
        h('div', { class: 'card' }, legend([['일반 검색', '#111'], ['AI 검색(텍스트·음성·이미지)', '#a8a8a8']]), barChart(items))));
  });
  append(root, [pageHead('대시보드', '서비스 현황을 한눈에 확인해요.', refreshButton(block.reload)), block.el]);
  block.reload();
}

// ── 2. 사용자 관리 ─────────────────────────────────────────────────────
function viewUsers(root) {
  const search = h('input', { class: 'input inline', type: 'search', placeholder: '이메일·이름 검색', 'aria-label': '사용자 검색' });
  const me = session.user;

  async function patch(user, changes, control, revert) {
    try {
      await api('PATCH', `/admin/users/${user.id}`, changes);
      Object.assign(user, changes);
      toast('사용자 정보를 변경했어요.');
    } catch (err) {
      revert();
      toastError(err);
    }
  }

  const table = dataTable({
    load: (limit, offset) => api('GET', `/admin/users${query({ q: search.value.trim(), limit, offset })}`),
    empty: '조건에 맞는 사용자가 없어요.',
    columns: [
      { title: 'ID', cls: 'num', render: (u) => u.id },
      { title: '이메일', cls: 'wrap', render: (u) => dash(u.email) },
      { title: '이름', cls: 'wrap', render: (u) => dash(u.display_name) },
      { title: '로그인', render: (u) => badge(u.login === 'apple' ? 'Apple' : '이메일', 'plain') },
      {
        title: '등급', render: (u) => {
          const select = selectInput([['free', 'free'], ['plus', 'plus'], ['pro', 'pro']], u.tier, { class: 'input small inline', 'aria-label': '등급' });
          select.addEventListener('change', () => patch(u, { tier: select.value }, select, () => { select.value = u.tier; }));
          return select;
        },
      },
      {
        title: '활성', render: (u) => {
          const self = me && me.id === u.id;
          const sw = switchInput(u.is_active, async (checked, input) => {
            if (!checked && !(await confirmDialog('계정 비활성화', `${u.email || `사용자 #${u.id}`} 계정을 비활성화할까요? 이 사용자는 로그인할 수 없게 돼요.`, { confirmLabel: '비활성화', danger: true }))) {
              input.checked = true;
              return;
            }
            patch(u, { is_active: checked }, input, () => { input.checked = !checked; });
          }, null, self);
          return sw.el;
        },
      },
      {
        title: '관리자', render: (u) => {
          const self = me && me.id === u.id;
          const sw = switchInput(u.is_admin, async (checked, input) => {
            const ok = await confirmDialog(checked ? '관리자 권한 부여' : '관리자 권한 해제',
              `${u.email || `사용자 #${u.id}`} 계정의 관리자 권한을 ${checked ? '부여' : '해제'}할까요?`, { confirmLabel: checked ? '부여' : '해제', danger: !checked });
            if (!ok) { input.checked = !checked; return; }
            patch(u, { is_admin: checked }, input, () => { input.checked = !checked; });
          }, null, self);
          return sw.el;
        },
      },
      { title: '가입일', cls: 'nowrap', render: (u) => fmtDate(u.created_at) },
    ],
  });
  search.addEventListener('input', debounce(() => table.reload(true)));
  append(root, [
    pageHead('사용자 관리', '계정 상태, 관리자 권한, 구독 등급을 변경해요. 본인 계정의 권한은 해제할 수 없어요.'),
    h('div', { class: 'toolbar' }, search, h('span', { class: 'spacer' }), refreshButton(() => table.reload())),
    table.el,
  ]);
  table.reload();
}

// ── 3. 상품 관리 ───────────────────────────────────────────────────────
function viewProducts(root) {
  const search = h('input', { class: 'input inline', type: 'search', placeholder: '상품명 검색', 'aria-label': '상품 검색' });
  const table = dataTable({
    load: (limit, offset) => api('GET', `/admin/products${query({ q: search.value.trim(), limit, offset })}`),
    empty: '저장된 상품이 없어요.',
    columns: [
      { title: 'ID', cls: 'num', render: (p) => p.id },
      { title: '상품명', cls: 'wrap', render: (p) => [p.canonical_name, p.is_mock ? [' ', badge('Mock', 'warn')] : null] },
      { title: '브랜드', render: (p) => dash(p.brand) },
      { title: '모델명', cls: 'mono', render: (p) => dash(p.model_number) },
      { title: '카테고리', cls: 'num', render: (p) => dash(p.category_id) },
      { title: '판매처', cls: 'num', render: (p) => fmtNum(p.offers) },
      { title: '최저가', cls: 'num', render: (p) => fmtMoney(p.lowest_price) },
      { title: '수정일', cls: 'nowrap', render: (p) => fmtDate(p.updated_at) },
      {
        title: '', cls: 'actions', render: (p) => h('button', {
          class: 'btn danger small', type: 'button',
          onclick: async (event) => {
            if (!(await confirmDialog('상품 삭제', `"${p.canonical_name}" 상품과 연결된 판매처 가격을 삭제할까요? 되돌릴 수 없어요.`, { confirmLabel: '삭제', danger: true }))) return;
            busy(event.target, async () => {
              try { await api('DELETE', `/admin/products/${p.id}`); toast('상품을 삭제했어요.'); table.reload(); } catch (err) { toastError(err); }
            });
          },
        }, '삭제'),
      },
    ],
  });
  search.addEventListener('input', debounce(() => table.reload(true)));
  append(root, [
    pageHead('상품 관리', '공급처에서 받아 저장한 상품이에요. 잘못 병합된 상품은 삭제하면 다음 검색 때 다시 만들어져요.'),
    h('div', { class: 'toolbar' }, search, h('span', { class: 'spacer' }), refreshButton(() => table.reload())),
    table.el,
  ]);
  table.reload();
}

// ── 4. 카테고리 관리 ───────────────────────────────────────────────────
function categoryTree(list) {
  const byParent = new Map();
  const ids = new Set(list.map((c) => c.id));
  for (const c of list) {
    const key = c.parent_id !== null && ids.has(c.parent_id) ? c.parent_id : null;
    if (!byParent.has(key)) byParent.set(key, []);
    byParent.get(key).push(c);
  }
  const out = [];
  const walk = (parent, depth) => {
    for (const c of byParent.get(parent) || []) { out.push({ ...c, depth }); walk(c.id, depth + 1); }
  };
  walk(null, 0);
  return out;
}

function descendants(list, id) {
  const found = new Set([id]);
  let grew = true;
  while (grew) {
    grew = false;
    for (const c of list) if (c.parent_id !== null && found.has(c.parent_id) && !found.has(c.id)) { found.add(c.id); grew = true; }
  }
  return found;
}

function viewCategories(root) {
  let all = [];

  function editDialog(cat) {
    const blocked = cat ? descendants(all, cat.id) : new Set();
    const tree = categoryTree(all).filter((c) => !blocked.has(c.id));
    const parent = selectInput([['', '(최상위)'], ...tree.map((c) => [c.id, `${'— '.repeat(c.depth)}${c.name}`])], cat ? cat.parent_id : '');
    const slug = textInput(cat && cat.slug, { placeholder: 'wireless-earphones', maxLength: 80, dataset: { f: 'slug' } });
    const name = textInput(cat && cat.name, { maxLength: 80, dataset: { f: 'name' } });
    const icon = textInput(cat && cat.icon, { maxLength: 60, placeholder: 'SF Symbol 이름 (예: headphones)' });
    const keyword = textInput(cat && cat.search_keyword, { maxLength: 120 });
    const order = h('input', { class: 'input', type: 'number', step: '1', value: String(cat ? cat.sort_order : 0) });
    const active = switchInput(cat ? cat.is_active : true, null, '앱에 노출');
    const attrs = h('div');
    const error = h('div', { class: 'form-error hidden' });

    const addAttr = (attr) => {
      const row = h('div', { class: 'attr-row' },
        textInput(attr && attr.key, { placeholder: 'key (예: battery_hours)', 'aria-label': '속성 key', dataset: { f: 'attr-key' } }),
        textInput(attr && attr.label, { placeholder: '표시 이름 (예: 배터리 시간)', 'aria-label': '속성 표시 이름', dataset: { f: 'attr-label' } }),
        h('button', { class: 'btn secondary', type: 'button', 'aria-label': '속성 삭제', onclick: () => row.remove() }, '삭제'));
      row.original = attr || {};
      attrs.append(row);
    };
    ((cat && cat.compare_attributes) || []).forEach(addAttr);

    const body = h('form', { class: 'form-grid', onsubmit: (e) => e.preventDefault() },
      h('div', { class: 'full' }, error),
      field('이름', name),
      field('slug', slug, '영문 소문자·숫자·하이픈, 2~80자'),
      field('상위 카테고리', parent),
      field('정렬 순서', order, '작을수록 먼저 보여요.'),
      field('아이콘', icon),
      field('검색 키워드', keyword, '비우면 카테고리 이름으로 검색해요.'),
      h('div', { class: 'field full' }, h('div', { class: 'label' }, '노출'), active.el),
      h('div', { class: 'field full' },
        h('div', { class: 'label' }, '비교 속성'),
        h('div', { class: 'hint' }, '상품 비교 화면에 표시할 속성이에요. key 는 공급처 속성 키, 표시 이름은 앱에 보이는 이름이에요.'),
        attrs,
        h('div', null, h('button', { class: 'btn secondary small', type: 'button', dataset: { act: 'add-attr' }, onclick: () => addAttr(null) }, '속성 추가'))));

    openDialog({
      title: cat ? '카테고리 수정' : '카테고리 추가', body,
      actions: (close) => [
        h('button', { class: 'btn secondary', type: 'button', onclick: close }, '취소'),
        h('button', {
          class: 'btn', type: 'button', dataset: { act: 'save' },
          onclick: (event) => busy(event.target, async () => {
            const fail = (message) => { error.textContent = message; error.classList.remove('hidden'); };
            const compare = [];
            for (const row of attrs.children) {
              const [k, l] = row.querySelectorAll('input');
              if (!k.value.trim() && !l.value.trim()) continue;
              if (!k.value.trim() || !l.value.trim()) return fail('비교 속성은 key 와 표시 이름을 모두 입력해 주세요.');
              compare.push({ ...row.original, key: k.value.trim(), label: l.value.trim() });
            }
            if (!name.value.trim()) return fail('이름을 입력해 주세요.');
            if (!/^[a-z0-9-]{2,80}$/.test(slug.value.trim())) return fail('slug 는 영문 소문자·숫자·하이픈 2~80자로 입력해 주세요.');
            if (order.value.trim() === '' || !Number.isInteger(Number(order.value))) return fail('정렬 순서는 정수로 입력해 주세요.');
            const payload = {
              parent_id: parent.value === '' ? null : Number(parent.value), slug: slug.value.trim(), name: name.value.trim(),
              icon: icon.value.trim() || null, search_keyword: keyword.value.trim() || null, compare_attributes: compare,
              sort_order: Number(order.value), is_active: active.input.checked,
            };
            try {
              if (cat) await api('PUT', `/admin/categories/${cat.id}`, payload);
              else await api('POST', '/admin/categories', payload);
              toast(cat ? '카테고리를 수정했어요.' : '카테고리를 추가했어요.');
              close();
              table.reload();
            } catch (err) {
              if (err.code !== 'session_expired') fail(err.message);
            }
            return undefined;
          }),
        }, '저장'),
      ],
    });
  }

  const table = dataTable({
    paged: false, free: true, empty: '카테고리가 없어요. 먼저 카테고리를 추가해 주세요.',
    load: async () => { all = await api('GET', '/admin/categories'); return categoryTree(all); },
    columns: [
      { title: '이름', cls: 'nowrap', render: (c) => [Array.from({ length: c.depth }, () => h('span', { class: 'indent' }, '└')), h('span', { style: c.depth ? '' : 'font-weight:600' }, c.name)] },
      { title: 'slug', cls: 'mono', render: (c) => c.slug },
      { title: '아이콘', cls: 'mono', render: (c) => dash(c.icon) },
      { title: '검색 키워드', cls: 'wrap', render: (c) => dash(c.search_keyword) },
      { title: '비교 속성', cls: 'wrap', render: (c) => ((c.compare_attributes || []).length ? c.compare_attributes.map((a) => dash(a.label || a.key)).join(', ') : '-') },
      { title: '순서', cls: 'num', render: (c) => c.sort_order },
      { title: '상태', render: (c) => (c.is_active ? badge('노출', 'ok') : badge('숨김')) },
      {
        title: '', cls: 'actions', render: (c) => [
          h('button', { class: 'btn secondary small', type: 'button', dataset: { act: 'edit' }, onclick: () => editDialog(c) }, '수정'),
          h('button', {
            class: 'btn danger small', type: 'button', dataset: { act: 'delete' },
            onclick: async () => {
              const kids = descendants(all, c.id).size - 1;
              const message = `"${c.name}" 카테고리를 삭제할까요?${kids ? ` 하위 카테고리 ${kids}개도 함께 삭제돼요.` : ''} 되돌릴 수 없어요.`;
              if (!(await confirmDialog('카테고리 삭제', message, { confirmLabel: '삭제', danger: true }))) return;
              try { await api('DELETE', `/admin/categories/${c.id}`); toast('카테고리를 삭제했어요.'); table.reload(); } catch (err) { toastError(err); }
            },
          }, '삭제'),
        ],
      },
    ],
  });
  append(root, [
    pageHead('카테고리 관리', '앱 카테고리와 카테고리별 비교 속성을 관리해요. 숨김 상태도 함께 보여요.',
      refreshButton(() => table.reload()), h('button', { class: 'btn', type: 'button', dataset: { act: 'new-category' }, onclick: () => editDialog(null) }, '카테고리 추가')),
    table.el,
  ]);
  table.reload();
}

// ── 5. 데이터 공급처 관리 ──────────────────────────────────────────────
const POLICY_NUMBERS = [
  ['retention_hours', '보관 기간(시간)', '0 = 식별자 외 보관 금지'],
  ['cache_seconds', '검색 캐시(초)', '같은 검색어 응답 캐시 시간'],
  ['rate_limit_per_minute', '분당 호출 한도', '0 = 미확인'],
  ['rate_limit_per_hour', '시간당 호출 한도', '0 = 미확인'],
  ['rate_limit_per_day', '일일 호출 한도', '0 = 미확인'],
];
const POLICY_BOOLS = [
  ['price_tracking', '가격 추적(주기적 재조회·알림) 허용'],
  ['price_history', '가격 이력 저장 허용'],
  ['ai_analysis', 'LLM 요약·분석에 상품 정보 사용 허용'],
  ['affiliate', '제휴(수수료) 링크 — 앱에 경제적 이해관계 표시'],
];

function healthBadge(status) {
  if (!status) return badge('점검 전');
  if (status === 'ok') return badge('정상', 'ok');
  if (status === 'not_configured') return badge('미설정', 'warn');
  if (status === 'unavailable') return badge('사용 불가', 'warn');
  return badge(status === 'error' ? '오류' : status, 'err');
}

function providerCard(p, onChanged) {
  const policy = p.data_policy || {};
  const numbers = Object.fromEntries(POLICY_NUMBERS.map(([key]) => [key, numberInput(policy[key], { dataset: { policy: key } })]));
  const bools = Object.fromEntries(POLICY_BOOLS.map(([key, label]) => [key, switchInput(policy[key], null, label)]));
  const image = selectInput([['hotlink', 'hotlink — 공급처 이미지 URL 그대로 표시'], ['none', 'none — 이미지 표시 금지']], policy.image_use || 'hotlink', { dataset: { policy: 'image_use' } });
  const attribution = textInput(policy.attribution, { placeholder: '예: 네이버 쇼핑 검색 결과', maxLength: 200, dataset: { policy: 'attribution' } });
  const notes = h('textarea', { class: 'input', rows: 3, value: p.notes || '', dataset: { f: 'notes' }, placeholder: '약관 확인 일자, 담당자 답변 등 근거를 남겨 주세요.' });

  const enable = switchInput(p.is_enabled, async (checked, input) => {
    if (!checked && !(await confirmDialog('공급처 비활성화', `${p.name} 공급처를 끄면 이 공급처의 검색 결과가 앱에 나오지 않아요. 계속할까요?`, { confirmLabel: '비활성화', danger: true }))) {
      input.checked = true;
      return;
    }
    input.disabled = true;
    try {
      onChanged(await api('PATCH', `/admin/providers/${p.id}`, { is_enabled: checked }));
      toast(`${p.name} 공급처를 ${checked ? '켰어요' : '껐어요'}.`);
    } catch (err) {
      input.checked = !checked;
      input.disabled = false;
      toastError(err);
    }
  }, p.is_enabled ? '사용 중' : '꺼짐');
  enable.input.dataset.act = 'toggle-provider';

  const save = h('button', {
    class: 'btn', type: 'button', dataset: { act: 'save-policy' },
    onclick: () => busy(save, async () => {
      let data;
      try {
        data = { image_use: image.value, attribution: attribution.value.trim() };
        for (const [key, label] of POLICY_NUMBERS) data[key] = readInt(numbers[key], label);
        for (const [key] of POLICY_BOOLS) data[key] = bools[key].input.checked;
      } catch (err) { toast(err.message, 'error'); return; }
      const ok = await confirmDialog('데이터 정책 저장', `${p.name}의 데이터 정책을 저장할까요? 입력한 값이 공급처의 실제 약관과 일치하는지 다시 확인해 주세요.`, { confirmLabel: '저장' });
      if (!ok) return;
      try {
        onChanged(await api('PATCH', `/admin/providers/${p.id}`, { data_policy: data, notes: notes.value }));
        toast('데이터 정책을 저장했어요.');
      } catch (err) { toastError(err); }
    }),
  }, '정책 저장');

  return h('div', { class: 'provider', dataset: { provider: p.code } },
    h('div', { class: 'provider-head' },
      h('div', null,
        h('h3', null, p.name, ' ', h('span', { class: 'mono muted' }, p.code)),
        h('div', { class: 'row', style: 'margin-top:8px' },
          p.available ? (p.configured ? badge('API 키 설정됨', 'ok') : badge('API 키 미설정', 'warn')) : badge('이 환경에서 사용 불가', 'warn'),
          healthBadge(p.last_health_status))),
      enable.el),
    h('div', { class: 'provider-body' },
      h('div', { class: 'form-grid three' },
        POLICY_NUMBERS.map(([key, label, hint]) => field(label, numbers[key], hint)),
        field('이미지 사용', image, '서버 복제 저장은 지원하지 않아요.'),
        h('div', { class: 'full' }, field('출처 표기', attribution, '앱에서 사용자에게 보여 주는 출처 문구예요.')),
        h('div', { class: 'field full' }, h('div', { class: 'label' }, '허용 범위'), h('div', { class: 'check-grid' }, POLICY_BOOLS.map(([key]) => bools[key].el))),
        h('div', { class: 'full' }, field('메모', notes))),
      h('div', { class: 'provider-foot' }, save)));
}

function viewProviders(root) {
  const block = asyncBlock(() => api('GET', '/admin/providers'), (list) => {
    if (!list.length) return stateBox('empty', '등록된 공급처가 없어요.');
    const wrap = h('div');
    const draw = (p) => {
      const card = providerCard(p, (updated) => { card.replaceWith(draw(updated)); });
      return card;
    };
    list.forEach((p) => wrap.append(draw(p)));
    return wrap;
  });
  append(root, [
    pageHead('데이터 공급처 관리', '상품·가격 데이터를 받아오는 공급처를 켜고 끄고, 데이터 사용 정책을 설정해요.', refreshButton(block.reload)),
    h('div', { class: 'notice warn', role: 'note', style: 'margin-bottom:16px' },
      h('strong', null, '주의: '), '데이터 정책 값은 반드시 각 공급처의 실제 이용약관·API 정책과 일치해야 해요. 약관이나 공급처 답변으로 허용이 확인된 항목만 켜고, 확인되지 않은 항목은 가장 보수적인 값(금지·0)으로 두세요. 근거는 메모에 남겨 주세요.'),
    block.el,
  ]);
  block.reload();
}

// ── 6. API 연결 상태 ───────────────────────────────────────────────────
function viewConnections(root) {
  const providers = dataTable({
    paged: false, free: true, empty: '등록된 공급처가 없어요.',
    load: () => api('GET', '/admin/providers'),
    columns: [
      { title: '공급처', render: (p) => [p.name, ' ', h('span', { class: 'mono muted' }, p.code)] },
      { title: '사용', render: (p) => (p.is_enabled ? badge('사용 중', 'ok') : badge('꺼짐')) },
      { title: 'API 키', render: (p) => (!p.available ? badge('사용 불가', 'warn') : p.configured ? badge('설정됨', 'ok') : badge('미설정', 'warn')) },
      { title: '최근 점검 결과', render: (p) => healthBadge(p.last_health_status) },
      { title: '상세', cls: 'wrap', render: (p) => dash(p.last_health_detail) },
      { title: '점검 시각', cls: 'nowrap', render: (p) => fmtDate(p.last_health_at) },
      {
        title: '', cls: 'actions', render: (p) => h('button', {
          class: 'btn secondary small', type: 'button', dataset: { act: 'health', provider: p.code },
          onclick: (event) => busy(event.target, async () => {
            try {
              const result = await api('POST', `/admin/providers/${p.id}/health`);
              toast(`${p.name}: ${result.last_health_status === 'ok' ? '연결 정상' : `점검 결과 ${dash(result.last_health_status)}${result.last_health_detail ? ` — ${result.last_health_detail}` : ''}`}`, result.last_health_status === 'ok' ? undefined : 'error');
              providers.reload();
              logs.reload(true);
            } catch (err) { toastError(err); }
          }),
        }, '연결 점검'),
      },
    ],
  });

  const status = selectInput([['', '전체 상태'], ['ok', '성공(ok)'], ['error', '오류(error)']], '', { class: 'input inline', 'aria-label': '상태 필터' });
  const logs = dataTable({
    limit: PAGE_SIZE, empty: '호출 로그가 없어요.',
    load: (limit, offset) => api('GET', `/admin/provider-logs${query({ status: status.value, limit, offset })}`),
    columns: [
      { title: '시각', cls: 'nowrap', render: (l) => fmtDate(l.created_at) },
      { title: '공급처', cls: 'mono', render: (l) => l.provider },
      { title: '작업', render: (l) => dash(l.operation) },
      { title: '상태', render: (l) => badge(dash(l.status), l.status === 'ok' ? 'ok' : 'err') },
      { title: 'HTTP', cls: 'num', render: (l) => dash(l.http_status) },
      { title: '응답 시간', cls: 'num', render: (l) => fmtMs(l.latency_ms) },
      { title: '결과 수', cls: 'num', render: (l) => fmtNum(l.result_count) },
      { title: '오류', cls: 'wrap', render: (l) => dash(l.error) },
    ],
  });
  status.addEventListener('change', () => logs.reload(true));

  append(root, [
    pageHead('API 연결 상태', '공급처별 API 설정 여부와 최근 점검 결과를 확인해요. 연결 점검은 공급처 API 를 실제로 1회 호출해요.', refreshButton(() => { providers.reload(); logs.reload(); })),
    providers.el,
    section('최근 공급처 호출 로그', h('div', { class: 'toolbar' }, status), logs.el),
  ]);
  providers.reload();
  logs.reload();
}

// ── 7·8. 검색 로그 / AI 요청 로그 ──────────────────────────────────────
const KIND_LABELS = { keyword: '키워드', ai: 'AI', image: '이미지', voice: '음성', category: '카테고리' };
const kindBadge = (kind) => badge(KIND_LABELS[kind] || dash(kind), 'plain');
/** 필터/AI 해석 결과에서 값이 있는 항목만 "key=value" 로 짧게 보여 준다. */
function filtersText(filters) {
  if (!filters || typeof filters !== 'object') return '-';
  const flat = filters.intent && typeof filters.intent === 'object' ? { ...filters, ...filters.intent } : { ...filters };
  delete flat.intent;
  const parts = Object.entries(flat)
    .filter(([, v]) => v !== null && v !== undefined && v !== '' && v !== false && !(Array.isArray(v) && !v.length))
    .map(([k, v]) => `${k}=${typeof v === 'object' ? JSON.stringify(v) : v}`);
  return parts.length ? parts.join(', ') : '-';
}

function viewSearches(root) {
  const kind = selectInput([['', '전체 종류'], ...Object.entries(KIND_LABELS).map(([v, l]) => [v, `${l} (${v})`])], '', { class: 'input inline', 'aria-label': '검색 종류' });
  const errorsOnly = switchInput(false, () => table.reload(true), '오류만 보기');
  const table = dataTable({
    empty: '검색 로그가 없어요.',
    load: (limit, offset) => api('GET', `/admin/searches${query({ kind: kind.value, errors_only: errorsOnly.input.checked, limit, offset })}`),
    columns: [
      { title: '시각', cls: 'nowrap', render: (s) => fmtDate(s.created_at) },
      { title: '종류', render: (s) => kindBadge(s.kind) },
      { title: '검색어', cls: 'wrap', render: (s) => dash(s.query) },
      { title: '필터', cls: 'wrap mono', render: (s) => filtersText(s.filters) },
      { title: '결과 수', cls: 'num', render: (s) => fmtNum(s.result_count) },
      { title: '응답 시간', cls: 'num', render: (s) => fmtMs(s.latency_ms) },
      { title: '사용자', cls: 'num', render: (s) => (s.user_id === null || s.user_id === undefined ? '비회원' : `#${s.user_id}`) },
      { title: '오류', cls: 'wrap', render: (s) => (s.error ? h('span', { style: 'color:var(--err)' }, s.error) : '-') },
    ],
  });
  kind.addEventListener('change', () => table.reload(true));
  append(root, [
    pageHead('검색 로그', '앱에서 들어온 모든 검색 요청이에요.'),
    h('div', { class: 'toolbar' }, kind, errorsOnly.el, h('span', { class: 'spacer' }), refreshButton(() => table.reload())),
    table.el,
  ]);
  table.reload();
}

function viewAiLogs(root) {
  const errorsOnly = switchInput(false, () => table.reload(true), '오류만 보기');
  errorsOnly.input.dataset.act = 'errors-only';
  const table = dataTable({
    empty: 'AI 요청 로그가 없어요.',
    load: (limit, offset) => api('GET', `/admin/searches${query({ kind: 'ai', errors_only: errorsOnly.input.checked, limit, offset })}`),
    columns: [
      { title: '시각', cls: 'nowrap', render: (s) => fmtDate(s.created_at) },
      { title: '입력', render: (s) => kindBadge(s.kind) },
      { title: '요청 내용', cls: 'wrap', render: (s) => dash(s.query) },
      { title: '처리 방식', render: (s) => (s.mode === 'llm' ? badge('LLM', 'ok') : s.mode === 'rules' ? badge('규칙 기반', 'warn') : badge(dash(s.mode), 'plain')) },
      { title: '해석된 조건', cls: 'wrap mono', render: (s) => filtersText(s.filters) },
      { title: '결과 수', cls: 'num', render: (s) => fmtNum(s.result_count) },
      { title: '응답 시간', cls: 'num', render: (s) => fmtMs(s.latency_ms) },
      { title: '사용자', cls: 'num', render: (s) => (s.user_id === null || s.user_id === undefined ? '비회원' : `#${s.user_id}`) },
      { title: '오류', cls: 'wrap', render: (s) => (s.error ? h('span', { style: 'color:var(--err)' }, s.error) : '-') },
    ],
  });
  append(root, [
    pageHead('AI 요청 로그', 'AI 검색(텍스트·음성·이미지) 요청이에요. 처리 방식이 "규칙 기반"이면 LLM 없이 규칙으로 해석한 요청이에요.'),
    h('div', { class: 'toolbar' }, errorsOnly.el, h('span', { class: 'spacer' }), refreshButton(() => table.reload())),
    table.el,
  ]);
  table.reload();
}

// ── 9·10. 데이터 오류 ──────────────────────────────────────────────────
function issuesView(kind, title, desc) {
  return (root) => {
    const resolved = switchInput(false, () => table.reload(true), '해결된 항목 보기');
    const table = dataTable({
      empty: resolved.input.checked ? '해결된 항목이 없어요.' : '미해결 오류가 없어요.',
      load: (limit, offset) => api('GET', `/admin/data-issues${query({ kind, resolved: resolved.input.checked ? 'true' : null, limit, offset })}`),
      columns: [
        { title: 'ID', cls: 'num', render: (i) => i.id },
        { title: '발생 시각', cls: 'nowrap', render: (i) => fmtDate(i.created_at) },
        { title: '공급처', cls: 'mono', render: (i) => dash(i.provider_code) },
        { title: '판매처 가격 ID', cls: 'num', render: (i) => dash(i.offer_id) },
        { title: '내용', cls: 'wrap', render: (i) => dash(i.detail) },
        {
          title: '', cls: 'actions', render: (i) => (i.resolved ? badge('해결됨', 'ok') : h('button', {
            class: 'btn secondary small', type: 'button', dataset: { act: 'resolve' },
            onclick: (event) => busy(event.target, async () => {
              try { await api('POST', `/admin/data-issues/${i.id}/resolve`); toast('해결 처리했어요.'); table.reload(); } catch (err) { toastError(err); }
            }),
          }, '해결 처리')),
        },
      ],
    });
    append(root, [
      pageHead(title, desc),
      h('div', { class: 'toolbar' }, resolved.el, h('span', { class: 'spacer' }), refreshButton(() => table.reload())),
      table.el,
    ]);
    table.reload();
  };
}

// ── 11. 제휴 클릭 통계 ─────────────────────────────────────────────────
function viewClicks(root) {
  const days = selectInput([['7', '최근 7일'], ['30', '최근 30일'], ['90', '최근 90일']], '30', { class: 'input inline', 'aria-label': '기간' });
  const block = asyncBlock(() => api('GET', `/admin/clicks${query({ days: days.value })}`), (d) => {
    const total = d.by_provider.reduce((s, x) => s + x.clicks, 0);
    const affiliate = d.by_provider.reduce((s, x) => s + x.affiliate_clicks, 0);
    const commission = d.by_provider.reduce((s, x) => s + x.confirmed_commission, 0);
    const stat = (label, value) => h('div', { class: 'card stat' }, h('div', { class: 'label' }, label), h('div', { class: 'value' }, value));
    return h('div', null,
      d.note ? h('div', { class: 'notice', style: 'margin-bottom:16px' }, d.note) : null,
      h('div', { class: 'cards' }, stat('전체 클릭', fmtNum(total)), stat('제휴 링크 클릭', fmtNum(affiliate)), stat('확정 수수료', fmtMoney(commission))),
      section('공급처별', h('div', { class: 'table-wrap free' }, d.by_provider.length ? buildTable([
        { title: '공급처', render: (x) => x.provider },
        { title: '클릭', cls: 'num', render: (x) => fmtNum(x.clicks) },
        { title: '제휴 클릭', cls: 'num', render: (x) => fmtNum(x.affiliate_clicks) },
        { title: '확정 수수료', cls: 'num', render: (x) => fmtMoney(x.confirmed_commission) },
      ], d.by_provider) : stateBox('empty', '이 기간에 클릭이 없어요.'))),
      section('일별 클릭', d.by_day.length
        ? h('div', { class: 'card' }, barChart(d.by_day.map((x) => ({ label: x.day.slice(5), parts: [{ value: x.clicks, color: '#111', name: '클릭' }] }))))
        : h('div', { class: 'table-wrap free' }, stateBox('empty', '이 기간에 클릭이 없어요.'))));
  });
  days.addEventListener('change', block.reload);
  append(root, [
    pageHead('제휴 클릭 통계', '앱에서 판매처로 이동한 클릭 수예요.'),
    h('div', { class: 'toolbar' }, days, h('span', { class: 'spacer' }), refreshButton(block.reload)),
    block.el,
  ]);
  block.reload();
}

// ── 12. 구독 통계 ──────────────────────────────────────────────────────
function planDialog(plan, onSaved) {
  const name = textInput(plan.name, { dataset: { f: 'name' } });
  const price = numberInput(plan.price_krw, { dataset: { f: 'price_krw' } });
  const daily = numberInput(plan.daily_ai_searches, { dataset: { f: 'daily_ai_searches' } });
  const wishlist = numberInput(plan.max_wishlist, { dataset: { f: 'max_wishlist' } });
  const alerts = switchInput(plan.price_alerts_enabled, null, '가격 알림 사용 가능');
  const active = switchInput(plan.is_active, null, '판매 중');
  const appleId = textInput(plan.apple_product_id, { placeholder: 'App Store 상품 ID' });
  const features = h('textarea', { class: 'input', rows: 4, value: (plan.features || []).join('\n') });
  const error = h('div', { class: 'form-error hidden' });
  openDialog({
    title: `요금제 수정 — ${plan.code}`,
    body: h('form', { class: 'form-grid', onsubmit: (e) => e.preventDefault() },
      h('div', { class: 'full' }, error),
      field('이름', name), field('월 가격(원)', price),
      field('일일 AI 검색 횟수', daily), field('찜 최대 개수', wishlist),
      h('div', { class: 'field' }, h('div', { class: 'label' }, '가격 알림'), alerts.el),
      h('div', { class: 'field' }, h('div', { class: 'label' }, '상태'), active.el),
      h('div', { class: 'full' }, field('Apple 상품 ID', appleId, '비우려면 서버에서 직접 지워야 해요(빈 값은 빈 문자열로 저장돼요).')),
      h('div', { class: 'full' }, field('혜택 목록', features, '한 줄에 하나씩 입력해요.'))),
    actions: (close) => [
      h('button', { class: 'btn secondary', type: 'button', onclick: close }, '취소'),
      h('button', {
        class: 'btn', type: 'button', dataset: { act: 'save' },
        onclick: (event) => busy(event.target, async () => {
          const fail = (message) => { error.textContent = message; error.classList.remove('hidden'); };
          let body;
          try {
            if (!name.value.trim()) throw new Error('이름을 입력해 주세요.');
            body = {
              name: name.value.trim(), price_krw: readInt(price, '월 가격'), daily_ai_searches: readInt(daily, '일일 AI 검색 횟수'),
              max_wishlist: readInt(wishlist, '찜 최대 개수'), price_alerts_enabled: alerts.input.checked, is_active: active.input.checked,
              features: features.value.split('\n').map((x) => x.trim()).filter(Boolean),
            };
            // 서버는 null 을 "변경 없음"으로 처리하므로, 값이 바뀐 경우에만 보낸다
            if (appleId.value.trim() !== (plan.apple_product_id || '')) body.apple_product_id = appleId.value.trim();
          } catch (err) { fail(err.message); return; }
          try {
            await api('PATCH', `/admin/plans/${encodeURIComponent(plan.code)}`, body);
            toast('요금제를 저장했어요.');
            close();
            onSaved();
          } catch (err) { if (err.code !== 'session_expired') fail(err.message); }
        }),
      }, '저장'),
    ],
  });
}

function viewSubscriptions(root) {
  const stat = (label, value, sub) => h('div', { class: 'card stat' }, h('div', { class: 'label' }, label), h('div', { class: 'value' }, value), sub ? h('div', { class: 'sub' }, sub) : null);
  const block = asyncBlock(() => api('GET', '/admin/subscriptions'), (d) => {
    const tiers = [...new Set(['free', 'plus', 'pro', ...Object.keys(d.users_by_tier || {})])];
    const activeTotal = Object.values(d.active_subscriptions || {}).reduce((s, x) => s + x, 0);
    return h('div', null,
      d.note ? h('div', { class: 'notice', style: 'margin-bottom:16px' }, d.note) : null,
      h('div', { class: 'cards' },
        stat('예상 월 매출(MRR)', fmtMoney(d.estimated_mrr_krw), '활성 구독 × 요금제 가격'),
        stat('활성 구독', fmtNum(activeTotal)),
        tiers.map((tier) => stat(`${tier} 등급 사용자`, fmtNum((d.users_by_tier || {})[tier] || 0), `활성 구독 ${fmtNum((d.active_subscriptions || {})[tier] || 0)}건`))),
      section('요금제', h('div', { class: 'table-wrap free' }, d.plans.length ? buildTable([
        { title: '코드', cls: 'mono', render: (p) => p.code },
        { title: '이름', render: (p) => p.name },
        { title: '월 가격', cls: 'num', render: (p) => fmtMoney(p.price_krw) },
        { title: '일일 AI 검색', cls: 'num', render: (p) => fmtNum(p.daily_ai_searches) },
        { title: '찜 최대', cls: 'num', render: (p) => fmtNum(p.max_wishlist) },
        { title: '가격 알림', render: (p) => boolBadge(p.price_alerts_enabled, '가능', '불가') },
        { title: '혜택', cls: 'wrap', render: (p) => ((p.features || []).length ? p.features.join(' · ') : '-') },
        { title: 'Apple 상품 ID', cls: 'mono', render: (p) => dash(p.apple_product_id) },
        { title: '상태', render: (p) => (p.is_active ? badge('판매 중', 'ok') : badge('중지')) },
        { title: '', cls: 'actions', render: (p) => h('button', { class: 'btn secondary small', type: 'button', dataset: { act: 'edit-plan', plan: p.code }, onclick: () => planDialog(p, block.reload) }, '수정') },
      ], d.plans) : stateBox('empty', '등록된 요금제가 없어요.'))));
  });
  append(root, [pageHead('구독 통계', '등급별 사용자 수와 요금제를 관리해요.', refreshButton(block.reload)), block.el]);
  block.reload();
}

// ── 13. 시스템 설정 ────────────────────────────────────────────────────
const SETTING_TITLES = { billing: '결제', limits: '사용 한도', legal: '법적 고지' };
const SETTING_LABELS = {
  'billing.enforced': ['유료 기능 제한 적용', '끄면 유료 기능(가격 알림 등)을 모든 사용자에게 열어 둬요. 인앱결제 연결 전에는 꺼 두세요.'],
  'limits.guest_daily_ai_searches': ['비회원 일일 AI 검색 횟수'],
  'limits.price_check_interval_minutes': ['가격 확인 주기(분)'],
  'legal.privacy_url': ['개인정보 처리방침 URL'],
  'legal.terms_url': ['이용약관 URL'],
  'legal.support_email': ['고객 지원 이메일'],
};

function settingCard(key, values) {
  const controls = {};
  const fields = Object.entries(values).map(([name, value]) => {
    const [label, hint] = SETTING_LABELS[`${key}.${name}`] || [name];
    if (typeof value === 'boolean') {
      const sw = switchInput(value, null, label);
      sw.input.dataset.setting = `${key}.${name}`;
      controls[name] = () => sw.input.checked;
      return h('div', { class: 'field full' }, sw.el, hint ? h('div', { class: 'hint' }, hint) : null);
    }
    if (typeof value === 'number') {
      const input = numberInput(value, { dataset: { setting: `${key}.${name}` } });
      controls[name] = () => readInt(input, label);
      return field(label, input, hint);
    }
    if (typeof value === 'string') {
      const input = textInput(value, { dataset: { setting: `${key}.${name}` } });
      controls[name] = () => input.value.trim();
      return field(label, input, hint);
    }
    // 알 수 없는 형태(객체·배열)는 JSON 으로 편집
    const input = h('textarea', { class: 'input mono', rows: 3, value: JSON.stringify(value) });
    controls[name] = () => { try { return JSON.parse(input.value); } catch { throw new Error(`${label}: JSON 형식이 올바르지 않아요.`); } };
    return h('div', { class: 'full' }, field(label, input, hint));
  });
  const save = h('button', {
    class: 'btn', type: 'button', dataset: { act: 'save-setting', key },
    onclick: () => busy(save, async () => {
      let body;
      try { body = Object.fromEntries(Object.entries(controls).map(([name, read]) => [name, read()])); } catch (err) { toast(err.message, 'error'); return; }
      try {
        await api('PUT', `/admin/settings/${encodeURIComponent(key)}`, body);
        toast(`${SETTING_TITLES[key] || key} 설정을 저장했어요.`);
      } catch (err) { toastError(err); }
    }),
  }, '저장');
  return h('div', { class: 'provider' },
    h('div', { class: 'provider-head' }, h('h3', null, SETTING_TITLES[key] || key, ' ', h('span', { class: 'mono muted' }, key))),
    h('div', { class: 'provider-body' }, h('div', { class: 'form-grid' }, fields), h('div', { class: 'provider-foot' }, save)));
}

const JOB_STAT_LABELS = { checked: '확인한 알림', triggered: '조건 충족', pushed: '푸시 발송', skipped_unsupported: '추적 미허용으로 건너뜀', errors: '오류', removed: '삭제된 항목' };

function statsList(stats) {
  return h('dl', { class: 'kv', style: 'margin:12px 0 0' }, Object.entries(stats).map(([k, v]) => [
    h('dt', null, JOB_STAT_LABELS[k] || k),
    h('dd', null, typeof v === 'object' && v !== null ? JSON.stringify(v) : typeof v === 'number' ? fmtNum(v) : String(v)),
  ]));
}

function viewSettings(root) {
  const settings = asyncBlock(() => api('GET', '/admin/settings'), (data) => {
    const keys = Object.keys(data);
    return keys.length ? h('div', null, keys.map((key) => settingCard(key, data[key]))) : stateBox('empty', '설정 항목이 없어요.');
  });

  const logs = dataTable({
    empty: '작업 로그가 없어요.',
    load: (limit, offset) => api('GET', `/admin/logs${query({ limit, offset })}`),
    columns: [
      { title: '시각', cls: 'nowrap', render: (l) => fmtDate(l.created_at) },
      { title: '관리자', cls: 'wrap', render: (l) => dash(l.admin) },
      { title: '작업', cls: 'mono', render: (l) => l.action },
      { title: '대상', cls: 'mono', render: (l) => dash(l.target) },
      { title: '상세', cls: 'wrap mono', render: (l) => (l.detail && Object.keys(l.detail).length ? JSON.stringify(l.detail) : '-') },
    ],
  });

  function jobCard(title, desc, path, { confirmText, act }) {
    const result = h('div');
    const button = h('button', {
      class: 'btn secondary', type: 'button', dataset: { act },
      onclick: async () => {
        if (confirmText && !(await confirmDialog(title, confirmText, { confirmLabel: '실행', danger: true }))) return;
        busy(button, async () => {
          clear(result).append(h('p', { class: 'muted', style: 'margin-top:12px' }, '실행 중…'));
          try {
            const stats = await api('POST', path);
            clear(result).append(statsList(stats), h('p', { class: 'hint muted', style: 'margin-top:8px;font-size:12px' }, `${fmtDate(new Date().toISOString())} 실행 완료`));
            toast(`${title} 작업을 실행했어요.`);
            logs.reload(true);
          } catch (err) {
            clear(result);
            if (err.code !== 'session_expired') result.append(h('div', { class: 'form-error', style: 'margin:12px 0 0' }, err.message));
            toastError(err);
          }
        });
      },
    }, '지금 실행');
    return h('div', { class: 'card' }, h('div', { class: 'row', style: 'justify-content:space-between' }, h('div', null, h('h3', { style: 'font-size:14px' }, title), h('p', { class: 'muted', style: 'font-size:13px' }, desc)), button), result);
  }

  append(root, [
    pageHead('시스템 설정', '서비스 전체에 적용되는 설정과 수동 작업이에요.', refreshButton(() => { settings.reload(); logs.reload(); })),
    settings.el,
    section('수동 작업', h('div', { class: 'cards', style: 'grid-template-columns:repeat(auto-fill,minmax(320px,1fr))' },
      jobCard('가격 확인', '활성 가격 알림의 가격을 지금 다시 확인해요.', '/admin/jobs/price-check', { act: 'job-price-check' }),
      jobCard('만료 데이터 삭제', '공급처 정책의 보관 기간이 지난 데이터를 삭제해요.', '/admin/jobs/purge', { act: 'job-purge', confirmText: '보관 기간이 지난 공급처 데이터를 지금 삭제할까요? 되돌릴 수 없어요.' }))),
    section('관리자 작업 로그', logs.el),
  ]);
  settings.reload();
  logs.reload();
}

// ── 라우팅·셸 ──────────────────────────────────────────────────────────
const ROUTES = [
  ['dashboard', '대시보드', viewDashboard],
  ['users', '사용자 관리', viewUsers],
  ['products', '상품 관리', viewProducts],
  ['categories', '카테고리 관리', viewCategories],
  ['providers', '데이터 공급처 관리', viewProviders],
  ['connections', 'API 연결 상태', viewConnections],
  null,
  ['searches', '검색 로그', viewSearches],
  ['ai-logs', 'AI 요청 로그', viewAiLogs],
  ['product-issues', '상품 데이터 오류', issuesView('product', '상품 데이터 오류', '공급처 상품 데이터를 처리하다 생긴 문제예요. 확인한 뒤 해결 처리해 주세요.')],
  ['price-issues', '가격 데이터 오류', issuesView('price', '가격 데이터 오류', '가격이 없거나 재조회에 실패한 항목이에요. 확인한 뒤 해결 처리해 주세요.')],
  null,
  ['clicks', '제휴 클릭 통계', viewClicks],
  ['subscriptions', '구독 통계', viewSubscriptions],
  ['settings', '시스템 설정', viewSettings],
];

const app = document.getElementById('app');
let shell = null;

function currentRoute() {
  const id = location.hash.replace(/^#\/?/, '');
  return ROUTES.find((r) => r && r[0] === id) || ROUTES[0];
}

function renderRoute() {
  if (!shell) return;
  document.querySelectorAll('dialog[open]').forEach((d) => d.close());
  const [id, title, view] = currentRoute();
  for (const link of shell.nav.querySelectorAll('a')) {
    const on = link.dataset.route === id;
    link.classList.toggle('active', on);
    if (on) { link.setAttribute('aria-current', 'page'); link.scrollIntoView({ block: 'nearest', inline: 'nearest' }); } else link.removeAttribute('aria-current');
  }
  document.title = `${title} · Picko 관리자`;
  const main = h('main', { class: 'main', dataset: { view: id } });
  shell.main.replaceWith(main);
  shell.main = main;
  view(main);
}

async function logout() {
  const token = session.refresh;
  session.clear();
  if (token) rawRequest('POST', '/auth/logout', { refresh_token: token }).catch(() => {});
  renderLogin();
}

function renderShell() {
  const user = session.user || {};
  const nav = h('nav', { class: 'nav', 'aria-label': '관리 메뉴' }, ROUTES.map((r) => (r ? h('a', { href: `#/${r[0]}`, dataset: { route: r[0] } }, r[1]) : h('div', { class: 'sep' }))));
  const main = h('main', { class: 'main' });
  shell = { nav, main };
  app.className = 'shell';
  clear(app).append(
    h('aside', { class: 'sidebar' },
      h('div', { class: 'brand' }, 'Picko', h('span', null, '관리자')),
      nav,
      h('div', { class: 'account' },
        h('div', { class: 'email', title: user.email || '' }, user.email || user.display_name || '관리자'),
        h('button', { class: 'btn secondary small', type: 'button', dataset: { act: 'logout' }, onclick: logout }, '로그아웃'))),
    main);
  renderRoute();
}

function renderLogin(message) {
  shell = null;
  document.querySelectorAll('dialog[open]').forEach((d) => d.close());
  document.title = '로그인 · Picko 관리자';
  const email = h('input', { class: 'input', type: 'email', name: 'email', autocomplete: 'username', required: true, id: 'login-email' });
  const password = h('input', { class: 'input', type: 'password', name: 'password', autocomplete: 'current-password', required: true, minLength: 8, id: 'login-password' });
  const error = h('div', { class: `form-error${message ? '' : ' hidden'}`, role: 'alert' }, message || '');
  const submit = h('button', { class: 'btn', type: 'submit' }, '로그인');
  const form = h('form', {
    class: 'login',
    onsubmit: (event) => {
      event.preventDefault();
      busy(submit, async () => {
        error.classList.add('hidden');
        try {
          const tokens = await rawRequest('POST', '/auth/email', { mode: 'login', email: email.value.trim(), password: password.value });
          if (!tokens.user || !tokens.user.is_admin) {
            rawRequest('POST', '/auth/logout', { refresh_token: tokens.refresh_token }).catch(() => {});
            throw new Error('관리자 권한이 없는 계정이에요. 관리자 계정으로 로그인해 주세요.');
          }
          session.save(tokens);
          renderShell();
        } catch (err) {
          error.textContent = err.message || '로그인에 실패했어요.';
          error.classList.remove('hidden');
          password.value = '';
          password.focus();
        }
      });
    },
  },
  h('h1', null, 'Picko 관리자'),
  h('p', { class: 'muted' }, '관리자 계정으로 로그인해 주세요.'),
  error,
  h('div', { class: 'field' }, h('label', { htmlFor: 'login-email' }, '이메일'), email),
  h('div', { class: 'field' }, h('label', { htmlFor: 'login-password' }, '비밀번호'), password),
  submit);
  app.className = 'login-wrap';
  clear(app).append(form);
  email.focus();
}

window.addEventListener('hashchange', renderRoute);
if (session.access && session.user && session.user.is_admin) renderShell();
else renderLogin();
