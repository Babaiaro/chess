import { WHITE } from '../engine/position';

interface Props {
  side: number;
  onPick: (pieceType: number) => void;
  onCancel: () => void;
}

/** Overlay on the board asking which piece a pawn promotes to. */
export default function Promo({ side, onPick, onCancel }: Props) {
  return (
    <div className="promo" onClick={onCancel}>
      <div className="promo-box" onClick={(e) => e.stopPropagation()}>
        <div>Promote to</div>
        {[5, 4, 3, 2].map((t) => (
          <button key={t} className={`piece ${side === WHITE ? 'white' : 'black'}`} onClick={() => onPick(t)}>
            {['', '', '♞', '♝', '♜', '♛'][t]}
          </button>
        ))}
      </div>
    </div>
  );
}
