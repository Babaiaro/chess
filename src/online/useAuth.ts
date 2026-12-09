import { useEffect, useState } from 'react';
import type { User } from '@supabase/supabase-js';
import { supabase } from '../lib/supabase';

export interface Auth {
  ready: boolean;
  user: User | null;
  username: string | null;
  signOut: () => void;
}

export function useAuth(): Auth {
  const [ready, setReady] = useState(!supabase);
  const [user, setUser] = useState<User | null>(null);
  const [username, setUsername] = useState<string | null>(null);

  useEffect(() => {
    if (!supabase) return;
    supabase.auth.getSession().then(({ data }) => {
      setUser(data.session?.user ?? null);
      setReady(true);
    });
    const { data } = supabase.auth.onAuthStateChange((_event, session) => setUser(session?.user ?? null));
    return () => data.subscription.unsubscribe();
  }, []);

  const uid = user?.id;
  useEffect(() => {
    setUsername(null);
    if (!supabase || !uid) return;
    let cancelled = false;
    // The profile row is created by a database trigger at sign-up; retry briefly in case it lags.
    const load = async (tries: number) => {
      const { data } = await supabase!.from('profiles').select('username').eq('id', uid).maybeSingle();
      if (cancelled) return;
      if (data) setUsername(data.username);
      else if (tries > 0) setTimeout(() => load(tries - 1), 700);
    };
    load(3);
    return () => {
      cancelled = true;
    };
  }, [uid]);

  return { ready, user, username, signOut: () => supabase?.auth.signOut() };
}
