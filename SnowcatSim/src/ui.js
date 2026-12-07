import { SLOPES, VEHICLES, UPGRADES, FACILITIES, UPG_MAX, upgradeCost, TARGET, SHIFT_START, SHIFT_END, DEADLINE, won, fmtClock, clamp,
  FUEL_PRICE, TOW_FEE, CELL, MAP, pisteCenter, GROOM_Q } from './config.js';
import { WX, wxAt } from './weather.js';
import { GARAGE, MID_FUEL, LIFTS } from './world.js';
import { baseHeight } from './terrain.js';
import { vehicleStats } from './vehicle.js';

const $ = (id) => document.getElementById(id);
const pct = (v) => Math.round(v * 100) + '%';

function roughnessOf(g) {
  let s = 0, c = 0;
  const { nx, nt, d, piste } = g;
  for (let j = 3; j < nt - 3; j += 3) for (let i = 3; i < nx - 3; i += 3) {
    const k = j * nx + i;
    if (!piste[k]) continue;
    const m = (d[k - 3] + d[k + 3] + d[k - 3 * nx] + d[k + 3 * nx]) / 4;
    s += Math.abs(d[k] - m); c++;
  }
  return c ? s / c : 0;
}
function roughLabel(r) { return r < 0.06 ? '매끈함' : r < 0.12 ? '약간 울퉁불퉁' : r < 0.22 ? '울퉁불퉁' : '심한 모굴'; }

export class UI {
  constructor(g) {
    this.g = g;
    this.panel = $('panel'); this.card = $('panelCard');
    this.cur = null; this.prev = null; this.boardStart = false; this.fromTitle = false; this.shopTab = 'veh'; this.newConfirm = false;
    this.card.addEventListener('click', (e) => {
      const b = e.target.closest('[data-act]');
      if (!b || b.disabled) return;
      this.g.sfx.init();
      this.g.sfx.blip(760, 0.04, 'sine', 0.08);
      this.act(b.dataset.act, b.dataset.arg);
    });
    this.card.addEventListener('input', (e) => this.onSetting(e.target));
    this.card.addEventListener('change', (e) => this.onSetting(e.target));
    $('btnNew').onclick = () => {
      g.sfx.init();
      if (g.hasSave() && !this.newConfirm) { this.newConfirm = true; $('btnNew').textContent = '정말 새로 시작? (저장 삭제) — 한 번 더 클릭'; return; }
      this.newConfirm = false; $('btnNew').textContent = '새로 시작';
      g.newGame();
    };
    $('btnCont').onclick = () => { g.sfx.init(); g.continueGame(); };
    $('btnHelpT').onclick = () => { this.fromTitle = true; this.openHelp(true); };
    $('btnSetT').onclick = () => { this.fromTitle = true; this.openSettings(true); };
    const fe = document.documentElement;
    if (fe.requestFullscreen || fe.webkitRequestFullscreen) {
      $('btnFull').classList.remove('hidden');
      $('btnFull').onclick = () => {
        try {
          const p = (fe.requestFullscreen || fe.webkitRequestFullscreen).call(fe);
          const lock = () => { try { const o = screen.orientation; if (o && o.lock) o.lock('landscape').catch(() => {}); } catch (e) { /* 무시 */ } };
          if (p && p.then) p.then(lock).catch(() => this.toast('전체 화면을 쓸 수 없는 환경이에요')); else lock();
        } catch (e) { this.toast('전체 화면을 쓸 수 없는 환경이에요'); }
      };
    }
    $('btnPortrait').onclick = () => document.body.classList.add('portraitOk');
    document.addEventListener('gesturestart', (e) => e.preventDefault());
    this.mm = $('minimap'); this.mmx = this.mm.getContext('2d');
    this.buildMapBase();
    this.showTitle();
    const sub = document.querySelector('#title .sub');
    if (sub && g.isTouch) sub.textContent = '폰·태블릿 · 화면을 가로로 돌려 주세요';
  }

  showTitle() {
    this.close(true);
    $('title').classList.remove('hidden'); $('hud').classList.add('hidden'); document.body.classList.remove('playing');
    const s = this.g.hasSave() ? JSON.parse(localStorage.getItem('snowcat-night-v1') || 'null') : null;
    $('btnCont').disabled = !s;
    $('titleNote').textContent = s ? `저장: ${s.day}일차 · ${won(s.money)} · 평가 ${Math.round(s.rating)}` : '저장된 게임 없음';
  }
  hideTitle() { $('title').classList.add('hidden'); $('hud').classList.remove('hidden'); document.body.classList.add('playing'); }

  isOpen() { return !!this.cur; }
  open(kind, html) {
    if (this.cur && this.cur !== kind) this.prev = this.cur;
    this.cur = kind;
    this.card.innerHTML = html;
    this.panel.classList.remove('hidden');
    this.g.paused = true;
  }
  close(silent) {
    this.panel.classList.add('hidden');
    this.cur = null; this.prev = null;
    if (!silent && this.g.mode === 'play' && this.g.shift && !this.g.shift.ended) this.g.paused = false;
  }
  /** Esc: 한 단계 뒤로 */
  back() {
    if (this.cur === 'board' && this.boardStart) { this.startDriving(); return; }
    if (this.cur === 'report') return;
    if (this.fromTitle && (this.cur === 'help' || this.cur === 'settings')) { this.fromTitle = false; this.close(true); return; }
    if (this.cur === 'shop' && this.shopFrom === 'report') { this.openReport(this.g.lastReport); return; }
    if (this.cur === 'shop' && this.shopFrom === 'garage') { this.openGarage(); return; }
    if ((this.cur === 'help' || this.cur === 'settings' || this.cur === 'map' || this.cur === 'board') && this.prev === 'pause') { this.openPause(); return; }
    this.close();
  }
  startDriving() { this.boardStart = false; this.close(); this.g.beginDriving(); }

  act(a, arg) {
    const g = this.g;
    switch (a) {
      case 'close': this.back(); break;
      case 'accept': {
        const o = g.shift.orders[+arg];
        if (!o.done) o.accepted = !o.accepted;
        this.openBoard(this.boardStart); break;
      }
      case 'acceptAll': g.shift.orders.forEach(o => { if (!o.done) o.accepted = true; }); this.openBoard(this.boardStart); break;
      case 'start': this.startDriving(); break;
      case 'refuel': g.refuel('정비고'); this.openGarage(); break;
      case 'shop': this.openShop(arg || this.shopTab, this.cur === 'report' ? 'report' : this.cur === 'garage' ? 'garage' : this.shopFrom); break;
      case 'tab': this.openShop(arg, this.shopFrom); break;
      case 'board': this.openBoard(false); break;
      case 'garage': this.openGarage(); break;
      case 'endShift': this.close(true); g.endShift(false); break;
      case 'endTow': { this.close(true); g.tow(); g.endShift(false); break; }
      case 'buyVeh': g.buyVehicle(arg); this.openShop('veh', this.shopFrom); break;
      case 'useVeh': g.useVehicle(arg); this.openShop('veh', this.shopFrom); break;
      case 'upg': g.buyUpgrade(arg); this.openShop('upg', this.shopFrom); break;
      case 'fac': g.buyFacility(arg); this.openShop('fac', this.shopFrom); break;
      case 'next': this.close(true); g.nextShift(); break;
      case 'resume': this.close(); break;
      case 'help': this.openHelp(false); break;
      case 'settings': this.openSettings(false); break;
      case 'map': this.openMap(); break;
      case 'title': this.close(true); g.toTitle(); break;
      case 'reportBack': this.openReport(g.lastReport); break;
    }
  }

  onSetting(el) {
    const s = this.g.settings;
    if (!el || !el.dataset.set) return;
    const k = el.dataset.set;
    if (k === 'quality') { s.quality = +el.value; this.g.applyQuality(); }
    else if (k === 'volume') s.volume = +el.value;
    else if (k === 'sens') s.sens = +el.value;
    else if (k === 'timeScale') s.timeScale = +el.value;
    else if (k === 'keysHint') s.keysHint = el.checked;
    else if (k === 'touchUI') { s.touchUI = el.checked; this.g.touch.setVisible(s.touchUI); }
    this.g.saveSettings();
  }

  // ---------- 패널 ----------
  wxLine(night) {
    return night.segs.map(s => `${WX[s.kind].icon} ${WX[s.kind].name} ${fmtClock(s.from)}~${fmtClock(s.to)}`).join(' → ');
  }

  openBoard(start) {
    const g = this.g, sh = g.shift, st = g.state;
    this.boardStart = !!start;
    const mult = g.ratingMult();
    const cards = SLOPES.map(s => {
      const o = sh.orders[s.id], grid = g.grids[s.id];
      const rough = roughnessOf(grid);
      const warn = s.level === '최상급' && !g.cat.st.winch ? '<div class="d" style="color:#ffb36b">⚠ 경사 27°: 일반 차량은 미끄러져요. 특수지형(윈치) 차량 권장</div>' : '';
      const btn = o.done ? `<button disabled class="ok">완료 ✓ +${won(o.pay)}</button>`
        : `<button data-act="accept" data-arg="${s.id}" class="${o.accepted ? 'ok' : ''}">${o.accepted ? '수락됨 ✓ (취소)' : '작업 수락'}</button>`;
      return `<div class="item ${o.accepted ? 'sel' : ''}">
        <div class="t"><span style="color:${s.level === '최상급' ? '#ddd' : s.color}">${s.sym}</span> ${s.name} <span class="badge">${s.level}</span></div>
        <div class="stat">경사 ${s.deg.toFixed(0)}° · 길이 ${s.len}m · 폭 ${s.half * 2}m<br>눈 상태: ${s.cond}<br>표면: ${roughLabel(rough)} · 현재 정설률 <b>${pct(grid.pct)}</b></div>
        <div class="bar"><i style="width:${Math.min(100, grid.pct * 100)}%"></i><em></em></div>
        <div class="d">기본 보수 ${won(s.pay)} + 면적·정확도·시간 보너스 (평가 배율 ×${mult.toFixed(2)})</div>${warn}
        ${btn}</div>`;
    }).join('');
    const radar = st.facilities.radar;
    const fc = radar ? [1, 2].map(d => { const n = g.nightFor(st.day + d); return `<div>${d === 1 ? '내일' : '모레'} 새벽: ${this.wxLine(n)}</div>`; }).join('') : '<div>기상 레이더를 사면 이틀 뒤 날씨까지 볼 수 있어요</div>';
    this.open('board', `
      <h2>작업 지시판 — ${st.day}일차 새벽</h2>
      <div class="sub">오늘 새벽 날씨: ${this.wxLine(sh.night)}<br>목표: 수락한 슬로프를 <b>정설률 ${TARGET * 100}%</b> 이상으로 · 근무 00:00 시작 · 마감 <b>06:00</b> · 근무 종료 07:00 · 미완료 시 위약금 10%</div>
      <div class="grid2">${cards}</div>
      <h3>예보</h3><div class="sub" style="margin:0">${fc}</div>
      <div class="row" style="margin-top:16px;justify-content:flex-end">
        <button data-act="acceptAll">모두 수락</button>
        ${start ? `<button class="pri" data-act="start">근무 시작 (${fmtClock(sh.time)})</button>` : '<button class="pri" data-act="close">닫기</button>'}
      </div>`);
  }

  openGarage() {
    const g = this.g, c = g.cat;
    const need = Math.max(0, c.st.fuelMax - c.fuel);
    const cost = Math.round(need * FUEL_PRICE);
    const allDone = g.shift.orders.filter(o => o.accepted).every(o => o.done);
    this.open('garage', `
      <h2>정비고</h2>
      <div class="sub">${g.state.day}일차 ${fmtClock(g.shift.time)} · 보유 ${won(g.state.money)}</div>
      <div class="grid2">
        <div class="item"><div class="t">⛽ 급유</div><div class="d">연료 ${c.fuel.toFixed(0)} / ${c.st.fuelMax.toFixed(0)} L · 리터당 ${won(FUEL_PRICE)}</div>
          <button data-act="refuel" ${need < 0.5 ? 'disabled' : ''}>가득 채우기 (${won(cost)})</button></div>
        <div class="item"><div class="t">🛠 상점·업그레이드</div><div class="d">차량 구매, 성능 업그레이드, 스키장 시설</div><button data-act="shop" data-arg="veh">상점 열기</button></div>
        <div class="item"><div class="t">📋 작업 지시판</div><div class="d">작업을 더 수락하거나 진행 상황 확인</div><button data-act="board">지시판 열기</button></div>
        <div class="item"><div class="t">🌅 근무 종료</div><div class="d">${allDone ? '수락한 작업을 모두 끝냈어요.' : '⚠ 아직 끝나지 않은 작업이 있어요(위약금 10%).'} 아침 보고로 넘어갑니다.</div><button data-act="endShift">근무 종료</button></div>
      </div>
      <div class="row" style="margin-top:14px;justify-content:flex-end"><button class="pri" data-act="close">작업 계속</button></div>`);
  }

  openShop(tab, from) {
    const g = this.g, st = g.state;
    this.shopTab = tab; this.shopFrom = from;
    let body = '';
    if (tab === 'veh') {
      body = '<div class="grid2">' + VEHICLES.map(v => {
        const own = st.owned.includes(v.id), cur = st.current === v.id;
        const s = vehicleStats(v, st.upgrades[v.id] || {});
        const btn = cur ? '<button disabled class="ok">사용 중</button>' : own ? `<button data-act="useVeh" data-arg="${v.id}">이 차량 사용</button>`
          : `<button class="pri" data-act="buyVeh" data-arg="${v.id}" ${st.money < v.price ? 'disabled' : ''}>구매 ${won(v.price)}</button>`;
        return `<div class="item ${cur ? 'sel' : ''}"><div class="t">${v.name} <span class="badge">${v.type}</span></div><div class="d">${v.desc}</div>
          <div class="stat">출력 ${(s.power / 1000).toFixed(0)}kW · 최고 ${s.top.toFixed(0)}km/h · 무게 ${(v.mass / 1000).toFixed(1)}t<br>블레이드 ${s.bladeW.toFixed(1)}m · 틸러 ${s.tillerW.toFixed(1)}m · 접지력 ${v.grip.toFixed(2)}<br>연료 ${s.fuelMax.toFixed(0)}L · 회전 ${v.turn.toFixed(2)}${v.winch ? ' · 윈치 ✓' : ''}</div>
          <div style="margin-top:8px">${btn}</div></div>`;
      }).join('') + '</div>';
    } else if (tab === 'upg') {
      const cur = VEHICLES.find(v => v.id === st.current), ups = st.upgrades[cur.id] || {};
      body = `<div class="sub">현재 차량: <b>${cur.name}</b> (업그레이드는 차량마다 따로)</div><div class="grid2">` + UPGRADES.map(u => {
        const lvl = ups[u.id] || 0, cost = lvl < UPG_MAX ? upgradeCost(u, lvl) : 0;
        return `<div class="item"><div class="t">${u.name} <span class="badge">Lv ${lvl}/${UPG_MAX}</span></div><div class="d">${u.desc}</div>
          <div class="bar"><i style="width:${lvl / UPG_MAX * 100}%;background:#ff8a2a"></i></div>
          <div style="margin-top:8px">${lvl >= UPG_MAX ? '<button disabled>최대</button>' : `<button class="pri" data-act="upg" data-arg="${u.id}" ${st.money < cost ? 'disabled' : ''}>업그레이드 ${won(cost)}</button>`}</div></div>`;
      }).join('') + '</div>';
    } else {
      body = '<div class="grid2">' + FACILITIES.map(f => {
        const own = !!st.facilities[f.id];
        return `<div class="item ${own ? 'sel' : ''}"><div class="t">${f.name}</div><div class="d">${f.desc}</div>
          ${own ? '<button disabled class="ok">설치됨 ✓</button>' : `<button class="pri" data-act="fac" data-arg="${f.id}" ${st.money < f.price ? 'disabled' : ''}>설치 ${won(f.price)}</button>`}</div>`;
      }).join('') + '</div>';
    }
    this.open('shop', `
      <h2>상점</h2><div class="sub">보유 자금 <span class="money">${won(st.money)}</span></div>
      <div class="tabs"><button data-act="tab" data-arg="veh" class="${tab === 'veh' ? 'act' : ''}">차량</button><button data-act="tab" data-arg="upg" class="${tab === 'upg' ? 'act' : ''}">업그레이드</button><button data-act="tab" data-arg="fac" class="${tab === 'fac' ? 'act' : ''}">시설</button></div>
      ${body}
      <div class="row" style="margin-top:14px;justify-content:flex-end"><button class="pri" data-act="close">돌아가기</button></div>`);
  }

  openReport(rep) {
    const g = this.g, st = g.state;
    const rows = rep.lines.map(l => `<tr><td>${l.t}${l.sub ? `<div class="sub" style="margin:2px 0 0;font-size:11.5px">${l.sub}</div>` : ''}</td><td class="${l.v >= 0 ? 'plus' : 'minus'}">${l.v >= 0 ? '+' : ''}${won(l.v)}</td></tr>`).join('')
      || '<tr><td>수입 없음</td><td>₩0</td></tr>';
    const sl = SLOPES.map((s, i) => `<tr><td>${s.sym} ${s.name} <span class="badge">${s.level}</span></td><td>${pct(rep.pcts[i])} ${rep.pcts[i] >= TARGET ? '✓' : ''} · 품질 ${rep.quals[i] ? pct(rep.quals[i]) : '-'}</td></tr>`).join('');
    const word = rep.after >= 85 ? '최고' : rep.after >= 70 ? '좋음' : rep.after >= 50 ? '보통' : rep.after >= 30 ? '나쁨' : '최악';
    const n1 = g.nightFor(st.day);
    this.open('report', `
      <h2>🌅 ${rep.day}일차 아침 보고</h2>
      <div class="sub">${rep.auto ? '07:00 근무 시간이 끝났어요.' : '근무를 마쳤어요.'} 리조트가 문을 열고 스키어들이 슬로프를 사용합니다.</div>
      <table class="rep">${rows}<tr><td><b>이번 근무 합계</b></td><td class="${rep.net >= 0 ? 'plus' : 'minus'}"><b>${rep.net >= 0 ? '+' : ''}${won(rep.net)}</b></td></tr>
      <tr><td><b>보유 자금</b></td><td class="money">${won(st.money)}</td></tr></table>
      <h3>슬로프 상태</h3><table class="rep">${sl}</table>
      <h3>스키장 평가</h3><div class="sub" style="margin:0">${Math.round(rep.before)} → <b>${Math.round(rep.after)}</b> (${word}) · 다음 근무 보수 배율 ×${g.ratingMult().toFixed(2)}<br>정설률이 높을수록 평가가 오르고, 평가가 높을수록 손님이 많아 슬로프가 더 빨리 망가져요.</div>
      <h3>다음 새벽 예보</h3><div class="sub" style="margin:0">${this.wxLine(n1)}</div>
      <div class="row" style="margin-top:16px;justify-content:flex-end">
        <button data-act="shop" data-arg="veh">상점·업그레이드</button>
        <button data-act="title">저장 후 타이틀로</button>
        <button class="pri" data-act="next">${st.day}일차 새벽 근무 시작</button>
      </div>`);
    this.shopFrom = 'report';
  }

  openPause() {
    const g = this.g, onPad = g.onPad();
    this.open('pause', `
      <h2>일시정지</h2><div class="sub">${g.state.day}일차 ${fmtClock(g.shift.time)} · ${g.locName()}</div>
      <div class="row" style="flex-direction:column;align-items:stretch;gap:8px;max-width:360px">
        <button class="pri" data-act="resume">계속하기</button>
        <button data-act="board">작업 지시판</button>
        <button data-act="map">지도</button>
        <button data-act="help">조작법·도움말</button>
        <button data-act="settings">설정</button>
        ${onPad ? '<button data-act="endShift">근무 종료(아침 보고)</button>' : `<button data-act="endTow">견인 후 근무 종료 (-${won(TOW_FEE)})</button>`}
        <button data-act="title">저장 후 타이틀로</button>
      </div>`);
  }

  openHelp(fromTitle) {
    const k = (a, b) => `<div>${a}</div><div>${b}</div>`;
    this.open('help', `
      <h2>조작법</h2>
      <div class="keyhelp">
        ${k('<kbd>W</kbd> / <kbd>S</kbd>', '전진 / 후진 (놓으면 정유압 구동으로 서서히 정지)')}
        ${k('<kbd>A</kbd> / <kbd>D</kbd>', '조향 — 좌우 궤도 속도차. 멈춘 상태에서는 제자리 회전')}
        ${k('<kbd>Space</kbd>', '브레이크')}
        ${k('<kbd>R</kbd> / <kbd>F</kbd>', '기어 올림 / 내림 (1~3단, 단마다 최고 속도)')}
        ${k('<kbd>B</kbd>', '블레이드 내림(작업) / 올림(이동)')}
        ${k('<kbd>↑</kbd> <kbd>↓</kbd> 또는 마우스 휠', '블레이드 날 높이')}
        ${k('<kbd>Q</kbd> <kbd>E</kbd> 또는 <kbd>←</kbd> <kbd>→</kbd>', '블레이드 각도 (눈을 왼쪽/오른쪽으로 밀어냄) · <kbd>Z</kbd> 중앙')}
        ${k('<kbd>T</kbd>', '뒤쪽 틸러 내림/올림 (전진할 때만 작동)')}
        ${k('<kbd>K</kbd>', '윈치 연결/해제 (특수지형 차량)')}
        ${k('<kbd>C</kbd>', '1인칭(운전석) / 3인칭 시점')}
        ${k('마우스 드래그', '둘러보기 · <kbd>V</kbd> 시점 초기화 · <kbd>Shift</kbd>+휠 카메라 거리')}
        ${k('<kbd>G</kbd>', '정설 현황 색으로 보기')}
        ${k('<kbd>M</kbd> / <kbd>J</kbd>', '지도 / 작업 지시판')}
        ${k('<kbd>Enter</kbd>', '정비고 메뉴 · 급유 · (연료 없을 때) 견인')}
        ${k('<kbd>L</kbd>', '작업등 켜기/끄기')}
        ${k('<kbd>Esc</kbd> / <kbd>P</kbd>', '일시정지 · <kbd>H</kbd> 이 도움말')}
      </div>
      <h3>폰·태블릿(터치)</h3>
      <div class="sub" style="line-height:1.7;margin:0">왼쪽 <b>조이스틱</b>: 위 전진 · 아래 후진 · 좌우 조향(살짝 밀면 천천히) · 오른쪽 <b>브레이크</b>는 누르고 있기<br>
      <b>블레이드</b>·<b>틸러</b> 버튼으로 내리고 올리기 · <b>날▲▼</b> 높이 · <b>◀ ▶</b> 각도 · <b>기어 +/−</b><br>
      빈 화면을 한 손가락으로 끌면 둘러보기, 두 손가락으로 벌리면 카메라 거리 · 오른쪽 위 <b>≡</b> 메뉴</div>
      <h3>정설하는 법</h3>
      <div class="sub" style="line-height:1.7;margin:0">
        1) 작업 지시판에서 슬로프를 수락하고, 화살표(➤)를 따라 이동합니다.<br>
        2) 슬로프 표면은 스키어가 만든 모굴(둔덕)과 자국으로 울퉁불퉁합니다. <b>블레이드(B)</b>를 내리면 날보다 높은 눈을 깎아 앞으로 밀고, 패인 곳을 메웁니다. 각도(Q/E)를 주면 눈이 옆으로 밀려 둔덕이 생겨요.<br>
        3) <b>틸러(T)</b>를 내리고 전진하면 표면을 갈아 고르게 다지고 코듀로이 무늬를 남깁니다. 큰 모굴은 한 번에 다 펴지지 않으니 블레이드로 먼저 깎거나 두 번 지나가세요.<br>
        4) 틸러는 16km/h(업그레이드 시 더 빠르게) 이하에서 품질이 좋습니다. 정설된 면을 틸러 없이 지나가면 궤도 자국이 남아요.<br>
        5) 정설률 85%가 되면 즉시 보수를 받습니다(면적·정확도·시간·난이도). 아침에는 완성도 보너스가 붙어요.<br>
        6) 눈·눈보라가 오면 정설한 면이 덮이고, 경사가 급하면 미끄러질 수 있어요. 연료가 떨어지면 Enter로 견인을 부릅니다.
      </div>
      <div class="row" style="margin-top:14px;justify-content:flex-end"><button class="pri" data-act="close">닫기</button></div>`);
    if (fromTitle) this.fromTitle = true;
  }

  openSettings(fromTitle) {
    const s = this.g.settings;
    this.open('settings', `
      <h2>설정</h2>
      <div class="set">
        <div>그래픽 품질</div><select data-set="quality">${['낮음', '보통', '높음', '최고'].map((n, i) => `<option value="${i}" ${s.quality === i ? 'selected' : ''}>${n}</option>`).join('')}</select>
        <div>소리 크기</div><input type="range" min="0" max="1" step="0.05" value="${s.volume}" data-set="volume">
        <div>마우스 감도</div><input type="range" min="0.3" max="2.5" step="0.1" value="${s.sens}" data-set="sens">
        <div>시간 배속</div><select data-set="timeScale">${[0.5, 1, 2].map(n => `<option value="${n}" ${s.timeScale === n ? 'selected' : ''}>${n === 0.5 ? '기본 (실제 2초 = 게임 1분)' : n + '배 (실제 ' + (n === 1 ? '1초 = 게임 1분' : '1초 = 게임 2분') + ')'}</option>`).join('')}</select>
        <div>조작 안내 표시</div><label><input type="checkbox" data-set="keysHint" ${s.keysHint ? 'checked' : ''}> 화면 아래 키 안내</label>
        <div>터치 조작 버튼</div><label><input type="checkbox" data-set="touchUI" ${s.touchUI ? 'checked' : ''}> 조이스틱·버튼 표시 (폰·태블릿)</label>
      </div>
      <div class="row" style="margin-top:14px;justify-content:flex-end"><button class="pri" data-act="close">닫기</button></div>`);
    if (fromTitle) this.fromTitle = true;
  }

  openMap() {
    this.open('map', `<h2>지도</h2><div class="sub">위쪽이 산 정상 · 슬로프 색: 초록 정설 완료 · 노랑 부족 · 빨강 미정설</div>
      <canvas id="mapCanvas" width="780" height="990"></canvas>
      <div class="legend"><span><i style="background:#ff8a2a"></i>내 제설차</span><span><i style="background:#ffd400"></i>정비고·급유</span><span><i style="background:#333"></i>리프트·곤돌라</span><span><i style="background:#2c6a45"></i>숲</span></div>
      <div class="row" style="margin-top:10px;justify-content:flex-end"><button class="pri" data-act="close">닫기 (M)</button></div>`);
    this.drawBigMap();
  }

  // ---------- HUD ----------
  toast(msg, kind = 'info', ms = 3500) {
    const box = $('toast');
    const el = document.createElement('div'); el.className = 'toast ' + (kind === 'good' ? 'good' : kind === 'bad' ? 'bad' : '');
    el.textContent = msg; box.appendChild(el);
    while (box.children.length > 4) box.removeChild(box.firstChild);
    setTimeout(() => el.remove(), ms);
  }

  objective() {
    const g = this.g, c = g.cat, sh = g.shift;
    const open = sh.orders.filter(o => o.accepted && !o.done);
    if (!sh.orders.some(o => o.accepted)) return { text: '<kbd>J</kbd> 작업 지시판에서 작업을 수락하세요', tgt: null };
    if (!open.length) return { text: '모든 작업 완료! 정비고 작업장으로 돌아가 <kbd>Enter</kbd> → 근무 종료', tgt: { x: GARAGE.x, z: -GARAGE.t } };
    let best = null, bd = 1e9;
    for (const o of open) {
      const s = SLOPES[o.id], t = s.tBot + 12, x = pisteCenter(s, t);
      const d = g.gridAt(c.x, c.z) === g.grids[o.id] ? -1 : Math.hypot(c.x - x, c.z + t);
      if (d < bd) { bd = d; best = { o, s, x, z: -t }; }
    }
    const grid = g.grids[best.o.id];
    if (bd < 0) {
      let tip = '';
      if (!c.tillerDown) tip = ' · <kbd>T</kbd> 틸러를 내리세요';
      else if (c.kmh > 16 + 2 * c.st.tool) tip = ' · 너무 빨라요! 속도를 줄이세요';
      return { text: `${best.s.sym} ${best.s.name} 정설 <b>${pct(grid.pct)}</b> / 목표 85% · 마감 06:00${tip}`, tgt: null };
    }
    return { text: `${best.s.sym} ${best.s.name}(${best.s.level})으로 이동 · ${Math.round(bd)}m`, tgt: best };
  }

  hud() {
    const g = this.g, c = g.cat, sh = g.shift, st = g.state;
    $('clock').textContent = fmtClock(sh.time);
    $('wx').textContent = `${g.fx.cur.icon} ${g.fx.cur.name}`;
    $('day').textContent = st.day;
    $('money').textContent = won(st.money);
    $('rating').textContent = Math.round(st.rating);
    $('spd').textContent = Math.abs(c.kmh).toFixed(0);
    $('gear').textContent = (c.v < -0.2 ? 'R' : 'D') + c.gear;
    const fp = c.fuel / c.st.fuelMax;
    const fb = $('fuelBar').firstElementChild; fb.style.width = (fp * 100) + '%'; fb.style.background = fp < 0.15 ? '#ff5b4d' : '#f5c84b';
    $('fuelTxt').textContent = `${c.fuel.toFixed(0)}/${c.st.fuelMax.toFixed(0)}L`;
    $('loc').textContent = '📍 ' + g.locName();
    $('bladeTxt').innerHTML = c.bladeRaised ? '<span class="off">올림 (이동)</span>' : `<span class="on">${c.cutRate > 0.3 ? '깎는 중' : '내림'}</span> · 적재 ${c.loadM3.toFixed(1)}㎥`;
    $('bladeMeter').querySelector('i').style.left = ((c.bladeH + 0.4) / 1.3 * 100) + '%';
    $('bladeMeter').querySelector('em').style.left = (0.4 / 1.3 * 100) + '%';
    $('bladeH').textContent = (c.bladeH >= 0 ? '+' : '') + Math.round(c.bladeH * 100) + 'cm';
    const a = c.bladeAngle;
    $('bladeAng').textContent = Math.abs(a) < 0.05 ? '중앙' : (a < 0 ? `◀ 왼쪽 ${Math.round(-a * 100)}%` : `오른쪽 ${Math.round(a * 100)}% ▶`);
    $('tillerTxt').innerHTML = c.tillerDown ? (c.tillerActive ? '<span class="on">작동 중</span>' : '<span class="on">내림</span>') : '<span class="off">올림</span>';
    $('winchLab').style.display = c.st.winch ? '' : 'none';
    $('winchTxt').style.display = c.st.winch ? '' : 'none';
    $('winchTxt').innerHTML = c.winchOn ? '<span class="on">연결됨</span>' : '<span class="off">해제 (K)</span>';
    $('camTxt').textContent = g.cam.mode === 'cab' ? '1인칭 (C)' : '3인칭 (C)';
    const flags = [];
    if (c.slipping) flags.push(['미끄러짐!', '']);
    if (c.groundHit) flags.push(['블레이드가 땅에 닿음 — 날을 올리세요(↑)', 'y']);
    if (c.fuel <= 0.5) flags.push(['연료 없음 — Enter: 견인 요청', '']);
    else if (fp < 0.15) flags.push(['연료 부족', 'y']);
    if (c.tillerRev) flags.push(['틸러는 후진 중 작동하지 않아요', 'y']);
    else if (c.tillerActive && c.kmh > 16 + 2 * c.st.tool) flags.push(['틸러 속도 과다 — 품질 저하', 'y']);
    if (sh.time > DEADLINE && sh.orders.some(o => o.accepted && !o.done)) flags.push(['마감 지남', 'y']);
    $('flags').innerHTML = flags.map(f => `<div class="flag ${f[1]}">${f[0]}</div>`).join('');
    let pr = '';
    if (g.onPad() && Math.abs(c.v) < 1.5) pr = '<button id="pBtn">Enter · 정비고 (급유·상점·근무 종료)</button>';
    else if (st.facilities.fuel && g.nearMidFuel() && Math.abs(c.v) < 1.5) pr = '<button id="pBtn">Enter · 급유</button>';
    else if (c.fuel <= 0.5) pr = `<button id="pBtn">Enter · 견인 요청 (${won(TOW_FEE)})</button>`;
    if ($('prompt').dataset.v !== pr) { $('prompt').innerHTML = pr; $('prompt').dataset.v = pr; const b = $('pBtn'); if (b) b.onclick = () => g.interact(); }
    // 작업 목록
    const ord = sh.orders.filter(o => o.accepted).map(o => {
      const s = SLOPES[o.id], p = g.grids[o.id].pct;
      return `<div class="ord">${s.sym} ${s.name} ${o.done ? '✓ 완료' : pct(p)}<div class="bar"><i style="width:${Math.min(100, p * 100)}%;background:${o.done ? '#3ad07a' : p >= 0.6 ? '#f5c84b' : '#ff8a2a'}"></i><em></em></div></div>`;
    }).join('');
    if ($('orders').dataset.v !== ord) { $('orders').innerHTML = ord; $('orders').dataset.v = ord; }
    const ob = this.objective();
    $('objTxt').innerHTML = ob.text;
    const arrow = $('arrow');
    if (ob.tgt) {
      arrow.style.visibility = 'visible';
      const cam = g.camera, dir = { x: 0, z: 0 };
      const e = cam.matrixWorld.elements; dir.x = -e[8]; dir.z = -e[10];
      const camB = Math.atan2(dir.x, -dir.z), tgtB = Math.atan2(ob.tgt.x - c.x, -(ob.tgt.z - c.z));
      arrow.style.transform = `rotate(${(tgtB - camB) * 180 / Math.PI - 90}deg)`;
    } else arrow.style.visibility = 'hidden';
    const keys = $('keys');
    keys.style.display = g.settings.keysHint ? '' : 'none';
    keys.style.opacity = Math.abs(c.v) > 1 ? 0.25 : 1;
    $('orders').style.opacity = Math.abs(c.v) > 1 ? 0.7 : 1;
    if (g.settings.keysHint && !keys.dataset.set) {
      keys.dataset.set = 1;
      keys.innerHTML = '<kbd>W</kbd><kbd>S</kbd> 전후진 · <kbd>A</kbd><kbd>D</kbd> 조향 · <kbd>Space</kbd> 브레이크 · <kbd>R</kbd><kbd>F</kbd> 기어 · <kbd>B</kbd> 블레이드 · <kbd>↑</kbd><kbd>↓</kbd>/휠 날높이 · <kbd>Q</kbd><kbd>E</kbd> 각도 · <kbd>T</kbd> 틸러 · <kbd>C</kbd> 시점 · <kbd>G</kbd> 현황 · <kbd>M</kbd> 지도 · <kbd>J</kbd> 작업 · <kbd>H</kbd> 도움말';
    }
  }

  // ---------- 지도 ----------
  buildMapBase() {
    const W = 260, H = 330, sx = (MAP.x1 - MAP.x0) / W, st = (MAP.t1 - MAP.t0) / H;
    const cv = document.createElement('canvas'); cv.width = W; cv.height = H;
    const ctx = cv.getContext('2d'), img = ctx.createImageData(W, H);
    for (let py = 0; py < H; py++) for (let px = 0; px < W; px++) {
      const x = MAP.x0 + px * sx, t = MAP.t1 - py * st;
      const h = baseHeight(x, -t), hx = baseHeight(x + 2, -t) - h, ht = baseHeight(x, -t - 2) - h;
      const shade = clamp(0.78 + (-hx * 0.5 + ht * 0.3) * 0.6, 0.45, 1);
      let r = 205 * shade, gg = 215 * shade, b = 230 * shade;
      if (Math.floor(h / 10) !== Math.floor(baseHeight(x + sx, -t) / 10)) { r -= 18; gg -= 18; b -= 14; }
      const k = (py * W + px) * 4; img.data[k] = r; img.data[k + 1] = gg; img.data[k + 2] = b; img.data[k + 3] = 255;
    }
    ctx.putImageData(img, 0, 0);
    ctx.fillStyle = 'rgba(30,85,55,0.55)';
    for (const c of this.g.world.circles) if (c.kind === 'tree') ctx.fillRect((c.x - MAP.x0) / sx - 0.7, (MAP.t1 + c.z) / st - 0.7, 1.6, 1.6);
    ctx.fillStyle = '#5a5f66';
    for (const b of this.g.world.boxes) ctx.fillRect((b.x0 - MAP.x0) / sx, (MAP.t1 + b.z0) / st, (b.x1 - b.x0) / sx, (b.z1 - b.z0) / st);
    ctx.strokeStyle = 'rgba(30,30,30,0.8)'; ctx.setLineDash([3, 2]); ctx.lineWidth = 1;
    for (const L of LIFTS) { ctx.beginPath(); ctx.moveTo((L.x - MAP.x0) / sx, (MAP.t1 - L.ta) / st); ctx.lineTo((L.x - MAP.x0) / sx, (MAP.t1 - L.tb) / st); ctx.stroke(); }
    ctx.setLineDash([]);
    this.mapBase = cv; this.mapSX = sx; this.mapST = st;
  }

  drawMapLayer(ctx, W, H, big) {
    const g = this.g, sc = W / (MAP.x1 - MAP.x0), scT = H / (MAP.t1 - MAP.t0);
    ctx.clearRect(0, 0, W, H);
    ctx.drawImage(this.mapBase, 0, 0, W, H);
    const step = big ? 2 : 3, size = step * CELL;
    for (const grid of g.grids) {
      const { nx, nt, q, piste } = grid;
      for (let j = 0; j < nt; j += step) for (let i = 0; i < nx; i += step) {
        const k = j * nx + i; if (!piste[k]) continue;
        const v = q[k];
        ctx.fillStyle = v >= GROOM_Q ? '#2fbf62' : v > 0.3 ? '#f2b12f' : '#e5483b';
        ctx.fillRect((grid.x0 + i * CELL - MAP.x0) * sc, (MAP.t1 - (grid.t0 + j * CELL) - size) * scT, size * sc + 0.6, size * scT + 0.6);
      }
    }
    const P = (x, t) => [(x - MAP.x0) * sc, (MAP.t1 - t) * scT];
    ctx.fillStyle = '#ffd400';
    const gp = GARAGE.pad, [ax, ay] = P(gp.x0, gp.t1), [bx, by] = P(gp.x1, gp.t0);
    ctx.fillRect(ax, ay, bx - ax, by - ay);
    if (g.state.facilities.fuel) { const [fx, fy] = P(MID_FUEL.x, MID_FUEL.t); ctx.fillRect(fx - 3, fy - 3, 6, 6); }
    if (big) {
      ctx.font = 'bold 13px sans-serif'; ctx.textAlign = 'center';
      for (const s of SLOPES) {
        const [x, y] = P(s.cx, s.tTop + 22);
        ctx.fillStyle = 'rgba(0,0,0,0.6)'; ctx.fillRect(x - 46, y - 11, 92, 18);
        ctx.fillStyle = '#fff'; ctx.fillText(`${s.sym} ${s.name}`, x, y + 3);
      }
      const [gx, gy] = P(GARAGE.x, GARAGE.t - 22); ctx.fillStyle = '#ffd400'; ctx.fillText('정비고', gx, gy);
    }
    const c = g.cat, [vx, vy] = P(c.x, -c.z);
    ctx.save(); ctx.translate(vx, vy); ctx.rotate(c.yaw);
    const r = big ? 9 : 5;
    ctx.fillStyle = '#ff8a2a'; ctx.strokeStyle = '#000'; ctx.lineWidth = 1.5;
    ctx.beginPath(); ctx.moveTo(0, -r * 1.4); ctx.lineTo(r, r); ctx.lineTo(-r, r); ctx.closePath(); ctx.fill(); ctx.stroke();
    ctx.restore();
  }

  drawMinimap() { this.drawMapLayer(this.mmx, this.mm.width, this.mm.height, false); }
  drawBigMap() { const cv = $('mapCanvas'); if (cv) this.drawMapLayer(cv.getContext('2d'), cv.width, cv.height, true); }
}
