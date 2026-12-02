-- SAY! 계정 · 동기화 · 리그 (Cloudflare D1: say-db)
-- Apple 계정 식별값은 해시로만 저장한다. 이메일·이름은 받지 않는다.
CREATE TABLE IF NOT EXISTS users (
  id TEXT PRIMARY KEY,
  apple TEXT NOT NULL UNIQUE,      -- SHA-256(Apple 사용자 식별값)
  token TEXT NOT NULL,             -- SHA-256(로그인 토큰)
  nickname TEXT NOT NULL,
  avatar INTEGER NOT NULL DEFAULT 0,
  total_xp INTEGER NOT NULL DEFAULT 0,
  blob TEXT,                       -- 학습 기록 백업 (JSON)
  blob_at INTEGER NOT NULL DEFAULT 0,
  created INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS users_token ON users(token);
CREATE TABLE IF NOT EXISTS weekly (
  user_id TEXT NOT NULL,
  week TEXT NOT NULL,              -- 그 주 월요일 (한국 시간, YYYY-MM-DD)
  xp INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (user_id, week)
);
CREATE INDEX IF NOT EXISTS weekly_rank ON weekly(week, xp DESC);
CREATE TABLE IF NOT EXISTS reports (
  reporter TEXT NOT NULL,
  target TEXT NOT NULL,
  created INTEGER NOT NULL,
  PRIMARY KEY (reporter, target)
);
