import * as THREE from 'three';
import { CELL, OFF_DEPTH, GROOM_Q, inPiste, smooth } from './config.js';
import { baseHeight } from './terrain.js';
import { vnoise, fbm } from './noise.js';

const CH = 32;          // 청크 한 변 셀 수
const TALUS = 0.6;      // 이웃 노드 높이차가 이보다 크면 눈이 무너져 흐른다

export function mogul(x, t, ph) {
  const a = vnoise(x / 2.6 + ph * 13.1, t / 3.1 + ph * 7.7) * 2 - 1;
  const b = Math.sin(x * 0.9 + t * 0.42 + ph) * Math.sin(t * 0.85 - x * 0.31 + ph * 2.0);
  return a * 0.65 + b * 0.45;
}

/** 정설 자국(코듀로이) 줄무늬와 정설 현황 오버레이를 셰이더에서 그린다 */
export function createSnowMaterial() {
  const mat = new THREE.MeshStandardMaterial({ vertexColors: true, roughness: 0.8, metalness: 0 });
  const uniforms = { uOverlay: { value: 0 } };
  mat.userData.uniforms = uniforms;
  mat.onBeforeCompile = (sh) => {
    sh.uniforms.uOverlay = uniforms.uOverlay;
    sh.vertexShader = sh.vertexShader
      .replace('#include <common>', `#include <common>
attribute float aGroom; attribute vec2 aDir; attribute float aPiste;
varying float vGroom; varying vec2 vDir; varying float vPiste; varying vec3 vWPos;`)
      .replace('#include <begin_vertex>', `#include <begin_vertex>
vGroom = aGroom; vDir = aDir; vPiste = aPiste; vWPos = (modelMatrix * vec4(transformed, 1.0)).xyz;`);
    sh.fragmentShader = sh.fragmentShader
      .replace('#include <common>', `#include <common>
uniform float uOverlay; varying float vGroom; varying vec2 vDir; varying float vPiste; varying vec3 vWPos;`)
      .replace('#include <color_fragment>', `#include <color_fragment>
{
  vec2 dir = length(vDir) > 0.01 ? normalize(vDir) : vec2(0.0, 1.0);
  vec2 perp = vec2(-dir.y, dir.x);
  float coord = dot(vWPos.xz, perp) / 0.3;
  float w = fwidth(coord);
  float fade = 1.0 - smoothstep(0.3, 0.75, w);
  float stripe = 0.5 + 0.5 * sin(coord * 6.2831853);
  float g = smoothstep(0.3, 0.7, vGroom);
  diffuseColor.rgb *= mix(1.0, 0.86 + 0.14 * stripe, g * fade);
  if (uOverlay > 0.5 && vPiste > 0.5) {
    vec3 oc = vGroom >= 0.6 ? vec3(0.15, 0.85, 0.3) : (vGroom > 0.3 ? vec3(1.0, 0.72, 0.1) : vec3(1.0, 0.22, 0.18));
    diffuseColor.rgb = mix(diffuseColor.rgb, oc, 0.6);
  }
}`);
  };
  return mat;
}

/**
 * 슬로프 하나의 눈 높이장(heightfield).
 * base: 지면, d: 적설 깊이, q: 정설 품질(0~1), dir: 정설 방향(코듀로이 결)
 * 블레이드는 눈을 깎아 앞으로·옆으로 밀고(부피 보존), 틸러는 표면을 고르고 품질을 올리며,
 * 무한궤도는 눈을 눌러 자국을 남긴다.
 */
export class SnowGrid {
  constructor(slope, mat) {
    this.slope = slope;
    const D = slope.dom;
    this.x0 = D.x0; this.t0 = D.t0;
    this.nx = Math.floor((D.x1 - D.x0) / CELL) + 1;
    this.nt = Math.floor((D.t1 - D.t0) / CELL) + 1;
    this.x1 = this.x0 + (this.nx - 1) * CELL; this.t1 = this.t0 + (this.nt - 1) * CELL;
    const n = this.nx * this.nt; this.n = n;
    this.base = new Float32Array(n); this.d = new Float32Array(n); this.q = new Float32Array(n);
    this.dir = new Float32Array(n * 2); this.piste = new Uint8Array(n); this.fixed = new Uint8Array(n);
    this.pisteCount = 0; this.groomCount = 0;
    for (let j = 0; j < this.nt; j++) for (let i = 0; i < this.nx; i++) {
      const k = j * this.nx + i, x = this.x0 + i * CELL, t = this.t0 + j * CELL;
      this.base[k] = baseHeight(x, -t);
      if (inPiste(slope, x, t)) { this.piste[k] = 1; this.pisteCount++; }
      if (i < 2 || j < 2 || i > this.nx - 3 || j > this.nt - 3) this.fixed[k] = 1;
      this.dir[k * 2 + 1] = -1;
    }
    this.cnx = Math.ceil((this.nx - 1) / CH); this.cnt = Math.ceil((this.nt - 1) / CH);
    this.chunks = [];
    this.dirty = new Uint8Array(this.cnx * this.cnt);
    this.dirtyList = [];
    this.group = new THREE.Group();
    this.mat = mat;
    this.snowAccum = 0; this.chunkAccum = new Float32Array(this.cnx * this.cnt); this.rollIdx = 0;
    this._ok = new Uint8Array(4096);
  }

  idx(i, j) { return j * this.nx + i; }

  initSnow(phase) {
    const s = this.slope, nx = this.nx;
    for (let j = 0; j < this.nt; j++) for (let i = 0; i < nx; i++) {
      const k = j * nx + i, x = this.x0 + i * CELL, t = this.t0 + j * CELL;
      const ed = Math.min(i, j, nx - 1 - i, this.nt - 1 - j) * CELL;
      const w = smooth(1.6, 7, ed);
      let dd;
      if (this.piste[k]) dd = 0.85 + mogul(x, t, phase) * s.bumps;
      else dd = 0.8 + fbm(x / 7, t / 7, 2) * 0.25;
      this.d[k] = OFF_DEPTH * (1 - w) + dd * w;
      this.q[k] = 0;
    }
    this.recount();
    this.markAll();
  }

  /** 하루 영업(스키어 통행)·밤새 날씨가 지나간 뒤의 눈 상태 */
  degradeDay({ phase, traffic, snowAdd, melt, snowmaking }) {
    const s = this.slope, nx = this.nx;
    for (let j = 0; j < this.nt; j++) for (let i = 0; i < nx; i++) {
      const k = j * nx + i; if (this.fixed[k]) continue;
      const x = this.x0 + i * CELL, t = this.t0 + j * CELL;
      let dd = this.d[k];
      if (this.piste[k]) {
        this.q[k] = Math.min(this.q[k] * 0.12, 0.15);
        dd += mogul(x, t, phase) * s.bumps * traffic;
        dd += (vnoise(x * 1.4 + phase, t / 7) - 0.5) * 0.08 * traffic;
      }
      dd += snowAdd * (0.85 + 0.3 * vnoise(x / 6 + phase, t / 6));
      dd -= melt;
      if (snowmaking && this.piste[k] && dd < 0.75) dd += (0.75 - dd) * 0.6;
      this.d[k] = Math.max(0.05, dd);
    }
    this.recount();
    this.markAll();
  }

  recount() {
    let c = 0;
    for (let k = 0; k < this.n; k++) if (this.piste[k] && this.q[k] >= GROOM_Q) c++;
    this.groomCount = c;
  }

  get pct() { return this.pisteCount ? this.groomCount / this.pisteCount : 0; }

  avgQuality() {
    let s = 0, c = 0;
    for (let k = 0; k < this.n; k++) if (this.piste[k] && this.q[k] >= GROOM_Q) { s += this.q[k]; c++; }
    return c ? s / c : 0;
  }

  setQ(k, v) {
    const o = this.q[k];
    this.q[k] = v;
    if (this.piste[k]) {
      if (o >= GROOM_Q && v < GROOM_Q) this.groomCount--;
      else if (o < GROOM_Q && v >= GROOM_Q) this.groomCount++;
    }
  }

  // ---------- 메시 ----------
  buildMeshes() {
    const nx = this.nx;
    for (let cj = 0; cj < this.cnt; cj++) for (let ci = 0; ci < this.cnx; ci++) {
      const i0 = ci * CH, j0 = cj * CH;
      const w = Math.min(CH, nx - 1 - i0) + 1, h = Math.min(CH, this.nt - 1 - j0) + 1;
      const nv = w * h;
      const pos = new Float32Array(nv * 3), nor = new Float32Array(nv * 3), col = new Float32Array(nv * 3);
      const gr = new Float32Array(nv), dr = new Float32Array(nv * 2), pi = new Float32Array(nv);
      let v = 0;
      for (let jj = 0; jj < h; jj++) for (let ii = 0; ii < w; ii++, v++) {
        const i = i0 + ii, j = j0 + jj;
        pos[v * 3] = this.x0 + i * CELL; pos[v * 3 + 2] = -(this.t0 + j * CELL);
        pi[v] = this.piste[j * nx + i];
      }
      const index = [];
      for (let jj = 0; jj < h - 1; jj++) for (let ii = 0; ii < w - 1; ii++) {
        const a = jj * w + ii, b = a + 1, c = a + w, d = c + 1;
        index.push(a, b, c, b, d, c);
      }
      const geo = new THREE.BufferGeometry();
      const mk = (arr, n) => { const at = new THREE.BufferAttribute(arr, n); at.setUsage(THREE.DynamicDrawUsage); return at; };
      geo.setAttribute('position', mk(pos, 3));
      geo.setAttribute('normal', mk(nor, 3));
      geo.setAttribute('color', mk(col, 3));
      geo.setAttribute('aGroom', mk(gr, 1));
      geo.setAttribute('aDir', mk(dr, 2));
      geo.setAttribute('aPiste', new THREE.BufferAttribute(pi, 1));
      geo.setIndex(index);
      const mesh = new THREE.Mesh(geo, this.mat);
      mesh.receiveShadow = true;
      const c = { mesh, geo, i0, j0, w, h, pos, nor, col, gr, dr };
      this.chunks.push(c);
      this.group.add(mesh);
      this.updateChunk(this.chunks.length - 1);
      geo.computeBoundingSphere();
      geo.boundingSphere.radius += 6;
    }
    this.dirty.fill(0); this.dirtyList.length = 0;
  }

  updateChunk(ci) {
    const ch = this.chunks[ci];
    const { i0, j0, w, h, pos, nor, col, gr, dr } = ch;
    const { nx, nt, base, d, q, dir, piste } = this;
    let v = 0;
    for (let jj = 0; jj < h; jj++) {
      const j = j0 + jj;
      for (let ii = 0; ii < w; ii++, v++) {
        const i = i0 + ii, k = j * nx + i;
        pos[v * 3 + 1] = base[k] + d[k];
        const kl = i > 0 ? k - 1 : k, kr = i < nx - 1 ? k + 1 : k;
        const kd = j > 0 ? k - nx : k, ku = j < nt - 1 ? k + nx : k;
        const hx = (base[kr] + d[kr] - base[kl] - d[kl]) / ((kr - kl) * CELL);
        const ht = (base[ku] + d[ku] - base[kd] - d[kd]) / (((ku - kd) / nx) * CELL);
        const il = 1 / Math.sqrt(hx * hx + 1 + ht * ht);
        nor[v * 3] = -hx * il; nor[v * 3 + 1] = il; nor[v * 3 + 2] = ht * il;
        const qq = q[k], dd = d[k];
        let r = 0.85 + 0.13 * qq, g = 0.885 + 0.105 * qq, b = 0.955 + 0.045 * qq;
        if (!piste[k]) { r -= 0.02; g -= 0.012; }
        if (dd < 0.25) {
          const m = Math.min(1, (0.25 - dd) / 0.2);
          r = r * (1 - m) + 0.42 * m; g = g * (1 - m) + 0.36 * m; b = b * (1 - m) + 0.3 * m;
        }
        col[v * 3] = r; col[v * 3 + 1] = g; col[v * 3 + 2] = b;
        gr[v] = qq; dr[v * 2] = dir[k * 2]; dr[v * 2 + 1] = dir[k * 2 + 1];
      }
    }
    const at = ch.geo.attributes;
    at.position.needsUpdate = true; at.normal.needsUpdate = true; at.color.needsUpdate = true;
    at.aGroom.needsUpdate = true; at.aDir.needsUpdate = true;
  }

  markChunk(c) { if (!this.dirty[c]) { this.dirty[c] = 1; this.dirtyList.push(c); } }
  markAll() { for (let c = 0; c < this.cnx * this.cnt; c++) this.markChunk(c); }
  markDirtyRange(i0, i1, j0, j1) {
    i0 = Math.max(0, i0 - 1); j0 = Math.max(0, j0 - 1);
    i1 = Math.min(this.nx - 1, i1 + 1); j1 = Math.min(this.nt - 1, j1 + 1);
    const c0 = Math.max(0, Math.floor((i0 - 1) / CH)), c1 = Math.min(this.cnx - 1, Math.floor(i1 / CH));
    const r0 = Math.max(0, Math.floor((j0 - 1) / CH)), r1 = Math.min(this.cnt - 1, Math.floor(j1 / CH));
    for (let cj = r0; cj <= r1; cj++) for (let ci = c0; ci <= c1; ci++) this.markChunk(cj * this.cnx + ci);
  }
  processDirty(budget) {
    let n = 0;
    while (this.dirtyList.length && n < budget) {
      const c = this.dirtyList.shift();
      this.dirty[c] = 0;
      if (this.chunks.length) this.updateChunk(c);
      n++;
    }
    return n;
  }
  flushAll() { while (this.dirtyList.length) this.processDirty(64); }

  // ---------- 조회 ----------
  contains(x, z) {
    const t = -z;
    return x >= this.x0 && x <= this.x1 && t >= this.t0 && t <= this.t1;
  }
  surfaceAt(x, z) {
    const fi = (x - this.x0) / CELL, fj = (-z - this.t0) / CELL;
    if (fi < 0 || fj < 0 || fi > this.nx - 1 || fj > this.nt - 1) return null;
    let i = Math.floor(fi), j = Math.floor(fj);
    if (i >= this.nx - 1) i = this.nx - 2;
    if (j >= this.nt - 1) j = this.nt - 2;
    const u = fi - i, v = fj - j, k = j * this.nx + i, nx = this.nx, B = this.base, D = this.d;
    const h00 = B[k] + D[k], h10 = B[k + 1] + D[k + 1], h01 = B[k + nx] + D[k + nx], h11 = B[k + nx + 1] + D[k + nx + 1];
    return (h00 * (1 - u) + h10 * u) * (1 - v) + (h01 * (1 - u) + h11 * u) * v;
  }
  nodeAt(x, z) {
    const i = Math.round((x - this.x0) / CELL), j = Math.round((-z - this.t0) / CELL);
    if (i < 0 || j < 0 || i >= this.nx || j >= this.nt) return -1;
    return j * this.nx + i;
  }
  rangeFor(cx, cz, rad) {
    const i0 = Math.max(0, Math.floor((cx - rad - this.x0) / CELL)), i1 = Math.min(this.nx - 1, Math.ceil((cx + rad - this.x0) / CELL));
    const j0 = Math.max(0, Math.floor((-cz - rad - this.t0) / CELL)), j1 = Math.min(this.nt - 1, Math.ceil((-cz + rad - this.t0) / CELL));
    if (i0 > i1 || j0 > j1) return null;
    return { i0, i1, j0, j1 };
  }

  // ---------- 변형 ----------
  addD(k, a) {
    if (this.fixed[k]) return;
    this.d[k] += a;
    if (a > 0.015 && this.q[k] > 0.35) this.setQ(k, 0.35);
  }
  splat(x, z, a) {
    const fi = (x - this.x0) / CELL, fj = (-z - this.t0) / CELL;
    const i = Math.floor(fi), j = Math.floor(fj);
    if (i < 0 || j < 0 || i >= this.nx - 1 || j >= this.nt - 1) return;
    const u = fi - i, v = fj - j, k = j * this.nx + i, nx = this.nx;
    this.addD(k, a * (1 - u) * (1 - v)); this.addD(k + 1, a * u * (1 - v));
    this.addD(k + nx, a * (1 - u) * v); this.addD(k + nx + 1, a * u * v);
  }

  /**
   * 블레이드: 날 아래보다 높은 눈은 깎아 날 앞에 싣고(load), 날보다 낮은 곳은 실은 눈으로 메운다.
   * 날의 용량을 넘거나 각도를 주면 실은 눈이 날 끝 옆으로 흘러 둔덕(윈드로)이 된다. 부피는 보존된다.
   * load 단위: 노드 높이(m) 합. 실제 부피 = load × CELL²
   */
  applyBlade(p) {
    const { cx, cz, fx, fz, W, angle, yL, yR, dt, hard } = p;
    let load = p.load;
    const rx = -fz, rz = fx, halfW = W / 2;
    const R = this.rangeFor(cx, cz, halfW + 3.5);
    if (!R) return { cut: 0, ground: false, load };
    const { nx, base, d, fixed } = this;
    const rate = Math.min(1, dt * 16 / hard);
    const fillRate = Math.min(1, dt * 10);
    let cut = 0, ground = false;
    for (let j = R.j0; j <= R.j1; j++) for (let i = R.i0; i <= R.i1; i++) {
      const k = j * nx + i;
      if (fixed[k]) continue;
      const dx = this.x0 + i * CELL - cx, dz = -(this.t0 + j * CELL) - cz;
      const s = dx * rx + dz * rz;
      if (s < -halfW || s > halfW) continue;
      const f = dx * fx + dz * fz;
      const rel = f + angle * 0.35 * s;
      if (rel < -0.35 || rel > 0.45) continue;
      const bottom = yL + (yR - yL) * (s + halfW) / W;
      if (bottom < base[k] + 0.06) ground = true;
      const h = base[k] + d[k];
      if (h > bottom + 0.004) {
        let rem = (h - bottom) * rate;
        const maxRem = d[k] - 0.05;
        if (rem > maxRem) rem = Math.max(0, maxRem);
        if (rem <= 0) continue;
        d[k] -= rem; cut += rem; load += rem;
        if (this.q[k] > 0.35) this.setQ(k, 0.35);
      } else if (h < bottom - 0.01 && load > 0.001) {
        const add = Math.min((bottom - h) * fillRate, load);
        d[k] += add; load -= add;
        if (this.q[k] > 0.35) this.setQ(k, 0.35);
      }
    }
    // 넘치는 눈 → 날 끝 옆으로
    const cap = W * 0.9 / (CELL * CELL);
    let spill = Math.max(0, load - cap) * Math.min(1, dt * 3) + load * Math.abs(angle) * dt * 0.9;
    spill = Math.min(spill, load);
    if (spill > 1e-4) {
      load -= spill;
      const sides = angle > 0.08 ? [[1, 1]] : angle < -0.08 ? [[-1, 1]] : [[-1, 0.5], [1, 0.5]];
      for (const [side, w] of sides) {
        const ss = side * (halfW + 0.7);
        const fe = -angle * 0.35 * ss;
        for (const ff of [0.0, 0.5, 1.0]) this.splat(cx + rx * ss + fx * (fe + ff), cz + rz * ss + fz * (fe + ff), spill * w / 3);
      }
      this.relax(p, R);
    }
    this.markDirtyRange(R.i0, R.i1, R.j0, R.j1);
    return { cut, ground, load };
  }

  /** 블레이드를 들 때: 실은 눈을 날 앞에 내려놓는다 */
  dropLoad(cx, cz, fx, fz, W, load) {
    const rx = -fz, rz = fx;
    const n = Math.max(1, Math.round(W / CELL));
    for (let a = 0; a < n; a++) {
      const s = -W / 2 + (a + 0.5) * W / n;
      for (const ff of [0.6, 1.2]) this.splat(cx + rx * s + fx * ff, cz + rz * s + fz * ff, load / n / 2);
    }
    const R = this.rangeFor(cx, cz, W / 2 + 2);
    if (R) this.markDirtyRange(R.i0, R.i1, R.j0, R.j1);
  }

  relax(p, R) {
    const { cx, cz, fx, fz, W, angle } = p;
    const rx = -fz, rz = fx, halfW = W / 2;
    const w = R.i1 - R.i0 + 1, hh = R.j1 - R.j0 + 1;
    if (this._ok.length < w * hh) this._ok = new Uint8Array(w * hh * 2);
    const ok = this._ok, { nx, base, d, fixed } = this;
    for (let j = R.j0; j <= R.j1; j++) for (let i = R.i0; i <= R.i1; i++) {
      const dx = this.x0 + i * CELL - cx, dz = -(this.t0 + j * CELL) - cz;
      const s = dx * rx + dz * rz, f = dx * fx + dz * fz;
      const rel = f + angle * 0.35 * s;
      ok[(j - R.j0) * w + (i - R.i0)] = (!fixed[j * nx + i] && !(Math.abs(s) <= halfW + 0.3 && rel < 0.5)) ? 1 : 0;
    }
    const pair = (a, b) => {
      const diff = (base[a] + d[a]) - (base[b] + d[b]);
      const ad = Math.abs(diff);
      if (ad <= TALUS) return;
      let m = (ad - TALUS) * 0.25;
      if (diff > 0) { m = Math.min(m, d[a] - 0.05); if (m > 0) { d[a] -= m; d[b] += m; } }
      else { m = Math.min(m, d[b] - 0.05); if (m > 0) { d[b] -= m; d[a] += m; } }
    };
    for (let it = 0; it < 2; it++) {
      for (let j = R.j0; j < R.j1; j++) for (let i = R.i0; i < R.i1; i++) {
        const o = (j - R.j0) * w + (i - R.i0);
        if (!ok[o]) continue;
        const k = j * nx + i;
        if (ok[o + 1]) pair(k, k + 1);
        if (ok[o + w]) pair(k, k + nx);
      }
    }
  }

  /** 틸러: 표면 요철을 주변 평균으로 갈아 고르고, 다진 뒤 코듀로이 결을 남긴다 */
  applyTiller(p) {
    const { cx, cz, fx, fz, W, dist, qual, smoothK } = p;
    const rx = -fz, rz = fx, halfW = W / 2;
    const R = this.rangeFor(cx, cz, halfW + 1.2);
    if (!R) return;
    const { nx, nt, base, d, fixed, dir } = this;
    const a = 1 - Math.exp(-dist * smoothK);
    for (let j = R.j0; j <= R.j1; j++) for (let i = R.i0; i <= R.i1; i++) {
      const k = j * nx + i;
      if (fixed[k]) continue;
      const dx = this.x0 + i * CELL - cx, dz = -(this.t0 + j * CELL) - cz;
      const s = dx * rx + dz * rz;
      if (s < -halfW || s > halfW) continue;
      const f = dx * fx + dz * fz;
      if (f < -0.45 || f > 0.45) continue;
      let s7 = 0, c7 = 0, s9 = 0, c9 = 0;
      for (let jj = Math.max(0, j - 4); jj <= Math.min(nt - 1, j + 4); jj++)
        for (let ii = Math.max(0, i - 4); ii <= Math.min(nx - 1, i + 4); ii++) {
          const kk = jj * nx + ii, hh = base[kk] + d[kk];
          s9 += hh; c9++;
          if (jj >= j - 3 && jj <= j + 3 && ii >= i - 3 && ii <= i + 3) { s7 += hh; c7++; }
        }
      const dev = base[k] + d[k] - s7 / c7;
      d[k] = Math.max(0.05, d[k] - dev * a - 0.012 * dist);
      const after = base[k] + d[k] - s9 / c9;
      let qn = qual * (1 - Math.min(1, Math.abs(after) / 0.16));
      if (d[k] < 0.2) qn = Math.min(qn, 0.3);
      this.setQ(k, qn);
      dir[k * 2] = fx; dir[k * 2 + 1] = fz;
    }
    this.markDirtyRange(R.i0, R.i1, R.j0, R.j1);
  }

  /** 무한궤도: 눈을 누르고(자국), 정설된 면을 망가뜨린다(틸러가 뒤에서 다시 고른다) */
  applyTracks(p) {
    const { cx, cz, fx, fz, gauge, tw, len, dist } = p;
    const rx = -fz, rz = fx;
    const R = this.rangeFor(cx, cz, len / 2 + 1.5);
    if (!R) return;
    const { nx, d, q, fixed } = this;
    const inner = gauge / 2 - tw / 2, outer = gauge / 2 + tw / 2;
    const decay = Math.exp(-dist * 0.3);
    for (let j = R.j0; j <= R.j1; j++) for (let i = R.i0; i <= R.i1; i++) {
      const k = j * nx + i;
      if (fixed[k]) continue;
      const dx = this.x0 + i * CELL - cx, dz = -(this.t0 + j * CELL) - cz;
      const f = dx * fx + dz * fz;
      if (f < -len / 2 || f > len / 2) continue;
      const as = Math.abs(dx * rx + dz * rz);
      if (as < inner || as > outer) continue;
      d[k] = Math.max(0.05, d[k] - 0.004 * dist);
      if (q[k] > 0) this.setQ(k, q[k] * decay);
    }
    this.markDirtyRange(R.i0, R.i1, R.j0, R.j1);
  }

  /** 내리는 눈(또는 녹는 눈)을 청크 하나씩 돌아가며 반영 → 정설 면이 서서히 덮인다 */
  addSnowfall(m) { this.snowAccum += m; }
  rollSnow() {
    const total = this.cnx * this.cnt;
    if (!total) return;
    const c = this.rollIdx; this.rollIdx = (this.rollIdx + 1) % total;
    const amt = this.snowAccum - this.chunkAccum[c];
    if (Math.abs(amt) < 0.003) return;
    this.chunkAccum[c] = this.snowAccum;
    const ci = c % this.cnx, cj = Math.floor(c / this.cnx);
    const i0 = ci * CH, j0 = cj * CH;
    const i1 = Math.min(this.nx - 1, i0 + CH - 1 + (ci === this.cnx - 1 ? 1 : 0));
    const j1 = Math.min(this.nt - 1, j0 + CH - 1 + (cj === this.cnt - 1 ? 1 : 0));
    const { nx, d, q, fixed } = this;
    for (let j = j0; j <= j1; j++) for (let i = i0; i <= i1; i++) {
      const k = j * nx + i;
      if (fixed[k]) continue;
      d[k] = Math.max(0.05, d[k] + amt);
      if (amt > 0 && q[k] > 0) this.setQ(k, Math.max(0, q[k] - amt * 1.2));
    }
    this.markDirtyRange(i0, i1, j0, j1);
  }
}
