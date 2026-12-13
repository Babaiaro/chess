import { useCallback, useEffect, useMemo, useState } from 'react';
import { BLACK, Position, START_FEN, WHITE, moveFrom, moveTo, movePromo, moveToUci, parseSq, sq88 } from './engine/position';
import { evaluateDetailed } from './engine/evaluate';
import Board, { type Arrow } from './ui/Board';
import SearchPanel from './ui/SearchPanel';
import EvalPanel, { type HeatMode } from './ui/EvalPanel';
import TreePanel from './ui/TreePanel';
import { useEngine } from './ui/useEngine';
import { formatScore, whiteScore } from './ui/format';
import LearnPanel from './ui/LearnPanel';
import { DEFAULT_LEVEL, LEVELS, levelById, pickMove } from './ui/levels';
import { LEARN, type LearnGroup, type LearnItem } from './ui/learn';

type Mode = 'play' | 'analyze' | 'watch';
type Tab = 'search' | 'eval' | 'tree' | 'moves' | LearnGroup['id'];

const ARROW_COLORS = ['rgba(255, 170, 0, 0.9)', 'rgba(80, 160, 255, 0.75)', 'rgba(80, 160, 255, 0.55)', 'rgba(80, 160, 255, 0.4)', 'rgba(80, 160, 255, 0.3)'];

export default function App() {
  const [startFen, setStartFen] = useState(START_FEN);
  const [moves, setMoves] = useState<string[]>([]);
  const [mode, setMode] = useState<Mode>('play');
  const [human, setHuman] = useState(WHITE);
  const [flipped, setFlipped] = useState(false);
  const [selected, setSelected] = useState(-1);
  const [promo, setPromo] = useState<{ from: number; to: number } | null>(null);
  const [tab, setTab] = useState<Tab>('search');
  const [heatMode, setHeatMode] = useState<HeatMode>('none');
  const [showThoughts, setShowThoughts] = useState(true);
  const [timeMs, setTimeMs] = useState(2000);
  const [maxDepth, setMaxDepth] = useState(20);
  const [multiPV, setMultiPV] = useState(3);
  const [watchPaused, setWatchPaused] = useState(false);
  const [fenInput, setFenInput] = useState('');
  const [fenError, setFenError] = useState('');
  const [levelId, setLevelId] = useState(() => Number(localStorage.getItem('level')) || DEFAULT_LEVEL);
  const level = levelById(levelId);
  const changeLevel = (id: number) => {
    setLevelId(id);
    localStorage.setItem('level', String(id));
  };

  const engine = useEngine();

  // Current position = start FEN + moves (keeps history for repetition checks)
  const pos = useMemo(() => {
    const p = Position.fromFen(startFen);
    for (const u of moves) p.makeMove(p.parseUci(u));
    return p;
  }, [startFen, moves]);
  const legal = useMemo(() => pos.legalMoves(), [pos]);

  const sanHistory = useMemo(() => {
    const p = Position.fromFen(startFen);
    return moves.map((u) => {
      const m = p.parseUci(u);
      const s = p.toSan(m);
      p.makeMove(m);
      return s;
    });
  }, [startFen, moves]);
  const startPos = useMemo(() => Position.fromFen(startFen), [startFen]);

  const status = useMemo(() => {
    if (legal.length === 0) return pos.inCheck() ? `Checkmate: ${pos.side === WHITE ? 'Black' : 'White'} wins` : 'Stalemate: draw';
    if (pos.halfmove >= 100) return 'Draw by the 50-move rule';
    if (pos.repetitionCount() >= 3) return 'Draw by threefold repetition';
    if (pos.insufficientMaterial()) return 'Draw: insufficient material';
    return '';
  }, [pos, legal]);
  const over = status !== '';

  const ev = useMemo(() => evaluateDetailed(pos), [pos]);

  const play = useCallback((uci: string) => {
    setMoves((ms) => [...ms, uci]);
    setSelected(-1);
  }, []);

  // ---- Drive the engine whenever the position or mode changes
  const { start, stop } = engine;
  useEffect(() => {
    if (over) {
      stop();
      return;
    }
    const req = { fen: startFen, moves, side: pos.side, maxDepth, multiPV };
    if (mode === 'play' && pos.side !== human) {
      // The chosen level sets how deep the engine looks and how often it makes a deliberate mistake
      start(
        { ...req, maxDepth: level.maxDepth, timeMs: level.timeMs, multiPV: Math.max(level.candidates, multiPV) },
        (best, info) => {
          const mv = pickMove(info?.lines ?? [], level, best);
          if (mv) play(mv);
        },
      );
    } else if (mode === 'analyze') {
      start({ ...req, timeMs: 60_000 });
    } else if (mode === 'watch' && !watchPaused) {
      let cancelled = false;
      const t = setTimeout(() => {
        if (!cancelled) start({ ...req, timeMs }, (best) => best && play(best));
      }, 350);
      return () => {
        cancelled = true;
        clearTimeout(t);
      };
    } else {
      stop();
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [pos, mode, human, watchPaused, over, levelId]);

  // ---- Board input
  const humanCanMove = !over && (mode === 'analyze' || (mode === 'play' && pos.side === human));
  const targets = selected >= 0 ? legal.filter((m) => moveFrom(m) === selected).map(moveTo) : [];

  const tryMove = (from: number, to: number) => {
    const cands = legal.filter((m) => moveFrom(m) === from && moveTo(m) === to);
    if (!cands.length) return false;
    if (cands.length > 1) setPromo({ from, to });
    else play(moveToUci(cands[0]));
    return true;
  };

  const onSquare = (sq: number) => {
    if (!humanCanMove) return;
    if (selected >= 0 && selected !== sq && tryMove(selected, sq)) return;
    const pc = pos.board[sq];
    setSelected(pc && pc >> 3 === pos.side && sq !== selected ? sq : -1);
  };

  // ---- Controls
  const newGame = (fen = START_FEN) => {
    engine.reset();
    setStartFen(fen);
    setMoves([]);
    setSelected(-1);
    setPromo(null);
  };
  const undo = () => {
    engine.stop();
    setSelected(-1);
    // In play mode take back the engine's reply too, so it is your turn again
    setMoves((ms) => {
      let n = ms.length - 1;
      if (mode === 'play') {
        const first = Position.fromFen(startFen).side; // side to move after k moves = first ^ (k & 1)
        while (n > 0 && (first ^ (n & 1)) !== human) n--;
      }
      return ms.slice(0, Math.max(0, n));
    });
  };
  const loadFen = () => {
    try {
      Position.fromFen(fenInput);
      setFenError('');
      newGame(fenInput.trim());
    } catch (e) {
      setFenError((e as Error).message);
    }
  };
  // Learn tabs: set up an opening (moves from the start) or a position (FEN) on the board
  const showLesson = (item: LearnItem) => {
    const fen = item.fen ?? START_FEN;
    const side = Position.fromFen(fen).side;
    engine.reset();
    setStartFen(fen);
    setMoves(item.moves ?? []);
    setSelected(-1);
    setPromo(null);
    setWatchPaused(false);
    if (item.how === 'play') {
      setMode('play');
      setHuman(side);
      setFlipped(side === BLACK);
    } else {
      setMode('analyze');
      setFlipped(false);
    }
  };
  const switchMode = (m: Mode) => {
    setMode(m);
    setWatchPaused(false);
    if (m === 'play') setFlipped(human === BLACK);
  };
  const switchHuman = (c: number) => {
    setHuman(c);
    setFlipped(c === BLACK);
  };

  // ---- Arrows from the engine's current thoughts
  const arrows: Arrow[] = [];
  const info = engine.info;
  const infoIsForThisPos = info && engine.searchSide === pos.side && (engine.thinking || mode === 'analyze');
  if (showThoughts && info && infoIsForThisPos) {
    info.lines.forEach((l, i) => {
      const u = l.pv[0];
      if (!u) return;
      arrows.unshift({
        from: parseSq(u.slice(0, 2)),
        to: parseSq(u.slice(2, 4)),
        color: ARROW_COLORS[i] ?? ARROW_COLORS[4],
        width: i === 0 ? 0.2 : 0.13,
        label: info.lines.length > 1 ? formatScore(l.score, l.mate, engine.searchSide) : undefined,
      });
    });
  }

  // Piece-square values are stored from White's view; show each piece from its owner's view
  const ownerSign = (i: number) => (pos.board[sq88(i % 8, i >> 3)] >> 3 === WHITE ? 1 : -1);
  const heat =
    heatMode === 'pst'
      ? ev.squares.map((v, i) => (ownerSign(i) * v) / 50)
      : heatMode === 'control'
        ? Array.from({ length: 64 }, (_, i) => {
            const sq = sq88(i % 8, i >> 3);
            return (pos.countAttackers(sq, WHITE) - pos.countAttackers(sq, BLACK)) / 3;
          })
        : null;
  const heatLabels =
    heatMode === 'pst'
      ? ev.squares.map((v, i) => (pos.board[sq88(i % 8, i >> 3)] && v ? String(ownerSign(i) * v) : null))
      : heatMode === 'control'
        ? Array.from({ length: 64 }, (_, i) => {
            const sq = sq88(i % 8, i >> 3);
            const d = pos.countAttackers(sq, WHITE) - pos.countAttackers(sq, BLACK);
            return d ? (d > 0 ? '+' : '') + d : null;
          })
        : null;

  // Eval bar: engine score if we have one for this position, else static eval
  const barScore =
    info && infoIsForThisPos && info.lines[0]
      ? whiteScore(info.lines[0].score, info.lines[0].mate, engine.searchSide)
      : Math.max(-10, Math.min(10, ev.total / 100));
  const barLabel =
    info && infoIsForThisPos && info.lines[0] ? formatScore(info.lines[0].score, info.lines[0].mate, engine.searchSide) : (ev.total >= 0 ? '+' : '') + (ev.total / 100).toFixed(2);
  const whitePct = 50 + (Math.tanh(barScore / 4) * 50);

  const last = moves.length ? [parseSq(moves[moves.length - 1].slice(0, 2)), parseSq(moves[moves.length - 1].slice(2, 4))] as [number, number] : null;

  const turnText = over
    ? status
    : mode === 'watch'
      ? `${pos.side === WHITE ? 'White' : 'Black'} (engine) to move${watchPaused ? ', paused' : ''}`
      : mode === 'play' && pos.side !== human
        ? 'Engine is thinking…'
        : `${pos.side === WHITE ? 'White' : 'Black'} to move${pos.inCheck() ? ', in check' : ''}`;

  return (
    <div className="app">
      <header>
        <h1>Inside the Chess Engine</h1>
        <div className="seg">
          <button className={mode === 'play' ? 'active' : ''} onClick={() => switchMode('play')}>Play vs engine</button>
          <button className={mode === 'analyze' ? 'active' : ''} onClick={() => switchMode('analyze')}>Analyze</button>
          <button className={mode === 'watch' ? 'active' : ''} onClick={() => switchMode('watch')}>Engine vs engine</button>
        </div>
      </header>

      <main>
        <section className="left">
          <div className="board-wrap">
            <div className="evalbar" title="Evaluation (White's view)">
              <div className="black-part" style={{ height: `${100 - whitePct}%` }} />
              <span className={`evalbar-label ${barScore >= 0 ? 'bottom' : 'top'}`}>{barLabel}</span>
            </div>
            <div className="board-col">
              <div className={`turn ${over ? 'over' : ''}`}>{turnText}</div>
              <div className="board-holder">
                <Board
                  pos={pos}
                  flipped={flipped}
                  selected={selected}
                  targets={targets}
                  lastMove={last}
                  arrows={arrows}
                  heat={heat}
                  heatLabels={heatLabels}
                  interactive={humanCanMove}
                  onSquare={onSquare}
                  onDrop={(f, t) => {
                    if (!tryMove(f, t)) setSelected(-1);
                  }}
                />
                {promo && (
                  <div className="promo" onClick={() => setPromo(null)}>
                    <div className="promo-box" onClick={(e) => e.stopPropagation()}>
                      <div>Promote to</div>
                      {[5, 4, 3, 2].map((t) => (
                        <button
                          key={t}
                          className={`piece ${pos.side === WHITE ? 'white' : 'black'}`}
                          onClick={() => {
                            const m = legal.find((x) => moveFrom(x) === promo.from && moveTo(x) === promo.to && movePromo(x) === t);
                            if (m) play(moveToUci(m));
                            setPromo(null);
                          }}
                        >
                          {['', '', '♞', '♝', '♜', '♛'][t]}
                        </button>
                      ))}
                    </div>
                  </div>
                )}
              </div>
            </div>
          </div>

          <div className="controls">
            <button onClick={() => newGame(startFen === START_FEN ? START_FEN : startFen)}>Restart</button>
            <button onClick={() => newGame()}>New game</button>
            <button onClick={undo} disabled={!moves.length}>Undo</button>
            <button onClick={() => setFlipped(!flipped)}>Flip board</button>
            {mode === 'play' && (
              <select value={human} onChange={(e) => switchHuman(Number(e.target.value))}>
                <option value={WHITE}>I play White</option>
                <option value={BLACK}>I play Black</option>
              </select>
            )}
            {mode === 'play' && (
              <select value={levelId} onChange={(e) => changeLevel(Number(e.target.value))} title={level.about}>
                {LEVELS.map((l) => (
                  <option key={l.id} value={l.id}>Level {l.id}: {l.name}</option>
                ))}
              </select>
            )}
            {mode === 'watch' && <button onClick={() => setWatchPaused(!watchPaused)}>{watchPaused ? 'Resume' : 'Pause'}</button>}
            {/* Always rendered outside play mode (just disabled when idle), so the button row never jumps between moves */}
            {mode === 'watch' && (
              <button onClick={engine.stop} disabled={!engine.thinking}>Stop engine</button>
            )}
            {mode === 'analyze' && (
              <button onClick={engine.thinking ? engine.stop : () => start({ fen: startFen, moves, side: pos.side, maxDepth, multiPV, timeMs: 60_000 })} disabled={over}>
                {engine.thinking ? 'Stop engine' : 'Analyze again'}
              </button>
            )}
          </div>

          <div className="settings">
            <label>
              Think time <b>{(timeMs / 1000).toFixed(1)}s</b>
              <input type="range" min={200} max={10000} step={100} value={timeMs} onChange={(e) => setTimeMs(Number(e.target.value))} />
            </label>
            <label>
              Max depth <b>{maxDepth}</b>
              <input type="range" min={1} max={30} value={maxDepth} onChange={(e) => setMaxDepth(Number(e.target.value))} />
            </label>
            <label>
              Lines shown <b>{multiPV}</b>
              <input type="range" min={1} max={5} value={multiPV} onChange={(e) => setMultiPV(Number(e.target.value))} />
            </label>
            <label className="check">
              <input type="checkbox" checked={showThoughts} onChange={(e) => setShowThoughts(e.target.checked)} /> Show the engine's thoughts as arrows
            </label>
            <p className="hint">Lower max depth = weaker engine. More lines = slower search (each extra line is a separate search).</p>
          </div>
        </section>

        <section className="right">
          <nav className="tabs">
            <button className={tab === 'search' ? 'active' : ''} onClick={() => setTab('search')}>Search</button>
            <button className={tab === 'eval' ? 'active' : ''} onClick={() => setTab('eval')}>Evaluation</button>
            <button className={tab === 'tree' ? 'active' : ''} onClick={() => setTab('tree')}>Search tree</button>
            <button className={tab === 'moves' ? 'active' : ''} onClick={() => setTab('moves')}>Moves &amp; FEN</button>
          </nav>
          <nav className="tabs learn-tabs">
            <span className="learn-label">Learn</span>
            {LEARN.map((g) => (
              <button key={g.id} className={`learn-tab ${tab === g.id ? 'active' : ''}`} onClick={() => setTab(g.id)}>{g.tab}</button>
            ))}
          </nav>
          {tab === 'search' && (
            <SearchPanel info={infoIsForThisPos || !engine.thinking ? info : null} depthLog={engine.depthLog} thinking={engine.thinking} side={engine.searchSide} fullmove={pos.fullmove} />
          )}
          {tab === 'eval' && <EvalPanel ev={ev} heatMode={heatMode} setHeatMode={setHeatMode} />}
          {tab === 'tree' && <TreePanel pos={pos} />}
          {LEARN.map((g) => tab === g.id && <LearnPanel key={g.id} group={g} onShow={showLesson} />)}
          {tab === 'moves' && (
            <div className="panel-body">
              <h3>Moves</h3>
              <div className="movelist">
                {sanHistory.length === 0 && <span className="muted">No moves yet.</span>}
                {sanHistory.map((s, i) => {
                  const ply = i + (startPos.side === BLACK ? 1 : 0);
                  const num = startPos.fullmove + Math.floor(ply / 2);
                  return (
                    <span key={i}>
                      {ply % 2 === 0 && <span className="num">{num}.</span>}
                      {i === 0 && ply % 2 === 1 && <span className="num">{num}…</span>}
                      <span className="mv">{s}</span>{' '}
                    </span>
                  );
                })}
              </div>
              <h3>Position (FEN)</h3>
              <p className="hint">FEN is a one-line text description of a chess position. Paste one to set up any position.</p>
              <div className="fen-row">
                <input readOnly value={pos.toFen()} onFocus={(e) => e.target.select()} />
                <button onClick={() => navigator.clipboard?.writeText(pos.toFen())}>Copy</button>
              </div>
              <div className="fen-row">
                <input placeholder="Paste a FEN to load…" value={fenInput} onChange={(e) => setFenInput(e.target.value)} />
                <button onClick={loadFen}>Load</button>
              </div>
              {fenError && <p className="error">{fenError}</p>}
              <h3>Try these</h3>
              <div className="presets">
                {[
                  ['Mate in 2', '7k/8/8/8/8/8/R7/1R4K1 w - - 0 1'],
                  ['Win the queen', 'rnb1kbnr/pppp1ppp/8/4p1q1/4P3/3P4/PPP2PPP/RNBQKBNR w KQkq - 1 3'],
                  ['Busy middlegame', 'r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1'],
                  ['Pawn race', '8/5k2/8/1P6/8/8/6p1/1K6 w - - 0 1'],
                ].map(([name, f]) => (
                  <button key={name} onClick={() => newGame(f)}>{name}</button>
                ))}
              </div>
            </div>
          )}
        </section>
      </main>
      <footer>
        Engine: 0x88 board · alpha-beta with iterative deepening, PVS, transposition table, null-move pruning, late move reductions,
        quiescence search · tapered evaluation. Runs entirely in your browser.
      </footer>
    </div>
  );
}
