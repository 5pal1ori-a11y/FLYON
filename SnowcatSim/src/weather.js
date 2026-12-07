import * as THREE from 'three';
import { SHIFT_START, SHIFT_END } from './config.js';

export const WX = {
  clear:    { id: 'clear', name: '맑음', icon: '☀️', snow: 0, fog: 0.0012, wind: 0.05, part: 0, cloud: 0 },
  cloudy:   { id: 'cloudy', name: '흐림', icon: '☁️', snow: 0, fog: 0.0026, wind: 0.15, part: 0, cloud: 0.7 },
  snow:     { id: 'snow', name: '눈', icon: '🌨️', snow: 0.03, fog: 0.006, wind: 0.3, part: 0.45, cloud: 0.85 },
  blizzard: { id: 'blizzard', name: '눈보라', icon: '🌪️', snow: 0.08, fog: 0.03, wind: 1, part: 1, cloud: 1 },
  warm:     { id: 'warm', name: '포근함', icon: '🌡️', snow: -0.015, fog: 0.0024, wind: 0.05, part: 0, cloud: 0.3 },
};

/** 하룻밤 날씨 일정. snow는 m/시간(음수는 녹음) */
export function makeNight(r, day) {
  if (day === 1) return { main: 'clear', segs: [{ from: SHIFT_START, to: SHIFT_END, kind: 'clear' }] };
  const p = r();
  const main = p < 0.3 ? 'clear' : p < 0.55 ? 'cloudy' : p < 0.8 ? 'snow' : p < 0.9 ? 'warm' : 'blizzard';
  const segs = [];
  if (main === 'blizzard') {
    const a = SHIFT_START + 60 + Math.floor(r() * 4) * 60;
    segs.push({ from: SHIFT_START, to: a, kind: 'snow' }, { from: a, to: a + 180, kind: 'blizzard' }, { from: a + 180, to: SHIFT_END, kind: 'snow' });
  } else if ((main === 'snow' || main === 'cloudy') && r() < 0.3) {
    const a = SHIFT_START + 240 + Math.floor(r() * 5) * 60;
    segs.push({ from: SHIFT_START, to: a, kind: main }, { from: a, to: a + 90 + Math.floor(r() * 3) * 30, kind: 'blizzard' });
    segs.push({ from: segs[1].to, to: SHIFT_END, kind: 'snow' });
  } else segs.push({ from: SHIFT_START, to: SHIFT_END, kind: main });
  return { main, segs };
}

export function wxAt(night, min) {
  for (const s of night.segs) if (min >= s.from && min < s.to) return s.kind;
  return night.segs[night.segs.length - 1].kind;
}

function flakeTexture() {
  const c = document.createElement('canvas'); c.width = c.height = 32;
  const g = c.getContext('2d'); const gr = g.createRadialGradient(16, 16, 0, 16, 16, 16);
  gr.addColorStop(0, 'rgba(255,255,255,1)'); gr.addColorStop(0.5, 'rgba(255,255,255,0.7)'); gr.addColorStop(1, 'rgba(255,255,255,0)');
  g.fillStyle = gr; g.fillRect(0, 0, 32, 32);
  return new THREE.CanvasTexture(c);
}

/** 내리는 눈 파티클 + 날씨 값을 부드럽게 바꿔 준다 */
export class WeatherFX {
  constructor(scene) {
    this.max = 9000;
    this.pos = new Float32Array(this.max * 3);
    this.vel = new Float32Array(this.max);
    for (let i = 0; i < this.max; i++) {
      this.pos[i * 3] = (Math.random() - 0.5) * 90; this.pos[i * 3 + 1] = Math.random() * 40; this.pos[i * 3 + 2] = (Math.random() - 0.5) * 90;
      this.vel[i] = 0.7 + Math.random() * 0.8;
    }
    this.geo = new THREE.BufferGeometry();
    this.geo.setAttribute('position', new THREE.BufferAttribute(this.pos, 3).setUsage(THREE.DynamicDrawUsage));
    this.mat = new THREE.PointsMaterial({ color: 0xffffff, size: 0.16, map: flakeTexture(), transparent: true, depthWrite: false, opacity: 0.9 });
    this.points = new THREE.Points(this.geo, this.mat);
    this.points.frustumCulled = false;
    scene.add(this.points);
    this.cur = { ...WX.clear };
    this.windDir = 0.6;
    this.quality = 1;
  }

  /** target 날씨로 서서히 전환 */
  blend(target, dt) {
    const k = Math.min(1, dt * 0.25);
    for (const key of ['snow', 'fog', 'wind', 'part', 'cloud']) this.cur[key] += (target[key] - this.cur[key]) * k;
    this.cur.id = target.id; this.cur.name = target.name; this.cur.icon = target.icon;
  }

  update(dt, cam) {
    const n = Math.floor(this.max * Math.min(1, this.cur.part) * this.quality);
    this.geo.setDrawRange(0, n);
    this.points.visible = n > 10;
    if (!this.points.visible) return;
    const w = this.cur.wind;
    const wx = Math.cos(this.windDir) * w * 14, wz = Math.sin(this.windDir) * w * 14;
    const P = this.pos;
    const t = performance.now() * 0.001;
    // 눈송이는 월드 좌표에 있고, 카메라 주변 90m 상자 안에서 순환한다
    for (let i = 0; i < n; i++) {
      const fall = this.vel[i] * (2.2 + w * 3);
      let x = P[i * 3] + (wx + Math.sin(t + i) * 0.6) * dt;
      let y = P[i * 3 + 1] - fall * dt;
      let z = P[i * 3 + 2] + (wz + Math.cos(t * 1.3 + i) * 0.6) * dt;
      if (y < cam.y - 20) y += 45; else if (y > cam.y + 25) y -= 45;
      if (x - cam.x > 45) x -= 90; else if (x - cam.x < -45) x += 90;
      if (z - cam.z > 45) z -= 90; else if (z - cam.z < -45) z += 90;
      P[i * 3] = x; P[i * 3 + 1] = y; P[i * 3 + 2] = z;
    }
    this.geo.attributes.position.needsUpdate = true;
    this.mat.size = 0.13 + w * 0.08;
  }
}
