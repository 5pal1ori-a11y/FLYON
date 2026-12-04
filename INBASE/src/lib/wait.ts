import type { FacilityType, WaitSnapshot } from './types';

/** 서버 집계 규칙(inbase_recompute_wait)과 같은 기준. 15분이 지나면 현재 대기시간으로 쓰지 않는다. */
export const EXPIRE_MINUTES = 15;
export const STALE_MINUTES = 10;

export const WAIT_OPTIONS = [0, 3, 5, 10, 15, 20, 30, 45, 60] as const;
export const CROWD_LABELS = ['여유', '보통', '혼잡', '매우 혼잡'] as const;
export const QUEUE_LABELS = ['줄 없음', '짧아요', '보통', '길어요'] as const;
export const STALLS = [['free', '빈 칸 많음'], ['few', '빈 칸 적음'], ['full', '만석']] as const;
export const SUPPLY = [['ok', '충분'], ['low', '부족'], ['none', '없음']] as const;

export const FACILITY_LABELS: Record<FacilityType, string> = {
  food: '매점·음식', restroom: '화장실', gate: '출입구', shop: '굿즈샵', convenience: '편의시설', parking: '주차장',
};
export const FACILITY_ICONS: Record<FacilityType, string> = {
  food: 'fast-food', restroom: 'water', gate: 'enter', shop: 'shirt', convenience: 'storefront', parking: 'car',
};
/** 대기시간 제보를 받는 시설 유형 */
export const REPORTABLE: FacilityType[] = ['food', 'restroom'];

export function formatWait(minutes: number): string {
  if (minutes <= 0) return '대기 없음';
  if (minutes >= 60) return '약 60분 이상';
  return `약 ${minutes}분`;
}

export type Freshness = 'none' | 'fresh' | 'recent' | 'stale';
export type Tone = 'good' | 'warn' | 'bad' | 'info' | 'muted';

export interface WaitView {
  /** 표시할 수 있는 현재 예상 대기시간이 있는지 */
  hasData: boolean;
  minutes: number | null;
  label: string;
  crowdLabel: string | null;
  tone: Tone;
  freshness: Freshness;
  ageMinutes: number | null;
  ageLabel: string;
  confidence: number;
  confidenceLabel: '낮음' | '보통' | '높음' | null;
  reportCount: number;
}

export function minutesSince(iso: string, now: number): number {
  return Math.max(0, Math.floor((now - new Date(iso).getTime()) / 60000));
}

export function agoLabel(iso: string, now: number): string {
  const m = minutesSince(iso, now);
  if (m < 1) return '방금 전';
  if (m < 60) return `${m}분 전`;
  const h = Math.floor(m / 60);
  if (h < 24) return `${h}시간 전`;
  return `${Math.floor(h / 24)}일 전`;
}

export function crowdTone(level: number | null): Tone {
  if (level == null) return 'muted';
  return level <= 1 ? 'good' : level === 2 ? 'info' : level === 3 ? 'warn' : 'bad';
}

/** 집계 한 줄을 화면에 쓸 값으로 바꾼다. 만료된 집계는 "정보 없음"으로 처리한다. */
export function viewWait(snap: WaitSnapshot | null | undefined, now: number = Date.now()): WaitView {
  const empty: WaitView = {
    hasData: false, minutes: null, label: '제보 없음', crowdLabel: null, tone: 'muted', freshness: 'none',
    ageMinutes: null, ageLabel: '최근 15분 제보 없음', confidence: 0, confidenceLabel: null, reportCount: 0,
  };
  if (!snap || snap.estimated_wait == null || !snap.last_report_at || snap.report_count <= 0) return empty;
  const age = minutesSince(snap.last_report_at, now);
  if (age >= EXPIRE_MINUTES) return empty;

  const freshness: Freshness = age < 5 ? 'fresh' : age < STALE_MINUTES ? 'recent' : 'stale';
  // 서버가 재집계하기 전에도 시간이 지나면 신뢰도를 낮춰 보여 준다.
  const decay = freshness === 'fresh' ? 1 : freshness === 'recent' ? 0.8 : 0.5;
  const confidence = Math.round(snap.confidence * decay);
  return {
    hasData: true,
    minutes: snap.estimated_wait,
    label: formatWait(snap.estimated_wait),
    crowdLabel: snap.crowd_level ? CROWD_LABELS[snap.crowd_level - 1] : null,
    tone: crowdTone(snap.crowd_level),
    freshness,
    ageMinutes: age,
    ageLabel: freshness === 'stale' ? `${age}분 전 제보 · 오래된 정보` : age < 1 ? '방금 제보' : `${age}분 전 제보`,
    confidence,
    confidenceLabel: confidence >= 70 ? '높음' : confidence >= 40 ? '보통' : '낮음',
    reportCount: snap.report_count,
  };
}

export const GRADES = [
  { name: '루키', min: 0 }, { name: '팬', min: 50 }, { name: '플레이어', min: 200 },
  { name: '올스타', min: 600 }, { name: '레전드', min: 1500 },
] as const;

/** 등급은 포인트(유효 제보·추천·직관 기록으로만 쌓인다)로 정한다. 게시글 수는 반영하지 않는다. */
export function gradeOf(points: number) {
  let index = 0;
  GRADES.forEach((g, i) => { if (points >= g.min) index = i; });
  const next = GRADES[index + 1] ?? null;
  return {
    name: GRADES[index].name, index, next: next?.name ?? null,
    remaining: next ? next.min - points : 0,
    progress: next ? (points - GRADES[index].min) / (next.min - GRADES[index].min) : 1,
  };
}
