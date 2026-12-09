import { useMemo } from 'react';
import { BLACK, Position } from '../engine/position';

/** Numbered move list ("1. e4 e5 2. Nf3 …") for a game starting from any FEN. */
export default function MoveList({ startFen, san }: { startFen: string; san: string[] }) {
  const start = useMemo(() => Position.fromFen(startFen), [startFen]);
  return (
    <div className="movelist">
      {san.length === 0 && <span className="muted">No moves yet.</span>}
      {san.map((s, i) => {
        const ply = i + (start.side === BLACK ? 1 : 0);
        const num = start.fullmove + Math.floor(ply / 2);
        return (
          <span key={i}>
            {ply % 2 === 0 && <span className="num">{num}.</span>}
            {i === 0 && ply % 2 === 1 && <span className="num">{num}…</span>}
            <span className="mv">{s}</span>{' '}
          </span>
        );
      })}
    </div>
  );
}
