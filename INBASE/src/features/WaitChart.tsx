import { View } from 'react-native';

import { formatKst } from '@/lib/hooks';
import type { WaitHistory } from '@/lib/types';
import { formatWait } from '@/lib/wait';
import { Row, Txt, useTheme } from '@/ui';

const BUCKET = 10 * 60_000;
const BARS = 12;

/** 최근 2시간 대기시간 변화(10분 단위). 제보가 없던 구간은 비워 둔다(값을 지어내지 않는다). */
export function WaitChart({ history, now }: { history: WaitHistory[]; now: number }) {
  const t = useTheme();
  const end = Math.ceil(now / BUCKET) * BUCKET;
  const buckets = Array.from({ length: BARS }, (_, i) => {
    const from = end - (BARS - i) * BUCKET;
    const rows = history.filter((h) => {
      const at = new Date(h.recorded_at).getTime();
      return at >= from && at < from + BUCKET && h.estimated_wait != null;
    });
    // 구간의 마지막 집계값을 쓴다
    return { from, value: rows.length ? rows[rows.length - 1].estimated_wait : null };
  });
  const max = Math.max(10, ...buckets.map((b) => b.value ?? 0));
  const known = buckets.filter((b) => b.value != null);
  if (known.length === 0) {
    return <Txt variant="label" color="textMuted" style={{ fontWeight: '400' }}>최근 2시간 동안 제보가 없어 그래프를 그릴 수 없어요.</Txt>;
  }
  const summary = `최근 2시간 예상 대기시간. ${known.map((b) => `${formatKst(new Date(b.from).toISOString(), false)} ${formatWait(b.value!)}`).join(', ')}`;
  return (
    <View accessible accessibilityRole="image" accessibilityLabel={summary} style={{ gap: 6 }}>
      <Row gap={4} style={{ height: 96, alignItems: 'flex-end' }}>
        {buckets.map((b) => (
          <View key={b.from} style={{ flex: 1, height: '100%', justifyContent: 'flex-end', alignItems: 'center', gap: 3 }}>
            {b.value != null ? <Txt variant="caption" color="textSub" style={{ fontSize: 10 }}>{b.value}</Txt> : null}
            <View style={{
              width: '100%', borderRadius: 4,
              height: b.value == null ? 2 : Math.max(4, (b.value / max) * 70),
              backgroundColor: b.value == null ? t.border : b.value >= 30 ? t.bad : b.value >= 15 ? t.warn : t.good,
            }} />
          </View>
        ))}
      </Row>
      <Row style={{ justifyContent: 'space-between' }}>
        <Txt variant="caption" color="textMuted">{formatKst(new Date(buckets[0].from).toISOString(), false)}</Txt>
        <Txt variant="caption" color="textMuted">단위: 분 · 지금</Txt>
      </Row>
    </View>
  );
}
