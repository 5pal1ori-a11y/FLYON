import { supabase } from './supabase';
import type {
  AbuseReport, ChatMessage, Comment, Facility, FieldReport, FieldReportType, Game, Meetup, MeetupMember, Notice,
  Notification, PointsRow, Post, PostType, Profile, RankingRow, ReportTarget, Stadium, Team, VisitRecord, WaitHistory,
  WaitSnapshot,
} from './types';

/** 데이터 공급 계층. 화면은 이 파일의 함수만 부른다(공급자를 바꿀 때 여기만 고친다). */

const AUTHOR = 'author:inbase_profiles(id,nickname,favorite_team_id)';

async function unwrap<T>(q: PromiseLike<{ data: T | null; error: unknown }>): Promise<T> {
  const { data, error } = await q;
  if (error) throw error;
  return data as T;
}

// ── 기준 데이터
export const getTeams = () => unwrap<Team[]>(supabase.from('inbase_teams').select('*').order('sort_order'));
export const getStadiums = () => unwrap<Stadium[]>(supabase.from('inbase_stadiums').select('*').eq('is_active', true).order('name'));
export const getFacilities = (stadiumId: string) =>
  unwrap<Facility[]>(supabase.from('inbase_facilities').select('*').eq('stadium_id', stadiumId).order('type').order('name'));
export const getFacility = (id: string) => unwrap<Facility>(supabase.from('inbase_facilities').select('*').eq('id', id).single());
export const getNotices = (stadiumId?: string) => {
  let q = supabase.from('inbase_notices').select('*').eq('is_published', true).order('created_at', { ascending: false }).limit(20);
  if (stadiumId) q = q.or(`stadium_id.is.null,stadium_id.eq.${stadiumId}`);
  return unwrap<Notice[]>(q);
};

// ── 경기
export function getGames(opts: { from: string; to: string; stadiumId?: string }) {
  let q = supabase.from('inbase_games').select('*').gte('scheduled_at', opts.from).lt('scheduled_at', opts.to).order('scheduled_at');
  if (opts.stadiumId) q = q.eq('stadium_id', opts.stadiumId);
  return unwrap<Game[]>(q);
}
export const getGame = (id: string) => unwrap<Game>(supabase.from('inbase_games').select('*').eq('id', id).single());
export const getRecentGames = () =>
  unwrap<Game[]>(supabase.from('inbase_games').select('*').lte('scheduled_at', new Date().toISOString())
    .order('scheduled_at', { ascending: false }).limit(60));
export const getGameRoomId = async (gameId: string) =>
  (await unwrap<{ id: string }>(supabase.from('inbase_chat_rooms').select('id').eq('game_id', gameId).single())).id;
export const getMeetupRoomId = async (meetupId: string) =>
  (await unwrap<{ id: string } | null>(supabase.from('inbase_chat_rooms').select('id').eq('meetup_id', meetupId).maybeSingle()))?.id ?? null;

// ── 대기시간
export const getSnapshots = (stadiumId: string) =>
  unwrap<WaitSnapshot[]>(supabase.from('inbase_wait_snapshots').select('*').eq('stadium_id', stadiumId));
export const getSnapshot = (facilityId: string) =>
  unwrap<WaitSnapshot | null>(supabase.from('inbase_wait_snapshots').select('*').eq('facility_id', facilityId).maybeSingle());
export const getWaitHistory = (facilityId: string) =>
  unwrap<WaitHistory[]>(supabase.from('inbase_wait_history').select('*').eq('facility_id', facilityId)
    .gte('recorded_at', new Date(Date.now() - 3 * 3600_000).toISOString()).order('recorded_at'));

export interface WaitReportInput {
  facilityId: string; wait: number; crowd: number; queue?: number | null;
  stalls?: string | null; tissue?: string | null; soap?: string | null; note?: string;
}
export const submitWaitReport = (i: WaitReportInput) =>
  unwrap<WaitSnapshot>(supabase.rpc('inbase_submit_wait_report', {
    p_facility: i.facilityId, p_wait: i.wait, p_crowd: i.crowd, p_queue: i.queue ?? null,
    p_stalls: i.stalls ?? null, p_tissue: i.tissue ?? null, p_soap: i.soap ?? null, p_note: i.note?.trim() || null,
  }));

// ── 현장 제보
export const getFieldReports = (stadiumId: string) =>
  unwrap<FieldReport[]>(supabase.from('inbase_field_reports').select(`*, ${AUTHOR}, facility:inbase_facilities(name)`)
    .eq('stadium_id', stadiumId).gte('created_at', new Date(Date.now() - 6 * 3600_000).toISOString())
    .order('created_at', { ascending: false }).limit(50));
export const addFieldReport = (v: { stadium_id: string; facility_id: string | null; user_id: string; type: FieldReportType; content: string }) =>
  unwrap(supabase.from('inbase_field_reports').insert(v).select('id').single());
export const getMyHelpfulVotes = async (userId: string) =>
  (await unwrap<{ report_id: string }[]>(supabase.from('inbase_field_report_votes').select('report_id').eq('user_id', userId))).map((r) => r.report_id);
export const setHelpful = (reportId: string, userId: string, on: boolean) => on
  ? unwrap(supabase.from('inbase_field_report_votes').insert({ report_id: reportId, user_id: userId }))
  : unwrap(supabase.from('inbase_field_report_votes').delete().eq('report_id', reportId).eq('user_id', userId));

// ── 게시글
export const PAGE = 20;
export function getPosts(opts: { teamId?: string | null; type?: PostType | null; page: number; userId?: string }) {
  let q = supabase.from('inbase_posts').select(`*, ${AUTHOR}`).order('created_at', { ascending: false })
    .range(opts.page * PAGE, opts.page * PAGE + PAGE - 1);
  if (opts.teamId) q = q.eq('team_id', opts.teamId);
  if (opts.type) q = q.eq('type', opts.type);
  if (opts.userId) q = q.eq('user_id', opts.userId);
  return unwrap<Post[]>(q);
}
export const getPopularPosts = () =>
  unwrap<Post[]>(supabase.from('inbase_posts').select(`*, ${AUTHOR}`)
    .gte('created_at', new Date(Date.now() - 7 * 86400_000).toISOString())
    .order('like_count', { ascending: false }).order('comment_count', { ascending: false }).limit(5));
export const getPost = (id: string) => unwrap<Post | null>(supabase.from('inbase_posts').select(`*, ${AUTHOR}`).eq('id', id).maybeSingle());
export const createPost = (v: { user_id: string; team_id: string; type: PostType; title: string; content: string }) =>
  unwrap<{ id: string }>(supabase.from('inbase_posts').insert(v).select('id').single());
export const updatePost = (id: string, v: { title: string; content: string; type: PostType }) =>
  unwrap(supabase.from('inbase_posts').update(v).eq('id', id).select('id').single());
export const deletePost = (id: string) => unwrap(supabase.from('inbase_posts').delete().eq('id', id));
export const getComments = (postId: string) =>
  unwrap<Comment[]>(supabase.from('inbase_comments').select(`*, ${AUTHOR}`).eq('post_id', postId).order('created_at'));
export const addComment = (v: { post_id: string; user_id: string; parent_id: string | null; content: string }) =>
  unwrap(supabase.from('inbase_comments').insert(v).select('id').single());
export const deleteComment = (id: string) => unwrap(supabase.from('inbase_comments').delete().eq('id', id));
export async function getPostState(postId: string, userId: string) {
  const [like, mark] = await Promise.all([
    supabase.from('inbase_post_likes').select('post_id').eq('post_id', postId).eq('user_id', userId).maybeSingle(),
    supabase.from('inbase_bookmarks').select('post_id').eq('post_id', postId).eq('user_id', userId).maybeSingle(),
  ]);
  return { liked: !!like.data, bookmarked: !!mark.data };
}
export const setLike = (postId: string, userId: string, on: boolean) => on
  ? unwrap(supabase.from('inbase_post_likes').insert({ post_id: postId, user_id: userId }))
  : unwrap(supabase.from('inbase_post_likes').delete().eq('post_id', postId).eq('user_id', userId));
export const setBookmark = (postId: string, userId: string, on: boolean) => on
  ? unwrap(supabase.from('inbase_bookmarks').insert({ post_id: postId, user_id: userId }))
  : unwrap(supabase.from('inbase_bookmarks').delete().eq('post_id', postId).eq('user_id', userId));
export const getBookmarkedPosts = async (userId: string) =>
  (await unwrap<{ post: Post | null }[]>(supabase.from('inbase_bookmarks')
    .select(`post:inbase_posts(*, ${AUTHOR})`).eq('user_id', userId).order('created_at', { ascending: false }) as never))
    .map((r) => r.post).filter((p): p is Post => !!p);

// ── 채팅
export const getMessages = async (roomId: string) =>
  (await unwrap<ChatMessage[]>(supabase.from('inbase_chat_messages').select(`*, ${AUTHOR}`).eq('room_id', roomId)
    .order('created_at', { ascending: false }).limit(80))).reverse();
export const sendMessage = (roomId: string, userId: string, content: string) =>
  unwrap<ChatMessage>(supabase.from('inbase_chat_messages').insert({ room_id: roomId, user_id: userId, content }).select(`*, ${AUTHOR}`).single());
export const deleteMessage = (id: string) => unwrap(supabase.from('inbase_chat_messages').delete().eq('id', id));
export const getAuthor = (id: string) =>
  unwrap<Pick<Profile, 'id' | 'nickname' | 'favorite_team_id'> | null>(
    supabase.from('inbase_profiles').select('id,nickname,favorite_team_id').eq('id', id).maybeSingle());

// ── 동행
const MEETUP = `*, ${AUTHOR}, game:inbase_games(*)`;
export const getMeetups = () =>
  unwrap<Meetup[]>(supabase.from('inbase_meetups').select(MEETUP).order('created_at', { ascending: false }).limit(60));
export const getMeetup = (id: string) => unwrap<Meetup | null>(supabase.from('inbase_meetups').select(MEETUP).eq('id', id).maybeSingle());
export const createMeetup = (v: {
  user_id: string; game_id: string; team_id: string | null; title: string; description: string;
  seat_zone: string | null; purpose: string | null; max_members: number;
}) => unwrap<{ id: string }>(supabase.from('inbase_meetups').insert(v).select('id').single());
export const closeMeetup = (id: string) => unwrap(supabase.from('inbase_meetups').update({ status: 'closed' }).eq('id', id).select('id').single());
export const deleteMeetup = (id: string) => unwrap(supabase.from('inbase_meetups').delete().eq('id', id));
/** 본인 신청 또는 (모집자라면) 모든 신청이 온다. RLS 가 걸러 준다. */
export const getMeetupMembers = (meetupId: string) =>
  unwrap<MeetupMember[]>(supabase.from('inbase_meetup_members').select(`*, ${AUTHOR}`).eq('meetup_id', meetupId).order('created_at'));
export const applyMeetup = (meetupId: string, userId: string, message: string) =>
  unwrap(supabase.from('inbase_meetup_members').insert({ meetup_id: meetupId, user_id: userId, message: message.trim() || null }).select('id').single());
export const cancelApply = (memberId: string) => unwrap(supabase.from('inbase_meetup_members').delete().eq('id', memberId));
export const decideMember = (memberId: string, accept: boolean) =>
  unwrap(supabase.rpc('inbase_decide_meetup_member', { p_member: memberId, p_accept: accept }));

// ── 직관 기록
export const getVisits = (userId: string) =>
  unwrap<VisitRecord[]>(supabase.from('inbase_visit_records').select('*, game:inbase_games(*)').eq('user_id', userId)
    .order('visited_at', { ascending: false }));
export const addVisit = (v: {
  user_id: string; game_id: string | null; stadium_id: string; team_id: string | null; review: string | null;
  visited_at: string; visibility: 'public' | 'private';
}) => unwrap(supabase.from('inbase_visit_records').insert(v).select('id').single());
export const deleteVisit = (id: string) => unwrap(supabase.from('inbase_visit_records').delete().eq('id', id));

// ── 프로필·알림·포인트·신고·차단
export const getProfile = (id: string) => unwrap<Profile | null>(supabase.from('inbase_profiles').select('*').eq('id', id).maybeSingle());
export const createProfile = (nickname: string, teamId: string | null) =>
  unwrap<Profile>(supabase.rpc('inbase_create_profile', { p_nickname: nickname, p_team: teamId }));
export const updateProfile = (id: string, v: Partial<Pick<Profile, 'nickname' | 'favorite_team_id' | 'ranking_public'>>) =>
  unwrap<Profile>(supabase.from('inbase_profiles').update(v).eq('id', id).select('*').single());
export const deleteMyAccount = () => unwrap(supabase.rpc('inbase_delete_my_account'));
export const getNotifications = (userId: string) =>
  unwrap<Notification[]>(supabase.from('inbase_notifications').select('*').eq('user_id', userId).order('created_at', { ascending: false }).limit(50));
export const markAllRead = (userId: string) =>
  unwrap(supabase.from('inbase_notifications').update({ is_read: true }).eq('user_id', userId).eq('is_read', false));
export const getPoints = (userId: string) =>
  unwrap<PointsRow[]>(supabase.from('inbase_points_history').select('id,amount,reason,created_at').eq('user_id', userId)
    .order('created_at', { ascending: false }).limit(50));
export const getRanking = (period: 'week' | 'month', stadiumId: string | null) =>
  unwrap<RankingRow[]>(supabase.rpc('inbase_report_ranking', { p_period: period, p_stadium: stadiumId }));
export const reportAbuse = (v: { reporter_id: string; target_type: ReportTarget; target_id: string; reason: string; detail: string | null }) =>
  unwrap(supabase.from('inbase_reports').insert(v));
export const getBlocks = async (userId: string) =>
  (await unwrap<{ blocked_id: string }[]>(supabase.from('inbase_blocks').select('blocked_id').eq('blocker_id', userId))).map((r) => r.blocked_id);
export const getBlockedProfiles = async (userId: string) =>
  unwrap<{ blocked_id: string; profile: { nickname: string } | null }[]>(supabase.from('inbase_blocks')
    .select('blocked_id, profile:inbase_profiles!inbase_blocks_blocked_id_fkey(nickname)').eq('blocker_id', userId) as never);
export const setBlock = (userId: string, targetId: string, on: boolean) => on
  ? unwrap(supabase.from('inbase_blocks').insert({ blocker_id: userId, blocked_id: targetId }))
  : unwrap(supabase.from('inbase_blocks').delete().eq('blocker_id', userId).eq('blocked_id', targetId));

// ── 운영자 (서버가 권한을 다시 확인한다)
export const admin = {
  stats: () => unwrap<Record<string, number>>(supabase.rpc('inbase_admin_stats')),
  allFacilities: (stadiumId: string) =>
    unwrap<Facility[]>(supabase.from('inbase_facilities').select('*').eq('stadium_id', stadiumId).order('type').order('name')),
  saveFacility: (v: Partial<Facility> & { stadium_id: string; name: string; type: Facility['type'] }) =>
    unwrap(supabase.from('inbase_facilities').upsert(v).select('id').single()),
  deleteFacility: (id: string) => unwrap(supabase.from('inbase_facilities').delete().eq('id', id)),
  updateStadium: (id: string, v: Partial<Stadium>) => unwrap(supabase.from('inbase_stadiums').update(v).eq('id', id).select('id').single()),
  games: () => unwrap<Game[]>(supabase.from('inbase_games').select('*').order('scheduled_at', { ascending: false }).limit(100)),
  addGames: (rows: { scheduled_at: string; home_team_id: string; away_team_id: string; stadium_id: string; data_source: string }[]) =>
    unwrap<{ id: string }[]>(supabase.from('inbase_games').upsert(rows, { onConflict: 'home_team_id,away_team_id,scheduled_at', ignoreDuplicates: true }).select('id')),
  updateGame: (id: string, v: Partial<Pick<Game, 'status' | 'home_score' | 'away_score'>>) =>
    unwrap(supabase.from('inbase_games').update(v).eq('id', id).select('id').single()),
  deleteGame: (id: string) => unwrap(supabase.from('inbase_games').delete().eq('id', id)),
  reports: () => unwrap<AbuseReport[]>(supabase.from('inbase_reports').select('*').eq('status', 'open').order('created_at', { ascending: false }).limit(100)),
  resolveReport: (id: string, hide: boolean) => unwrap(supabase.rpc('inbase_admin_resolve_report', { p_report: id, p_hide: hide })),
  users: (search: string) => {
    let q = supabase.from('inbase_profiles').select('*').order('created_at', { ascending: false }).limit(50);
    if (search.trim()) q = q.ilike('nickname', `%${search.trim().replace(/[%_,()]/g, '')}%`);
    return unwrap<Profile[]>(q);
  },
  setUser: (id: string, v: { status?: string; trust?: number; points?: number }) =>
    unwrap(supabase.rpc('inbase_admin_set_user', { p_user: id, p_status: v.status ?? null, p_trust: v.trust ?? null, p_points: v.points ?? null })),
  notices: () => unwrap<Notice[]>(supabase.from('inbase_notices').select('*').order('created_at', { ascending: false }).limit(50)),
  addNotice: (v: { title: string; body: string; stadium_id: string | null }) => unwrap(supabase.from('inbase_notices').insert(v)),
  deleteNotice: (id: string) => unwrap(supabase.from('inbase_notices').delete().eq('id', id)),
  targetPreview: async (type: ReportTarget, id: string): Promise<string> => {
    const table: Partial<Record<ReportTarget, [string, string]>> = {
      post: ['inbase_posts', 'title'], comment: ['inbase_comments', 'content'], chat_message: ['inbase_chat_messages', 'content'],
      field_report: ['inbase_field_reports', 'content'], meetup: ['inbase_meetups', 'title'], user: ['inbase_profiles', 'nickname'],
      wait_report: ['inbase_wait_reports', 'wait_minutes'],
    };
    const t = table[type];
    if (!t) return '';
    const { data } = await supabase.from(t[0]).select(t[1]).eq('id', id).maybeSingle();
    return data ? String((data as unknown as Record<string, unknown>)[t[1]]) : '(삭제된 대상)';
  },
};
