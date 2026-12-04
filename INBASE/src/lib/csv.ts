import { z } from 'zod';

/** 관리자 경기 일괄 등록용 CSV. 한 줄: 날짜시간(KST),홈구단id,원정구단id,구장id */
export const CSV_HEADER = 'scheduled_at,home_team_id,away_team_id,stadium_id';
export const CSV_EXAMPLE = `${CSV_HEADER}\n2027-04-03 14:00,lg,doosan,jamsil`;

const rowSchema = (teams: string[], stadiums: string[]) => z.object({
  scheduled_at: z.string().regex(/^\d{4}-\d{2}-\d{2}[ T]\d{2}:\d{2}$/, '날짜는 2027-04-03 14:00 형식으로 적어 주세요'),
  home_team_id: z.string().refine((v) => teams.includes(v), '모르는 홈 구단 id'),
  away_team_id: z.string().refine((v) => teams.includes(v), '모르는 원정 구단 id'),
  stadium_id: z.string().refine((v) => stadiums.includes(v), '모르는 구장 id'),
}).refine((r) => r.home_team_id !== r.away_team_id, '홈과 원정이 같은 구단이에요');

export interface GameCsvRow { scheduled_at: string; home_team_id: string; away_team_id: string; stadium_id: string }
export interface CsvResult { rows: GameCsvRow[]; errors: string[] }

/** 한국 시각(KST, UTC+9) 문자열을 ISO 로 바꾼다. */
export function kstToIso(local: string): string {
  return new Date(`${local.replace(' ', 'T')}:00+09:00`).toISOString();
}

export function parseGamesCsv(text: string, teams: string[], stadiums: string[]): CsvResult {
  const lines = text.replace(/^﻿/, '').split(/\r?\n/).map((l) => l.trim()).filter(Boolean);
  const rows: GameCsvRow[] = [];
  const errors: string[] = [];
  const schema = rowSchema(teams, stadiums);
  const seen = new Set<string>();
  lines.forEach((line, i) => {
    if (i === 0 && line.toLowerCase().startsWith('scheduled_at')) return;
    const cells = line.split(',').map((c) => c.trim());
    if (cells.length !== 4) { errors.push(`${i + 1}번째 줄: 값이 4개여야 해요`); return; }
    const parsed = schema.safeParse({ scheduled_at: cells[0], home_team_id: cells[1], away_team_id: cells[2], stadium_id: cells[3] });
    if (!parsed.success) { errors.push(`${i + 1}번째 줄: ${parsed.error.issues[0].message}`); return; }
    const iso = kstToIso(parsed.data.scheduled_at);
    if (Number.isNaN(new Date(iso).getTime())) { errors.push(`${i + 1}번째 줄: 없는 날짜예요`); return; }
    const key = `${iso}|${parsed.data.home_team_id}|${parsed.data.away_team_id}`;
    if (seen.has(key)) { errors.push(`${i + 1}번째 줄: 같은 경기가 두 번 있어요`); return; }
    seen.add(key);
    rows.push({ ...parsed.data, scheduled_at: iso });
  });
  return { rows, errors };
}
