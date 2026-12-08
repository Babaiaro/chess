import { Position } from './position';

/** Counts leaf nodes of the legal move tree to `depth`. The standard move-generator correctness test. */
export function perft(pos: Position, depth: number): number {
  if (depth === 0) return 1;
  let nodes = 0;
  for (const m of pos.generate()) {
    if (!pos.makeMove(m)) continue;
    nodes += depth === 1 ? 1 : perft(pos, depth - 1);
    pos.unmakeMove();
  }
  return nodes;
}
