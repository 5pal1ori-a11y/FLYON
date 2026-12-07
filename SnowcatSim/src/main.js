import * as THREE from 'three';
import { SLOPES, VEHICLES, UPGRADES, FACILITIES, UPG_MAX, upgradeCost, CELL, OFF_DEPTH, TARGET, SHIFT_START, DEADLINE, SHIFT_END,
  FUEL_PRICE, TOW_FEE, CRASH_FEE, won, clamp, pisteCenter, inPiste } from './config.js';
import { baseHeight, buildTerrainMesh } from './terrain.js';
import { SnowGrid, createSnowMaterial } from './snow.js';
import { World, GARAGE, MID_FUEL } from './world.js';
import { Snowcat } from './vehicle.js';
import { WX, WeatherFX, makeNight, wxAt } from './weather.js';
import { Sfx } from './audio.js';
import { UI } from './ui.js';
import { TouchControls, isTouchDevice } from './touch.js';
import { rng } from './noise.js';

const SAVE_KEY = 'snowcat-night-v1';
const SET_KEY = 'snowcat-night-settings-v3';
export function storeGet(k) { try { const v = localStorage.getItem(k); return v ? JSON.parse(v) : null; } catch (e) { return null; } }
export function storeSet(k, v) { try { localStorage.setItem(k, JSON.stringify(v)); } catch (e) { /* 저장 불가 환경 */ } }
export function storeDel(k) { try { localStorage.removeItem(k); } catch (e) { /* 무시 */ } }

/** 종결 장비: 차량 4종 보유, 모든 업그레이드 최대, 시설 전부 설치 */
function maxOut(st) {
  st.owned = VEHICLES.map(v => v.id);
  st.upgrades = {};
  for (const v of VEHICLES) { st.upgrades[v.id] = {}; for (const u of UPGRADES) st.upgrades[v.id][u.id] = UPG_MAX; }
  st.facilities = {}; for (const f of FACILITIES) st.facilities[f.id] = true;
  if (!st.maxed) { st.current = 'winch'; st.maxed = true; }
  return st;
}
function newState() {
  return maxOut({ money: 250000, day: 1, rating: 45, owned: ['std'], current: 'std', upgrades: { std: {} }, facilities: {}, totalEarned: 0, shifts: 0 });
}

/** 블레이드·틸러가 튀기는 눈 */
class Spray {
  constructor(scene) {
    this.n = 700; this.pos = new Float32Array(this.n * 3); this.vel = new Float32Array(this.n * 3); this.life = new Float32Array(this.n);
    this.geo = new THREE.BufferGeometry();
    this.geo.setAttribute('position', new THREE.BufferAttribute(this.pos, 3).setUsage(THREE.DynamicDrawUsage));
    this.pts = new THREE.Points(this.geo, new THREE.PointsMaterial({ color: 0xffffff, size: 0.18, transparent: true, opacity: 0.85, depthWrite: false }));
    this.pts.frustumCulled = false; scene.add(this.pts); this.i = 0;
    for (let k = 0; k < this.n; k++) this.pos[k * 3 + 1] = -9999;
  }
  emit(x, y, z, vx, vy, vz, spread, count) {
    for (let c = 0; c < count; c++) {
      const k = this.i; this.i = (this.i + 1) % this.n;
      this.pos[k * 3] = x + (Math.random() - 0.5) * spread; this.pos[k * 3 + 1] = y; this.pos[k * 3 + 2] = z + (Math.random() - 0.5) * spread;
      this.vel[k * 3] = vx + (Math.random() - 0.5) * 2; this.vel[k * 3 + 1] = vy + Math.random() * 1.5; this.vel[k * 3 + 2] = vz + (Math.random() - 0.5) * 2;
      this.life[k] = 0.5 + Math.random() * 0.5;
    }
  }
  update(dt) {
    for (let k = 0; k < this.n; k++) {
      if (this.life[k] <= 0) continue;
      this.life[k] -= dt;
      if (this.life[k] <= 0) { this.pos[k * 3 + 1] = -9999; continue; }
      this.vel[k * 3 + 1] -= 9 * dt;
      this.pos[k * 3] += this.vel[k * 3] * dt; this.pos[k * 3 + 1] += this.vel[k * 3 + 1] * dt; this.pos[k * 3 + 2] += this.vel[k * 3 + 2] * dt;
    }
    this.geo.attributes.position.needsUpdate = true;
  }
}

export class Game {
  constructor() {
    const app = document.getElementById('app');
    const r = this.renderer = new THREE.WebGLRenderer({ antialias: true, powerPreference: 'high-performance' });
    r.domElement.className = 'gl';
    r.shadowMap.enabled = true; r.shadowMap.type = THREE.PCFSoftShadowMap;
    r.toneMapping = THREE.ACESFilmicToneMapping; r.toneMappingExposure = 1.0;
    app.prepend(r.domElement);
    this.scene = new THREE.Scene();
    this.camera = new THREE.PerspectiveCamera(62, 1, 0.1, 4000);
    this.isTouch = isTouchDevice();
    this.settings = Object.assign({ quality: 3, volume: 0.7, sens: 1, timeScale: 0.5, keysHint: !this.isTouch, touchUI: this.isTouch }, storeGet(SET_KEY) || {});

    this.snowMat = createSnowMaterial();
    this.grids = SLOPES.map(s => new SnowGrid(s, this.snowMat));
    this.grids.forEach((g, i) => { g.initSnow(1 + i * 3.7); g.buildMeshes(); this.scene.add(g.group); });
    this.scene.add(buildTerrainMesh());
    this.world = new World(this.scene);
    this.fx = new WeatherFX(this.scene);
    this.spray = new Spray(this.scene);
    this.sfx = new Sfx(); this.sfx.setVolume(this.settings.volume);
    this.state = newState();
    this.world.setFacilities(this.state.facilities);
    this.cat = new Snowcat(this.scene, VEHICLES.find(v => v.id === this.state.current), this.state.upgrades[this.state.current]);
    this.env = { groundAt: (x, z) => this.groundAt(x, z), surfaceInfo: (x, z) => this.surfaceInfo(x, z), gridAt: (x, z) => this.gridAt(x, z) };
    this.resetCatToPad();
    this.buildWinch();
    this.cam = { mode: 'third', yaw: 0, pitch: 0.3, fpPitch: 0, dist: 17, dragging: false, pos: new THREE.Vector3(), init: false };
    this.keys = {};
    this.mode = 'title'; this.paused = true; this.shift = null; this.titleT = 0;
    this.crashCD = 0; this.acc = 0; this.hudT = 0; this.mapT = 0; this.orderT = 0; this.warnCD = 0;
    this.applyQuality();
    this.ui = new UI(this);
    this.bindInput();
    this.touch = new TouchControls(this);
    this.touch.setVisible(!!this.settings.touchUI);
    window.addEventListener('resize', () => this.resize()); this.resize();
    this.last = performance.now();
    requestAnimationFrame(t => this.frame(t));
  }

  // ---------- 지형 조회 ----------
  gridAt(x, z) { for (const g of this.grids) if (g.contains(x, z)) return g; return null; }
  groundAt(x, z) {
    const g = this.gridAt(x, z);
    if (g) { const h = g.surfaceAt(x, z); if (h !== null) return h; }
    return baseHeight(x, z) + OFF_DEPTH;
  }
  surfaceInfo(x, z) {
    const g = this.gridAt(x, z);
    if (g) { const k = g.nodeAt(x, z); if (k >= 0) return { q: g.q[k], offPiste: !g.piste[k], hard: g.slope.hard }; }
    const t = -z;
    return { q: t < 45 ? 0.8 : 0.1, offPiste: t >= 45, hard: 1 };
  }
  locName() {
    const c = this.cat, g = this.gridAt(c.x, c.z);
    if (g) return `${g.slope.sym} ${g.slope.name}` + (inPiste(g.slope, c.x, -c.z) ? '' : ' 가장자리');
    if (this.onPad()) return '정비고 작업장';
    if (-c.z < 45) return '베이스';
    if (this.state.facilities.fuel && this.nearMidFuel()) return '중턱 급유소';
    return '숲·비정설 구역';
  }
  onPad() { const p = GARAGE.pad, c = this.cat, t = -c.z; return c.x > p.x0 && c.x < p.x1 && t > p.t0 && t < p.t1; }
  nearMidFuel() { return Math.hypot(this.cat.x - MID_FUEL.x, -this.cat.z - MID_FUEL.t) < 10; }

  resetCatToPad() {
    const c = this.cat;
    c.x = GARAGE.x; c.z = -GARAGE.t; c.yaw = 0; c.v = 0; c.vLat = 0; c.yawRate = 0; c.initialized = false;
    c.bladeRaised = true; c.tillerDown = false; c.winchOn = false; c.winchAnchor = null; c.bladeH = 0; c.bladeAngle = 0;
    if (this.cam) this.cam.init = false;
  }

  buildWinch() {
    const g = new THREE.BufferGeometry().setFromPoints([new THREE.Vector3(), new THREE.Vector3(0, 1, 0)]);
    this.winchLine = new THREE.Line(g, new THREE.LineBasicMaterial({ color: 0x222222 }));
    this.winchLine.visible = false; this.winchLine.frustumCulled = false; this.scene.add(this.winchLine);
    this.anchor = new THREE.Mesh(new THREE.CylinderGeometry(0.4, 0.5, 2.4, 8), new THREE.MeshStandardMaterial({ color: 0xffb000, roughness: 0.5 }));
    this.anchor.visible = false; this.scene.add(this.anchor);
  }

  // ---------- 설정 ----------
  applyQuality() {
    const q = this.settings.quality, r = this.renderer;
    const dpr = window.devicePixelRatio || 1;
    r.setPixelRatio(q === 0 ? Math.min(dpr, 0.85) : q === 1 ? Math.min(dpr, this.isTouch ? 1.25 : 1) : q === 2 ? Math.min(dpr, 1.5) : Math.min(dpr, 2));
    r.shadowMap.enabled = q > 0;
    const sz = q === 3 ? 4096 : q === 2 ? 2048 : 1024, sun = this.world.sun;
    const area = q === 3 ? 95 : 70, sc = sun.shadow.camera;
    sc.left = -area; sc.right = area; sc.top = area; sc.bottom = -area; sc.updateProjectionMatrix();
    r.toneMappingExposure = q === 3 ? 1.08 : 1.0;
    if (sun.shadow.mapSize.x !== sz) { sun.shadow.mapSize.set(sz, sz); if (sun.shadow.map) { sun.shadow.map.dispose(); sun.shadow.map = null; } }
    this.scene.traverse(o => { if (o.material) { const m = Array.isArray(o.material) ? o.material : [o.material]; m.forEach(mm => { mm.needsUpdate = true; }); } });
    this.fx.quality = q === 0 ? 0.35 : q === 1 ? 0.7 : 1;
    this.resize();
  }
  saveSettings() { storeSet(SET_KEY, this.settings); this.sfx.setVolume(this.settings.volume); }
  resize() {
    const w = window.innerWidth, h = window.innerHeight;
    this.renderer.setSize(w, h, false);
    this.camera.aspect = w / h; this.camera.updateProjectionMatrix();
  }

  // ---------- 저장 ----------
  hasSave() { return !!storeGet(SAVE_KEY); }
  save() { storeSet(SAVE_KEY, this.state); }

  newGame() {
    storeDel(SAVE_KEY);
    this.state = newState();
    this.grids.forEach((g, i) => { g.initSnow(1 + i * 3.7); g.flushAll(); });
    this.applyVehicle();
    this.world.setFacilities(this.state.facilities);
    this.startShift();
  }
  continueGame() {
    const s = storeGet(SAVE_KEY);
    if (!s) return this.newGame();
    this.state = maxOut(Object.assign(newState(), s));
    const st = this.state;
    this.grids.forEach((g, i) => {
      g.initSnow(st.day * 0.71 + i * 3.7);
      g.degradeDay({ phase: st.day * 1.37 + i, traffic: 0.6 + st.rating / 100 * 0.8, snowAdd: 0, melt: 0, snowmaking: !!st.facilities.snowmaking });
      g.flushAll();
    });
    this.applyVehicle();
    this.world.setFacilities(st.facilities);
    this.startShift();
  }
  applyVehicle() {
    const st = this.state, spec = VEHICLES.find(v => v.id === st.current) || VEHICLES[0];
    this.cat.setSpec(spec, st.upgrades[spec.id] || {});
    this.cat.fuel = this.cat.st.fuelMax;
  }
  toTitle() {
    if (this.shift && !this.shift.ended) this.save();
    this.mode = 'title'; this.paused = true; this.shift = null;
    this.sfx.silence();
    this.ui.showTitle();
  }

  // ---------- 근무 흐름 ----------
  nightFor(day) { return makeNight(rng(day * 7919 + 101), day); }
  ratingMult() { return 0.8 + this.state.rating / 100 * 0.5; }

  startShift() {
    const st = this.state;
    this.shift = {
      time: SHIFT_START, orders: SLOPES.map(s => ({ id: s.id, accepted: false, done: false, pay: 0 })),
      costs: { fuel: 0, tow: 0, crash: 0 }, earned: 0, startGroom: this.grids.map(g => g.groomCount),
      night: this.nightFor(st.day), lastKind: null, ended: false, hints: {},
    };
    this.fx.cur = { ...WX[wxAt(this.shift.night, SHIFT_START)] };
    this.resetCatToPad();
    const need = this.cat.st.fuelMax - this.cat.fuel;
    if (need > 0.5) { const cost = Math.round(need * FUEL_PRICE); st.money -= cost; this.shift.costs.fuel += cost; this.cat.fuel = this.cat.st.fuelMax; }
    this.mode = 'play'; this.paused = true;
    this.ui.hideTitle();
    this.ui.openBoard(true);
  }

  beginDriving() {
    this.paused = false;
    if (this.state.day === 1 && !this.shift.hints.intro) {
      this.shift.hints.intro = true;
      this.ui.toast('W 전진 · A/D 조향 · 마우스 드래그로 둘러보기. 화살표(➤)를 따라 슬로프로 가세요', 'info', 7000);
    }
  }

  checkOrders() {
    for (const o of this.shift.orders) {
      if (!o.accepted || o.done) continue;
      if (this.grids[o.id].pct >= TARGET) this.completeOrder(o);
    }
  }

  completeOrder(o) {
    const sh = this.shift, s = SLOPES[o.id], g = this.grids[o.id];
    const acc = g.avgQuality(), area = g.groomCount * CELL * CELL, mult = this.ratingMult();
    const b = {
      base: s.pay,
      area: Math.round(area * 22 * s.mult),
      acc: Math.round(s.pay * clamp((acc - 0.7) / 0.3, 0, 1) * 0.35),
      time: Math.round(s.pay * clamp((DEADLINE - sh.time) / 240, 0, 1) * 0.3),
      mult, accVal: acc, areaVal: area, late: sh.time > DEADLINE,
    };
    let total = (b.base + b.area + b.acc + b.time) * mult;
    if (b.late) total *= 0.5;
    b.total = Math.round(total);
    o.done = true; o.pay = b.total; o.breakdown = b;
    this.state.money += b.total; sh.earned += b.total;
    this.sfx.jingle();
    this.ui.toast(`✅ ${s.sym} ${s.name} 정설 완료! +${won(b.total)}  (면적 ${Math.round(area).toLocaleString()}㎡ · 정확도 ${Math.round(acc * 100)}%${b.late ? ' · 마감 지남 50%' : ''})`, 'good', 6000);
  }

  endShift(auto) {
    const sh = this.shift, st = this.state;
    if (!sh || sh.ended) return;
    sh.ended = true; this.paused = true;
    const lines = [];
    for (const o of sh.orders) if (o.done) {
      const s = SLOPES[o.id], b = o.breakdown;
      lines.push({ t: `${s.sym} ${s.name} 작업 보수`, v: o.pay, sub: `기본 ${won(b.base)} · 면적 ${won(b.area)} · 정확도 ${won(b.acc)} · 시간 ${won(b.time)} · 평가 배율 ×${b.mult.toFixed(2)}${b.late ? ' · 지각 50%' : ''}` });
      const pct = this.grids[o.id].pct;
      const bonus = Math.round(s.pay * clamp((pct - TARGET) / (1 - TARGET), 0, 1) * 0.3);
      if (bonus > 0) { lines.push({ t: `  완성도 보너스 (${Math.round(pct * 100)}%)`, v: bonus }); st.money += bonus; }
    }
    let free = 0;
    this.grids.forEach((g, i) => { if (!sh.orders[i].accepted) { const d = g.groomCount - sh.startGroom[i]; if (d > 0) free += d * CELL * CELL * 8; } });
    free = Math.round(free);
    if (free > 0) { lines.push({ t: '자율 정설 수당(지시 외 슬로프)', v: free }); st.money += free; }
    for (const o of sh.orders) if (o.accepted && !o.done) {
      const p = -Math.round(SLOPES[o.id].pay * 0.1);
      lines.push({ t: `${SLOPES[o.id].name} 미완료 위약금`, v: p }); st.money += p;
    }
    if (auto && !this.onPad()) { lines.push({ t: '근무 종료 시 정비고 밖 → 견인', v: -TOW_FEE }); st.money -= TOW_FEE; }
    if (sh.costs.fuel) lines.push({ t: '연료비', v: -sh.costs.fuel });
    if (sh.costs.tow) lines.push({ t: '견인비', v: -sh.costs.tow });
    if (sh.costs.crash) lines.push({ t: '충돌 수리비', v: -sh.costs.crash });
    const net = lines.reduce((a, l) => a + (l.t.startsWith('  ') || !l.t ? l.v : l.v), 0);
    const pcts = this.grids.map(g => g.pct);
    const avg = pcts.reduce((a, b) => a + b, 0) / pcts.length;
    const before = st.rating;
    const target = 25 + 75 * avg + (st.facilities.lights ? 5 : 0);
    st.rating = clamp(before + (target - before) * 0.5, 0, 100);
    st.shifts++;
    st.totalEarned += Math.max(0, net);
    const rep = { day: st.day, lines, net, before, after: st.rating, pcts, quals: this.grids.map(g => g.avgQuality()), auto };
    st.day++;
    this.lastReport = rep;
    this.save();
    this.sfx.silence();
    this.ui.openReport(rep);
  }

  /** 낮 영업(스키어)과 날씨가 슬로프를 다시 망가뜨린 뒤 다음 밤 근무 */
  nextShift() {
    const st = this.state;
    const r = rng(st.day * 3301 + 7);
    const prev = this.shift ? this.shift.night.main : 'clear';
    const snowAdd = r() < 0.25 ? 0.05 + r() * 0.06 : 0;
    const melt = prev === 'warm' ? 0.06 : 0;
    const traffic = 0.6 + st.rating / 100 * 0.8;
    this.grids.forEach((g, i) => {
      g.degradeDay({ phase: st.day * 1.37 + i, traffic, snowAdd, melt, snowmaking: !!st.facilities.snowmaking });
      g.flushAll();
    });
    this.startShift();
  }

  // ---------- 상호작용 ----------
  refuel(where) {
    const c = this.cat, st = this.state;
    const need = c.st.fuelMax - c.fuel;
    if (need < 0.5) { this.ui.toast('연료가 가득 차 있어요'); return; }
    const affordable = Math.max(0, Math.min(need, st.money / FUEL_PRICE));
    if (affordable < 0.5) { this.ui.toast('돈이 부족해 급유할 수 없어요', 'bad'); return; }
    const cost = Math.round(affordable * FUEL_PRICE);
    c.fuel += affordable; st.money -= cost;
    if (this.shift) this.shift.costs.fuel += cost;
    this.sfx.blip(660, 0.15, 'triangle');
    this.ui.toast(`⛽ ${where} 급유 ${affordable.toFixed(0)}L · -${won(cost)}`);
  }
  tow() {
    const st = this.state;
    st.money -= TOW_FEE; if (this.shift) this.shift.costs.tow += TOW_FEE;
    this.resetCatToPad();
    this.cat.fuel = Math.max(this.cat.fuel, 12);
    this.ui.toast(`🚚 정비고로 견인됨 · -${won(TOW_FEE)}`, 'bad');
  }
  interact() {
    const c = this.cat;
    if (this.onPad() && Math.abs(c.v) < 1.5) { this.ui.openGarage(); return; }
    if (this.state.facilities.fuel && this.nearMidFuel() && Math.abs(c.v) < 1.5) { this.refuel('중턱 급유소'); return; }
    if (c.fuel <= 0.5) { this.tow(); return; }
  }
  toggleWinch() {
    const c = this.cat;
    if (!c.st.winch) { this.ui.toast('윈치는 특수지형 차량(SC-W 마운틴)에만 있어요', 'bad'); return; }
    if (c.winchOn) { c.winchOn = false; c.winchAnchor = null; this.ui.toast('윈치 해제'); this.sfx.blip(440); return; }
    const g = this.gridAt(c.x, c.z);
    if (!g) { this.ui.toast('슬로프 안에서만 윈치를 걸 수 있어요', 'bad'); return; }
    const s = g.slope, t = s.tTop + 9, x = pisteCenter(s, s.tTop);
    c.winchAnchor = { x, z: -t, y: baseHeight(x, -t) + 1.5 };
    c.winchOn = true;
    this.anchor.position.set(x, c.winchAnchor.y, -t);
    this.ui.toast(`🪝 윈치 연결: ${s.name} 정상 앵커`, 'good');
    this.sfx.blip(880);
  }

  buyVehicle(id) {
    const v = VEHICLES.find(x => x.id === id), st = this.state;
    if (!v || st.owned.includes(id) || st.money < v.price) return;
    st.money -= v.price; st.owned.push(id); st.upgrades[id] = st.upgrades[id] || {};
    this.useVehicle(id);
    this.sfx.jingle();
    this.save();
  }
  useVehicle(id) {
    const st = this.state;
    if (!st.owned.includes(id)) return;
    st.current = id;
    const spec = VEHICLES.find(x => x.id === id);
    this.cat.setSpec(spec, st.upgrades[id] || {});
    this.cat.fuel = this.cat.st.fuelMax;
    this.resetCatToPad();
    this.save();
  }
  buyUpgrade(uid) {
    const st = this.state, cur = st.current, u = UPGRADES.find(x => x.id === uid);
    const ups = st.upgrades[cur] = st.upgrades[cur] || {};
    const lvl = ups[uid] || 0;
    if (lvl >= UPG_MAX) return;
    const cost = upgradeCost(u, lvl);
    if (st.money < cost) return;
    st.money -= cost; ups[uid] = lvl + 1;
    const fuel = this.cat.fuel;
    this.cat.setSpec(VEHICLES.find(x => x.id === cur), ups);
    this.cat.fuel = uid === 'tank' ? Math.min(this.cat.st.fuelMax, fuel + (this.cat.st.fuelMax - fuel)) : Math.min(fuel, this.cat.st.fuelMax);
    this.sfx.blip(990, 0.12, 'triangle');
    this.save();
  }
  buyFacility(id) {
    const f = FACILITIES.find(x => x.id === id), st = this.state;
    if (!f || st.facilities[id] || st.money < f.price) return;
    st.money -= f.price; st.facilities[id] = true;
    this.world.setFacilities(st.facilities);
    this.sfx.jingle();
    this.save();
  }

  // ---------- 입력 ----------
  bindInput() {
    const block = ['Space', 'ArrowUp', 'ArrowDown', 'ArrowLeft', 'ArrowRight', 'Tab', 'Enter', 'F1'];
    window.addEventListener('keydown', (e) => {
      if (e.target && (e.target.tagName === 'INPUT' || e.target.tagName === 'SELECT') && e.code !== 'Escape') return;
      if (block.includes(e.code)) e.preventDefault();
      this.keys[e.code] = true;
      if (!e.repeat) this.onKey(e.code);
    });
    window.addEventListener('keyup', (e) => { this.keys[e.code] = false; });
    window.addEventListener('blur', () => { this.keys = {}; this.cam.dragging = false; });
    const cv = this.renderer.domElement;
    cv.addEventListener('contextmenu', e => e.preventDefault());
    cv.addEventListener('mousedown', (e) => {
      if (this.isTouch && e.sourceCapabilities && e.sourceCapabilities.firesTouchEvents) return; this.sfx.init(); this.cam.dragging = true; this.cam.lx = e.clientX; this.cam.ly = e.clientY; });
    window.addEventListener('mouseup', () => { this.cam.dragging = false; });
    window.addEventListener('mousemove', (e) => {
      const c = this.cam;
      if (!c.dragging) return;
      const dx = e.clientX - c.lx, dy = e.clientY - c.ly; c.lx = e.clientX; c.ly = e.clientY;
      this.lookDrag(dx, dy, 1);
    });
    cv.addEventListener('wheel', (e) => {
      e.preventDefault();
      if (this.mode !== 'play' || this.paused) return;
      const d = Math.sign(e.deltaY);
      if (e.shiftKey || this.cam.mode === 'free') { this.cam.dist = clamp(this.cam.dist + d * 1.5, 8, 45); return; }
      this.cat.bladeH = clamp(this.cat.bladeH - d * 0.05, -0.4, 0.9);
    }, { passive: false });
  }

  lookDrag(dx, dy, mul) {
    const c = this.cam, s = 0.005 * this.settings.sens * mul;
    c.yaw -= dx * s;
    if (c.mode === 'cab') { c.yaw = clamp(c.yaw, -2.2, 2.2); c.fpPitch = clamp(c.fpPitch - dy * s, -0.9, 0.6); }
    else c.pitch = clamp(c.pitch + dy * s, 0.05, 1.2);
    this.lastLook = performance.now();
  }

  onKey(code) {
    const ui = this.ui;
    if (ui.isOpen()) {
      if (code === 'Escape' || (code === 'KeyM' && ui.cur === 'map') || (code === 'KeyJ' && ui.cur === 'board' && !ui.boardStart) || (code === 'KeyH' && ui.cur === 'help')) ui.back();
      return;
    }
    if (this.mode !== 'play' || this.paused) return;
    const c = this.cat;
    switch (code) {
      case 'KeyR': if (c.gear < 3) { c.gear++; this.sfx.blip(700, 0.05); } break;
      case 'KeyF': if (c.gear > 1) { c.gear--; this.sfx.blip(500, 0.05); } break;
      case 'KeyB': c.bladeRaised = !c.bladeRaised; this.sfx.blip(c.bladeRaised ? 620 : 420, 0.08); break;
      case 'KeyT': c.tillerDown = !c.tillerDown; this.sfx.blip(c.tillerDown ? 420 : 620, 0.08); break;
      case 'KeyZ': c.bladeAngle = 0; break;
      case 'KeyC': this.cam.mode = this.cam.mode === 'third' ? 'cab' : 'third'; this.cam.yaw = 0; this.cam.fpPitch = 0; this.cam.init = false; break;
      case 'KeyV': this.cam.yaw = 0; this.cam.fpPitch = 0; this.cam.pitch = 0.3; break;
      case 'KeyG': { const u = this.snowMat.userData.uniforms.uOverlay; u.value = u.value > 0.5 ? 0 : 1; ui.toast(u.value ? '정설 현황 보기: 초록=완료 · 노랑=부족 · 빨강=미정설' : '정설 현황 보기 끔'); break; }
      case 'KeyM': ui.openMap(); break;
      case 'KeyL': c.lights = !c.lights; c.applyLights(); break;
      case 'KeyK': this.toggleWinch(); break;
      case 'KeyJ': ui.openBoard(false); break;
      case 'Enter': this.interact(); break;
      case 'KeyH': case 'F1': ui.openHelp(false); break;
      case 'Escape': case 'KeyP': ui.openPause(); break;
    }
  }

  // ---------- 루프 ----------
  frame(now) {
    requestAnimationFrame(t => this.frame(t));
    let dt = (now - this.last) / 1000; this.last = now;
    if (dt > 0.1) dt = 0.1;
    try {
      const playing = this.mode === 'play' && !this.paused;
      if (playing) this.update(dt); else this.titleT += dt;
      this.updateVisuals(dt, playing);
      this.renderer.render(this.scene, this.camera);
    } catch (e) {
      const el = document.getElementById('err'); if (el && !el.textContent) el.textContent = '오류: ' + (e && e.stack || e);
      throw e;
    }
  }

  collideCat() {
    const c = this.cat;
    const fx = Math.sin(c.yaw), fz = -Math.cos(c.yaw);
    let hit = null;
    for (const f of [2.2, 0, -2.2]) {
      const res = this.world.collide(c.x + fx * f, c.z + fz * f, 2.1);
      if (res) { c.x += res.px; c.z += res.pz; hit = res.hit; }
    }
    // 블레이드 끝(앞)
    if (!c.bladeRaised || true) {
      const res = this.world.collide(c.x + fx * 4.2, c.z + fz * 4.2, 1.0);
      if (res) { c.x += res.px; c.z += res.pz; hit = hit || res.hit; }
    }
    if (hit) {
      if (Math.abs(c.v) > 2.2 && hit !== 'edge' && this.crashCD <= 0) {
        this.state.money -= CRASH_FEE; this.shift.costs.crash += CRASH_FEE; this.crashCD = 2.5;
        this.sfx.blip(140, 0.25, 'sawtooth', 0.25);
        const nm = { tree: '나무', rock: '바위', building: '건물', car: '차량', tower: '리프트 기둥', lamp: '조명탑', pump: '주유기', sign: '표지판' }[hit] || '장애물';
        this.ui.toast(`💥 ${nm}에 충돌! 수리비 -${won(CRASH_FEE)}`, 'bad');
      }
      c.v *= 0.3;
    }
  }

  update(dt) {
    const sh = this.shift, c = this.cat, k = this.keys;
    if (k.ArrowUp) c.bladeH = Math.min(0.9, c.bladeH + 0.5 * dt);
    if (k.ArrowDown) c.bladeH = Math.max(-0.4, c.bladeH - 0.5 * dt);
    if (k.KeyQ || k.ArrowLeft) c.bladeAngle = Math.max(-1, c.bladeAngle - 1.2 * dt);
    if (k.KeyE || k.ArrowRight) c.bladeAngle = Math.min(1, c.bladeAngle + 1.2 * dt);
    const T = this.touch;
    const inp = {
      thr: clamp((k.KeyW ? 1 : 0) - (k.KeyS ? 1 : 0) + T.thr, -1, 1),
      steer: clamp((k.KeyD ? 1 : 0) - (k.KeyA ? 1 : 0) + T.steer, -1, 1),
      brake: !!k.Space || T.brake,
    };
    this.acc += dt;
    const h = 1 / 60; let n = 0;
    while (this.acc >= h && n < 6) {
      c.step(h, inp, this.env);
      this.collideCat();
      c.applyTools(h, this.env);
      this.acc -= h; n++;
    }
    if (n >= 6) this.acc = 0;
    this.crashCD -= dt;
    // 윈치 케이블이 너무 길면 풀림
    if (c.winchOn && c.winchAnchor) {
      const L = Math.hypot(c.x - c.winchAnchor.x, c.z - c.winchAnchor.z);
      if (L > 420 || !this.gridAt(c.x, c.z)) { c.winchOn = false; c.winchAnchor = null; this.ui.toast('윈치가 풀렸어요(슬로프 밖/케이블 길이 초과)'); }
    }
    // 시간·날씨
    const ts = this.settings.timeScale;
    sh.time += dt * ts;
    const kind = wxAt(sh.night, sh.time);
    this.fx.blend(WX[kind], dt);
    if (kind !== sh.lastKind) {
      if (sh.lastKind) this.ui.toast(`날씨 변화: ${WX[kind].icon} ${WX[kind].name}` + (kind === 'blizzard' ? ' — 시야가 나빠지고 눈이 빠르게 쌓여요!' : ''), kind === 'blizzard' ? 'bad' : 'info', 5000);
      sh.lastKind = kind;
    }
    const snowM = this.fx.cur.snow / 60 * dt * ts;
    if (snowM !== 0) for (const g of this.grids) g.addSnowfall(snowM);
    for (const g of this.grids) g.rollSnow();
    // 작업 진행
    this.orderT += dt;
    if (this.orderT > 0.4) { this.orderT = 0; this.checkOrders(); }
    if (!sh.hints.fuel && c.fuel < c.st.fuelMax * 0.15) { sh.hints.fuel = true; this.ui.toast('⛽ 연료가 15% 남았어요. 정비고(또는 중턱 급유소)에서 Enter로 급유하세요', 'bad', 6000); this.sfx.warn(); }
    if (!sh.hints.deadline && sh.time >= DEADLINE - 60) { sh.hints.deadline = true; this.ui.toast('⏰ 마감 1시간 전(05:00)! 06:00 이후 완료는 보수 50%', 'bad', 5000); }
    if (!sh.hints.slope && this.gridAt(c.x, c.z) && c.bladeRaised && !c.tillerDown) { sh.hints.slope = true; this.ui.toast('슬로프 도착! T로 틸러를 내리고 천천히 전진하세요. 모굴이 크면 B로 블레이드를 내려 먼저 깎으세요', 'info', 8000); }
    // 눈 튀김
    const fx = Math.sin(c.yaw), fz = -Math.cos(c.yaw);
    if (c.cutRate > 0.4 || (c.loadM3 > 0.3 && Math.abs(c.v) > 0.5)) {
      const sx = c.right3.x * c.st.bladeW * 0.5 * (c.bladeAngle >= 0 ? 1 : -1);
      const sz = c.right3.z * c.st.bladeW * 0.5 * (c.bladeAngle >= 0 ? 1 : -1);
      this.spray.emit(c.x + fx * 4.6 + sx, c.y + 0.8, c.z + fz * 4.6 + sz, fx * c.v * 0.6 + sx * 0.4, 1.2, fz * c.v * 0.6 + sz * 0.4, 1, Math.min(6, 1 + (c.cutRate + c.loadM3) | 0));
    }
    if (c.tillerActive) this.spray.emit(c.x - fx * 5.2, c.y + 0.4, c.z - fz * 5.2, -fx * 2, 1.8, -fz * 2, c.st.tillerW, 3);
    if (sh.time >= SHIFT_END) this.endShift(true);
  }

  updateCamera(dt) {
    const c = this.cat, cm = this.cam, cam = this.camera;
    if (this.mode === 'title') {
      const a = Math.sin(this.titleT * 0.05) * 0.6;
      cam.up.set(0, 1, 0);
      cam.position.set(-40 + Math.sin(a) * 120, 38, 95 + Math.cos(a) * 20);
      cam.lookAt(-40 + Math.sin(a) * 40, 40, -220);
      cm.init = false;
      return;
    }
    if (cm.mode === 'cab') { c.cabCamera(cam, cm.yaw, cm.fpPitch); return; }
    if (!cm.dragging && Math.abs(c.v) > 1 && performance.now() - (this.lastLook || 0) > 1500) cm.yaw *= Math.exp(-dt * 0.8);
    const hd = c.yaw + cm.yaw, fx = Math.sin(hd), fz = -Math.cos(hd);
    const dist = cm.dist * (cam.aspect < 1 ? 1.6 : 1);
    const tgt = new THREE.Vector3(c.x, c.y + 2.6, c.z);
    const des = new THREE.Vector3(c.x - fx * dist * Math.cos(cm.pitch), c.y + 2.6 + dist * Math.sin(cm.pitch), c.z - fz * dist * Math.cos(cm.pitch));
    const gy = this.groundAt(des.x, des.z) + 1.5;
    if (des.y < gy) des.y = gy;
    if (!cm.init) { cm.pos.copy(des); cm.init = true; } else cm.pos.lerp(des, 1 - Math.exp(-dt * 6));
    cam.position.copy(cm.pos); cam.up.set(0, 1, 0); cam.lookAt(tgt);
  }

  updateVisuals(dt, playing) {
    const c = this.cat;
    const time = this.shift ? this.shift.time : SHIFT_START - 25;
    const focus = new THREE.Vector3(c.x, c.y, c.z);
    const night = this.world.updateSky(time, this.fx.cur, this.camera.position, focus, !!this.state.facilities.lights);
    this.night = night;
    c.updateVisual(dt, night);
    this.updateCamera(dt);
    this.world.updateLamps(this.camera.position, night);
    const tod = ((time % 1440) + 1440) % 1440;
    this.world.updateLifts(playing ? dt : dt * 0.3, tod > 510 && tod < 1050);
    this.fx.update(dt, this.camera.position);
    this.spray.update(dt);
    let budget = 10;
    for (const g of this.grids) budget -= g.processDirty(Math.max(2, budget));
    if (c.winchOn && c.winchAnchor) {
      const p = this.winchLine.geometry.attributes.position;
      const rear = new THREE.Vector3(0, 2.2, 3.2); c.root.localToWorld(rear);
      p.setXYZ(0, rear.x, rear.y, rear.z); p.setXYZ(1, c.winchAnchor.x, c.winchAnchor.y + 1, c.winchAnchor.z); p.needsUpdate = true;
      this.winchLine.visible = true; this.anchor.visible = true;
    } else { this.winchLine.visible = false; this.anchor.visible = false; }
    if (this.mode === 'play' && this.shift) {
      this.hudT -= dt;
      if (this.hudT <= 0) { this.hudT = 0.1; this.ui.hud(); if (this.settings.touchUI) this.touch.refresh(); }
      this.mapT -= dt;
      if (this.mapT <= 0) { this.mapT = 0.5; this.ui.drawMinimap(); if (this.ui.cur === 'map') this.ui.drawBigMap(); }
    }
    this.sfx.update({ running: this.mode === 'play' && !this.paused && c.fuel > 0, speed: c.v, load: c.powFrac, tiller: c.tillerActive, cut: c.cutRate, wind: this.mode === 'play' ? this.fx.cur.wind : 0, reverse: playing && c.v < -0.3 });
  }
}

window.addEventListener('DOMContentLoaded', () => {
  try {
    window.game = new Game();
    document.getElementById('loading').classList.add('hidden');
  } catch (e) {
    document.getElementById('loading').textContent = '3D를 시작하지 못했어요. WebGL을 지원하는 PC 브라우저(크롬·엣지·파이어폭스)에서 열어 주세요.\n' + (e && e.message);
    throw e;
  }
});
