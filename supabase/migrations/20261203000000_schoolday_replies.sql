-- 스쿨데이 커뮤니티: "급식 이야기" 게시판, 댓글에 답글(한 단계)
alter table public.schoolday_posts drop constraint if exists schoolday_posts_channel_check;
alter table public.schoolday_posts add constraint schoolday_posts_channel_check
  check (channel in ('free', 'school', 'study', 'question', 'meal', 'club', 'lost'));

alter table public.schoolday_comments
  add column if not exists parent_id uuid references public.schoolday_comments(id) on delete cascade;
create index if not exists schoolday_comments_parent on public.schoolday_comments (parent_id);
