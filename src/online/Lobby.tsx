import { useCallback, useEffect, useState } from 'react';
import { supabase } from '../lib/supabase';
import { parseGameId, type GameRow } from '../lib/games';

interface Props {
  userId: string;
  username: string | null;
  onOpen: (gameId: string) => void;
  onReview: (startFen: string, moves: string[]) => void;
}

type Row = GameRow & { white: { username: string } | null; black: { username: string } | null };

export default function Lobby({ userId, username, onOpen, onReview }: Props) {
  const sb = supabase!;
  const [color, setColor] = useState<'white' | 'black' | 'random'>('random');
  const [joinText, setJoinText] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [games, setGames] = useState<Row[] | null>(null);
  const [listError, setListError] = useState('');

  const loadGames = useCallback(async () => {
    const { data, error } = await sb
      .from('games')
      .select('*, white:profiles!games_white_id_fkey(username), black:profiles!games_black_id_fkey(username)')
      .or(`white_id.eq.${userId},black_id.eq.${userId},created_by.eq.${userId}`)
      .order('updated_at', { ascending: false })
      .limit(50);
    if (error) setListError(error.message);
    else {
      setListError('');
      setGames(data as Row[]);
    }
  }, [sb, userId]);

  useEffect(() => {
    loadGames();
    const onVisible = () => document.visibilityState === 'visible' && loadGames();
    document.addEventListener('visibilitychange', onVisible);
    return () => document.removeEventListener('visibilitychange', onVisible);
  }, [loadGames]);

  const create = async () => {
    setBusy(true);
    setError('');
    const { data, error } = await sb.rpc('create_online_game', { p_color: color });
    setBusy(false);
    if (error) setError(error.message);
    else onOpen((data as GameRow).id);
  };

  const join = () => {
    const id = parseGameId(joinText);
    if (id) onOpen(id);
    else setError('That does not look like a game link.');
  };

  const remove = async (id: string) => {
    const { error } = await sb.from('games').delete().eq('id', id);
    if (error) setListError(error.message);
    else setGames((gs) => gs?.filter((g) => g.id !== id) ?? null);
  };

  return (
    <main>
      <section className="left">
        <div className="card">
          <h2>New online game</h2>
          <p className="hint">Create a game, then send the link to a friend. It starts when they open it.</p>
          <div className="row">
            <select value={color} onChange={(e) => setColor(e.target.value as typeof color)}>
              <option value="random">Random colour</option>
              <option value="white">I play White</option>
              <option value="black">I play Black</option>
            </select>
            <button className="primary" onClick={create} disabled={busy}>{busy ? 'Creating…' : 'Create game'}</button>
          </div>
          <h2>Join a game</h2>
          <div className="row">
            <input placeholder="Paste an invite link…" value={joinText} onChange={(e) => setJoinText(e.target.value)} onKeyDown={(e) => e.key === 'Enter' && join()} />
            <button onClick={join}>Join</button>
          </div>
          {error && <p className="error">{error}</p>}
          <p className="hint">
            Signed in as <b>{username ?? '…'}</b>. Your finished games against the engine are saved here too.
          </p>
        </div>
      </section>

      <section className="right">
        <div className="panel-body">
          <h3>My games</h3>
          {listError && <p className="error">{listError}</p>}
          {!games && !listError && <p className="muted">Loading…</p>}
          {games?.length === 0 && <p className="muted">No games yet. Create one, or finish a game against the engine.</p>}
          {!!games?.length && (
            <table className="games">
              <thead>
                <tr><th>Opponent</th><th>You</th><th>Result</th><th className="num-col">Moves</th><th>Date</th><th /></tr>
              </thead>
              <tbody>
                {games.map((g) => {
                  const iAmWhite = g.white_id === userId;
                  const opp = g.kind === 'engine' ? 'Engine' : (iAmWhite ? g.black?.username : g.white?.username) ?? 'Open seat';
                  let res = g.status === 'waiting' ? 'Waiting' : g.status === 'active' ? 'In progress' : 'Draw';
                  if (g.result && g.result !== '1/2-1/2') res = (g.result === '1-0') === iAmWhite ? 'Won' : 'Lost';
                  return (
                    <tr key={g.id}>
                      <td>{opp}</td>
                      <td>{iAmWhite ? 'White' : 'Black'}</td>
                      <td className={res === 'Won' ? 'pos' : res === 'Lost' ? 'neg' : ''}>{res}{g.reason ? <span className="muted small"> · {g.reason}</span> : null}</td>
                      <td className="num-col">{Math.ceil(g.moves.length / 2)}</td>
                      <td className="nowrap">{new Date(g.updated_at).toLocaleDateString()}</td>
                      <td className="actions">
                        {g.kind === 'online' && g.status !== 'finished' ? (
                          <button className="primary" onClick={() => onOpen(g.id)}>Open</button>
                        ) : (
                          <button onClick={() => onReview(g.start_fen, g.moves)}>Review</button>
                        )}
                        {g.kind === 'engine' && <button onClick={() => remove(g.id)} title="Delete this game">Delete</button>}
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          )}
        </div>
      </section>
    </main>
  );
}
