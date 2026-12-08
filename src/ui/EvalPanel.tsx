import type { EvalBreakdown } from '../engine/evaluate';

export type HeatMode = 'none' | 'pst' | 'control';

interface Props {
  ev: EvalBreakdown;
  heatMode: HeatMode;
  setHeatMode: (m: HeatMode) => void;
}

const NOTES: Record<string, string> = {
  Material: 'Pawn 100, knight 320, bishop 330, rook 500, queen 900.',
  'Piece-square tables': 'A bonus or penalty for each piece on each square (knights like the centre, kings like safety early and activity late).',
  'Pawn structure': 'Penalties for doubled and isolated pawns, bonuses for passed pawns (bigger the further they are advanced).',
  Mobility: 'How many squares the knights, bishops, rooks and queens can move to.',
  'King safety': 'Pawns sheltering the king, penalties for open files next to it. Fades out in the endgame.',
  'Bishop pair': 'Two bishops together cover both colours of squares.',
  'Rooks on open files': 'Rooks are strongest on files with no pawns.',
};

export default function EvalPanel({ ev, heatMode, setHeatMode }: Props) {
  const maxAbs = Math.max(30, ...ev.terms.filter((t) => t.name !== 'Material').map((t) => Math.abs(t.white - t.black)));
  const total = ev.total / 100;
  return (
    <div className="panel-body">
      <div className="eval-total">
        <div>
          <div className={`big ${total > 0.3 ? 'pos' : total < -0.3 ? 'neg' : ''}`}>{(total > 0 ? '+' : '') + total.toFixed(2)}</div>
          <div className="muted">static evaluation (White's view, in pawns)</div>
        </div>
        <div className="phase">
          <div className="muted">Game phase</div>
          <div className="phase-bar"><div style={{ width: `${(ev.phase / 24) * 100}%` }} /></div>
          <div className="phase-labels"><span>endgame</span><span>middlegame</span></div>
        </div>
      </div>
      <p className="hint">
        This is the score <i>without looking ahead</i>, the number the search uses at the end of every branch. Each term is
        blended between middlegame and endgame values by the game phase.
      </p>

      <table className="eval-table">
        <thead>
          <tr><th>Term</th><th>White</th><th>Black</th><th>Diff</th><th className="bar-col">Who it favours</th></tr>
        </thead>
        <tbody>
          {ev.terms.map((t) => {
            const d = t.white - t.black;
            const w = t.name === 'Material' ? Math.min(100, (Math.abs(d) / 900) * 100) : (Math.abs(d) / maxAbs) * 100;
            return (
              <tr key={t.name} title={NOTES[t.name]}>
                <td>
                  {t.name}
                  <div className="term-note">{NOTES[t.name]}</div>
                </td>
                <td>{t.white}</td>
                <td>{t.black}</td>
                <td className={d > 0 ? 'pos' : d < 0 ? 'neg' : ''}>{d > 0 ? '+' : ''}{d}</td>
                <td className="bar-col">
                  <div className="diverge">
                    <div className="half left">{d < 0 && <div className="fill neg" style={{ width: `${w}%` }} />}</div>
                    <div className="half right">{d > 0 && <div className="fill pos" style={{ width: `${w}%` }} />}</div>
                  </div>
                </td>
              </tr>
            );
          })}
        </tbody>
      </table>

      <h3>Show on board</h3>
      <div className="seg">
        <button className={heatMode === 'none' ? 'active' : ''} onClick={() => setHeatMode('none')}>Nothing</button>
        <button className={heatMode === 'pst' ? 'active' : ''} onClick={() => setHeatMode('pst')}>Piece placement</button>
        <button className={heatMode === 'control' ? 'active' : ''} onClick={() => setHeatMode('control')}>Square control</button>
      </div>
      <p className="hint">
        {heatMode === 'pst' && 'Green: this piece stands on a square the engine likes (for its owner). Red: a poor square. Numbers are the centipawn bonus or penalty for that piece\'s owner.'}
        {heatMode === 'control' && 'Each square shows how many White pieces attack it minus how many Black pieces do. Green = White controls it.'}
        {heatMode === 'none' && 'Pick a view to paint the evaluation onto the board.'}
      </p>
    </div>
  );
}
