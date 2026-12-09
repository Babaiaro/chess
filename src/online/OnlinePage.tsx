import { supabase } from '../lib/supabase';
import type { Auth } from './useAuth';
import AuthForm from './AuthForm';
import Lobby from './Lobby';
import OnlineGame from './OnlineGame';

interface Props {
  auth: Auth;
  gameId: string | null;
  setGameId: (id: string | null) => void;
  onReview: (startFen: string, moves: string[]) => void;
}

export default function OnlinePage({ auth, gameId, setGameId, onReview }: Props) {
  if (!supabase) {
    return (
      <div className="card">
        <h2>Online play is not set up</h2>
        <p className="hint">
          This build has no Supabase connection. Set <code>VITE_SUPABASE_URL</code> and <code>VITE_SUPABASE_PUBLISHABLE_KEY</code>, then
          build again. Playing against the engine works without it.
        </p>
      </div>
    );
  }
  if (!auth.ready) return <div className="card muted">Loading…</div>;
  if (!auth.user) return <AuthForm invited={!!gameId} />;
  if (gameId) return <OnlineGame key={gameId} gameId={gameId} userId={auth.user.id} onLeave={() => setGameId(null)} onReview={onReview} />;
  return <Lobby userId={auth.user.id} username={auth.username} onOpen={setGameId} onReview={onReview} />;
}
