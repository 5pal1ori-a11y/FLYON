-- 스쿨데이 커뮤니티: "학교생활" 게시판 추가
alter table public.schoolday_posts drop constraint if exists schoolday_posts_channel_check;
alter table public.schoolday_posts add constraint schoolday_posts_channel_check
  check (channel in ('free', 'school', 'study', 'question', 'club', 'lost'));
