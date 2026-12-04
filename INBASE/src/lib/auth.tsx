import type { Session } from '@supabase/supabase-js';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { router } from 'expo-router';
import { createContext, useContext, useEffect, useMemo, useState, type ReactNode } from 'react';

import { getProfile } from './api';
import { isConfigured, supabase } from './supabase';
import type { Profile } from './types';

interface AuthValue {
  ready: boolean;
  session: Session | null;
  userId: string | null;
  profile: Profile | null;
  profileLoading: boolean;
  /** 글·제보를 쓸 수 있는 상태(로그인 + 프로필 + 제한 없음) */
  canWrite: boolean;
  isAdmin: boolean;
  refreshProfile: () => void;
  signOut: () => Promise<void>;
}

const AuthContext = createContext<AuthValue | null>(null);

export function AuthProvider({ children }: { children: ReactNode }) {
  const [session, setSession] = useState<Session | null>(null);
  const [ready, setReady] = useState(!isConfigured);
  const qc = useQueryClient();

  useEffect(() => {
    if (!isConfigured) return;
    supabase.auth.getSession().then(({ data }) => { setSession(data.session); setReady(true); });
    const { data } = supabase.auth.onAuthStateChange((_event, next) => setSession(next));
    return () => data.subscription.unsubscribe();
  }, []);

  const userId = session?.user.id ?? null;
  const profileQuery = useQuery({ queryKey: ['profile', userId], queryFn: () => getProfile(userId!), enabled: !!userId });
  const profile = profileQuery.data ?? null;

  const value = useMemo<AuthValue>(() => ({
    ready, session, userId, profile,
    profileLoading: !!userId && profileQuery.isLoading,
    canWrite: !!profile && profile.status === 'active',
    isAdmin: profile?.role === 'admin',
    refreshProfile: () => { qc.invalidateQueries({ queryKey: ['profile', userId] }); },
    signOut: async () => { await supabase.auth.signOut(); qc.clear(); },
  }), [ready, session, userId, profile, profileQuery.isLoading, qc]);

  return <AuthContext.Provider value={value}>{children}</AuthContext.Provider>;
}

export function useAuth(): AuthValue {
  const v = useContext(AuthContext);
  if (!v) throw new Error('AuthProvider 가 필요해요');
  return v;
}

/**
 * 로그인이 필요한 동작 앞에서 부른다. 로그인·프로필이 없으면 해당 화면으로 보내고 false 를 돌려준다.
 * 조회는 로그인 없이 할 수 있고, 쓰기만 막는다.
 */
export function useRequireAuth() {
  const { userId, profile, profileLoading } = useAuth();
  return (): boolean => {
    if (!userId) { router.push('/auth/sign-in'); return false; }
    if (!profile && !profileLoading) { router.push('/auth/profile'); return false; }
    return !!profile;
  };
}
