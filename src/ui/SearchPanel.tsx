import type { WireInfo } from '../engine/worker';
import { fmtInt, fmtPct, formatScore, numberLine } from './format';

interface Props {
  info: WireInfo | null;
  depthLog: WireInfo[];
  thinking: boolean;
  side: number;
  fullmove: number;
}

export default function SearchPanel({ info, depthLog, thinking, side, fullmove }: Props) {
  if (!info) {
    return (
      <div className="panel-body">
        <p className="muted">
          {thinking ? 'Starting search…' : 'No search yet. Switch to Analyze mode, or play a move against the engine, to watch it think.'}
        </p>
        <Explainer />
      </div>
    );
  }
  const s = info.stats;
  const maxNodes = Math.max(...depthLog.map((d) => d.stats.nodes), 1);

  return (
    <div className="panel-body">
      <div className="search-head">
        <span className={`dot ${thinking ? 'on' : ''}`} />
        <span>{thinking ? 'Thinking' : 'Finished'}</span>
        <span className="kv"><b>Depth</b> {info.depth}/{info.seldepth}</span>
        <span className="kv"><b>Nodes</b> {fmtInt(s.nodes)}</span>
        <span className="kv"><b>Speed</b> {fmtInt(Math.round(info.nps / 1000))}k/s</span>
        <span className="kv"><b>Time</b> {(info.timeMs / 1000).toFixed(1)}s</span>
      </div>

      <h3>Candidate lines</h3>
      <p className="hint">The best sequences found so far, for both sides. Line 1 is what the engine will play.</p>
      <ol className="lines">
        {info.lines.map((l, i) => (
          <li key={i}>
            <span className={`score ${scoreClass(l.score, l.mate, side)}`}>{formatScore(l.score, l.mate, side)}</span>
            <span className="pv">{numberLine(l.san, fullmove, side)}</span>
          </li>
        ))}
      </ol>

      <h3>Iterative deepening</h3>
      <p className="hint">
        The engine searches 1 move ahead, then 2, then 3… Each depth costs several times more nodes than the last; that growth
        rate is the <i>effective branching factor</i>. Good move ordering keeps it small.
      </p>
      <table className="depth-table">
        <thead>
          <tr><th>Depth</th><th>Best</th><th>Score</th><th>Nodes</th><th className="bar-col" /><th>×</th></tr>
        </thead>
        <tbody>
          {depthLog.map((d, i) => {
            const prev = depthLog[i - 1];
            return (
              <tr key={d.depth}>
                <td>{d.depth}</td>
                <td>{d.lines[0]?.san[0]}</td>
                <td>{formatScore(d.lines[0].score, d.lines[0].mate, side)}</td>
                <td>{fmtInt(d.stats.nodes)}</td>
                <td className="bar-col"><div className="bar" style={{ width: `${Math.max(2, (Math.log10(d.stats.nodes + 1) / Math.log10(maxNodes + 1)) * 100)}%` }} /></td>
                <td className="muted">{prev ? (d.stats.nodes / Math.max(prev.stats.nodes, 1)).toFixed(1) : ''}</td>
              </tr>
            );
          })}
        </tbody>
      </table>

      <h3>What the search did</h3>
      <div className="stats">
        <Stat label="Quiescence nodes" value={fmtPct(s.qnodes, s.nodes)} note="Share of nodes spent resolving captures at the horizon, so the engine never stops mid-exchange." />
        <Stat label="Move ordering" value={fmtPct(s.firstMoveCutoffs, s.betaCutoffs)} note="How often the first move tried was already good enough to cut off the branch. Higher = less wasted work." />
        <Stat label="Beta cutoffs" value={fmtInt(s.betaCutoffs)} note="Branches abandoned because the opponent would never allow them." />
        <Stat label="Transposition hits" value={fmtPct(s.ttHits, s.ttProbes)} note="Positions already seen via a different move order, found in memory." />
        <Stat label="Memory cutoffs" value={fmtInt(s.ttCutoffs)} note="Times a remembered result was good enough to skip searching a position again." />
        <Stat label="Null-move cutoffs" value={fmtInt(s.nullCutoffs)} note={'"Even if I pass, I\'m still winning here", so the branch is pruned.'} />
        <Stat label="Late move reductions" value={fmtInt(s.lmrReductions)} note={`Quiet moves ordered late searched shallower. ${fmtInt(s.lmrResearches)} had to be re-searched at full depth.`} />
        <Stat label="PVS re-searches" value={fmtInt(s.pvsResearches)} note="Moves that beat the cheap null-window test and needed a full search." />
      </div>
    </div>
  );
}

function scoreClass(score: number, mate: number | null, side: number) {
  const w = (mate !== null ? Math.sign(mate) * 1000 : score) * (side === 0 ? 1 : -1);
  return w > 30 ? 'pos' : w < -30 ? 'neg' : '';
}

function Stat({ label, value, note }: { label: string; value: string; note: string }) {
  return (
    <div className="stat" title={note}>
      <div className="stat-value">{value}</div>
      <div className="stat-label">{label}</div>
      <div className="stat-note">{note}</div>
    </div>
  );
}

function Explainer() {
  return (
    <div className="explainer">
      <h3>How this engine thinks</h3>
      <ol>
        <li><b>Generate moves</b>: every legal move in the position.</li>
        <li><b>Look ahead</b>: for each move, consider every reply, then every reply to that… (a tree).</li>
        <li><b>Evaluate</b>: at the end of each branch, score the position (see the Evaluation tab).</li>
        <li><b>Minimax</b>: assume both sides pick their best move; back the scores up the tree.</li>
        <li><b>Prune</b>: alpha-beta skips branches that cannot change the decision (see the Search tree tab).</li>
      </ol>
    </div>
  );
}
