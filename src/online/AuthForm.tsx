import { useState, type FormEvent } from 'react';
import { supabase } from '../lib/supabase';

type Tab = 'signin' | 'signup' | 'guest';

const NAME_RE = /^[A-Za-z0-9_]{3,20}$/;

export default function AuthForm({ invited }: { invited: boolean }) {
  const [tab, setTab] = useState<Tab>(invited ? 'guest' : 'signin');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [username, setUsername] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [notice, setNotice] = useState('');

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    if (!supabase) return;
    setError('');
    setNotice('');
    if (tab !== 'signin' && !NAME_RE.test(username)) {
      setError('Names are 3–20 letters, digits or underscores.');
      return;
    }
    setBusy(true);
    try {
      if (tab === 'signin') {
        const { error } = await supabase.auth.signInWithPassword({ email, password });
        if (error) throw error;
      } else if (tab === 'signup') {
        const { data: free, error: checkError } = await supabase.rpc('username_available', { p_username: username });
        if (checkError) throw checkError;
        if (!free) throw new Error('That name is taken. Try another.');
        const { data, error } = await supabase.auth.signUp({
          email,
          password,
          // Bring the player back to this page (and any game link in it) after confirming their email
          options: { data: { username }, emailRedirectTo: window.location.href },
        });
        if (error) throw error;
        if (!data.session) setNotice(`Almost there: open the link we sent to ${email} to confirm your account.`);
      } else {
        const { error } = await supabase.auth.signInAnonymously({ options: { data: { username } } });
        if (error) {
          throw new Error(
            /anonymous/i.test(error.message) ? 'Guest play is turned off for this site. Create an account instead.' : error.message,
          );
        }
      }
    } catch (err) {
      setError((err as Error).message);
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="card auth">
      <h2>{invited ? 'You have been invited to a game' : 'Play chess online'}</h2>
      <p className="hint">
        {invited
          ? 'Pick a name to join as a guest, or sign in to keep the game in your history.'
          : 'Sign in to play friends over the internet and keep your games, including the ones against the engine.'}
      </p>
      <div className="seg">
        <button type="button" className={tab === 'signin' ? 'active' : ''} onClick={() => setTab('signin')}>Sign in</button>
        <button type="button" className={tab === 'signup' ? 'active' : ''} onClick={() => setTab('signup')}>Create account</button>
        <button type="button" className={tab === 'guest' ? 'active' : ''} onClick={() => setTab('guest')}>Play as guest</button>
      </div>
      <form onSubmit={submit} className="form">
        {tab !== 'signin' && (
          <label>
            Name shown to your opponent
            <input value={username} onChange={(e) => setUsername(e.target.value)} autoComplete="nickname" maxLength={20} required />
          </label>
        )}
        {tab !== 'guest' && (
          <>
            <label>
              Email
              <input type="email" value={email} onChange={(e) => setEmail(e.target.value)} autoComplete="email" required />
            </label>
            <label>
              Password
              <input
                type="password"
                value={password}
                onChange={(e) => setPassword(e.target.value)}
                autoComplete={tab === 'signup' ? 'new-password' : 'current-password'}
                minLength={6}
                required
              />
            </label>
          </>
        )}
        {tab === 'guest' && <p className="hint">Guest games are kept only on this device until you sign out.</p>}
        <button className="primary" disabled={busy}>
          {busy ? 'Please wait…' : tab === 'signin' ? 'Sign in' : tab === 'signup' ? 'Create account' : 'Continue as guest'}
        </button>
        {error && <p className="error">{error}</p>}
        {notice && <p className="notice">{notice}</p>}
      </form>
    </div>
  );
}
