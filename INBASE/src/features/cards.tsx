import { router } from 'expo-router';
import { Pressable, View } from 'react-native';
import Animated, { FadeIn } from 'react-native-reanimated';

import { formatKst, GAME_STATUS, useLookup } from '@/lib/hooks';
import type { Facility, FieldReport, Game, Meetup, Post, WaitSnapshot } from '@/lib/types';
import { agoLabel, FACILITY_ICONS, viewWait } from '@/lib/wait';
import { Avatar, Badge, Card, Icon, Row, space, TeamTag, toneColors, Txt, useTheme, type IconName, type Tone } from '@/ui';

export const POST_TYPES = [
  ['free', '자유'], ['game', '경기'], ['review', '직관 후기'], ['photo', '사진'], ['question', '질문'], ['cheer', '응원'], ['info', '정보'],
] as const;
export const postTypeLabel = (type: string) => POST_TYPES.find(([k]) => k === type)?.[1] ?? type;

export const FIELD_TYPES = [
  ['crowd', '혼잡'], ['closed', '운영 중단'], ['soldout', '품절'], ['entry', '입장 줄'], ['parking', '주차'], ['etc', '기타'],
] as const;
export const fieldTypeLabel = (type: string) => FIELD_TYPES.find(([k]) => k === type)?.[1] ?? type;

const STATUS_TONE: Record<Game['status'], Tone> = {
  scheduled: 'info', live: 'good', final: 'muted', canceled: 'bad', postponed: 'warn', suspended: 'warn',
};

/** 경기 카드. 점수는 서버에 값이 있을 때만 보여 준다. */
export function GameCard({ game, compact }: { game: Game; compact?: boolean }) {
  const { team, stadium } = useLookup();
  const home = team(game.home_team_id); const away = team(game.away_team_id);
  const hasScore = game.home_score != null && game.away_score != null && game.status !== 'scheduled';
  const label = `${away?.name ?? ''} 대 ${home?.name ?? ''}, ${GAME_STATUS[game.status]}, 채팅 들어가기`;
  return (
    <Card onPress={() => router.push(`/game/${game.id}`)} label={label} style={compact ? { width: 250 } : undefined}>
      <Row style={{ justifyContent: 'space-between' }}>
        <Row gap={6}>
          <Badge label={GAME_STATUS[game.status]} tone={STATUS_TONE[game.status]} dot={game.status === 'live'} />
          {game.data_source === 'sample' ? <Badge label="샘플" tone="warn" /> : null}
        </Row>
        <Txt variant="caption" color="textMuted">{formatKst(game.scheduled_at, !compact)}</Txt>
      </Row>
      <Row style={{ justifyContent: 'space-between', marginTop: 2 }}>
        <View style={{ flex: 1 }}>
          <Txt variant="caption" color="textMuted">원정</Txt>
          <Txt variant="heading" numberOfLines={1}>{away?.short_name ?? game.away_team_id}</Txt>
        </View>
        <Txt variant="title" style={{ fontVariant: ['tabular-nums'] }}>
          {hasScore ? `${game.away_score} : ${game.home_score}` : 'vs'}
        </Txt>
        <View style={{ flex: 1, alignItems: 'flex-end' }}>
          <Txt variant="caption" color="textMuted">홈</Txt>
          <Txt variant="heading" numberOfLines={1}>{home?.short_name ?? game.home_team_id}</Txt>
        </View>
      </Row>
      <Row style={{ justifyContent: 'space-between' }}>
        <Txt variant="caption" color="textSub" numberOfLines={1} style={{ flexShrink: 1 }}>{stadium(game.stadium_id)?.name ?? ''}</Txt>
        <Row gap={3}><Icon name="chatbubbles-outline" size={13} /><Txt variant="caption">채팅</Txt></Row>
      </Row>
    </Card>
  );
}

/** 대기시간 숫자. 값이 바뀌면 살짝 페이드한다. */
export function WaitPill({ snapshot, now, large }: { snapshot: WaitSnapshot | null | undefined; now: number; large?: boolean }) {
  const t = useTheme();
  const v = viewWait(snapshot, now);
  const c = toneColors(t, v.tone);
  return (
    <Animated.View key={`${v.minutes}-${v.freshness}`} entering={FadeIn.duration(260)}
      style={{ backgroundColor: c.bg, borderRadius: 12, paddingHorizontal: large ? 16 : 10, paddingVertical: large ? 10 : 6, alignItems: 'center', minWidth: large ? 120 : 86 }}>
      <Txt variant={large ? 'title' : 'bodyBold'} style={{ color: v.hasData ? c.fg : t.textMuted, fontVariant: ['tabular-nums'] }}>{v.label}</Txt>
      {v.hasData && v.crowdLabel ? <Txt variant="caption" style={{ color: c.fg }}>{v.crowdLabel}</Txt> : null}
    </Animated.View>
  );
}

export function FacilityRow({ facility, snapshot, now }: { facility: Facility; snapshot: WaitSnapshot | undefined; now: number }) {
  const t = useTheme();
  const v = viewWait(snapshot, now);
  const where = [facility.floor, facility.section].filter(Boolean).join(' · ');
  const closed = facility.operating_status === 'closed';
  return (
    <Card onPress={() => router.push(`/facility/${facility.id}`)} label={`${facility.name}, ${closed ? '운영 안 함' : v.label}`}>
      <Row gap={space.md}>
        <View style={{ width: 40, height: 40, borderRadius: 12, backgroundColor: t.surfaceAlt, alignItems: 'center', justifyContent: 'center' }}>
          <Icon name={FACILITY_ICONS[facility.type] as IconName} size={19} color={t.textSub} />
        </View>
        <View style={{ flex: 1, gap: 2 }}>
          <Row gap={6}>
            <Txt variant="bodyBold" numberOfLines={1} style={{ flexShrink: 1 }}>{facility.name}</Txt>
            {facility.is_sample ? <Badge label="샘플" tone="warn" /> : null}
          </Row>
          <Txt variant="caption" color="textMuted" numberOfLines={1}>
            {[where, closed ? null : v.hasData ? `${v.ageLabel} · ${v.reportCount}명` : v.ageLabel].filter(Boolean).join(' · ')}
          </Txt>
        </View>
        {closed ? <Badge label="운영 안 함" tone="bad" /> : <WaitPill snapshot={snapshot} now={now} />}
      </Row>
    </Card>
  );
}

export function AuthorLine({ nickname, teamName, time }: { nickname: string; teamName?: string; time: string }) {
  return (
    <Row gap={6}>
      <Txt variant="caption" color="textSub" style={{ fontWeight: '700' }}>{nickname}</Txt>
      {teamName ? <TeamTag name={teamName} /> : null}
      <Txt variant="caption" color="textMuted">· {time}</Txt>
    </Row>
  );
}

export function PostCard({ post, now, showTeam }: { post: Post; now: number; showTeam?: boolean }) {
  const { teamName } = useLookup();
  return (
    <Card onPress={() => router.push(`/post/${post.id}`)} label={`${post.title}, 댓글 ${post.comment_count}개`}>
      <Row gap={6}>
        <Badge label={postTypeLabel(post.type)} />
        {showTeam ? <TeamTag name={teamName(post.team_id)} /> : null}
      </Row>
      <Txt variant="bodyBold" numberOfLines={1}>{post.title}</Txt>
      <Txt variant="label" color="textSub" numberOfLines={2} style={{ fontWeight: '400' }}>{post.content}</Txt>
      <Row style={{ justifyContent: 'space-between', marginTop: 2 }}>
        <AuthorLine nickname={post.author?.nickname ?? '탈퇴한 회원'} time={agoLabel(post.created_at, now)} />
        <Row gap={10}>
          <Row gap={3}><Icon name="heart-outline" size={14} /><Txt variant="caption">{post.like_count}</Txt></Row>
          <Row gap={3}><Icon name="chatbubble-outline" size={13} /><Txt variant="caption">{post.comment_count}</Txt></Row>
        </Row>
      </Row>
    </Card>
  );
}

export function FieldReportCard({ report, now, voted, onVote, onMore }: {
  report: FieldReport; now: number; voted: boolean; onVote: () => void; onMore: () => void;
}) {
  const t = useTheme();
  return (
    <Card>
      <Row style={{ justifyContent: 'space-between' }}>
        <Row gap={6}>
          <Badge label={fieldTypeLabel(report.type)} tone={report.type === 'closed' || report.type === 'soldout' ? 'bad' : 'info'} />
          {report.facility ? <Txt variant="caption" color="textSub">{report.facility.name}</Txt> : null}
        </Row>
        <Pressable accessibilityRole="button" accessibilityLabel="신고 또는 차단" onPress={onMore} hitSlop={10}>
          <Icon name="ellipsis-horizontal" size={18} color={t.textMuted} />
        </Pressable>
      </Row>
      <Txt>{report.content}</Txt>
      <Row style={{ justifyContent: 'space-between' }}>
        <AuthorLine nickname={report.author?.nickname ?? '탈퇴한 회원'} time={agoLabel(report.created_at, now)} />
        <Pressable accessibilityRole="button" accessibilityState={{ selected: voted }} accessibilityLabel={`도움돼요 ${report.helpful_count}`}
          onPress={onVote} hitSlop={8} style={{ flexDirection: 'row', alignItems: 'center', gap: 4 }}>
          <Icon name={voted ? 'thumbs-up' : 'thumbs-up-outline'} size={16} color={voted ? t.info : t.textSub} />
          <Txt variant="caption" color={voted ? 'info' : 'textSub'}>도움돼요 {report.helpful_count}</Txt>
        </Pressable>
      </Row>
    </Card>
  );
}

export const MEETUP_STATUS: Record<Meetup['status'], [string, Tone]> = {
  open: ['모집 중', 'good'], full: ['모집 완료', 'info'], closed: ['마감', 'muted'],
};
/** 경기 상태까지 반영한 동행 상태 */
export function meetupState(m: Meetup): [string, Tone] {
  if (m.game?.status === 'final' || m.game?.status === 'canceled') return ['종료', 'muted'];
  if (m.status !== 'open' && m.game?.status === 'scheduled') return m.status === 'full' ? ['진행 예정', 'info'] : MEETUP_STATUS.closed;
  return MEETUP_STATUS[m.status];
}

export function MeetupCard({ meetup }: { meetup: Meetup }) {
  const { teamName, stadium } = useLookup();
  const [label, tone] = meetupState(meetup);
  const g = meetup.game;
  return (
    <Card onPress={() => router.push(`/meetup/${meetup.id}`)} label={`${meetup.title}, ${label}`}>
      <Row style={{ justifyContent: 'space-between' }}>
        <Badge label={label} tone={tone} dot={tone === 'good'} />
        <Txt variant="caption" color="textMuted">{meetup.max_members}명 모임</Txt>
      </Row>
      <Txt variant="bodyBold" numberOfLines={1}>{meetup.title}</Txt>
      {g ? (
        <Txt variant="label" color="textSub" style={{ fontWeight: '400' }} numberOfLines={1}>
          {formatKst(g.scheduled_at)} · {teamName(g.away_team_id)} vs {teamName(g.home_team_id)} · {stadium(g.stadium_id)?.name ?? ''}
        </Txt>
      ) : null}
      <Row gap={6}>
        <Avatar name={meetup.author?.nickname ?? '?'} size={20} />
        <Txt variant="caption" color="textSub">{meetup.author?.nickname ?? '탈퇴한 회원'}</Txt>
        {meetup.team_id ? <TeamTag name={`${teamName(meetup.team_id)} 응원`} /> : null}
        {meetup.seat_zone ? <Txt variant="caption" color="textMuted">· {meetup.seat_zone}</Txt> : null}
      </Row>
    </Card>
  );
}
