import { useCallback, useEffect, useMemo, useState } from 'react';
import { BLACK, WHITE, moveFrom, moveTo, movePromo, moveToUci, parseSq } from '../engine/position';
import { supabase } from '../lib/supabase';
import { describeOutcome, gameLink, outcome, replay, sanList, type GameRow } from '../lib/games';
import Board from '../ui/Board';
import Promo from '../ui/Promo';
import MoveList from './MoveList';

interface Props {
  gameId: string;
  userId: string;
  onLeave: () => void;
  onReview: (startFen: string, moves: string[]) => void;
}

export default function OnlineGame({ gameId, userId, onLeave, onReview }: Props) {
  const sb = supabase!;
  const [game, setGame] = useState<GameRow | null>(null);
  const [names, setNames] = useState<Record<string, string>>({});
  const [loadError, setLoadError] = useState('');
  const [error, setError] = useState('');
  const [selected, setSelected] = useState(-1);
  const [promo, setPromo] = useState<{ from: number; to: number } | null>(null);
  const [pending, setPending] = useState(false);
  const [confirmResign, setConfirmResign] = useState(false);
  const [flipOverride, setFlipOverride] = useState(false);
  const [copied, setCopied] = useState(false);

  // Keep the newest copy: realtime messages can arrive out of order or after our own reply.
  const accept = useCallback((g: GameRow | null) => {
    if (g) setGame((cur) => (!cur || cur.id !== g.id || g.version >= cur.version ? g : cur));
  }, []);

  const load = useCallback(async () => {
    const { data, error } = await sb.rpc('join_online_game', { p_game: gameId });
    if (error) setLoadError(error.message);
    else {
      setLoadError('');
      accept(data as GameRow);
    }
  }, [sb, gameId, accept]);

  useEffect(() => {
    setGame(null);
    const channel = sb
      .channel(`game-${gameId}`)
      .on('postgres_changes', { event: 'UPDATE', schema: 'public', table: 'games', filter: `id=eq.${gameId}` }, (payload) =>
        accept(payload.new as GameRow),
      )
      // Load once the subscription is live, so no move can slip between the fetch and the subscription
      .subscribe((status) => status === 'SUBSCRIBED' && load());
    // Catch up after the tab was in the background or the connection dropped
    const onVisible = () => document.visibilityState === 'visible' && load();
    document.addEventListener('visibilitychange', onVisible);
    window.addEventListener('online', load);
    return () => {
      sb.removeChannel(channel);
      document.removeEventListener('visibilitychange', onVisible);
      window.removeEventListener('online', load);
    };
  }, [sb, gameId, load, accept]);

  const white = game?.white_id;
  const black = game?.black_id;
  useEffect(() => {
    const ids = [white, black].filter((x): x is string => !!x);
    if (!ids.length) return;
    sb.from('profiles')
      .select('id, username')
      .in('id', ids)
      .then(({ data }) => data && setNames(Object.fromEntries(data.map((p) => [p.id, p.username]))));
  }, [sb, white, black]);

  const replayed = useMemo(() => (game ? replay(game.start_fen, game.moves) : null), [game]);
  const san = useMemo(() => (game ? sanList(game.start_fen, game.moves) : []), [game]);
  const legal = useMemo(() => replayed?.pos.legalMoves() ?? [], [replayed]);

  if (loadError) {
    return (
      <div className="card">
        <h2>Can't open this game</h2>
        <p className="error">{loadError}</p>
        <button onClick={onLeave}>Back to the lobby</button>
      </div>
    );
  }
  if (!game || !replayed) return <div className="card muted">Loading game…</div>;

  const { pos, bad } = replayed;
  const myColor = game.white_id === userId ? WHITE : game.black_id === userId ? BLACK : -1;
  const opponentId = myColor === WHITE ? game.black_id : game.white_id;
  const opponent = opponentId ? names[opponentId] ?? 'Opponent' : null;
  const myTurn = game.status === 'active' && pos.side === myColor && !pending && !bad;
  const flipped = (myColor === BLACK) !== flipOverride;
  const targets = selected >= 0 ? legal.filter((m) => moveFrom(m) === selected).map(moveTo) : [];
  const lastUci = game.moves[game.moves.length - 1];
  const last = lastUci ? ([parseSq(lastUci.slice(0, 2)), parseSq(lastUci.slice(2, 4))] as [number, number]) : null;

  const run = async (fn: string) => {
    setError('');
    const { data, error } = await sb.rpc(fn, { p_game: game.id });
    if (error) setError(error.message);
    else accept(data as GameRow);
  };

  const play = async (uci: string) => {
    setSelected(-1);
    setError('');
    const moves = [...game.moves, uci];
    const end = outcome(replay(game.start_fen, moves).pos);
    // Show the move at once; the server reply (or a reload on error) replaces this
    setGame({ ...game, moves, draw_offer: null, ...(end ? { status: 'finished', result: end.result, reason: end.reason } : {}) });
    setPending(true);
    const { data, error } = await sb.rpc('make_move', {
      p_game: game.id,
      p_ply: game.moves.length,
      p_uci: uci,
      p_result: end?.result ?? null,
      p_reason: end?.reason ?? null,
    });
    setPending(false);
    if (error) {
      setError(error.message);
      setGame(game);
      load();
    } else accept(data as GameRow);
  };

  const tryMove = (from: number, to: number) => {
    const cands = legal.filter((m) => moveFrom(m) === from && moveTo(m) === to);
    if (!cands.length) return false;
    if (cands.length > 1) setPromo({ from, to });
    else play(moveToUci(cands[0]));
    return true;
  };

  const onSquare = (sq: number) => {
    if (!myTurn) return;
    if (selected >= 0 && selected !== sq && tryMove(selected, sq)) return;
    const pc = pos.board[sq];
    setSelected(pc && pc >> 3 === pos.side && sq !== selected ? sq : -1);
  };

  const copyLink = async () => {
    try {
      await navigator.clipboard.writeText(gameLink(game.id));
      setCopied(true);
      setTimeout(() => setCopied(false), 1500);
    } catch {
      setError('Copy failed: select the link and copy it by hand.');
    }
  };

  let status: string;
  if (bad) status = 'This game contains a move this app cannot play. Reload the page.';
  else if (game.status === 'waiting') status = 'Waiting for an opponent to join…';
  else if (game.status === 'finished' && game.result) {
    const won = (game.result === '1-0' && myColor === WHITE) || (game.result === '0-1' && myColor === BLACK);
    status = `${describeOutcome(game.result, game.reason)}${game.result === '1/2-1/2' ? '' : won ? '. You won!' : '. You lost.'}`;
  } else if (game.status === 'active' && pos.side === myColor) status = `Your move${pos.inCheck() ? ', you are in check' : ''}`;
  else status = `Waiting for ${opponent ?? 'your opponent'} to move…`;

  const drawOfferedByMe = game.draw_offer === userId;
  const drawOfferedToMe = !!game.draw_offer && !drawOfferedByMe;
  const player = (id: string | null, color: string) => (
    <div className={`player ${game.status === 'active' && (color === 'White') === (pos.side === WHITE) ? 'to-move' : ''}`}>
      <span className={`swatch ${color.toLowerCase()}`} />
      <b>{id ? names[id] ?? '…' : 'Open seat'}</b>
      {id === userId && <span className="muted"> (you)</span>}
    </div>
  );

  return (
    <main>
      <section className="left">
        <div className="board-wrap">
          <div className="board-col no-bar">
            <div className={`turn ${game.status === 'finished' ? 'over' : ''}`}>{status}</div>
            <div className="board-holder">
              <Board
                pos={pos}
                flipped={flipped}
                selected={selected}
                targets={targets}
                lastMove={last}
                arrows={[]}
                interactive={myTurn}
                onSquare={onSquare}
                onDrop={(f, t) => {
                  if (!myTurn || !tryMove(f, t)) setSelected(-1);
                }}
              />
              {promo && (
                <Promo
                  side={pos.side}
                  onCancel={() => setPromo(null)}
                  onPick={(t) => {
                    const m = legal.find((x) => moveFrom(x) === promo.from && moveTo(x) === promo.to && movePromo(x) === t);
                    setPromo(null);
                    if (m) play(moveToUci(m));
                  }}
                />
              )}
            </div>
          </div>
        </div>
        <div className="controls no-bar">
          <button onClick={onLeave}>Lobby</button>
          <button onClick={() => setFlipOverride(!flipOverride)}>Flip board</button>
          {game.status === 'active' &&
            (confirmResign ? (
              <>
                <button className="danger" onClick={() => { setConfirmResign(false); run('resign_game'); }}>Yes, resign</button>
                <button onClick={() => setConfirmResign(false)}>Keep playing</button>
              </>
            ) : (
              <button onClick={() => setConfirmResign(true)}>Resign</button>
            ))}
          {game.status === 'active' && !drawOfferedToMe && (
            <button onClick={() => run('offer_draw')} disabled={drawOfferedByMe}>{drawOfferedByMe ? 'Draw offered' : 'Offer draw'}</button>
          )}
          {game.status === 'waiting' && game.created_by === userId && (
            <button onClick={async () => { await run('cancel_online_game'); onLeave(); }}>Cancel game</button>
          )}
          {game.status === 'finished' && <button onClick={() => onReview(game.start_fen, game.moves)}>Review with the engine</button>}
        </div>
        {error && <p className="error no-bar">{error}</p>}
      </section>

      <section className="right">
        <div className="panel-body">
          {drawOfferedToMe && game.status === 'active' && (
            <div className="banner">
              <span>{opponent ?? 'Your opponent'} offers a draw.</span>
              <button className="primary" onClick={() => run('offer_draw')}>Accept</button>
              <button onClick={() => run('decline_draw')}>Decline</button>
            </div>
          )}
          {game.status === 'waiting' && (
            <>
              <h3>Invite a friend</h3>
              <p className="hint">Send this link. The game starts as soon as they open it.</p>
              <div className="fen-row">
                <input readOnly value={gameLink(game.id)} onFocus={(e) => e.target.select()} />
                <button onClick={copyLink}>{copied ? 'Copied' : 'Copy'}</button>
              </div>
            </>
          )}
          <h3>Players</h3>
          {player(game.white_id, 'White')}
          {player(game.black_id, 'Black')}
          <h3>Moves</h3>
          <MoveList startFen={game.start_fen} san={san} />
        </div>
      </section>
    </main>
  );
}
