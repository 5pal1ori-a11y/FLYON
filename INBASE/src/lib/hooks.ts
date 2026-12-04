import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useEffect, useMemo, useState } from 'react';

import * as api from './api';
import { useAuth } from './auth';
import { isConfigured, supabase } from './supabase';
import type { Game, Stadium, Team, WaitSnapshot } from './types';

const DAY = 86400_000;

export const useTeams = () => useQuery({ queryKey: ['teams'], queryFn: api.getTeams, staleTime: DAY, enabled: isConfigured });
export const useStadiums = () => useQuery({ queryKey: ['stadiums'], queryFn: api.getStadiums, staleTime: 5 * 60_000, enabled: isConfigured });

export function useLookup() {
  const teams = useTeams().data;
  const stadiums = useStadiums().data;
  return useMemo(() => {
    const t = new Map<string, Team>((teams ?? []).map((x) => [x.id, x]));
    const s = new Map<string, Stadium>((stadiums ?? []).map((x) => [x.id, x]));
    return {
      team: (id: string | null | undefined) => (id ? t.get(id) ?? null : null),
      stadium: (id: string | null | undefined) => (id ? s.get(id) ?? null : null),
      teamName: (id: string | null | undefined) => (id ? t.get(id)?.short_name ?? id : ''),
    };
  }, [teams, stadiums]);
}

/** 한국 시각 기준 오늘 0시~내일 0시 (UTC ISO) */
export function kstDayRange(offsetDays = 0, spanDays = 1) {
  const now = new Date(Date.now() + 9 * 3600_000);
  const start = Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate() + offsetDays) - 9 * 3600_000;
  return { from: new Date(start).toISOString(), to: new Date(start + spanDays * DAY).toISOString() };
}

export function useGames(offsetDays: number, spanDays: number, stadiumId?: string) {
  const range = kstDayRange(offsetDays, spanDays);
  return useQuery({
    queryKey: ['games', range.from, range.to, stadiumId ?? null],
    queryFn: () => api.getGames({ ...range, stadiumId }),
    enabled: isConfigured, refetchInterval: 60_000,
  });
}

/** 1분마다 다시 그려서 "n분 전"과 만료 표시를 맞춘다. */
export function useNow(intervalMs = 30_000) {
  const [now, setNow] = useState(() => Date.now());
  useEffect(() => {
    const t = setInterval(() => setNow(Date.now()), intervalMs);
    return () => clearInterval(t);
  }, [intervalMs]);
  return now;
}

/** 구장의 시설별 대기시간 집계. 화면이 떠 있는 동안만 실시간으로 받는다(구장 단위 채널 1개). */
export function useSnapshots(stadiumId: string | null | undefined) {
  const qc = useQueryClient();
  const key = useMemo(() => ['snapshots', stadiumId], [stadiumId]);
  const query = useQuery({ queryKey: key, queryFn: () => api.getSnapshots(stadiumId!), enabled: isConfigured && !!stadiumId });

  useEffect(() => {
    if (!isConfigured || !stadiumId) return;
    const channel = supabase.channel(`wait:${stadiumId}`)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'inbase_wait_snapshots', filter: `stadium_id=eq.${stadiumId}` },
        (payload) => {
          const row = payload.new as WaitSnapshot;
          if (!row?.facility_id) return;
          qc.setQueryData<WaitSnapshot[]>(key, (prev) => [...(prev ?? []).filter((s) => s.facility_id !== row.facility_id), row]);
          qc.setQueryData(['snapshot', row.facility_id], row);
        })
      .subscribe();
    return () => { supabase.removeChannel(channel); };
  }, [stadiumId, qc, key]);

  const map = useMemo(() => new Map((query.data ?? []).map((s) => [s.facility_id, s])), [query.data]);
  return { ...query, map };
}

/** 내가 차단한 회원. 목록에서 이 회원의 글·메시지를 뺀다. */
export function useBlocks() {
  const { userId } = useAuth();
  const q = useQuery({ queryKey: ['blocks', userId], queryFn: () => api.getBlocks(userId!), enabled: !!userId });
  return useMemo(() => new Set(q.data ?? []), [q.data]);
}

export function useUnreadCount() {
  const { userId } = useAuth();
  const qc = useQueryClient();
  const q = useQuery({ queryKey: ['notifications', userId], queryFn: () => api.getNotifications(userId!), enabled: !!userId });
  useEffect(() => {
    if (!userId) return;
    const channel = supabase.channel(`noti:${userId}`)
      .on('postgres_changes', { event: 'INSERT', schema: 'public', table: 'inbase_notifications', filter: `user_id=eq.${userId}` },
        () => { qc.invalidateQueries({ queryKey: ['notifications', userId] }); })
      .subscribe();
    return () => { supabase.removeChannel(channel); };
  }, [userId, qc]);
  return (q.data ?? []).filter((n) => !n.is_read).length;
}

export const GAME_STATUS: Record<Game['status'], string> = {
  scheduled: '예정', live: '경기 중', final: '종료', canceled: '취소', postponed: '연기', suspended: '중단',
};

export function formatKst(iso: string, withDate = true) {
  const d = new Date(new Date(iso).getTime() + 9 * 3600_000);
  const hm = `${String(d.getUTCHours()).padStart(2, '0')}:${String(d.getUTCMinutes()).padStart(2, '0')}`;
  if (!withDate) return hm;
  const day = '일월화수목금토'[d.getUTCDay()];
  return `${d.getUTCMonth() + 1}.${d.getUTCDate()} (${day}) ${hm}`;
}
export function kstDate(iso: string) {
  return new Date(new Date(iso).getTime() + 9 * 3600_000).toISOString().slice(0, 10);
}
