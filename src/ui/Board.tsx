import { useState } from 'react';
import { KING, Position, colorOf, sq88, sqFile, sqName, sqRank, typeOf } from '../engine/position';

export interface Arrow {
  from: number;
  to: number;
  color: string;
  width: number;
  label?: string;
}

interface Props {
  pos: Position;
  flipped: boolean;
  selected: number;
  targets: number[];
  lastMove: [number, number] | null;
  arrows: Arrow[];
  /** Optional heatmap, indexed rank*8+file, values in [-1, 1] (positive = good for White). */
  heat?: number[] | null;
  heatLabels?: (string | null)[] | null;
  interactive: boolean;
  onSquare: (sq: number) => void;
  onDrop: (from: number, to: number) => void;
}

// Filled glyphs for both colours; CSS colours them.
const GLYPH = ['', '♟', '♞', '♝', '♜', '♛', '♚'];

export default function Board({ pos, flipped, selected, targets, lastMove, arrows, heat, heatLabels, interactive, onSquare, onDrop }: Props) {
  const [dragFrom, setDragFrom] = useState(-1);
  const checkSq = pos.inCheck() ? pos.kings[pos.side] : -1;

  const squares = [];
  for (let row = 0; row < 8; row++) {
    for (let col = 0; col < 8; col++) {
      const rank = flipped ? row : 7 - row;
      const file = flipped ? 7 - col : col;
      const sq = sq88(file, rank);
      const pc = pos.board[sq];
      const light = (rank + file) % 2 === 1;
      const classes = ['sq', light ? 'light' : 'dark'];
      if (sq === selected) classes.push('selected');
      if (lastMove && (sq === lastMove[0] || sq === lastMove[1])) classes.push('last');
      if (sq === checkSq) classes.push('check');
      const isTarget = targets.includes(sq);
      const h = heat?.[rank * 8 + file] ?? 0;
      const label = heatLabels?.[rank * 8 + file];

      squares.push(
        <div
          key={sq}
          className={classes.join(' ')}
          onClick={() => onSquare(sq)}
          onDragOver={(e) => interactive && e.preventDefault()}
          onDrop={(e) => {
            e.preventDefault();
            if (dragFrom >= 0) onDrop(dragFrom, sq);
            setDragFrom(-1);
          }}
          data-square={sqName(sq)}
        >
          {heat && h !== 0 && (
            <div
              className="heat"
              style={{ background: h > 0 ? `rgba(46, 204, 113, ${Math.min(Math.abs(h), 1) * 0.65})` : `rgba(231, 76, 60, ${Math.min(Math.abs(h), 1) * 0.65})` }}
            />
          )}
          {label && <span className="heat-label">{label}</span>}
          {col === 0 && <span className="coord rank">{rank + 1}</span>}
          {row === 7 && <span className="coord file">{'abcdefgh'[file]}</span>}
          {pc !== 0 && (
            <span
              className={`piece ${colorOf(pc) === 0 ? 'white' : 'black'} ${typeOf(pc) === KING ? 'king' : ''} ${dragFrom === sq ? 'dragging' : ''}`}
              draggable={interactive && colorOf(pc) === pos.side}
              onDragStart={(e) => {
                e.dataTransfer.effectAllowed = 'move';
                setDragFrom(sq);
                onSquare(sq);
              }}
              onDragEnd={() => setDragFrom(-1)}
            >
              {GLYPH[typeOf(pc)]}
            </span>
          )}
          {isTarget && <span className={pc ? 'target capture' : 'target'} />}
        </div>,
      );
    }
  }

  const center = (sq: number) => {
    const f = sqFile(sq);
    const r = sqRank(sq);
    return [(flipped ? 7 - f : f) + 0.5, (flipped ? r : 7 - r) + 0.5];
  };

  return (
    <div className="board">
      {squares}
      <svg className="arrows" viewBox="0 0 8 8">
        <defs>
          {arrows.map((a, i) => (
            <marker key={i} id={`head-${i}`} markerWidth="3" markerHeight="3" refX="1.6" refY="1.5" orient="auto" markerUnits="strokeWidth">
              <path d="M0,0 L3,1.5 L0,3 z" fill={a.color} />
            </marker>
          ))}
        </defs>
        {arrows.map((a, i) => {
          const [x1, y1] = center(a.from);
          const [x2, y2] = center(a.to);
          const len = Math.hypot(x2 - x1, y2 - y1);
          const shorten = 0.35;
          const ex = x2 - ((x2 - x1) / len) * shorten;
          const ey = y2 - ((y2 - y1) / len) * shorten;
          return (
            <g key={i}>
              <line x1={x1} y1={y1} x2={ex} y2={ey} stroke={a.color} strokeWidth={a.width} strokeLinecap="round" markerEnd={`url(#head-${i})`} />
              {a.label && (
                <text x={x2} y={y2 - 0.32} className="arrow-label" textAnchor="middle">
                  {a.label}
                </text>
              )}
            </g>
          );
        })}
      </svg>
    </div>
  );
}
