/**
 * A small, fully recorded alpha-beta search for the "Search tree" view.
 *
 * The real engine (search.ts) is far too fast and large to show node by node,
 * so this runs plain alpha-beta (captures ordered first, no TT, no pruning
 * tricks, static evaluation at the leaves) and keeps every node. It shows the
 * core idea: once a move is good enough to "refute" the opponent's choice,
 * the remaining siblings are skipped (a beta cutoff).
 */
import { evaluate, PIECE_VALUE } from './evaluate';
import { FLAG_EP, PAWN, Position, moveFlags, moveTo, movePromo, typeOf } from './position';
import { MATE } from './search';

export type Outcome = 'new best' | 'cutoff' | 'not better' | 'unexplored';

export interface TraceNode {
  id: number;
  san: string;
  /** Value of this move for the player who played it (higher = better for them). */
  value: number;
  /** The window [alpha, beta] of the parent when this move was tried, from the mover's view. */
  alpha: number;
  beta: number;
  outcome: Outcome;
  /** Number of sibling moves skipped because this move caused a cutoff. */
  skipped: number;
  leaf: boolean;
  children: TraceNode[];
}

export interface TraceResult {
  children: TraceNode[];
  nodes: number;
  truncated: boolean;
  bestSan: string;
  score: number;
}

export function traceSearch(pos: Position, depth: number, maxNodes = 6000): TraceResult {
  let nodes = 0;
  let truncated = false;
  let nextId = 0;

  // returns [score from side-to-move view, recorded children]
  function ab(depthLeft: number, alpha: number, beta: number, ply: number): [number, TraceNode[]] {
    nodes++;
    if (depthLeft === 0 || nodes >= maxNodes) {
      if (depthLeft > 0) truncated = true;
      return [evaluate(pos), []];
    }
    const legal = pos.legalMoves();
    if (legal.length === 0) return [pos.inCheck() ? -MATE + ply : 0, []];

    // order captures first (most valuable victim)
    const victim = (m: number) => (moveFlags(m) & FLAG_EP ? PAWN : typeOf(pos.board[moveTo(m)]));
    legal.sort((a, b) => PIECE_VALUE[victim(b)] + PIECE_VALUE[movePromo(b)] - PIECE_VALUE[victim(a)] - PIECE_VALUE[movePromo(a)]);
    const sans = legal.map((m) => pos.toSan(m, legal));

    const kids: TraceNode[] = [];
    let best = -Infinity;
    for (let i = 0; i < legal.length; i++) {
      const a0 = alpha;
      pos.makeMove(legal[i]);
      const [childScore, grand] = ab(depthLeft - 1, -beta, -alpha, ply + 1);
      pos.unmakeMove();
      const value = -childScore;
      const node: TraceNode = {
        id: nextId++, san: sans[i], value, alpha: a0, beta, outcome: 'not better',
        skipped: 0, leaf: depthLeft === 1 || grand.length === 0, children: grand,
      };
      kids.push(node);
      if (value > best) best = value;
      if (value > alpha) {
        alpha = value;
        node.outcome = 'new best';
      }
      if (alpha >= beta) {
        node.outcome = 'cutoff';
        node.skipped = legal.length - i - 1;
        for (let j = i + 1; j < legal.length; j++)
          kids.push({ id: nextId++, san: sans[j], value: NaN, alpha, beta, outcome: 'unexplored', skipped: 0, leaf: true, children: [] });
        break;
      }
    }
    return [best, kids];
  }

  const [score, children] = ab(depth, -Infinity, Infinity, 0);
  const best = children.filter((c) => c.outcome === 'new best').pop();
  return { children, nodes, truncated, bestSan: best?.san ?? '', score };
}
