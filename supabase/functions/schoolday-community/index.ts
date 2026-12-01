// 스쿨데이 커뮤니티 — 전국 공개 게시판 (앱이 anon 키로 호출, 세션은 헤더 x-schoolday-session)
//   POST   /join                 { identity_token, nickname, age_confirmed, agreed, school_id, school_name, school_level } → { session, nickname, school_id }
//   GET    /me                                                    → { nickname, school_id, school_name }
//   POST   /school               { school_id, school_name, school_level }  학교 변경 (30일에 한 번)
//   DELETE /me                                                    탈퇴: 글·댓글·추천·신고·차단 전부 삭제
//   GET    /posts?scope=all|school&channel=&sort=latest|popular&period=day|week|month&q=&before=  → { posts }
//   GET    /me/posts | /me/comments | /me/likes                   내 활동 (내가 쓴 글 · 댓글 · 추천한 글)
//   POST   /posts                { channel, title, body }         → { post }
//   GET    /posts/:id                                             → { post, comments }
//   DELETE /posts/:id            (내 글)
//   POST   /posts/:id/like       (누르면 추천, 다시 누르면 취소)   → { liked, like_count }
//   POST   /posts/:id/comments   { body, parent_id? }             → { comment }   parent_id: 답글을 다는 댓글 (한 단계만)
//   DELETE /comments/:id         (내 댓글)
//   POST   /reports              { target_type, target_id, reason, detail? }
//   POST   /blocks               { target_type, target_id }       그 글·댓글의 작성자를 차단
//   GET    /blocks                                                → { blocks: [{ nickname }] }
//   DELETE /blocks?nickname=
//
// 원칙
// - 가입한 회원이면 전국의 글을 본다. scope=school 이면 같은 학교(school_id)로 등록한 회원의 글만 본다.
// - 글에는 닉네임과 학교급(초등·중등·고등)만 붙인다. 학교 이름은 다른 회원에게 내보내지 않는다.
// - 학교는 본인이 등록한 값이며 재학 여부를 확인하지는 않는다.
// - 만 14세 이상만 가입한다. 생년은 받지 않고 확인 여부만 저장한다.
// - Apple 로그인 identity token을 Apple 공개키로 검증하고, 계정 식별값(sub)은 해시로만 저장한다.
// - 글은 글자만. 링크·전화번호·욕설은 서버에서 막는다. 서로 다른 3명이 신고하면 자동으로 숨긴다.
import { createClient } from "npm:@supabase/supabase-js@2";
import { createRemoteJWKSet, jwtVerify } from "npm:jose@5";

const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
const APPLE_KEYS = createRemoteJWKSet(new URL("https://appleid.apple.com/auth/keys"));
const AUDIENCES = (Deno.env.get("SCHOOLDAY_BUNDLE_IDS") ?? "com.flight.flyon").split(",").map((s) => s.trim()).filter(Boolean);
// 배포 직후 자동 점검에서만 쓰는 임시 키. 비어 있으면(평소) 테스트 가입은 꺼져 있다.
const TEST_KEY = Deno.env.get("SCHOOLDAY_TEST_KEY") ?? "";

const CHANNELS = ["free", "school", "study", "question", "meal", "club", "lost"];
const REASONS = ["abuse", "bullying", "privacy", "sexual", "spam", "other"];
const LEVELS = ["초등", "중등", "고등"];
const NICK = /^[가-힣A-Za-z0-9_]{2,10}$/u;
const SESSION = /^[0-9a-f]{64}$/;
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const SCHOOL_ID = /^[A-Z0-9]{2,10}-[A-Z0-9]{3,12}$/;
const RESERVED = ["admin", "관리자", "운영자", "스쿨데이", "schoolday", "선생님", "교사"];
const REPORTS_TO_HIDE = 3;

// 욕설·비하·성적 표현. 띄어쓰기와 기호를 지운 뒤 비교한다.
const BANNED = [
  "시발", "씨발", "씨바", "ㅅㅂ", "ㅆㅂ", "병신", "ㅂㅅ", "지랄", "ㅈㄹ", "좆", "존나", "개새", "새끼", "ㅅㄲ",
  "닥쳐", "꺼져", "미친놈", "미친년", "걸레", "창녀", "섹스", "야동", "자지", "보지", "느금", "니애미", "패드립",
];
const LINK = /(https?:\/\/|www\.|[a-z0-9-]+\.(com|net|org|kr|io|me|gg|ly|co)(\/|\b))/i;
const PHONE = /01[016789][\s.\-]?\d{3,4}[\s.\-]?\d{4}/;

const json = (body: unknown, status = 200) => Response.json(body, { status });
const bad = (msg: string, status = 400) => json({ error: msg }, status);

async function sha256(text: string) {
  const buf = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return [...new Uint8Array(buf)].map((b) => b.toString(16).padStart(2, "0")).join("");
}
function randomHex(bytes = 32) {
  const a = new Uint8Array(bytes); crypto.getRandomValues(a);
  return [...a].map((b) => b.toString(16).padStart(2, "0")).join("");
}

async function appleSub(token: string): Promise<string | null> {
  try {
    const { payload } = await jwtVerify(token, APPLE_KEYS, { issuer: "https://appleid.apple.com", audience: AUDIENCES });
    return typeof payload.sub === "string" ? payload.sub : null;
  } catch { return null; }
}

type Member = { member_id: string; nickname: string; school_id: string; school_name: string; school_level: string; status: string; school_changed_at: string | null };

async function memberFromSession(req: Request): Promise<Member | null> {
  const s = req.headers.get("x-schoolday-session") ?? "";
  if (!SESSION.test(s)) return null;
  const { data } = await db.from("schoolday_members")
    .select("member_id,nickname,school_id,school_name,school_level,status,school_changed_at")
    .eq("session_hash", await sha256(s)).maybeSingle();
  return (data as Member | null) ?? null;
}

function validNickname(n: unknown): n is string {
  if (typeof n !== "string" || !NICK.test(n)) return false;
  const lower = n.toLowerCase();
  return !RESERVED.some((w) => lower.includes(w)) && textProblem(n) === null;
}

/** 올릴 수 없는 내용이면 이유를, 괜찮으면 null을 돌려준다. */
function textProblem(text: string): string | null {
  if (LINK.test(text)) return "링크는 올릴 수 없어요.";
  if (PHONE.test(text)) return "전화번호 같은 개인정보는 올릴 수 없어요.";
  const squeezed = text.toLowerCase().replace(/[\s.,!?~\-_*^@#$%&()\[\]{}'"`:;\/\\|+=<>0-9]/g, "");
  if (BANNED.some((w) => squeezed.includes(w))) return "다른 친구가 불쾌할 수 있는 표현이 들어 있어요.";
  return null;
}

function clean(value: unknown, min: number, max: number): string | null {
  if (typeof value !== "string") return null;
  const text = value.replace(/\r\n/g, "\n").replace(/\n{3,}/g, "\n\n").trim();
  const length = [...text].length;
  return length >= min && length <= max ? text : null;
}

async function recentCount(table: string, memberId: string, minutes: number) {
  const since = new Date(Date.now() - minutes * 60_000).toISOString();
  const { count } = await db.from(table).select("id", { count: "exact", head: true })
    .eq("member_id", memberId).gte("created_at", since);
  return count ?? 0;
}

async function blockedIds(memberId: string): Promise<string[]> {
  const { data } = await db.from("schoolday_blocks").select("blocked_id").eq("member_id", memberId);
  return (data ?? []).map((r: { blocked_id: string }) => r.blocked_id);
}

type Author = { nickname: string; level: string };
const UNKNOWN: Author = { nickname: "알 수 없음", level: "" };

/** 글쓴이 표시 정보: 닉네임과 학교급만. (학교 이름은 내보내지 않는다) */
async function authors(ids: string[]): Promise<Map<string, Author>> {
  const unique = [...new Set(ids)];
  if (unique.length === 0) return new Map();
  const { data } = await db.from("schoolday_members").select("member_id,nickname,school_level").in("member_id", unique);
  return new Map((data ?? []).map((r: { member_id: string; nickname: string; school_level: string }) =>
    [r.member_id, { nickname: r.nickname, level: r.school_level }]));
}

type PostRow = { id: string; channel: string; title: string; body: string; member_id: string; created_at: string; like_count: number; comment_count: number };

async function presentPosts(rows: PostRow[], me: Member) {
  const names = await authors(rows.map((r) => r.member_id));
  let liked = new Set<string>();
  if (rows.length > 0) {
    const { data } = await db.from("schoolday_likes").select("post_id").eq("member_id", me.member_id).in("post_id", rows.map((r) => r.id));
    liked = new Set((data ?? []).map((r: { post_id: string }) => r.post_id));
  }
  return rows.map((r) => ({
    id: r.id, channel: r.channel, title: r.title, body: r.body,
    nickname: (names.get(r.member_id) ?? UNKNOWN).nickname, level: (names.get(r.member_id) ?? UNKNOWN).level,
    created_at: r.created_at, like_count: r.like_count, comment_count: r.comment_count,
    liked: liked.has(r.id), mine: r.member_id === me.member_id,
  }));
}

const POST_COLUMNS = "id,channel,title,body,member_id,created_at,like_count,comment_count";

async function recountComments(postId: string) {
  const { count } = await db.from("schoolday_comments").select("id", { count: "exact", head: true }).eq("post_id", postId).eq("hidden", false);
  await db.from("schoolday_posts").update({ comment_count: count ?? 0 }).eq("id", postId);
}

Deno.serve(async (req) => {
  const url = new URL(req.url);
  const path = url.pathname.replace(/^.*\/schoolday-community/, "") || "/";
  const method = req.method;

  // ── 가입 ────────────────────────────────────────────────────────────────
  if (method === "POST" && path === "/join") {
    const body = await req.json().catch(() => ({}));
    if (body.age_confirmed !== true) return bad("커뮤니티는 만 14세 이상만 이용할 수 있어요.", 403);
    if (body.agreed !== true) return bad("이용약관과 커뮤니티 규칙에 동의해야 해요.");
    if (!validNickname(body.nickname)) return bad("닉네임은 한글·영문·숫자 2~10자로 정해 주세요.");
    const schoolName = clean(body.school_name, 2, 40);
    if (typeof body.school_id !== "string" || !SCHOOL_ID.test(body.school_id) || !schoolName || !LEVELS.includes(body.school_level)) {
      return bad("학교 정보가 올바르지 않아요.");
    }

    let sub: string | null = null;
    const testKey = req.headers.get("x-schoolday-test") ?? "";
    if (TEST_KEY.length >= 32 && testKey === TEST_KEY && typeof body.test_sub === "string") {
      sub = `test:${body.test_sub}`;
    } else if (typeof body.identity_token === "string") {
      sub = await appleSub(body.identity_token);
    }
    if (!sub) return bad("Apple 로그인 확인에 실패했어요.", 401);

    const memberId = await sha256(`schoolday:${sub}`);
    const { data: existing } = await db.from("schoolday_members").select("member_id,status").eq("member_id", memberId).maybeSingle();
    if (existing?.status === "suspended") return bad("이용이 정지된 계정이에요.", 403);
    const { data: taken } = await db.from("schoolday_members").select("member_id").eq("nickname", body.nickname).maybeSingle();
    if (taken && taken.member_id !== memberId) return bad("이미 쓰고 있는 닉네임이에요.", 409);

    const session = randomHex();
    const now = new Date().toISOString();
    const row: Record<string, unknown> = {
      member_id: memberId, nickname: body.nickname, session_hash: await sha256(session),
      age_confirmed: true, agreed_at: now, updated_at: now,
    };
    // 이미 가입한 계정이 다시 로그인할 때는 학교를 바꾸지 않는다. (학교 변경은 /school)
    if (!existing) { row.school_id = body.school_id; row.school_name = schoolName; row.school_level = body.school_level; }
    const { error } = existing
      ? await db.from("schoolday_members").update(row).eq("member_id", memberId)
      : await db.from("schoolday_members").insert(row);
    if (error) return bad("잠시 후 다시 시도해 주세요.", 500);
    const { data: saved } = await db.from("schoolday_members").select("nickname,school_id,school_name").eq("member_id", memberId).maybeSingle();
    return json({ session, nickname: saved?.nickname, school_id: saved?.school_id, school_name: saved?.school_name });
  }

  // 이 아래는 모두 로그인(세션) 필요
  const me = await memberFromSession(req);
  if (!me) return bad("로그인이 필요해요.", 401);
  if (me.status !== "active") return bad("이용이 정지된 계정이에요.", 403);

  if (method === "GET" && path === "/me") {
    return json({ nickname: me.nickname, school_id: me.school_id, school_name: me.school_name });
  }

  if (method === "POST" && path === "/school") {
    const body = await req.json().catch(() => ({}));
    const schoolName = clean(body.school_name, 2, 40);
    if (typeof body.school_id !== "string" || !SCHOOL_ID.test(body.school_id) || !schoolName || !LEVELS.includes(body.school_level)) {
      return bad("학교 정보가 올바르지 않아요.");
    }
    if (body.school_id === me.school_id) return json({ school_id: me.school_id, school_name: me.school_name });
    if (me.school_changed_at && Date.now() - Date.parse(me.school_changed_at) < 30 * 86_400_000) {
      return bad("커뮤니티 학교는 30일에 한 번만 바꿀 수 있어요.", 429);
    }
    const now = new Date().toISOString();
    const { error } = await db.from("schoolday_members")
      .update({ school_id: body.school_id, school_name: schoolName, school_level: body.school_level, school_changed_at: now, updated_at: now })
      .eq("member_id", me.member_id);
    if (error) return bad("잠시 후 다시 시도해 주세요.", 500);
    return json({ school_id: body.school_id, school_name: schoolName });
  }

  if (method === "DELETE" && path === "/me") {
    // 내가 댓글을 단 다른 사람 글의 댓글 수를 맞추기 위해 먼저 대상 글을 모아 둔다.
    const { data: mine } = await db.from("schoolday_comments").select("post_id").eq("member_id", me.member_id).limit(500);
    const postIds = [...new Set<string>((mine ?? []).map((r: { post_id: string }) => r.post_id))];
    const { error } = await db.from("schoolday_members").delete().eq("member_id", me.member_id); // 나머지는 FK cascade
    if (error) return bad("잠시 후 다시 시도해 주세요.", 500);
    for (const id of postIds) await recountComments(id);
    return json({ ok: true });
  }

  // ── 글 목록 ─────────────────────────────────────────────────────────────
  if (method === "GET" && path === "/posts") {
    const channel = url.searchParams.get("channel") ?? "";
    const sort = url.searchParams.get("sort") === "popular" ? "popular" : "latest";
    const before = url.searchParams.get("before") ?? "";
    let q = db.from("schoolday_posts").select(POST_COLUMNS).eq("hidden", false);
    if (url.searchParams.get("scope") === "school") q = q.eq("school_id", me.school_id);
    // 배포 점검용 계정(school_id가 TEST-로 시작)이 쓴 글은 실제 사용자에게 보이지 않게 한다.
    else if (!me.school_id.startsWith("TEST-")) q = q.not("school_id", "like", "TEST-%");
    if (CHANNELS.includes(channel)) q = q.eq("channel", channel);
    const blocked = await blockedIds(me.member_id);
    if (blocked.length > 0) q = q.not("member_id", "in", `(${blocked.join(",")})`);
    // 검색: 제목·내용에 들어 있는 글 (PostgREST 필터 문법에 쓰이는 기호는 지운다)
    const keyword = (url.searchParams.get("q") ?? "").replace(/[%,().*\\]/g, " ").trim().slice(0, 30);
    if (keyword.length >= 2) q = q.or(`title.ilike.%${keyword}%,body.ilike.%${keyword}%`);
    if (sort === "popular") {
      const days = { day: 1, week: 7, month: 30 }[url.searchParams.get("period") ?? "week"] ?? 7;
      q = q.gte("created_at", new Date(Date.now() - days * 86_400_000).toISOString())
        .order("like_count", { ascending: false }).order("created_at", { ascending: false }).limit(30);
    } else {
      if (before && !Number.isNaN(Date.parse(before))) q = q.lt("created_at", before);
      q = q.order("created_at", { ascending: false }).limit(20);
    }
    const { data, error } = await q;
    if (error) return bad("잠시 후 다시 시도해 주세요.", 500);
    return json({ posts: await presentPosts((data ?? []) as PostRow[], me) });
  }

  // ── 내 활동 ─────────────────────────────────────────────────────────────
  if (method === "GET" && path === "/me/posts") {
    const { data } = await db.from("schoolday_posts").select(POST_COLUMNS)
      .eq("member_id", me.member_id).order("created_at", { ascending: false }).limit(50);
    return json({ posts: await presentPosts((data ?? []) as PostRow[], me) });
  }

  if (method === "GET" && path === "/me/likes") {
    const { data: likes } = await db.from("schoolday_likes").select("post_id")
      .eq("member_id", me.member_id).order("created_at", { ascending: false }).limit(50);
    const ids = (likes ?? []).map((r: { post_id: string }) => r.post_id);
    if (ids.length === 0) return json({ posts: [] });
    const { data } = await db.from("schoolday_posts").select(POST_COLUMNS).in("id", ids).eq("hidden", false);
    const order = new Map<string, number>(ids.map((id: string, i: number) => [id, i] as [string, number]));
    const rows = ((data ?? []) as PostRow[]).sort((a, b) => (order.get(a.id) ?? 0) - (order.get(b.id) ?? 0));
    return json({ posts: await presentPosts(rows, me) });
  }

  if (method === "GET" && path === "/me/comments") {
    const { data: rows } = await db.from("schoolday_comments").select("id,body,created_at,post_id")
      .eq("member_id", me.member_id).eq("hidden", false).order("created_at", { ascending: false }).limit(50);
    const postIds = [...new Set<string>((rows ?? []).map((r: { post_id: string }) => r.post_id))];
    const { data: posts } = postIds.length
      ? await db.from("schoolday_posts").select(POST_COLUMNS + ",hidden").in("id", postIds)
      : { data: [] };
    const visible = ((posts ?? []) as (PostRow & { hidden: boolean })[]).filter((p) => !p.hidden || p.member_id === me.member_id);
    const presented = new Map((await presentPosts(visible, me)).map((p) => [p.id, p]));
    return json({
      comments: (rows ?? [])
        .filter((r: { post_id: string }) => presented.has(r.post_id))
        .map((r: { id: string; body: string; created_at: string; post_id: string }) => ({
          id: r.id, body: r.body, created_at: r.created_at, post: presented.get(r.post_id),
        })),
    });
  }

  // ── 글쓰기 ──────────────────────────────────────────────────────────────
  if (method === "POST" && path === "/posts") {
    const body = await req.json().catch(() => ({}));
    if (!CHANNELS.includes(body.channel)) return bad("게시판을 골라 주세요.");
    const title = clean(body.title, 2, 40);
    const text = clean(body.body, 1, 1000);
    if (!title) return bad("제목은 2~40자로 써 주세요.");
    if (!text) return bad("내용은 1~1000자로 써 주세요.");
    const problem = textProblem(title) ?? textProblem(text);
    if (problem) return bad(problem, 422);
    if (await recentCount("schoolday_posts", me.member_id, 60) >= 5) return bad("글은 한 시간에 5개까지 쓸 수 있어요.", 429);
    const { data, error } = await db.from("schoolday_posts")
      .insert({ school_id: me.school_id, member_id: me.member_id, channel: body.channel, title, body: text })
      .select(POST_COLUMNS).single();
    if (error || !data) return bad("잠시 후 다시 시도해 주세요.", 500);
    return json({ post: (await presentPosts([data as PostRow], me))[0] });
  }

  // ── 글 하나 (+ 댓글, 추천, 삭제) ────────────────────────────────────────
  const postMatch = path.match(/^\/posts\/([0-9a-f-]{36})(\/like|\/comments)?$/);
  if (postMatch && UUID.test(postMatch[1])) {
    const postId = postMatch[1];
    const action = postMatch[2] ?? "";
    const { data: post } = await db.from("schoolday_posts").select(POST_COLUMNS + ",hidden").eq("id", postId).maybeSingle();
    // 숨겨진 글은 글쓴이 말고는 없는 것으로 취급한다.
    if (!post || (post.hidden && post.member_id !== me.member_id)) return bad("글을 찾을 수 없어요.", 404);

    if (method === "GET" && action === "") {
      const blocked = await blockedIds(me.member_id);
      const { data: rows } = await db.from("schoolday_comments").select("id,body,member_id,created_at,parent_id")
        .eq("post_id", postId).eq("hidden", false).order("created_at", { ascending: true }).limit(300);
      const visible = (rows ?? []).filter((r: { member_id: string }) => !blocked.includes(r.member_id));
      const names = await authors(visible.map((r: { member_id: string }) => r.member_id));
      return json({
        post: (await presentPosts([post as PostRow], me))[0],
        comments: visible.map((r: { id: string; body: string; member_id: string; created_at: string; parent_id: string | null }) => ({
          id: r.id, body: r.body, parent_id: r.parent_id, nickname: (names.get(r.member_id) ?? UNKNOWN).nickname,
          level: (names.get(r.member_id) ?? UNKNOWN).level, created_at: r.created_at,
          mine: r.member_id === me.member_id, is_author: r.member_id === post.member_id,
        })),
      });
    }

    if (method === "DELETE" && action === "") {
      if (post.member_id !== me.member_id) return bad("내 글만 지울 수 있어요.", 403);
      await db.from("schoolday_posts").delete().eq("id", postId);
      return json({ ok: true });
    }

    if (method === "POST" && action === "/like") {
      const { data: had } = await db.from("schoolday_likes").select("post_id").eq("post_id", postId).eq("member_id", me.member_id).maybeSingle();
      if (had) await db.from("schoolday_likes").delete().eq("post_id", postId).eq("member_id", me.member_id);
      else await db.from("schoolday_likes").insert({ post_id: postId, member_id: me.member_id });
      const { count } = await db.from("schoolday_likes").select("post_id", { count: "exact", head: true }).eq("post_id", postId);
      await db.from("schoolday_posts").update({ like_count: count ?? 0 }).eq("id", postId);
      return json({ liked: !had, like_count: count ?? 0 });
    }

    if (method === "POST" && action === "/comments") {
      const body = await req.json().catch(() => ({}));
      const text = clean(body.body, 1, 300);
      if (!text) return bad("댓글은 1~300자로 써 주세요.");
      const problem = textProblem(text);
      if (problem) return bad(problem, 422);
      if (await recentCount("schoolday_comments", me.member_id, 60) >= 30) return bad("댓글은 한 시간에 30개까지 쓸 수 있어요.", 429);
      // 답글: 같은 글의, 숨겨지지 않은 일반 댓글에만 달 수 있다. (답글에 답글은 없음)
      let parentId: string | null = null;
      if (body.parent_id != null) {
        if (typeof body.parent_id !== "string" || !UUID.test(body.parent_id)) return bad("답글을 달 댓글을 찾을 수 없어요.");
        const { data: parent } = await db.from("schoolday_comments").select("id,post_id,parent_id,hidden").eq("id", body.parent_id).maybeSingle();
        if (!parent || parent.post_id !== postId || parent.hidden) return bad("답글을 달 댓글을 찾을 수 없어요.", 404);
        if (parent.parent_id) return bad("답글에는 답글을 달 수 없어요.");
        parentId = parent.id;
      }
      const { data, error } = await db.from("schoolday_comments")
        .insert({ post_id: postId, member_id: me.member_id, body: text, parent_id: parentId }).select("id,body,created_at,parent_id").single();
      if (error || !data) return bad("잠시 후 다시 시도해 주세요.", 500);
      await recountComments(postId);
      return json({ comment: { ...data, nickname: me.nickname, level: me.school_level, mine: true, is_author: post.member_id === me.member_id } });
    }
  }

  const commentMatch = path.match(/^\/comments\/([0-9a-f-]{36})$/);
  if (method === "DELETE" && commentMatch && UUID.test(commentMatch[1])) {
    const { data: comment } = await db.from("schoolday_comments").select("id,post_id,member_id").eq("id", commentMatch[1]).maybeSingle();
    if (!comment) return bad("댓글을 찾을 수 없어요.", 404);
    if (comment.member_id !== me.member_id) return bad("내 댓글만 지울 수 있어요.", 403);
    await db.from("schoolday_comments").delete().eq("id", comment.id);
    await recountComments(comment.post_id);
    return json({ ok: true });
  }

  // ── 신고 · 차단 ─────────────────────────────────────────────────────────
  if (method === "POST" && (path === "/reports" || path === "/blocks")) {
    const body = await req.json().catch(() => ({}));
    if (!["post", "comment"].includes(body.target_type) || typeof body.target_id !== "string" || !UUID.test(body.target_id)) {
      return bad("대상을 찾을 수 없어요.");
    }
    const table = body.target_type === "post" ? "schoolday_posts" : "schoolday_comments";
    const { data: target } = await db.from(table).select("id,member_id").eq("id", body.target_id).maybeSingle();
    if (!target) return bad("대상을 찾을 수 없어요.", 404);
    if (target.member_id === me.member_id) return bad("내가 쓴 글에는 할 수 없어요.");

    if (path === "/blocks") {
      await db.from("schoolday_blocks").upsert({ member_id: me.member_id, blocked_id: target.member_id });
      return json({ ok: true });
    }

    if (!REASONS.includes(body.reason)) return bad("신고 이유를 골라 주세요.");
    const detail = body.detail == null ? null : clean(body.detail, 0, 200);
    const { error } = await db.from("schoolday_reports")
      .insert({ target_type: body.target_type, target_id: body.target_id, reporter_id: me.member_id, reason: body.reason, detail });
    if (error && error.code !== "23505") return bad("잠시 후 다시 시도해 주세요.", 500);
    const { count } = await db.from("schoolday_reports").select("id", { count: "exact", head: true })
      .eq("target_type", body.target_type).eq("target_id", body.target_id);
    if ((count ?? 0) >= REPORTS_TO_HIDE) {
      await db.from(table).update({ hidden: true }).eq("id", body.target_id);
      if (body.target_type === "comment") {
        const { data: c } = await db.from("schoolday_comments").select("post_id").eq("id", body.target_id).maybeSingle();
        if (c) await recountComments(c.post_id);
      }
    }
    return json({ ok: true });
  }

  if (method === "GET" && path === "/blocks") {
    const ids = await blockedIds(me.member_id);
    const names = await authors(ids);
    return json({ blocks: ids.map((id) => ({ nickname: (names.get(id) ?? UNKNOWN).nickname })) });
  }

  if (method === "DELETE" && path === "/blocks") {
    const nickname = url.searchParams.get("nickname") ?? "";
    const { data: target } = await db.from("schoolday_members").select("member_id").eq("nickname", nickname).maybeSingle();
    if (target) await db.from("schoolday_blocks").delete().eq("member_id", me.member_id).eq("blocked_id", target.member_id);
    return json({ ok: true });
  }

  return bad("not found", 404);
});
