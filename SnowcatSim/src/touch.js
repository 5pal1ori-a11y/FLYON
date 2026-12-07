/**
 * 폰·태블릿용 터치 조작: 왼쪽 가상 조이스틱(전후진·조향, 아날로그), 오른쪽 작업 버튼,
 * 빈 화면 드래그 = 시점 회전, 두 손가락 벌리기 = 카메라 거리.
 */
export function isTouchDevice() {
  try { return (window.matchMedia && matchMedia('(pointer: coarse)').matches) || (navigator.maxTouchPoints || 0) > 0; } catch (e) { return false; }
}

const HOLD = { bladeUp: 'ArrowUp', bladeDown: 'ArrowDown', angL: 'KeyQ', angR: 'KeyE' };

export class TouchControls {
  constructor(game) {
    this.g = game;
    this.thr = 0; this.steer = 0; this.brake = false;
    this.root = document.getElementById('touch');
    this.stick = document.getElementById('stick');
    this.knob = document.getElementById('knob');
    this.stickId = null;
    this.bindStick();
    this.bindButtons();
    this.bindLook();
  }

  setVisible(v) {
    document.body.classList.toggle('touch', v);
  }

  bindStick() {
    const st = this.stick;
    const upd = (e) => {
      const r = st.getBoundingClientRect();
      const cx = r.left + r.width / 2, cy = r.top + r.height / 2, R = r.width / 2;
      let dx = (e.clientX - cx) / R, dy = (e.clientY - cy) / R;
      const m = Math.hypot(dx, dy); if (m > 1) { dx /= m; dy /= m; }
      this.knob.style.transform = `translate(${dx * R * 0.6}px, ${dy * R * 0.6}px)`;
      const dz = (v) => Math.abs(v) < 0.18 ? 0 : (v - Math.sign(v) * 0.18) / 0.82;
      this.thr = -dz(dy); this.steer = dz(dx);
    };
    st.addEventListener('pointerdown', (e) => {
      e.preventDefault(); this.g.sfx.init();
      this.stickId = e.pointerId; try { st.setPointerCapture(e.pointerId); } catch (er) { /* 무시 */ }
      upd(e);
    });
    st.addEventListener('pointermove', (e) => { if (e.pointerId === this.stickId) { e.preventDefault(); upd(e); } });
    const end = (e) => {
      if (e.pointerId !== this.stickId) return;
      this.stickId = null; this.thr = 0; this.steer = 0;
      this.knob.style.transform = 'translate(0px, 0px)';
    };
    st.addEventListener('pointerup', end); st.addEventListener('pointercancel', end); st.addEventListener('lostpointercapture', end);
  }

  bindButtons() {
    const g = this.g;
    this.root.querySelectorAll('[data-k]').forEach((b) => {
      const k = b.dataset.k;
      const down = (e) => {
        e.preventDefault(); e.stopPropagation(); g.sfx.init();
        b.classList.add('pressed');
        if (k === 'brake') this.brake = true;
        else if (HOLD[k]) g.keys[HOLD[k]] = true;
        else g.onKey(k);
        if (navigator.vibrate) try { navigator.vibrate(8); } catch (er) { /* 무시 */ }
      };
      const up = (e) => {
        b.classList.remove('pressed');
        if (k === 'brake') this.brake = false;
        else if (HOLD[k]) g.keys[HOLD[k]] = false;
      };
      b.addEventListener('pointerdown', down);
      b.addEventListener('pointerup', up); b.addEventListener('pointercancel', up); b.addEventListener('pointerleave', up);
      b.addEventListener('contextmenu', (e) => e.preventDefault());
    });
  }

  bindLook() {
    const cv = this.g.renderer.domElement, c = this.g.cam;
    const pts = new Map();
    let pinch = 0;
    cv.addEventListener('pointerdown', (e) => {
      if (e.pointerType === 'mouse') return;
      this.g.sfx.init();
      pts.set(e.pointerId, { x: e.clientX, y: e.clientY });
      try { cv.setPointerCapture(e.pointerId); } catch (er) { /* 무시 */ }
      if (pts.size === 2) { const [a, b] = [...pts.values()]; pinch = Math.hypot(a.x - b.x, a.y - b.y); }
    });
    cv.addEventListener('pointermove', (e) => {
      if (e.pointerType === 'mouse' || !pts.has(e.pointerId)) return;
      const p = pts.get(e.pointerId);
      if (pts.size === 1) this.g.lookDrag(e.clientX - p.x, e.clientY - p.y, 1.4);
      p.x = e.clientX; p.y = e.clientY;
      if (pts.size === 2) {
        const [a, b] = [...pts.values()];
        const d = Math.hypot(a.x - b.x, a.y - b.y);
        if (pinch) c.dist = Math.max(8, Math.min(45, c.dist * pinch / d));
        pinch = d;
      }
    });
    const end = (e) => { pts.delete(e.pointerId); if (pts.size < 2) pinch = 0; };
    cv.addEventListener('pointerup', end); cv.addEventListener('pointercancel', end);
  }

  /** HUD 버튼 상태 표시(블레이드·틸러 등) */
  refresh() {
    const c = this.g.cat;
    const set = (k, on, txt) => { const b = this.root.querySelector(`[data-k="${k}"]`); if (!b) return; b.classList.toggle('on', on); if (txt) b.querySelector('small').textContent = txt; };
    set('KeyB', !c.bladeRaised, c.bladeRaised ? '올림' : `${c.bladeH >= 0 ? '+' : ''}${Math.round(c.bladeH * 100)}cm`);
    set('KeyT', c.tillerDown, c.tillerDown ? (c.tillerActive ? '작동' : '내림') : '올림');
    set('KeyK', c.winchOn, c.winchOn ? '연결' : '해제');
    const w = this.root.querySelector('[data-k="KeyK"]'); if (w) w.style.display = c.st.winch ? '' : 'none';
    const gear = this.root.querySelector('#tGear'); if (gear) gear.textContent = (c.v < -0.2 ? 'R' : 'D') + c.gear;
  }
}
