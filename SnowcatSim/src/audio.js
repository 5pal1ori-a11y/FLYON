/** WebAudio로 합성한 엔진·궤도·틸러·블레이드·바람·후진 경고음. 파일을 쓰지 않는다. */
export class Sfx {
  constructor() { this.ctx = null; this.volume = 0.7; this.ok = false; }

  init() {
    if (this.ctx) { if (this.ctx.state === 'suspended') this.ctx.resume().catch(() => {}); return; }
    try {
      const AC = window.AudioContext || window.webkitAudioContext;
      if (!AC) return;
      const ctx = this.ctx = new AC();
      this.master = ctx.createGain(); this.master.gain.value = this.volume; this.master.connect(ctx.destination);
      const noiseBuf = ctx.createBuffer(1, ctx.sampleRate * 2, ctx.sampleRate);
      const d = noiseBuf.getChannelData(0); for (let i = 0; i < d.length; i++) d[i] = Math.random() * 2 - 1;
      const noise = () => { const s = ctx.createBufferSource(); s.buffer = noiseBuf; s.loop = true; s.start(); return s; };
      // 엔진
      this.engGain = ctx.createGain(); this.engGain.gain.value = 0;
      this.engFilter = ctx.createBiquadFilter(); this.engFilter.type = 'lowpass'; this.engFilter.frequency.value = 400;
      this.o1 = ctx.createOscillator(); this.o1.type = 'sawtooth'; this.o1.frequency.value = 40;
      this.o2 = ctx.createOscillator(); this.o2.type = 'square'; this.o2.frequency.value = 20;
      const g2 = ctx.createGain(); g2.gain.value = 0.5;
      this.o1.connect(this.engFilter); this.o2.connect(g2); g2.connect(this.engFilter);
      this.engFilter.connect(this.engGain); this.engGain.connect(this.master);
      this.o1.start(); this.o2.start();
      // 궤도 덜컹거림: 노이즈를 LFO로 진폭변조
      this.trkGain = ctx.createGain(); this.trkGain.gain.value = 0;
      const tf = ctx.createBiquadFilter(); tf.type = 'bandpass'; tf.frequency.value = 900; tf.Q.value = 1.2; this.trkFilter = tf;
      const am = ctx.createGain(); am.gain.value = 0.5;
      this.lfo = ctx.createOscillator(); this.lfo.type = 'square'; this.lfo.frequency.value = 8;
      const lfoG = ctx.createGain(); lfoG.gain.value = 0.5; this.lfo.connect(lfoG); lfoG.connect(am.gain); this.lfo.start();
      noise().connect(tf); tf.connect(am); am.connect(this.trkGain); this.trkGain.connect(this.master);
      // 틸러
      this.tilGain = ctx.createGain(); this.tilGain.gain.value = 0;
      const tl = ctx.createBiquadFilter(); tl.type = 'lowpass'; tl.frequency.value = 700;
      noise().connect(tl); tl.connect(this.tilGain); this.tilGain.connect(this.master);
      // 블레이드 긁힘
      this.bldGain = ctx.createGain(); this.bldGain.gain.value = 0;
      const bf = ctx.createBiquadFilter(); bf.type = 'bandpass'; bf.frequency.value = 2200; bf.Q.value = 0.8;
      noise().connect(bf); bf.connect(this.bldGain); this.bldGain.connect(this.master);
      // 바람
      this.windGain = ctx.createGain(); this.windGain.gain.value = 0;
      this.windFilter = ctx.createBiquadFilter(); this.windFilter.type = 'bandpass'; this.windFilter.frequency.value = 500; this.windFilter.Q.value = 0.6;
      noise().connect(this.windFilter); this.windFilter.connect(this.windGain); this.windGain.connect(this.master);
      // 후진 경고음
      this.beepGain = ctx.createGain(); this.beepGain.gain.value = 0;
      const bo = ctx.createOscillator(); bo.type = 'square'; bo.frequency.value = 1050; bo.connect(this.beepGain);
      const bg2 = ctx.createGain(); bg2.gain.value = 0.06; this.beepGain.connect(bg2); bg2.connect(this.master); bo.start();
      this.ok = true;
    } catch (e) { this.ok = false; }
  }

  setVolume(v) { this.volume = v; if (this.master) this.master.gain.value = v; }

  update(s) {
    if (!this.ok) return;
    const t = this.ctx.currentTime, k = 0.08;
    const rpm = s.running ? 0.25 + 0.5 * Math.min(1, Math.abs(s.speed) / 6) + 0.35 * s.load : 0;
    this.o1.frequency.setTargetAtTime(32 + rpm * 70, t, k);
    this.o2.frequency.setTargetAtTime(16 + rpm * 35, t, k);
    this.engFilter.frequency.setTargetAtTime(250 + rpm * 900, t, k);
    this.engGain.gain.setTargetAtTime(s.running ? 0.07 + rpm * 0.08 : 0, t, k);
    const sp = Math.min(1, Math.abs(s.speed) / 5);
    this.trkGain.gain.setTargetAtTime(sp * 0.09, t, k);
    this.lfo.frequency.setTargetAtTime(3 + Math.abs(s.speed) * 4, t, k);
    this.tilGain.gain.setTargetAtTime(s.tiller ? 0.07 : 0, t, k);
    this.bldGain.gain.setTargetAtTime(Math.min(0.08, s.cut * 0.02), t, k);
    this.windGain.gain.setTargetAtTime(0.01 + s.wind * 0.12, t, 0.5);
    this.windFilter.frequency.setTargetAtTime(380 + Math.sin(t * 0.7) * 120 + s.wind * 300, t, 0.3);
    const beepOn = s.reverse && (Math.floor(t * 2) % 2 === 0);
    this.beepGain.gain.setTargetAtTime(beepOn ? 1 : 0, t, 0.01);
  }

  blip(freq = 880, dur = 0.08, type = 'sine', vol = 0.15) {
    if (!this.ok) return;
    const o = this.ctx.createOscillator(), g = this.ctx.createGain();
    o.type = type; o.frequency.value = freq; g.gain.value = vol;
    o.connect(g); g.connect(this.master);
    const t = this.ctx.currentTime;
    g.gain.setValueAtTime(vol, t); g.gain.exponentialRampToValueAtTime(0.001, t + dur);
    o.start(t); o.stop(t + dur + 0.02);
  }
  jingle() { [523, 659, 784, 1046].forEach((f, i) => setTimeout(() => this.blip(f, 0.18, 'triangle', 0.18), i * 110)); }
  warn() { this.blip(330, 0.2, 'square', 0.1); }
  silence() { if (this.ok) this.update({ running: false, speed: 0, load: 0, tiller: false, cut: 0, wind: 0, reverse: false }); }
}
