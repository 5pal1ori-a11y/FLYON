-- INBASE: 야구장 실시간 현장 정보 + 팬 커뮤니티
-- FLYON과 같은 Supabase 프로젝트를 쓰되 inbase_ 접두사로 분리한다.
-- 앱은 supabase-js 로 직접 읽고 쓴다 → 모든 표에 RLS를 켜고, 포인트·집계·상태 변경은 security definer 함수만 한다.
-- 저장하는 개인정보: 이메일(Supabase Auth), 닉네임, 응원 구단, 작성한 글·제보·직관 기록. 성별·연락처·위치는 저장하지 않는다.

-- ───────────────────────── 기준 데이터 ─────────────────────────

create table if not exists public.inbase_stadiums (
  id            text primary key,
  name          text not null,
  address       text not null,
  latitude      double precision,           -- 검증된 좌표만 넣는다. 모르면 null
  longitude     double precision,
  photo_url     text,
  map_image_url text,                       -- 구장 내부 안내도(권리 확인된 이미지). 없으면 목록으로만 보여 준다
  data_verified boolean not null default false, -- 운영자가 현장·공식 자료로 확인했는지
  is_active     boolean not null default true,
  created_at    timestamptz not null default now()
);

create table if not exists public.inbase_teams (
  id              text primary key,
  name            text not null,
  short_name      text not null,
  logo_url        text,                     -- 구단 로고는 상표. 사용 허락을 받은 경우에만 넣는다
  home_stadium_id text references public.inbase_stadiums(id) on delete set null,
  sort_order      integer not null default 0
);

create table if not exists public.inbase_profiles (
  id               uuid primary key references auth.users(id) on delete cascade,
  nickname         text not null unique check (char_length(nickname) between 2 and 12),
  profile_image    text,
  favorite_team_id text references public.inbase_teams(id) on delete set null,
  role             text not null default 'user' check (role in ('user', 'admin')),
  status           text not null default 'active' check (status in ('active', 'restricted', 'suspended')),
  points           integer not null default 0,
  valid_reports    integer not null default 0,
  trust_score      numeric(3,2) not null default 1.00 check (trust_score between 0 and 1.5),
  ranking_public   boolean not null default true,
  agreed_at        timestamptz not null default now(),
  created_at       timestamptz not null default now()
);

create table if not exists public.inbase_facilities (
  id               uuid primary key default gen_random_uuid(),
  stadium_id       text not null references public.inbase_stadiums(id) on delete cascade,
  name             text not null check (char_length(name) between 1 and 40),
  type             text not null check (type in ('food', 'restroom', 'gate', 'shop', 'convenience', 'parking')),
  section          text,
  floor            text,
  latitude         double precision,
  longitude        double precision,
  map_x            real check (map_x between 0 and 1),  -- 안내도 이미지 위 상대 좌표. 확인된 경우에만
  map_y            real check (map_y between 0 and 1),
  operating_status text not null default 'open' check (operating_status in ('open', 'closed')),
  is_active        boolean not null default true,
  is_sample        boolean not null default false,      -- 샘플 데이터 표시용. 실제 시설이 아니다
  created_at       timestamptz not null default now()
);
create index if not exists inbase_facilities_stadium on public.inbase_facilities (stadium_id, type);

create table if not exists public.inbase_games (
  id           uuid primary key default gen_random_uuid(),
  home_team_id text not null references public.inbase_teams(id),
  away_team_id text not null references public.inbase_teams(id),
  stadium_id   text not null references public.inbase_stadiums(id),
  scheduled_at timestamptz not null,
  status       text not null default 'scheduled'
               check (status in ('scheduled', 'live', 'final', 'canceled', 'postponed', 'suspended')),
  home_score   integer check (home_score >= 0),
  away_score   integer check (away_score >= 0),
  data_source  text not null default 'admin',           -- admin | csv | sample | (추후 공급사 이름)
  updated_at   timestamptz not null default now(),
  created_at   timestamptz not null default now(),
  check (home_team_id <> away_team_id),
  unique (home_team_id, away_team_id, scheduled_at)
);
create index if not exists inbase_games_time on public.inbase_games (scheduled_at);
create index if not exists inbase_games_stadium on public.inbase_games (stadium_id, scheduled_at);

create table if not exists public.inbase_notices (
  id           uuid primary key default gen_random_uuid(),
  stadium_id   text references public.inbase_stadiums(id) on delete cascade,
  title        text not null check (char_length(title) between 1 and 60),
  body         text not null check (char_length(body) between 1 and 2000),
  is_published boolean not null default true,
  created_at   timestamptz not null default now()
);

-- ───────────────────────── 대기시간 제보 ─────────────────────────

create table if not exists public.inbase_wait_reports (
  id            uuid primary key default gen_random_uuid(),
  facility_id   uuid not null references public.inbase_facilities(id) on delete cascade,
  user_id       uuid not null references public.inbase_profiles(id) on delete cascade,
  wait_minutes  integer not null check (wait_minutes in (0, 3, 5, 10, 15, 20, 30, 45, 60)),
  crowd_level   smallint not null check (crowd_level between 1 and 4),  -- 여유·보통·혼잡·매우 혼잡
  queue_level   smallint check (queue_level between 1 and 4),           -- 없음·짧음·보통·김
  stalls_status text check (stalls_status in ('free', 'few', 'full')),  -- 화장실 전용
  tissue_status text check (tissue_status in ('ok', 'low', 'none')),
  soap_status   text check (soap_status in ('ok', 'low', 'none')),
  note          text check (char_length(note) <= 100),
  status        text not null default 'valid' check (status in ('valid', 'removed')),
  created_at    timestamptz not null default now()                       -- 서버 시각만 쓴다
);
create index if not exists inbase_wait_reports_facility on public.inbase_wait_reports (facility_id, created_at desc);
create index if not exists inbase_wait_reports_user on public.inbase_wait_reports (user_id, created_at desc);

create table if not exists public.inbase_wait_snapshots (
  facility_id    uuid primary key references public.inbase_facilities(id) on delete cascade,
  stadium_id     text not null references public.inbase_stadiums(id) on delete cascade,
  estimated_wait integer,                    -- 분. null = 최근 제보 없음
  crowd_level    smallint,
  report_count   integer not null default 0, -- 최근 15분, 사람 수 기준
  confidence     smallint not null default 0 check (confidence between 0 and 100),
  last_report_at timestamptz,
  updated_at     timestamptz not null default now()
);
create index if not exists inbase_wait_snapshots_stadium on public.inbase_wait_snapshots (stadium_id);

create table if not exists public.inbase_wait_history (
  id             bigint generated always as identity primary key,
  facility_id    uuid not null references public.inbase_facilities(id) on delete cascade,
  estimated_wait integer,
  report_count   integer not null,
  confidence     smallint not null,
  recorded_at    timestamptz not null default now()
);
create index if not exists inbase_wait_history_facility on public.inbase_wait_history (facility_id, recorded_at desc);

-- 현장 제보(운영 중단·품절·기타). 대기시간 제보와 따로 관리한다.
create table if not exists public.inbase_field_reports (
  id            uuid primary key default gen_random_uuid(),
  stadium_id    text not null references public.inbase_stadiums(id) on delete cascade,
  facility_id   uuid references public.inbase_facilities(id) on delete set null,
  user_id       uuid not null references public.inbase_profiles(id) on delete cascade,
  type          text not null check (type in ('crowd', 'closed', 'soldout', 'entry', 'parking', 'etc')),
  content       text not null check (char_length(content) between 2 and 200),
  helpful_count integer not null default 0,
  hidden        boolean not null default false,
  created_at    timestamptz not null default now()
);
create index if not exists inbase_field_reports_stadium on public.inbase_field_reports (stadium_id, created_at desc);

create table if not exists public.inbase_field_report_votes (
  report_id  uuid not null references public.inbase_field_reports(id) on delete cascade,
  user_id    uuid not null references public.inbase_profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (report_id, user_id)
);

-- ───────────────────────── 커뮤니티 ─────────────────────────

create table if not exists public.inbase_posts (
  id            uuid primary key default gen_random_uuid(),
  user_id       uuid not null references public.inbase_profiles(id) on delete cascade,
  team_id       text not null references public.inbase_teams(id),
  type          text not null check (type in ('free', 'game', 'review', 'photo', 'question', 'cheer', 'info')),
  title         text not null check (char_length(title) between 2 and 60),
  content       text not null check (char_length(content) between 1 and 3000),
  like_count    integer not null default 0,
  comment_count integer not null default 0,
  hidden        boolean not null default false,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);
create index if not exists inbase_posts_team on public.inbase_posts (team_id, created_at desc);
create index if not exists inbase_posts_feed on public.inbase_posts (created_at desc);
create index if not exists inbase_posts_user on public.inbase_posts (user_id, created_at desc);

create table if not exists public.inbase_comments (
  id         uuid primary key default gen_random_uuid(),
  post_id    uuid not null references public.inbase_posts(id) on delete cascade,
  user_id    uuid not null references public.inbase_profiles(id) on delete cascade,
  parent_id  uuid references public.inbase_comments(id) on delete cascade,
  content    text not null check (char_length(content) between 1 and 500),
  hidden     boolean not null default false,
  created_at timestamptz not null default now()
);
create index if not exists inbase_comments_post on public.inbase_comments (post_id, created_at);

create table if not exists public.inbase_post_likes (
  post_id    uuid not null references public.inbase_posts(id) on delete cascade,
  user_id    uuid not null references public.inbase_profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (post_id, user_id)
);

create table if not exists public.inbase_bookmarks (
  post_id    uuid not null references public.inbase_posts(id) on delete cascade,
  user_id    uuid not null references public.inbase_profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (post_id, user_id)
);

create table if not exists public.inbase_blocks (
  blocker_id uuid not null references public.inbase_profiles(id) on delete cascade,
  blocked_id uuid not null references public.inbase_profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  check (blocker_id <> blocked_id)
);

-- ───────────────────────── 직관 동행 ─────────────────────────

create table if not exists public.inbase_meetups (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references public.inbase_profiles(id) on delete cascade,
  game_id     uuid not null references public.inbase_games(id) on delete cascade,
  team_id     text references public.inbase_teams(id),
  title       text not null check (char_length(title) between 2 and 40),
  description text not null check (char_length(description) between 1 and 500),
  seat_zone   text check (char_length(seat_zone) <= 30),
  purpose     text check (char_length(purpose) <= 30),
  max_members integer not null check (max_members between 2 and 10),  -- 모집자 포함
  status      text not null default 'open' check (status in ('open', 'full', 'closed')),
  hidden      boolean not null default false,
  created_at  timestamptz not null default now()
);
create index if not exists inbase_meetups_game on public.inbase_meetups (game_id, created_at desc);

create table if not exists public.inbase_meetup_members (
  id         uuid primary key default gen_random_uuid(),
  meetup_id  uuid not null references public.inbase_meetups(id) on delete cascade,
  user_id    uuid not null references public.inbase_profiles(id) on delete cascade,
  message    text check (char_length(message) <= 200),
  status     text not null default 'pending' check (status in ('pending', 'accepted', 'rejected', 'canceled')),
  created_at timestamptz not null default now(),
  unique (meetup_id, user_id)
);

-- ───────────────────────── 채팅 ─────────────────────────

create table if not exists public.inbase_chat_rooms (
  id         uuid primary key default gen_random_uuid(),
  type       text not null check (type in ('game', 'meetup')),
  game_id    uuid unique references public.inbase_games(id) on delete cascade,
  meetup_id  uuid unique references public.inbase_meetups(id) on delete cascade,
  created_at timestamptz not null default now(),
  check ((type = 'game' and game_id is not null and meetup_id is null)
      or (type = 'meetup' and meetup_id is not null and game_id is null))
);

create table if not exists public.inbase_chat_messages (
  id           uuid primary key default gen_random_uuid(),
  room_id      uuid not null references public.inbase_chat_rooms(id) on delete cascade,
  user_id      uuid not null references public.inbase_profiles(id) on delete cascade,
  content      text not null check (char_length(content) between 1 and 300),
  message_type text not null default 'text' check (message_type in ('text')),
  hidden       boolean not null default false,
  created_at   timestamptz not null default now()
);
create index if not exists inbase_chat_messages_room on public.inbase_chat_messages (room_id, created_at desc);
create index if not exists inbase_chat_messages_user on public.inbase_chat_messages (user_id, created_at desc);

-- ───────────────────────── 알림·신고·포인트·직관 기록 ─────────────────────────

create table if not exists public.inbase_notifications (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references public.inbase_profiles(id) on delete cascade,
  type       text not null,
  title      text not null,
  body       text not null default '',
  link       text,
  is_read    boolean not null default false,
  created_at timestamptz not null default now()
);
create index if not exists inbase_notifications_user on public.inbase_notifications (user_id, created_at desc);

create table if not exists public.inbase_reports (
  id          uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references public.inbase_profiles(id) on delete cascade,
  target_type text not null check (target_type in
              ('post', 'comment', 'chat_message', 'field_report', 'wait_report', 'meetup', 'user')),
  target_id   uuid not null,
  reason      text not null check (reason in ('spam', 'abuse', 'false_info', 'sexual', 'privacy', 'etc')),
  detail      text check (char_length(detail) <= 300),
  status      text not null default 'open' check (status in ('open', 'resolved', 'dismissed')),
  created_at  timestamptz not null default now(),
  unique (reporter_id, target_type, target_id)
);
create index if not exists inbase_reports_status on public.inbase_reports (status, created_at desc);

create table if not exists public.inbase_points_history (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references public.inbase_profiles(id) on delete cascade,
  amount     integer not null,
  reason     text not null,   -- wait_report | field_report | helpful | visit | admin
  ref_id     uuid,
  created_at timestamptz not null default now(),
  unique (user_id, reason, ref_id)
);
create index if not exists inbase_points_user on public.inbase_points_history (user_id, created_at desc);

create table if not exists public.inbase_visit_records (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references public.inbase_profiles(id) on delete cascade,
  game_id    uuid references public.inbase_games(id) on delete set null,
  stadium_id text not null references public.inbase_stadiums(id),
  team_id    text references public.inbase_teams(id),    -- 그날 응원한 구단
  review     text check (char_length(review) <= 1000),
  visited_at date not null,
  visibility text not null default 'private' check (visibility in ('public', 'private')),
  created_at timestamptz not null default now(),
  unique (user_id, game_id)
);
create index if not exists inbase_visits_user on public.inbase_visit_records (user_id, visited_at desc);

-- ───────────────────────── 권한 확인 함수 ─────────────────────────

create or replace function public.inbase_is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.inbase_profiles where id = auth.uid() and role = 'admin');
$$;

-- 글·제보를 쓸 수 있는 회원인지 (프로필이 있고 제한·정지되지 않음)
create or replace function public.inbase_is_active() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.inbase_profiles where id = auth.uid() and status = 'active');
$$;

create or replace function public.inbase_can_read_room(p_room uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.inbase_chat_rooms r
    where r.id = p_room and (
      r.type = 'game'
      or exists (select 1 from public.inbase_meetups m where m.id = r.meetup_id and m.user_id = auth.uid())
      or exists (select 1 from public.inbase_meetup_members mm
                 where mm.meetup_id = r.meetup_id and mm.user_id = auth.uid() and mm.status = 'accepted')
    )
  );
$$;

-- 경기 채팅은 경기가 끝나면(final·canceled) 읽기 전용
create or replace function public.inbase_can_post_room(p_room uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select public.inbase_is_active() and public.inbase_can_read_room(p_room) and exists (
    select 1 from public.inbase_chat_rooms r
    left join public.inbase_games g on g.id = r.game_id
    where r.id = p_room and (r.type = 'meetup' or g.status not in ('final', 'canceled'))
  );
$$;

-- ───────────────────────── 도배 방지 ─────────────────────────

create or replace function public.inbase_rate_limit() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_window interval := tg_argv[0]::interval;
  v_max    integer  := tg_argv[1]::integer;
  v_count  integer;
begin
  execute format('select count(*) from public.%I where user_id = $1 and created_at > now() - $2', tg_table_name)
    into v_count using new.user_id, v_window;
  if v_count >= v_max then
    raise exception 'RATE_LIMIT' using errcode = 'P0001', hint = '잠시 후 다시 시도해 주세요.';
  end if;
  return new;
end $$;

drop trigger if exists inbase_posts_rate on public.inbase_posts;
create trigger inbase_posts_rate before insert on public.inbase_posts
  for each row execute function public.inbase_rate_limit('10 minutes', '5');
drop trigger if exists inbase_comments_rate on public.inbase_comments;
create trigger inbase_comments_rate before insert on public.inbase_comments
  for each row execute function public.inbase_rate_limit('1 minute', '6');
drop trigger if exists inbase_chat_rate on public.inbase_chat_messages;
create trigger inbase_chat_rate before insert on public.inbase_chat_messages
  for each row execute function public.inbase_rate_limit('10 seconds', '5');
drop trigger if exists inbase_field_reports_rate on public.inbase_field_reports;
create trigger inbase_field_reports_rate before insert on public.inbase_field_reports
  for each row execute function public.inbase_rate_limit('10 minutes', '5');
drop trigger if exists inbase_meetups_rate on public.inbase_meetups;
create trigger inbase_meetups_rate before insert on public.inbase_meetups
  for each row execute function public.inbase_rate_limit('1 day', '5');

-- ───────────────────────── 포인트 ─────────────────────────

-- 같은 (회원, 사유, 대상)에는 한 번만 준다. 하루 한도를 넘으면 주지 않는다.
create or replace function public.inbase_award_points(p_user uuid, p_amount integer, p_reason text, p_ref uuid, p_daily_cap integer)
returns integer language plpgsql security definer set search_path = public as $$
declare v_today integer;
begin
  select coalesce(sum(amount), 0) into v_today from public.inbase_points_history
   where user_id = p_user and reason = p_reason and created_at > now() - interval '1 day';
  if v_today + p_amount > p_daily_cap then return 0; end if;
  insert into public.inbase_points_history (user_id, amount, reason, ref_id)
    values (p_user, p_amount, p_reason, p_ref)
    on conflict (user_id, reason, ref_id) do nothing;
  if not found then return 0; end if;
  update public.inbase_profiles set points = points + p_amount where id = p_user;
  return p_amount;
end $$;

-- ───────────────────────── 대기시간 집계 ─────────────────────────
-- 최근 15분 제보만 쓴다. 한 사람은 가장 최근 제보 1건만 반영한다.
-- 시간 가중치: 0~2분 1.0 / 2~5분 0.8 / 5~10분 0.5 / 10~15분 0.25, 여기에 회원 신뢰도를 곱한다.
-- 4명 이상이면 중앙값에서 크게 벗어난 값(15분 또는 중앙값의 1.5배 초과)은 빼고 가중 중앙값을 낸다.
create or replace function public.inbase_recompute_wait(p_facility uuid, p_now timestamptz default now())
returns public.inbase_wait_snapshots
language plpgsql security definer set search_path = public as $$
declare
  v_stadium text;
  v_n integer; v_med numeric; v_total numeric; v_wait integer; v_crowd smallint;
  v_last timestamptz; v_newest numeric; v_dev numeric; v_trust numeric; v_conf numeric;
  v_snap public.inbase_wait_snapshots;
begin
  select stadium_id into v_stadium from public.inbase_facilities where id = p_facility;
  if v_stadium is null then raise exception 'FACILITY_NOT_FOUND'; end if;

  create temporary table if not exists inbase_tmp_w (wait integer, crowd smallint, w numeric, trust numeric, created_at timestamptz) on commit drop;
  truncate inbase_tmp_w;

  insert into inbase_tmp_w
  select r.wait_minutes, r.crowd_level,
         (case when p_now - r.created_at <= interval '2 minutes' then 1.0
               when p_now - r.created_at <= interval '5 minutes' then 0.8
               when p_now - r.created_at <= interval '10 minutes' then 0.5
               else 0.25 end) * p.trust_score,
         p.trust_score, r.created_at
  from (select distinct on (user_id) * from public.inbase_wait_reports
         where facility_id = p_facility and status = 'valid'
           and created_at > p_now - interval '15 minutes' and created_at <= p_now
         order by user_id, created_at desc) r
  join public.inbase_profiles p on p.id = r.user_id
  where p.trust_score > 0 and p.status = 'active';

  select count(*) into v_n from inbase_tmp_w;

  if v_n >= 4 then
    select percentile_cont(0.5) within group (order by wait) into v_med from inbase_tmp_w;
    delete from inbase_tmp_w where abs(wait - v_med) > greatest(15, v_med * 1.5);
    select count(*) into v_n from inbase_tmp_w;
  end if;

  if v_n = 0 then
    v_wait := null; v_crowd := null; v_conf := 0; v_last := null;
  else
    select sum(w), max(created_at), max(w / trust), avg(trust) into v_total, v_last, v_newest, v_trust from inbase_tmp_w;
    select wait into v_wait from (
      select wait, sum(w) over (order by wait, created_at) as cum from inbase_tmp_w) s
     where cum >= v_total / 2 order by cum limit 1;
    select crowd into v_crowd from (
      select crowd, sum(w) over (order by crowd, created_at) as cum from inbase_tmp_w) s
     where cum >= v_total / 2 order by cum limit 1;
    select sum(w * abs(wait - v_wait)) / v_total into v_dev from inbase_tmp_w;

    -- 신뢰도 = 제보 수(50) + 최신성(30) + 제보 간 일치(20), 회원 신뢰도 반영
    v_conf := (least(v_n, 5) / 5.0) * 50 + v_newest * 30 + (1 - least(1, v_dev / 15.0)) * 20;
    v_conf := v_conf * least(1, v_trust);
    if v_n = 1 then v_conf := least(v_conf, 35); end if;   -- 제보 1건으로 높은 신뢰도를 주지 않는다
    if v_n = 2 then v_conf := least(v_conf, 60); end if;
  end if;

  insert into public.inbase_wait_snapshots as s
    (facility_id, stadium_id, estimated_wait, crowd_level, report_count, confidence, last_report_at, updated_at)
  values (p_facility, v_stadium, v_wait, v_crowd, v_n, round(v_conf), v_last, p_now)
  on conflict (facility_id) do update set
    estimated_wait = excluded.estimated_wait, crowd_level = excluded.crowd_level,
    report_count = excluded.report_count, confidence = excluded.confidence,
    last_report_at = excluded.last_report_at, updated_at = excluded.updated_at
  returning * into v_snap;

  insert into public.inbase_wait_history (facility_id, estimated_wait, report_count, confidence, recorded_at)
    values (p_facility, v_wait, v_n, round(v_conf), p_now);
  return v_snap;
end $$;

-- 제보 등록: 검증 → 저장 → 재집계 → 포인트. 앱은 이 함수로만 제보한다.
create or replace function public.inbase_submit_wait_report(
  p_facility uuid, p_wait integer, p_crowd integer, p_queue integer default null,
  p_stalls text default null, p_tissue text default null, p_soap text default null, p_note text default null)
returns public.inbase_wait_snapshots
language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid();
  v_fac public.inbase_facilities;
  v_id uuid;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED' using hint = '로그인이 필요해요.'; end if;
  if not public.inbase_is_active() then raise exception 'NOT_ALLOWED' using hint = '제보가 제한된 계정이에요.'; end if;

  select * into v_fac from public.inbase_facilities where id = p_facility and is_active;
  if not found then raise exception 'FACILITY_NOT_FOUND' using hint = '시설을 찾을 수 없어요.'; end if;
  if v_fac.type not in ('food', 'restroom') then
    raise exception 'FACILITY_TYPE' using hint = '이 시설은 아직 대기시간 제보를 받지 않아요.';
  end if;
  if v_fac.operating_status = 'closed' then
    raise exception 'FACILITY_CLOSED' using hint = '운영하지 않는 시설이에요.';
  end if;
  if v_fac.type <> 'restroom' and (p_stalls is not null or p_tissue is not null or p_soap is not null) then
    raise exception 'INVALID_INPUT' using hint = '화장실에만 쓸 수 있는 항목이에요.';
  end if;

  -- 같은 시설 3분 안 재제보 금지, 한 시간 20건 제한
  if exists (select 1 from public.inbase_wait_reports
              where user_id = v_uid and facility_id = p_facility and created_at > now() - interval '3 minutes') then
    raise exception 'DUPLICATE_REPORT' using hint = '같은 시설은 3분 뒤에 다시 제보할 수 있어요.';
  end if;
  if (select count(*) from public.inbase_wait_reports
       where user_id = v_uid and created_at > now() - interval '1 hour') >= 20 then
    raise exception 'RATE_LIMIT' using hint = '제보가 너무 많아요. 잠시 후 다시 시도해 주세요.';
  end if;

  insert into public.inbase_wait_reports
    (facility_id, user_id, wait_minutes, crowd_level, queue_level, stalls_status, tissue_status, soap_status, note)
  values (p_facility, v_uid, p_wait, p_crowd, p_queue, p_stalls, p_tissue, p_soap, nullif(btrim(p_note), ''))
  returning id into v_id;

  -- 같은 시설 30분에 한 번만 포인트 (연속 제보로 포인트를 쌓지 못하게)
  if not exists (select 1 from public.inbase_wait_reports
                  where user_id = v_uid and facility_id = p_facility and id <> v_id
                    and created_at > now() - interval '30 minutes') then
    if public.inbase_award_points(v_uid, 5, 'wait_report', v_id, 100) > 0 then
      update public.inbase_profiles set valid_reports = valid_reports + 1 where id = v_uid;
    end if;
  end if;

  return public.inbase_recompute_wait(p_facility);
end $$;

-- 오래된 집계 정리(15분 지난 제보 제외). pg_cron 으로 1분마다 돌린다. 앱도 last_report_at 으로 한 번 더 걸러 낸다.
create or replace function public.inbase_expire_wait_snapshots() returns integer
language plpgsql security definer set search_path = public as $$
declare v_row record; v_n integer := 0;
begin
  for v_row in select facility_id from public.inbase_wait_snapshots
                where report_count > 0 and updated_at < now() - interval '1 minute' loop
    perform public.inbase_recompute_wait(v_row.facility_id);
    v_n := v_n + 1;
  end loop;
  delete from public.inbase_wait_history where recorded_at < now() - interval '30 days';
  return v_n;
end $$;

-- ───────────────────────── 집계 수·알림 트리거 ─────────────────────────

create or replace function public.inbase_notify(p_user uuid, p_type text, p_title text, p_body text, p_link text)
returns void language sql security definer set search_path = public as $$
  insert into public.inbase_notifications (user_id, type, title, body, link)
  select p_user, p_type, p_title, left(coalesce(p_body, ''), 120), p_link
  where p_user is not null and p_user is distinct from auth.uid();
$$;

create or replace function public.inbase_on_like() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    update public.inbase_posts set like_count = like_count + 1 where id = new.post_id;
  else
    update public.inbase_posts set like_count = greatest(0, like_count - 1) where id = old.post_id;
  end if;
  return null;
end $$;
drop trigger if exists inbase_post_likes_count on public.inbase_post_likes;
create trigger inbase_post_likes_count after insert or delete on public.inbase_post_likes
  for each row execute function public.inbase_on_like();

create or replace function public.inbase_on_comment() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_owner uuid; v_parent uuid; v_title text;
begin
  if tg_op = 'INSERT' then
    update public.inbase_posts set comment_count = comment_count + 1 where id = new.post_id
      returning user_id, title into v_owner, v_title;
    perform public.inbase_notify(v_owner, 'comment', '내 글에 댓글이 달렸어요', v_title, '/post/' || new.post_id);
    if new.parent_id is not null then
      select user_id into v_parent from public.inbase_comments where id = new.parent_id;
      if v_parent is distinct from v_owner then
        perform public.inbase_notify(v_parent, 'reply', '내 댓글에 답글이 달렸어요', v_title, '/post/' || new.post_id);
      end if;
    end if;
  else
    update public.inbase_posts set comment_count = greatest(0, comment_count - 1) where id = old.post_id;
  end if;
  return null;
end $$;
drop trigger if exists inbase_comments_count on public.inbase_comments;
create trigger inbase_comments_count after insert or delete on public.inbase_comments
  for each row execute function public.inbase_on_comment();

-- 대댓글은 한 단계만, 같은 글 안에서만
create or replace function public.inbase_check_comment() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_p public.inbase_comments;
begin
  if new.parent_id is not null then
    select * into v_p from public.inbase_comments where id = new.parent_id;
    if v_p.post_id <> new.post_id or v_p.parent_id is not null then
      raise exception 'INVALID_INPUT' using hint = '답글을 달 수 없는 댓글이에요.';
    end if;
  end if;
  return new;
end $$;
drop trigger if exists inbase_comments_check on public.inbase_comments;
create trigger inbase_comments_check before insert on public.inbase_comments
  for each row execute function public.inbase_check_comment();

create or replace function public.inbase_on_helpful() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_author uuid;
begin
  if tg_op = 'INSERT' then
    update public.inbase_field_reports set helpful_count = helpful_count + 1 where id = new.report_id
      returning user_id into v_author;
    if v_author = new.user_id then raise exception 'INVALID_INPUT' using hint = '내 제보는 추천할 수 없어요.'; end if;
    perform public.inbase_award_points(v_author, 1, 'helpful', gen_random_uuid(), 20);
    -- 처음 추천을 받은 제보에 한 번 5P
    perform public.inbase_award_points(v_author, 5, 'field_report', new.report_id, 50);
  else
    update public.inbase_field_reports set helpful_count = greatest(0, helpful_count - 1) where id = old.report_id;
  end if;
  return null;
end $$;
drop trigger if exists inbase_helpful_count on public.inbase_field_report_votes;
create trigger inbase_helpful_count after insert or delete on public.inbase_field_report_votes
  for each row execute function public.inbase_on_helpful();

create or replace function public.inbase_on_visit() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  perform public.inbase_award_points(new.user_id, 3, 'visit', new.id, 3);  -- 하루 1건만
  return null;
end $$;
drop trigger if exists inbase_visit_points on public.inbase_visit_records;
create trigger inbase_visit_points after insert on public.inbase_visit_records
  for each row execute function public.inbase_on_visit();

create or replace function public.inbase_touch_updated() returns trigger
language plpgsql as $$ begin new.updated_at := now(); return new; end $$;
drop trigger if exists inbase_posts_touch on public.inbase_posts;
create trigger inbase_posts_touch before update of title, content, type on public.inbase_posts
  for each row execute function public.inbase_touch_updated();
drop trigger if exists inbase_games_touch on public.inbase_games;
create trigger inbase_games_touch before update on public.inbase_games
  for each row execute function public.inbase_touch_updated();

-- 경기·동행이 생기면 채팅방도 만든다
create or replace function public.inbase_make_room() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_table_name = 'inbase_games' then
    insert into public.inbase_chat_rooms (type, game_id) values ('game', new.id) on conflict do nothing;
  else
    insert into public.inbase_chat_rooms (type, meetup_id) values ('meetup', new.id) on conflict do nothing;
  end if;
  return null;
end $$;
drop trigger if exists inbase_games_room on public.inbase_games;
create trigger inbase_games_room after insert on public.inbase_games
  for each row execute function public.inbase_make_room();
drop trigger if exists inbase_meetups_room on public.inbase_meetups;
create trigger inbase_meetups_room after insert on public.inbase_meetups
  for each row execute function public.inbase_make_room();

-- 서로 다른 3명이 신고하면 자동으로 가린다(운영자가 검토 후 복구할 수 있다)
create or replace function public.inbase_on_report() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_n integer;
begin
  select count(*) into v_n from public.inbase_reports
   where target_type = new.target_type and target_id = new.target_id and status = 'open';
  if v_n >= 3 then perform public.inbase_set_hidden(new.target_type, new.target_id, true); end if;
  return null;
end $$;

create or replace function public.inbase_set_hidden(p_type text, p_id uuid, p_hidden boolean)
returns void language plpgsql security definer set search_path = public as $$
declare v_fac uuid;
begin
  case p_type
    when 'post' then update public.inbase_posts set hidden = p_hidden where id = p_id;
    when 'comment' then update public.inbase_comments set hidden = p_hidden where id = p_id;
    when 'chat_message' then update public.inbase_chat_messages set hidden = p_hidden where id = p_id;
    when 'field_report' then update public.inbase_field_reports set hidden = p_hidden where id = p_id;
    when 'meetup' then update public.inbase_meetups set hidden = p_hidden where id = p_id;
    when 'wait_report' then
      update public.inbase_wait_reports set status = case when p_hidden then 'removed' else 'valid' end
       where id = p_id returning facility_id into v_fac;
      if v_fac is not null then perform public.inbase_recompute_wait(v_fac); end if;
    else null;
  end case;
end $$;

drop trigger if exists inbase_reports_auto on public.inbase_reports;
create trigger inbase_reports_auto after insert on public.inbase_reports
  for each row execute function public.inbase_on_report();

-- ───────────────────────── 앱이 부르는 함수 ─────────────────────────

-- 가입 직후 프로필 만들기. auth.users 에 트리거를 걸지 않는다(같은 프로젝트의 다른 앱에 영향을 주지 않게).
create or replace function public.inbase_create_profile(p_nickname text, p_team text default null)
returns public.inbase_profiles language plpgsql security definer set search_path = public as $$
declare v_row public.inbase_profiles; v_nick text := btrim(p_nickname);
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED' using hint = '로그인이 필요해요.'; end if;
  if v_nick !~ '^[0-9A-Za-z가-힣_]{2,12}$' then
    raise exception 'INVALID_NICKNAME' using hint = '닉네임은 한글·영문·숫자 2~12자로 정해 주세요.';
  end if;
  if exists (select 1 from public.inbase_profiles where lower(nickname) = lower(v_nick) and id <> auth.uid()) then
    raise exception 'NICKNAME_TAKEN' using hint = '이미 쓰고 있는 닉네임이에요.';
  end if;
  insert into public.inbase_profiles (id, nickname, favorite_team_id) values (auth.uid(), v_nick, p_team)
  on conflict (id) do update set nickname = excluded.nickname, favorite_team_id = excluded.favorite_team_id
  returning * into v_row;
  return v_row;
end $$;

-- 동행 신청 수락·거절. 정원이 차면 모집 완료로 바꾼다.
create or replace function public.inbase_decide_meetup_member(p_member uuid, p_accept boolean)
returns public.inbase_meetup_members language plpgsql security definer set search_path = public as $$
declare v_mm public.inbase_meetup_members; v_m public.inbase_meetups; v_n integer;
begin
  select * into v_mm from public.inbase_meetup_members where id = p_member for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  select * into v_m from public.inbase_meetups where id = v_mm.meetup_id for update;
  if v_m.user_id is distinct from auth.uid() then raise exception 'NOT_ALLOWED' using hint = '모집자만 처리할 수 있어요.'; end if;
  if v_mm.status <> 'pending' then raise exception 'INVALID_STATE' using hint = '이미 처리한 신청이에요.'; end if;

  if p_accept then
    select count(*) into v_n from public.inbase_meetup_members where meetup_id = v_m.id and status = 'accepted';
    if v_n + 1 >= v_m.max_members then  -- 모집자 포함 정원
      raise exception 'MEETUP_FULL' using hint = '정원이 다 찼어요.';
    end if;
    update public.inbase_meetup_members set status = 'accepted' where id = p_member returning * into v_mm;
    if v_n + 2 >= v_m.max_members then
      update public.inbase_meetups set status = 'full' where id = v_m.id;
    end if;
    perform public.inbase_notify(v_mm.user_id, 'meetup', '동행 신청이 수락됐어요', v_m.title, '/meetup/' || v_m.id);
  else
    update public.inbase_meetup_members set status = 'rejected' where id = p_member returning * into v_mm;
    perform public.inbase_notify(v_mm.user_id, 'meetup', '동행 신청이 거절됐어요', v_m.title, '/meetup/' || v_m.id);
  end if;
  return v_mm;
end $$;

create or replace function public.inbase_on_meetup_apply() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_m public.inbase_meetups;
begin
  select * into v_m from public.inbase_meetups where id = new.meetup_id;
  perform public.inbase_notify(v_m.user_id, 'meetup', '새 동행 신청이 왔어요', v_m.title, '/meetup/' || v_m.id);
  return null;
end $$;
drop trigger if exists inbase_meetup_apply_notify on public.inbase_meetup_members;
create trigger inbase_meetup_apply_notify after insert on public.inbase_meetup_members
  for each row execute function public.inbase_on_meetup_apply();

-- 제보 랭킹. 공개에 동의한 회원만 나온다.
create or replace function public.inbase_report_ranking(p_period text default 'week', p_stadium text default null)
returns table (user_id uuid, nickname text, favorite_team_id text, report_count bigint)
language sql stable security definer set search_path = public as $$
  select p.id, p.nickname, p.favorite_team_id, count(*) as report_count
  from public.inbase_wait_reports r
  join public.inbase_profiles p on p.id = r.user_id
  join public.inbase_facilities f on f.id = r.facility_id
  where r.status = 'valid' and p.ranking_public and p.status = 'active'
    and r.created_at > now() - (case when p_period = 'month' then interval '30 days' else interval '7 days' end)
    and (p_stadium is null or f.stadium_id = p_stadium)
  group by p.id, p.nickname, p.favorite_team_id
  order by report_count desc, p.nickname
  limit 50;
$$;

-- 회원 탈퇴: 계정과 모든 글·제보·기록을 지운다.
create or replace function public.inbase_delete_my_account() returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  delete from public.inbase_profiles where id = auth.uid();
  delete from auth.users where id = auth.uid();
end $$;

-- ───────────────────────── 운영자 함수 ─────────────────────────

create or replace function public.inbase_admin_set_user(p_user uuid, p_status text default null, p_trust numeric default null, p_points integer default null)
returns public.inbase_profiles language plpgsql security definer set search_path = public as $$
declare v_row public.inbase_profiles;
begin
  if not public.inbase_is_admin() then raise exception 'NOT_ALLOWED' using hint = '운영자만 할 수 있어요.'; end if;
  if p_points is not null and p_points <> 0 then
    insert into public.inbase_points_history (user_id, amount, reason, ref_id) values (p_user, p_points, 'admin', gen_random_uuid());
  end if;
  update public.inbase_profiles set
    status = coalesce(p_status, status),
    trust_score = coalesce(p_trust, trust_score),
    points = greatest(0, points + coalesce(p_points, 0))
  where id = p_user returning * into v_row;
  return v_row;
end $$;

create or replace function public.inbase_admin_resolve_report(p_report uuid, p_hide boolean)
returns void language plpgsql security definer set search_path = public as $$
declare v_r public.inbase_reports;
begin
  if not public.inbase_is_admin() then raise exception 'NOT_ALLOWED' using hint = '운영자만 할 수 있어요.'; end if;
  select * into v_r from public.inbase_reports where id = p_report;
  if not found then raise exception 'NOT_FOUND'; end if;
  perform public.inbase_set_hidden(v_r.target_type, v_r.target_id, p_hide);
  update public.inbase_reports set status = case when p_hide then 'resolved' else 'dismissed' end
   where target_type = v_r.target_type and target_id = v_r.target_id and status = 'open';
end $$;

create or replace function public.inbase_admin_stats() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.inbase_is_admin() then raise exception 'NOT_ALLOWED' using hint = '운영자만 볼 수 있어요.'; end if;
  return jsonb_build_object(
    'users', (select count(*) from public.inbase_profiles),
    'users_7d', (select count(*) from public.inbase_profiles where created_at > now() - interval '7 days'),
    'wait_reports_24h', (select count(*) from public.inbase_wait_reports where created_at > now() - interval '1 day'),
    'posts_24h', (select count(*) from public.inbase_posts where created_at > now() - interval '1 day'),
    'chat_24h', (select count(*) from public.inbase_chat_messages where created_at > now() - interval '1 day'),
    'open_reports', (select count(*) from public.inbase_reports where status = 'open'),
    'facilities', (select count(*) from public.inbase_facilities where is_active),
    'games', (select count(*) from public.inbase_games));
end $$;

-- ───────────────────────── RLS ─────────────────────────

alter table public.inbase_stadiums           enable row level security;
alter table public.inbase_teams              enable row level security;
alter table public.inbase_profiles           enable row level security;
alter table public.inbase_facilities         enable row level security;
alter table public.inbase_games              enable row level security;
alter table public.inbase_notices            enable row level security;
alter table public.inbase_wait_reports       enable row level security;
alter table public.inbase_wait_snapshots     enable row level security;
alter table public.inbase_wait_history       enable row level security;
alter table public.inbase_field_reports      enable row level security;
alter table public.inbase_field_report_votes enable row level security;
alter table public.inbase_posts              enable row level security;
alter table public.inbase_comments           enable row level security;
alter table public.inbase_post_likes         enable row level security;
alter table public.inbase_bookmarks          enable row level security;
alter table public.inbase_blocks             enable row level security;
alter table public.inbase_meetups            enable row level security;
alter table public.inbase_meetup_members     enable row level security;
alter table public.inbase_chat_rooms         enable row level security;
alter table public.inbase_chat_messages      enable row level security;
alter table public.inbase_notifications      enable row level security;
alter table public.inbase_reports            enable row level security;
alter table public.inbase_points_history     enable row level security;
alter table public.inbase_visit_records      enable row level security;

-- 정책을 다시 만들 수 있게 먼저 지운다
do $$ declare r record; begin
  for r in select policyname, tablename from pg_policies where schemaname = 'public' and tablename like 'inbase\_%' loop
    execute format('drop policy %I on public.%I', r.policyname, r.tablename);
  end loop;
end $$;

-- 기준 데이터: 누구나 읽고 운영자만 쓴다
create policy read_all on public.inbase_stadiums for select using (true);
create policy admin_all on public.inbase_stadiums for all using (public.inbase_is_admin()) with check (public.inbase_is_admin());
create policy read_all on public.inbase_teams for select using (true);
create policy admin_all on public.inbase_teams for all using (public.inbase_is_admin()) with check (public.inbase_is_admin());
create policy read_all on public.inbase_facilities for select using (is_active or public.inbase_is_admin());
create policy admin_all on public.inbase_facilities for all using (public.inbase_is_admin()) with check (public.inbase_is_admin());
create policy read_all on public.inbase_games for select using (true);
create policy admin_all on public.inbase_games for all using (public.inbase_is_admin()) with check (public.inbase_is_admin());
create policy read_all on public.inbase_notices for select using (is_published or public.inbase_is_admin());
create policy admin_all on public.inbase_notices for all using (public.inbase_is_admin()) with check (public.inbase_is_admin());

-- 프로필: 닉네임·구단·등급은 공개. 수정은 본인이 허용된 열만(아래 grant)
create policy read_all on public.inbase_profiles for select using (true);
create policy update_own on public.inbase_profiles for update using (id = auth.uid()) with check (id = auth.uid());

-- 대기시간: 집계는 누구나, 원본 제보는 본인과 운영자만. 쓰기는 함수로만
create policy read_all on public.inbase_wait_snapshots for select using (true);
create policy read_all on public.inbase_wait_history for select using (true);
create policy read_own on public.inbase_wait_reports for select using (user_id = auth.uid() or public.inbase_is_admin());

create policy read_all on public.inbase_field_reports for select
  using (not hidden or user_id = auth.uid() or public.inbase_is_admin());
create policy insert_own on public.inbase_field_reports for insert
  with check (user_id = auth.uid() and public.inbase_is_active() and not hidden and helpful_count = 0);
create policy delete_own on public.inbase_field_reports for delete using (user_id = auth.uid() or public.inbase_is_admin());
create policy read_own on public.inbase_field_report_votes for select using (user_id = auth.uid());
create policy insert_own on public.inbase_field_report_votes for insert with check (user_id = auth.uid() and public.inbase_is_active());
create policy delete_own on public.inbase_field_report_votes for delete using (user_id = auth.uid());

-- 게시글·댓글
create policy read_all on public.inbase_posts for select
  using (not hidden or user_id = auth.uid() or public.inbase_is_admin());
create policy insert_own on public.inbase_posts for insert
  with check (user_id = auth.uid() and public.inbase_is_active() and not hidden and like_count = 0 and comment_count = 0);
create policy update_own on public.inbase_posts for update using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy delete_own on public.inbase_posts for delete using (user_id = auth.uid() or public.inbase_is_admin());

create policy read_all on public.inbase_comments for select
  using (not hidden or user_id = auth.uid() or public.inbase_is_admin());
create policy insert_own on public.inbase_comments for insert
  with check (user_id = auth.uid() and public.inbase_is_active() and not hidden);
create policy delete_own on public.inbase_comments for delete using (user_id = auth.uid() or public.inbase_is_admin());

create policy read_own on public.inbase_post_likes for select using (user_id = auth.uid());
create policy insert_own on public.inbase_post_likes for insert with check (user_id = auth.uid() and public.inbase_is_active());
create policy delete_own on public.inbase_post_likes for delete using (user_id = auth.uid());
create policy all_own on public.inbase_bookmarks for all using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy all_own on public.inbase_blocks for all using (blocker_id = auth.uid()) with check (blocker_id = auth.uid());

-- 동행
create policy read_all on public.inbase_meetups for select
  using (not hidden or user_id = auth.uid() or public.inbase_is_admin());
create policy insert_own on public.inbase_meetups for insert
  with check (user_id = auth.uid() and public.inbase_is_active() and status = 'open' and not hidden);
create policy update_own on public.inbase_meetups for update using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy delete_own on public.inbase_meetups for delete using (user_id = auth.uid() or public.inbase_is_admin());

-- 신청 내역은 신청자와 모집자만 본다
create policy read_party on public.inbase_meetup_members for select using (
  user_id = auth.uid() or public.inbase_is_admin()
  or exists (select 1 from public.inbase_meetups m where m.id = meetup_id and m.user_id = auth.uid()));
create policy insert_own on public.inbase_meetup_members for insert with check (
  user_id = auth.uid() and status = 'pending' and public.inbase_is_active()
  and exists (select 1 from public.inbase_meetups m
               where m.id = meetup_id and m.status = 'open' and not m.hidden and m.user_id <> auth.uid())
  and not exists (select 1 from public.inbase_blocks b, public.inbase_meetups m
                   where m.id = meetup_id and b.blocker_id = m.user_id and b.blocked_id = auth.uid()));
create policy delete_own on public.inbase_meetup_members for delete using (user_id = auth.uid() and status = 'pending');

-- 채팅
create policy read_room on public.inbase_chat_rooms for select using (public.inbase_can_read_room(id));
create policy read_msg on public.inbase_chat_messages for select
  using (public.inbase_can_read_room(room_id) and (not hidden or user_id = auth.uid() or public.inbase_is_admin()));
create policy insert_msg on public.inbase_chat_messages for insert
  with check (user_id = auth.uid() and not hidden and public.inbase_can_post_room(room_id));
create policy delete_own on public.inbase_chat_messages for delete using (user_id = auth.uid() or public.inbase_is_admin());

-- 알림·포인트·신고·직관 기록
create policy read_own on public.inbase_notifications for select using (user_id = auth.uid());
create policy update_own on public.inbase_notifications for update using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy delete_own on public.inbase_notifications for delete using (user_id = auth.uid());
create policy read_own on public.inbase_points_history for select using (user_id = auth.uid() or public.inbase_is_admin());
create policy read_own on public.inbase_reports for select using (reporter_id = auth.uid() or public.inbase_is_admin());
create policy insert_own on public.inbase_reports for insert
  with check (reporter_id = auth.uid() and status = 'open' and public.inbase_is_active());
create policy read_visits on public.inbase_visit_records for select
  using (user_id = auth.uid() or visibility = 'public');
create policy insert_own on public.inbase_visit_records for insert with check (user_id = auth.uid());
create policy update_own on public.inbase_visit_records for update using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy delete_own on public.inbase_visit_records for delete using (user_id = auth.uid());

-- ───────────────────────── 열·함수 권한 ─────────────────────────
-- 본인이 바꿀 수 있는 열만 연다. role·status·points·trust_score 는 서버만 바꾼다.
revoke insert, update, delete on public.inbase_profiles from anon, authenticated;
grant update (nickname, profile_image, favorite_team_id, ranking_public) on public.inbase_profiles to authenticated;
revoke update on public.inbase_posts from anon, authenticated;
grant update (title, content, type) on public.inbase_posts to authenticated;
revoke update on public.inbase_meetups from anon, authenticated;
grant update (title, description, seat_zone, purpose, status) on public.inbase_meetups to authenticated;
revoke update on public.inbase_notifications from anon, authenticated;
grant update (is_read) on public.inbase_notifications to authenticated;
revoke update on public.inbase_visit_records from anon, authenticated;
grant update (review, visibility, team_id) on public.inbase_visit_records to authenticated;
revoke insert, update, delete on public.inbase_wait_reports, public.inbase_wait_snapshots, public.inbase_wait_history,
  public.inbase_points_history, public.inbase_chat_rooms from anon, authenticated;
revoke insert on public.inbase_notifications from anon, authenticated;

-- 내부 함수는 앱에서 직접 부르지 못하게 한다
revoke execute on function public.inbase_award_points(uuid, integer, text, uuid, integer) from public, anon, authenticated;
revoke execute on function public.inbase_recompute_wait(uuid, timestamptz) from public, anon, authenticated;
revoke execute on function public.inbase_expire_wait_snapshots() from public, anon, authenticated;
revoke execute on function public.inbase_notify(uuid, text, text, text, text) from public, anon, authenticated;
revoke execute on function public.inbase_set_hidden(text, uuid, boolean) from public, anon, authenticated;
revoke execute on function public.inbase_submit_wait_report(uuid, integer, integer, integer, text, text, text, text) from public, anon;
revoke execute on function public.inbase_create_profile(text, text) from public, anon;
revoke execute on function public.inbase_decide_meetup_member(uuid, boolean) from public, anon;
revoke execute on function public.inbase_delete_my_account() from public, anon;
revoke execute on function public.inbase_admin_set_user(uuid, text, numeric, integer) from public, anon;
revoke execute on function public.inbase_admin_resolve_report(uuid, boolean) from public, anon;
revoke execute on function public.inbase_admin_stats() from public, anon;
grant execute on function public.inbase_submit_wait_report(uuid, integer, integer, integer, text, text, text, text),
  public.inbase_create_profile(text, text), public.inbase_decide_meetup_member(uuid, boolean),
  public.inbase_delete_my_account(), public.inbase_admin_set_user(uuid, text, numeric, integer),
  public.inbase_admin_resolve_report(uuid, boolean), public.inbase_admin_stats() to authenticated;

-- ───────────────────────── 실시간 ─────────────────────────
do $$ declare t text; begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach t in array array['inbase_wait_snapshots', 'inbase_chat_messages', 'inbase_notifications', 'inbase_field_reports'] loop
      if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = t) then
        execute format('alter publication supabase_realtime add table public.%I', t);
      end if;
    end loop;
  end if;
end $$;

-- ───────────────────────── 구단·구장 ─────────────────────────
-- 이름과 주소만 넣는다. 좌표·사진·내부 시설은 운영자가 확인한 뒤 관리자 화면에서 넣는다(data_verified).
insert into public.inbase_stadiums (id, name, address) values
  ('jamsil',   '잠실야구장',               '서울특별시 송파구 올림픽로 25'),
  ('gocheok',  '고척스카이돔',             '서울특별시 구로구 경인로 430'),
  ('incheon',  '인천 SSG랜더스필드',       '인천광역시 미추홀구 매소홀로 618'),
  ('suwon',    '수원 KT위즈파크',          '경기도 수원시 장안구 경수대로 893'),
  ('daejeon',  '대전 한화생명볼파크',      '대전광역시 중구 대종로 373'),
  ('daegu',    '대구 삼성라이온즈파크',    '대구광역시 수성구 야구전설로 1'),
  ('gwangju',  '광주-기아 챔피언스 필드',  '광주광역시 북구 서림로 10'),
  ('changwon', '창원NC파크',               '경상남도 창원시 마산회원구 삼호로 63'),
  ('sajik',    '사직야구장',               '부산광역시 동래구 사직로 45')
on conflict (id) do nothing;

insert into public.inbase_teams (id, name, short_name, home_stadium_id, sort_order) values
  ('lg',      'LG 트윈스',     'LG',   'jamsil',   1),
  ('doosan',  '두산 베어스',   '두산', 'jamsil',   2),
  ('kiwoom',  '키움 히어로즈', '키움', 'gocheok',  3),
  ('ssg',     'SSG 랜더스',    'SSG',  'incheon',  4),
  ('kt',      'KT 위즈',       'KT',   'suwon',    5),
  ('hanwha',  '한화 이글스',   '한화', 'daejeon',  6),
  ('samsung', '삼성 라이온즈', '삼성', 'daegu',    7),
  ('kia',     'KIA 타이거즈',  'KIA',  'gwangju',  8),
  ('nc',      'NC 다이노스',   'NC',   'changwon', 9),
  ('lotte',   '롯데 자이언츠', '롯데', 'sajik',    10)
on conflict (id) do nothing;

-- ───────────────────────── 만료 작업 ─────────────────────────
-- pg_cron 이 켜져 있으면 1분마다 오래된 집계를 정리한다. 없으면 앱이 last_report_at 으로 걸러 낸다.
do $$ begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('inbase-expire-wait', '* * * * *', 'select public.inbase_expire_wait_snapshots()');
  end if;
end $$;
