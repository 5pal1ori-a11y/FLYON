-- 스쿨데이 커뮤니티: 전국 공개 게시판 (FLYON과 같은 프로젝트를 쓰되 schoolday_ 접두사로 분리)
-- 글에는 닉네임과 학교급(초등·중등·고등)만 보여 준다. 학교 이름은 "우리 학교" 필터에만 쓰고 다른 회원에게 보여 주지 않는다.
-- 앱은 직접 접근하지 않고 Edge Function(schoolday-community, service role)만 읽고 쓴다 → RLS 켜고 정책 없음
-- 저장하는 개인정보: Apple 계정 식별값의 해시, 닉네임, 학교, 작성한 글·댓글. 이름·연락처·생년월일은 저장하지 않는다.

create table if not exists public.schoolday_members (
  member_id         text primary key,                 -- sha256("schoolday:" || apple sub)
  nickname          text not null unique check (char_length(nickname) between 2 and 10),
  session_hash      text not null,                    -- 앱이 가진 세션 토큰의 sha256
  school_id         text not null,                    -- "교육청코드-학교코드" (본인이 등록한 학교)
  school_name       text not null,
  school_level      text not null check (school_level in ('초등', '중등', '고등')),
  school_changed_at timestamptz,
  age_confirmed     boolean not null default false,   -- 만 14세 이상 확인 (생년은 저장하지 않음)
  agreed_at         timestamptz not null default now(), -- 이용약관·개인정보 처리방침·커뮤니티 규칙 동의 시각
  status            text not null default 'active' check (status in ('active', 'suspended')),
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now()
);
create index if not exists schoolday_members_session on public.schoolday_members (session_hash);

create table if not exists public.schoolday_posts (
  id            uuid primary key default gen_random_uuid(),
  school_id     text not null,
  member_id     text not null references public.schoolday_members(member_id) on delete cascade,
  channel       text not null check (channel in ('free', 'question', 'study', 'club', 'lost')),
  title         text not null check (char_length(title) between 2 and 40),
  body          text not null check (char_length(body) between 1 and 1000),
  like_count    integer not null default 0,
  comment_count integer not null default 0,
  hidden        boolean not null default false,       -- 신고 누적 또는 운영자 조치로 숨김
  created_at    timestamptz not null default now()
);
create index if not exists schoolday_posts_feed on public.schoolday_posts (created_at desc);
create index if not exists schoolday_posts_school on public.schoolday_posts (school_id, created_at desc);
create index if not exists schoolday_posts_member on public.schoolday_posts (member_id, created_at desc);

create table if not exists public.schoolday_comments (
  id         uuid primary key default gen_random_uuid(),
  post_id    uuid not null references public.schoolday_posts(id) on delete cascade,
  member_id  text not null references public.schoolday_members(member_id) on delete cascade,
  body       text not null check (char_length(body) between 1 and 300),
  hidden     boolean not null default false,
  created_at timestamptz not null default now()
);
create index if not exists schoolday_comments_post on public.schoolday_comments (post_id, created_at asc);
create index if not exists schoolday_comments_member on public.schoolday_comments (member_id, created_at desc);

create table if not exists public.schoolday_likes (
  post_id    uuid not null references public.schoolday_posts(id) on delete cascade,
  member_id  text not null references public.schoolday_members(member_id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (post_id, member_id)
);

-- 신고. 같은 대상을 한 사람이 한 번만 신고할 수 있다. 서로 다른 3명이 신고하면 자동으로 숨긴다.
-- 운영자는 Supabase 대시보드에서 이 표를 보고 hidden 해제·삭제·회원 정지(status)를 처리한다.
create table if not exists public.schoolday_reports (
  id          uuid primary key default gen_random_uuid(),
  target_type text not null check (target_type in ('post', 'comment')),
  target_id   uuid not null,
  reporter_id text not null references public.schoolday_members(member_id) on delete cascade,
  reason      text not null check (reason in ('abuse', 'bullying', 'privacy', 'sexual', 'spam', 'other')),
  detail      text check (detail is null or char_length(detail) <= 200),
  handled     boolean not null default false,
  created_at  timestamptz not null default now(),
  unique (target_type, target_id, reporter_id)
);
create index if not exists schoolday_reports_open on public.schoolday_reports (handled, created_at desc);

create table if not exists public.schoolday_blocks (
  member_id  text not null references public.schoolday_members(member_id) on delete cascade,
  blocked_id text not null references public.schoolday_members(member_id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (member_id, blocked_id)
);

alter table public.schoolday_members enable row level security;
alter table public.schoolday_posts enable row level security;
alter table public.schoolday_comments enable row level security;
alter table public.schoolday_likes enable row level security;
alter table public.schoolday_reports enable row level security;
alter table public.schoolday_blocks enable row level security;
