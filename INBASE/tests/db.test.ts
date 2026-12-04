import { PGlite } from '@electric-sql/pglite';
import { readFileSync } from 'node:fs';
import { beforeEach, describe, expect, it } from 'vitest';
import { addFacility, addUser, as, createDb, MIGRATION, recompute, seedReport } from './helpers';

let db: PGlite;
beforeEach(async () => { db = await createDb(); });

const submit = (facility: string, wait: number, crowd = 2, extra = '') =>
  db.query<any>(`select * from public.inbase_submit_wait_report('${facility}', ${wait}, ${crowd}${extra})`);

describe('마이그레이션', () => {
  it('두 번 적용해도 오류가 없다', async () => {
    await db.exec(readFileSync(MIGRATION, 'utf8'));
    const { rows } = await db.query<any>('select count(*)::int as n from public.inbase_stadiums');
    expect(rows[0].n).toBe(9);
    const teams = await db.query<any>('select count(*)::int as n from public.inbase_teams');
    expect(teams.rows[0].n).toBe(10);
  });

  it('inbase 표는 모두 RLS 가 켜져 있다', async () => {
    const { rows } = await db.query<any>(
      `select relname from pg_class where relnamespace = 'public'::regnamespace and relkind = 'r'
        and relname like 'inbase\\_%' and not relrowsecurity`);
    expect(rows).toEqual([]);
  });
});

describe('대기시간 집계', () => {
  it('제보가 없으면 예상 대기시간을 만들지 않는다', async () => {
    const f = await addFacility(db);
    const s = await recompute(db, f);
    expect(s.estimated_wait).toBeNull();
    expect(s.report_count).toBe(0);
    expect(s.confidence).toBe(0);
  });

  it('제보 1건은 신뢰도가 낮다', async () => {
    const f = await addFacility(db);
    const u = await addUser(db, '유저1');
    await seedReport(db, f, u, 10, 0);
    const s = await recompute(db, f);
    expect(s.estimated_wait).toBe(10);
    expect(s.report_count).toBe(1);
    expect(s.confidence).toBeLessThanOrEqual(35);
  });

  it('최신 제보에 가중치를 더 준다(가중 중앙값)', async () => {
    const f = await addFacility(db);
    const [a, b, c] = [await addUser(db, '유저a'), await addUser(db, '유저b'), await addUser(db, '유저c')];
    await seedReport(db, f, a, 30, 12);  // 0.25
    await seedReport(db, f, b, 30, 11);  // 0.25
    await seedReport(db, f, c, 5, 1);    // 1.0
    const s = await recompute(db, f);
    expect(s.estimated_wait).toBe(5);
    expect(s.report_count).toBe(3);
  });

  it('15분이 지난 제보는 집계에서 뺀다', async () => {
    const f = await addFacility(db);
    const u = await addUser(db, '유저1');
    await seedReport(db, f, u, 20, 16);
    const s = await recompute(db, f);
    expect(s.estimated_wait).toBeNull();
    expect(s.report_count).toBe(0);
  });

  it('한 사람이 여러 번 제보해도 최근 1건만 반영한다', async () => {
    const f = await addFacility(db);
    const [a, b, c] = [await addUser(db, '도배'), await addUser(db, '유저b'), await addUser(db, '유저c')];
    for (const m of [1, 4, 7, 10, 13]) await seedReport(db, f, a, 60, m);
    await seedReport(db, f, b, 5, 1);
    await seedReport(db, f, c, 5, 2);
    const s = await recompute(db, f);
    expect(s.report_count).toBe(3);
    expect(s.estimated_wait).toBe(5);
  });

  it('동떨어진 제보는 이상치로 뺀다', async () => {
    const f = await addFacility(db);
    const users = await Promise.all(['가가', '나나', '다다', '라라', '마마'].map((n) => addUser(db, n)));
    for (const u of users.slice(0, 4)) await seedReport(db, f, u, 5, 1);
    await seedReport(db, f, users[4], 60, 0);
    const s = await recompute(db, f);
    expect(s.report_count).toBe(4);
    expect(s.estimated_wait).toBe(5);
  });

  it('여러 명이 일치하면 신뢰도가 높고, 엇갈리면 낮다', async () => {
    const f1 = await addFacility(db); const f2 = await addFacility(db);
    const users = await Promise.all(['가가', '나나', '다다', '라라', '마마'].map((n) => addUser(db, n)));
    for (const u of users) await seedReport(db, f1, u, 10, 1);
    const waits = [0, 10, 20, 30, 15];
    for (const [i, u] of users.entries()) await seedReport(db, f2, u, waits[i], 1);
    const agree = await recompute(db, f1); const split = await recompute(db, f2);
    expect(agree.confidence).toBeGreaterThanOrEqual(90);
    expect(split.confidence).toBeLessThan(agree.confidence);
  });

  it('신뢰도가 0인 회원의 제보는 반영하지 않는다', async () => {
    const f = await addFacility(db);
    const bad = await addUser(db, '허위', `update public.inbase_profiles set trust_score = 0 where id = '$ID';`);
    await seedReport(db, f, bad, 60, 0);
    expect((await recompute(db, f)).report_count).toBe(0);
  });
});

describe('제보 등록', () => {
  it('비로그인은 조회만 할 수 있다', async () => {
    const f = await addFacility(db);
    await as(db, null, async () => {
      await expect(submit(f, 10)).rejects.toThrow();
      const { rows } = await db.query('select * from public.inbase_wait_snapshots');
      expect(rows).toEqual([]);
      await expect(db.query(`insert into public.inbase_wait_snapshots (facility_id, stadium_id, estimated_wait) values ('${f}', 'jamsil', 1)`)).rejects.toThrow();
    });
  });

  it('제보하면 집계가 갱신되고 포인트 5P 를 받는다', async () => {
    const f = await addFacility(db);
    const u = await addUser(db, '유저1');
    const snap = await as(db, u, () => submit(f, 15, 3, ', 3'));
    expect(snap.rows[0].estimated_wait).toBe(15);
    expect(snap.rows[0].crowd_level).toBe(3);
    const p = await db.query<any>(`select points, valid_reports from public.inbase_profiles where id = '${u}'`);
    expect(p.rows[0]).toEqual({ points: 5, valid_reports: 1 });
  });

  it('같은 시설은 3분 안에 다시 제보할 수 없다', async () => {
    const f = await addFacility(db);
    const u = await addUser(db, '유저1');
    await as(db, u, () => submit(f, 10));
    await as(db, u, () => expect(submit(f, 20)).rejects.toThrow(/DUPLICATE_REPORT/));
  });

  it('30분 안의 같은 시설 재제보는 포인트를 주지 않는다', async () => {
    const f = await addFacility(db);
    const u = await addUser(db, '유저1');
    await as(db, u, () => submit(f, 10));
    await db.exec(`update public.inbase_wait_reports set created_at = now() - interval '5 minutes'`);
    await as(db, u, () => submit(f, 20));
    const p = await db.query<any>(`select points from public.inbase_profiles where id = '${u}'`);
    expect(p.rows[0].points).toBe(5);
  });

  it('허용되지 않은 값·시설 유형·정지 계정을 거른다', async () => {
    const f = await addFacility(db);
    const gate = await addFacility(db, 'gate');
    const u = await addUser(db, '유저1');
    const banned = await addUser(db, '정지', `update public.inbase_profiles set status = 'suspended' where id = '$ID';`);
    await as(db, u, async () => {
      await expect(submit(f, 7)).rejects.toThrow();
      await expect(submit(f, 10, 9)).rejects.toThrow();
      await expect(submit(gate, 10)).rejects.toThrow(/FACILITY_TYPE/);
      await expect(submit(f, 10, 2, `, null, 'free'`)).rejects.toThrow(/INVALID_INPUT/);
    });
    await as(db, banned, () => expect(submit(f, 10)).rejects.toThrow(/NOT_ALLOWED/));
  });

  it('화장실은 칸·휴지·비누 상태를 함께 받는다', async () => {
    const f = await addFacility(db, 'restroom');
    const u = await addUser(db, '유저1');
    await as(db, u, () => submit(f, 3, 1, `, 2, 'few', 'ok', 'none'`));
    const r = await db.query<any>('select stalls_status, tissue_status, soap_status from public.inbase_wait_reports');
    expect(r.rows[0]).toEqual({ stalls_status: 'few', tissue_status: 'ok', soap_status: 'none' });
  });

  it('여러 명이 동시에 제보해도 모두 반영된다', async () => {
    const f = await addFacility(db);
    const users = await Promise.all(Array.from({ length: 12 }, (_, i) => addUser(db, `동시${i}`)));
    for (const [i, u] of users.entries()) await as(db, u, () => submit(f, i % 2 ? 10 : 15));
    const s = await db.query<any>('select * from public.inbase_wait_snapshots');
    expect(s.rows[0].report_count).toBe(12);
    expect([10, 15]).toContain(s.rows[0].estimated_wait);
    expect(s.rows[0].confidence).toBeGreaterThan(60);
    const h = await db.query<any>('select count(*)::int as n from public.inbase_wait_history');
    expect(h.rows[0].n).toBe(12);
  });

  it('신고로 지운 제보는 집계에서 빠진다', async () => {
    const f = await addFacility(db);
    const u = await addUser(db, '유저1');
    await as(db, u, () => submit(f, 60, 4));
    const r = await db.query<any>('select id from public.inbase_wait_reports');
    await db.query(`select public.inbase_set_hidden('wait_report', $1, true)`, [r.rows[0].id]);
    const s = await db.query<any>('select * from public.inbase_wait_snapshots');
    expect(s.rows[0].estimated_wait).toBeNull();
  });
});

describe('권한', () => {
  it('회원은 자기 등급·포인트·권한을 바꿀 수 없다', async () => {
    const u = await addUser(db, '유저1');
    await as(db, u, async () => {
      await expect(db.exec(`update public.inbase_profiles set role = 'admin'`)).rejects.toThrow();
      await expect(db.exec(`update public.inbase_profiles set points = 9999`)).rejects.toThrow();
      await db.exec(`update public.inbase_profiles set nickname = '새이름' where id = '${u}'`);
      await expect(db.query(`select public.inbase_award_points('${u}', 100, 'x', gen_random_uuid(), 1000)`)).rejects.toThrow();
      await expect(db.query(`select public.inbase_admin_stats()`)).rejects.toThrow(/NOT_ALLOWED/);
    });
    const p = await db.query<any>(`select nickname, role, points from public.inbase_profiles where id = '${u}'`);
    expect(p.rows[0]).toEqual({ nickname: '새이름', role: 'user', points: 0 });
  });

  it('시설·경기는 운영자만 등록한다', async () => {
    const u = await addUser(db, '유저1');
    const admin = await addUser(db, '운영자', `update public.inbase_profiles set role = 'admin' where id = '$ID';`);
    const sql = `insert into public.inbase_facilities (stadium_id, name, type) values ('jamsil', '1루 매점', 'food')`;
    await as(db, u, () => expect(db.exec(sql)).rejects.toThrow());
    await as(db, admin, () => db.exec(sql));
    const { rows } = await db.query<any>('select count(*)::int as n from public.inbase_facilities');
    expect(rows[0].n).toBe(1);
  });

  it('남의 글은 고치거나 지울 수 없고, 정지 회원은 글을 쓸 수 없다', async () => {
    const a = await addUser(db, '작성자'); const b = await addUser(db, '다른이');
    const banned = await addUser(db, '정지', `update public.inbase_profiles set status = 'suspended' where id = '$ID';`);
    const ins = (uid: string) => `insert into public.inbase_posts (user_id, team_id, type, title, content) values ('${uid}', 'lg', 'free', '제목입니다', '내용')`;
    await as(db, a, () => db.exec(ins(a)));
    await as(db, b, async () => {
      await expect(db.exec(ins(a))).rejects.toThrow();
      await db.exec(`update public.inbase_posts set title = '해킹됨'`);
      await db.exec(`delete from public.inbase_posts`);
    });
    await as(db, banned, () => expect(db.exec(ins(banned))).rejects.toThrow());
    const { rows } = await db.query<any>('select title from public.inbase_posts');
    expect(rows).toEqual([{ title: '제목입니다' }]);
  });
});

describe('커뮤니티', () => {
  async function post(uid: string) {
    return as(db, uid, async () => (await db.query<any>(
      `insert into public.inbase_posts (user_id, team_id, type, title, content) values ($1, 'lg', 'free', '제목입니다', '내용') returning id`, [uid])).rows[0].id as string);
  }

  it('댓글·좋아요 수가 맞게 바뀌고 글쓴이에게 알림이 간다', async () => {
    const a = await addUser(db, '작성자'); const b = await addUser(db, '다른이');
    const id = await post(a);
    await as(db, b, async () => {
      await db.query(`insert into public.inbase_comments (post_id, user_id, content) values ($1, $2, '댓글')`, [id, b]);
      await db.query(`insert into public.inbase_post_likes (post_id, user_id) values ($1, $2)`, [id, b]);
      await expect(db.query(`insert into public.inbase_post_likes (post_id, user_id) values ($1, $2)`, [id, b])).rejects.toThrow();
    });
    const p = await db.query<any>('select like_count, comment_count from public.inbase_posts');
    expect(p.rows[0]).toEqual({ like_count: 1, comment_count: 1 });
    const n = await as(db, a, () => db.query<any>('select type from public.inbase_notifications'));
    expect(n.rows).toEqual([{ type: 'comment' }]);
    const nb = await as(db, b, () => db.query<any>('select type from public.inbase_notifications'));
    expect(nb.rows).toEqual([]);
  });

  it('도배를 막는다', async () => {
    const a = await addUser(db, '작성자');
    for (let i = 0; i < 5; i++) await post(a);
    await expect(post(a)).rejects.toThrow(/RATE_LIMIT/);
  });

  it('3명이 신고하면 글이 가려지고, 운영자가 복구할 수 있다', async () => {
    const a = await addUser(db, '작성자');
    const id = await post(a);
    const reporters = await Promise.all(['신고1', '신고2', '신고3'].map((n) => addUser(db, n)));
    for (const r of reporters) {
      await as(db, r, () => db.query(`insert into public.inbase_reports (reporter_id, target_type, target_id, reason) values ($1, 'post', $2, 'spam')`, [r, id]));
    }
    const seen = await as(db, reporters[0], () => db.query('select id from public.inbase_posts'));
    expect(seen.rows).toEqual([]);
    const admin = await addUser(db, '운영자', `update public.inbase_profiles set role = 'admin' where id = '$ID';`);
    const rep = await db.query<any>('select id from public.inbase_reports limit 1');
    await as(db, admin, () => db.query('select public.inbase_admin_resolve_report($1, false)', [rep.rows[0].id]));
    const again = await as(db, reporters[0], () => db.query('select id from public.inbase_posts'));
    expect(again.rows.length).toBe(1);
    const open = await db.query<any>(`select count(*)::int as n from public.inbase_reports where status = 'open'`);
    expect(open.rows[0].n).toBe(0);
  });
});

describe('경기 채팅·동행', () => {
  async function game(status = 'live') {
    return (await db.query<any>(
      `insert into public.inbase_games (home_team_id, away_team_id, stadium_id, scheduled_at, status)
       values ('lg', 'doosan', 'jamsil', now(), $1) returning id`, [status])).rows[0].id as string;
  }
  const roomOf = async (col: string, id: string) =>
    (await db.query<any>(`select id from public.inbase_chat_rooms where ${col} = $1`, [id])).rows[0].id as string;
  const say = (room: string, uid: string) =>
    db.query(`insert into public.inbase_chat_messages (room_id, user_id, content) values ($1, $2, '안녕하세요')`, [room, uid]);

  it('경기를 등록하면 채팅방이 생기고, 경기가 끝나면 읽기 전용이 된다', async () => {
    const g = await game(); const room = await roomOf('game_id', g);
    const u = await addUser(db, '유저1');
    await as(db, u, () => say(room, u));
    await as(db, null, async () => {
      expect((await db.query('select id from public.inbase_chat_messages')).rows.length).toBe(1);
    });
    await db.exec(`update public.inbase_games set status = 'final', home_score = 3, away_score = 2`);
    await as(db, u, () => expect(say(room, u)).rejects.toThrow());
  });

  it('채팅 도배를 막는다', async () => {
    const room = await roomOf('game_id', await game());
    const u = await addUser(db, '유저1');
    await as(db, u, async () => {
      for (let i = 0; i < 5; i++) await say(room, u);
      await expect(say(room, u)).rejects.toThrow(/RATE_LIMIT/);
    });
  });

  it('동행: 신청 → 수락 → 정원 마감, 동행 채팅은 참여자만 본다', async () => {
    const g = await game('scheduled');
    const host = await addUser(db, '모집자'); const m1 = await addUser(db, '신청1'); const m2 = await addUser(db, '신청2');
    const meetup = await as(db, host, async () => (await db.query<any>(
      `insert into public.inbase_meetups (user_id, game_id, title, description, max_members) values ($1, $2, '같이 봐요', '1루 응원석', 2) returning id`, [host, g])).rows[0].id as string);
    const apply = (uid: string) => as(db, uid, async () => (await db.query<any>(
      `insert into public.inbase_meetup_members (meetup_id, user_id) values ($1, $2) returning id`, [meetup, uid])).rows[0].id as string);
    await as(db, host, () => expect(db.query(`insert into public.inbase_meetup_members (meetup_id, user_id) values ($1, $2)`, [meetup, host])).rejects.toThrow());
    const a1 = await apply(m1); const a2 = await apply(m2);
    await expect(apply(m1)).rejects.toThrow();
    await as(db, m1, () => expect(db.query('select public.inbase_decide_meetup_member($1, true)', [a1])).rejects.toThrow(/NOT_ALLOWED/));
    await as(db, host, () => db.query('select public.inbase_decide_meetup_member($1, true)', [a1]));
    await as(db, host, () => expect(db.query('select public.inbase_decide_meetup_member($1, true)', [a2])).rejects.toThrow(/MEETUP_FULL/));
    expect((await db.query<any>('select status from public.inbase_meetups')).rows[0].status).toBe('full');

    const room = await roomOf('meetup_id', meetup);
    await as(db, m1, () => say(room, m1));
    await as(db, m2, async () => {
      await expect(say(room, m2)).rejects.toThrow();
      expect((await db.query('select id from public.inbase_chat_messages')).rows).toEqual([]);
    });
    await as(db, host, async () => {
      expect((await db.query('select id from public.inbase_chat_messages')).rows.length).toBe(1);
    });
  });
});

describe('직관 기록·포인트·탈퇴', () => {
  it('직관 기록은 하루 한 번 3P, 비공개 기록은 남이 못 본다', async () => {
    const u = await addUser(db, '유저1'); const other = await addUser(db, '다른이');
    await as(db, u, async () => {
      await db.query(`insert into public.inbase_visit_records (user_id, stadium_id, visited_at) values ($1, 'jamsil', '2026-05-01')`, [u]);
      await db.query(`insert into public.inbase_visit_records (user_id, stadium_id, visited_at) values ($1, 'sajik', '2026-05-02')`, [u]);
    });
    expect((await db.query<any>(`select points from public.inbase_profiles where id = '${u}'`)).rows[0].points).toBe(3);
    const seen = await as(db, other, () => db.query('select id from public.inbase_visit_records'));
    expect(seen.rows).toEqual([]);
  });

  it('탈퇴하면 계정과 글이 모두 지워진다', async () => {
    const u = await addUser(db, '유저1');
    await as(db, u, async () => {
      await db.query(`insert into public.inbase_posts (user_id, team_id, type, title, content) values ($1, 'lg', 'free', '제목입니다', '내용')`, [u]);
    });
    await db.exec(`grant delete on auth.users to authenticated`); // 실제 환경에서는 함수 소유자(postgres) 권한으로 지운다
    await as(db, u, () => db.query('select public.inbase_delete_my_account()'));
    expect((await db.query('select 1 from auth.users')).rows).toEqual([]);
    expect((await db.query('select 1 from public.inbase_posts')).rows).toEqual([]);
  });
});
