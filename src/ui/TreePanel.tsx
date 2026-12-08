import { useMemo, useState } from 'react';
import { Position } from '../engine/position';
import { traceSearch, type TraceNode, type TraceResult } from '../engine/trace';
import { MATE } from '../engine/search';

const fmt = (v: number) => {
  if (!Number.isFinite(v)) return v > 0 ? '+∞' : '−∞';
  if (Math.abs(v) > MATE - 200) return v > 0 ? 'mate' : '−mate';
  return (v > 0 ? '+' : '') + (v / 100).toFixed(2);
};

export default function TreePanel({ pos }: { pos: Position }) {
  const [depth, setDepth] = useState(2);
  const [result, setResult] = useState<{ fen: string; depth: number; r: TraceResult } | null>(null);
  const fen = pos.toFen();
  const stale = result && result.fen !== fen;

  const counts = useMemo(() => {
    if (!result) return null;
    let cut = 0;
    let skipped = 0;
    const walk = (ns: TraceNode[]) =>
      ns.forEach((n) => {
        if (n.outcome === 'cutoff') cut++;
        if (n.outcome === 'unexplored') skipped++;
        walk(n.children);
      });
    walk(result.r.children);
    return { cut, skipped };
  }, [result]);

  const run = () => setResult({ fen, depth, r: traceSearch(pos.clone(), depth) });

  return (
    <div className="panel-body">
      <p className="hint">
        A small, fully recorded <b>alpha-beta</b> search of the current position. Each move shows its value <i>for the player who plays it</i>,
        and the window <b>[α, β]</b> it had to beat: α is the best score the mover is already guaranteed, β is the most the opponent will allow.
        When a move reaches β it is a <span className="tag cutoff">cutoff</span>: the opponent would avoid this line, so the remaining moves
        are <span className="tag unexplored">skipped</span> without being searched.
      </p>
      <div className="tree-controls">
        <label>Depth
          <select value={depth} onChange={(e) => setDepth(Number(e.target.value))}>
            <option value={1}>1 ply</option>
            <option value={2}>2 plies</option>
            <option value={3}>3 plies</option>
          </select>
        </label>
        <button className="primary" onClick={run}>Trace this position</button>
        {stale && <span className="muted">The board changed. Trace again.</span>}
      </div>
      {result && counts && !stale && (
        <>
          <div className="search-head">
            <span className="kv"><b>Best</b> {result.r.bestSan} ({fmt(result.r.score)})</span>
            <span className="kv"><b>Nodes visited</b> {result.r.nodes.toLocaleString()}</span>
            <span className="kv"><b>Cutoffs</b> {counts.cut}</span>
            <span className="kv"><b>Moves skipped</b> {counts.skipped.toLocaleString()}</span>
            {result.r.truncated && <span className="muted">(node limit reached)</span>}
          </div>
          <div className="tree">
            {result.r.children.map((n) => (
              <TreeRow key={n.id} node={n} level={0} />
            ))}
          </div>
        </>
      )}
    </div>
  );
}

function TreeRow({ node, level }: { node: TraceNode; level: number }) {
  const [open, setOpen] = useState(false);
  const hasKids = node.children.length > 0;
  return (
    <div className="tree-node">
      <div className={`tree-row ${node.outcome.replace(' ', '-')}`} style={{ paddingLeft: level * 18 + 4 }} onClick={() => hasKids && setOpen(!open)}>
        <span className="caret">{hasKids ? (open ? '▾' : '▸') : ''}</span>
        <span className="san">{node.san}</span>
        {node.outcome === 'unexplored' ? (
          <span className="tag unexplored">skipped</span>
        ) : (
          <>
            <span className="val">{fmt(node.value)}</span>
            <span className="window">[{fmt(node.alpha)}, {fmt(node.beta)}]</span>
            {node.outcome === 'new best' && <span className="tag best">new best</span>}
            {node.outcome === 'cutoff' && <span className="tag cutoff">cutoff, {node.skipped} skipped</span>}
            {hasKids && <span className="muted small">{node.children.length} replies</span>}
          </>
        )}
      </div>
      {open && node.children.map((c) => <TreeRow key={c.id} node={c} level={level + 1} />)}
    </div>
  );
}
