import { PGlite } from '@electric-sql/pglite';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';

export const MIGRATION = join(__dirname, '../../supabase/migrations/20261204000000_inbase_init.sql');

// Supabase 가 기본으로 제공하는 역할·auth 스키마·기본 권한을 흉내 낸다.
const SHIM = `
create role anon nologin; create role authenticated nologin; create role service_role nologin bypassrls;
create schema auth;
create table auth.users (id uuid primary key default gen_random_uuid(), email text);
create function auth.uid() returns uuid language sql stable as
  $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
grant usage on schema public, auth to anon, authenticated, service_role;
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
alter default privileges in schema public grant all on sequences to anon, authenticated, service_role;
alter default privileges in schema public grant execute on functions to anon, authenticated, service_role;
create publication supabase_realtime;
`;

export async function createDb() {
  const db = new PGlite();
  await db.exec(SHIM);
  await db.exec(readFileSync(MIGRATION, 'utf8'));
  return db;
}

export async function addUser(db: PGlite, nickname: string, extra = '') {
  const { rows } = await db.query<{ id: string }>('insert into auth.users default values returning id');
  const id = rows[0].id;
  await db.exec(`insert into public.inbase_profiles (id, nickname) values ('${id}', '${nickname}'); ${extra.replaceAll('$ID', id)}`);
  return id;
}

/** 해당 회원(null 이면 비로그인)의 권한으로 실행한다. */
export async function as<T>(db: PGlite, userId: string | null, fn: () => Promise<T>): Promise<T> {
  await db.exec(`select set_config('request.jwt.claim.sub', '${userId ?? ''}', false); set role ${userId ? 'authenticated' : 'anon'};`);
  try {
    return await fn();
  } finally {
    await db.exec(`reset role; select set_config('request.jwt.claim.sub', '', false);`);
  }
}

export async function addFacility(db: PGlite, type = 'food', stadium = 'jamsil') {
  const { rows } = await db.query<{ id: string }>(
    `insert into public.inbase_facilities (stadium_id, name, type) values ($1, '테스트 시설', $2) returning id`, [stadium, type]);
  return rows[0].id;
}

/** 특정 시각의 제보를 직접 넣는다(가중치 시험용). */
export async function seedReport(db: PGlite, facility: string, user: string, wait: number, minutesAgo: number, crowd = 2) {
  await db.query(
    `insert into public.inbase_wait_reports (facility_id, user_id, wait_minutes, crowd_level, created_at)
     values ($1, $2, $3, $4, now() - make_interval(secs => $5))`, [facility, user, wait, crowd, minutesAgo * 60]);
}

export async function recompute(db: PGlite, facility: string) {
  const { rows } = await db.query<any>('select * from public.inbase_recompute_wait($1)', [facility]);
  return rows[0];
}
