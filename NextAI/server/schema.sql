-- Next AI 사용량. 서버가 저장하는 유일한 데이터다.
-- device 는 앱이 만든 임의 식별자의 SHA-256 해시이며, '*' 행은 서비스 전체 합계다.
CREATE TABLE IF NOT EXISTS usage (
  day    TEXT    NOT NULL,   -- 한국 시각 기준 날짜 (YYYY-MM-DD)
  device TEXT    NOT NULL,
  count  INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (day, device)
);
