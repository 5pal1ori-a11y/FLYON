// 게임 전체 상수와 데이터. 실존 브랜드·리조트 이름은 쓰지 않는다(전부 창작).
export const CELL = 0.8;            // 눈 격자 간격(m)
export const GRAV = 9.81;
export const OFF_DEPTH = 0.5;       // 정설 구역 밖 기본 적설(m)
export const MAP = { x0: -305, x1: 215, t0: -145, t1: 515 }; // t = -z (산 위쪽이 +t)
export const GROOM_Q = 0.6;         // 이 품질 이상이면 "정설 완료" 칸
export const TARGET = 0.85;         // 작업 지시 목표 정설률
export const SHIFT_START = 24 * 60; // 새벽 00:00
export const DEADLINE = 30 * 60;    // 다음날 06:00
export const SHIFT_END = 31 * 60;   // 다음날 07:00
export const FUEL_PRICE = 350;     // 원/L
export const TOW_FEE = 150000;
export const CRASH_FEE = 20000;

export const SLOPES = [
  { id: 0, name: '은빛 초원', level: '초급', sym: '●', color: '#2fa84f', cx: -200, half: 15, len: 220, grade: 0.14, bumps: 0.10, cond: '부드러운 자연설', hard: 0.8, pay: 180000, mult: 1.0 },
  { id: 1, name: '솔바람', level: '중급', sym: '■', color: '#2f6fd6', cx: -95, half: 13, len: 300, grade: 0.26, bumps: 0.18, cond: '뭉친 눈·스키 자국', hard: 1.0, pay: 300000, mult: 1.3 },
  { id: 2, name: '독수리 능선', level: '상급', sym: '◆', color: '#d63a3a', cx: 10, half: 11, len: 320, grade: 0.38, bumps: 0.28, cond: '모굴·단단한 눈', hard: 1.25, pay: 450000, mult: 1.7 },
  { id: 3, name: '천둥 절벽', level: '최상급', sym: '◆◆', color: '#1d1d1d', cx: 110, half: 9, len: 260, grade: 0.52, bumps: 0.40, cond: '큰 모굴·빙판', hard: 1.5, pay: 650000, mult: 2.2 },
];
for (const s of SLOPES) {
  s.angle = Math.atan(s.grade);
  s.deg = s.angle * 180 / Math.PI;
  s.tBot = 55;
  s.tTop = 55 + s.len * Math.cos(s.angle);
  s.dom = { x0: s.cx - s.half - 12, x1: s.cx + s.half + 12, t0: 35, t1: s.tTop + 14 };
}
export function pisteCenter(s, t) { return s.cx + 5 * Math.sin(t / 55 + s.id * 1.7); }
export function inPiste(s, x, t) { return t >= s.tBot && t <= s.tTop && Math.abs(x - pisteCenter(s, t)) <= s.half; }

export const VEHICLES = [
  { id: 'std', name: 'SC-200 스탠다드', type: '기본형', price: 0, power: 240, mass: 8500, top: 18, blade: 5.2, tiller: 5.6, grip: 0.62, fuel: 160, turn: 0.9, winch: false, color: 0xe2502a,
    desc: '모든 일의 시작. 초급·중급 슬로프에 적당한 표준 장비.' },
  { id: 'pow', name: 'SC-400 파워', type: '고출력', price: 1500000, power: 360, mass: 9200, top: 22, blade: 5.6, tiller: 6.0, grip: 0.66, fuel: 200, turn: 0.95, winch: false, color: 0xf0b000,
    desc: '강한 엔진으로 무거운 눈을 밀어도 속도가 덜 떨어진다. 빠른 이동.' },
  { id: 'wide', name: 'SC-600 와이드', type: '대형', price: 2800000, power: 400, mass: 11800, top: 20, blade: 6.6, tiller: 7.2, grip: 0.64, fuel: 280, turn: 0.7, winch: false, color: 0x2c7be5,
    desc: '넓은 블레이드·틸러로 한 번에 더 넓게 정설. 대신 회전이 둔하다.' },
  { id: 'winch', name: 'SC-W 마운틴', type: '특수지형', price: 3600000, power: 380, mass: 10500, top: 18, blade: 5.6, tiller: 6.0, grip: 0.78, fuel: 240, turn: 0.85, winch: true, color: 0x2f9e55,
    desc: '접지력이 높고 윈치(K)로 급경사에서도 버틴다. 최상급 슬로프 전용 장비.' },
];

export const UPGRADES = [
  { id: 'engine', name: '엔진 출력', desc: '출력 +12%', base: 180000 },
  { id: 'speed', name: '최고 속도', desc: '최고 속도 +10%', base: 150000 },
  { id: 'blade', name: '블레이드·틸러 폭', desc: '작업 폭 +0.3m', base: 220000 },
  { id: 'eff', name: '연비 효율', desc: '연료 소모 -12%', base: 120000 },
  { id: 'tank', name: '연료 탱크', desc: '연료 용량 +20%', base: 100000 },
  { id: 'tool', name: '틸러 성능', desc: '정설 품질 향상, 틸러 허용 속도 +2km/h', base: 200000 },
];
export const UPG_MAX = 3;
export function upgradeCost(u, lvl) { return u.base * (lvl + 1); }

export const FACILITIES = [
  { id: 'lights', name: '슬로프 야간 조명', desc: '모든 슬로프에 조명탑 설치. 밤 시야 확보, 스키장 평판 +5', price: 600000 },
  { id: 'fuel', name: '산 중턱 급유소', desc: '능선 중턱에 급유소 설치. 내려오지 않고 급유', price: 450000 },
  { id: 'snowmaking', name: '인공 제설 시스템', desc: '매일 아침 얇아진 슬로프에 눈 보충', price: 900000 },
  { id: 'radar', name: '기상 레이더', desc: '다음 이틀 날씨와 눈보라 시각을 미리 알려 줌', price: 250000 },
];

export function won(n) { const r = Math.round(n); return (r < 0 ? '-₩' : '₩') + Math.abs(r).toLocaleString('ko-KR'); }
export function clamp(v, a, b) { return v < a ? a : v > b ? b : v; }
export function smooth(a, b, x) { const t = clamp((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t); }
export function fmtClock(min) {
  const m = ((Math.floor(min) % 1440) + 1440) % 1440;
  return String(Math.floor(m / 60)).padStart(2, '0') + ':' + String(m % 60).padStart(2, '0');
}
