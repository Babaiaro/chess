import { describe, expect, it } from 'vitest';
import { Position, START_FEN, moveToUci } from '../src/engine/position';
import { Searcher } from '../src/engine/search';
import { evaluate, evaluateDetailed } from '../src/engine/evaluate';
import { traceSearch } from '../src/engine/trace';

const best = (fen: string, depth = 6, timeMs = 5000) => {
  const pos = Position.fromFen(fen);
  const r = new Searcher().search(pos, { maxDepth: depth, timeMs, multiPV: 1 });
  return { move: moveToUci(r.bestMove), info: r.info! };
};

describe('evaluation', () => {
  it('start position is balanced', () => {
    expect(evaluateDetailed(Position.fromFen(START_FEN)).total).toBe(0);
  });
  it('is symmetric (mirror position gives same score for side to move)', () => {
    const a = Position.fromFen('r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3');
    const b = Position.fromFen('rnbqkb1r/pppp1ppp/5n2/4p3/4P3/2N5/PPPP1PPP/R1BQKBNR b KQkq - 2 3');
    expect(evaluate(a)).toBe(evaluate(b));
  });
  it('terms add up to the total', () => {
    const e = evaluateDetailed(Position.fromFen('r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1'));
    expect(e.terms.reduce((s, t) => s + t.white - t.black, 0)).toBe(e.total);
  });
});

describe('search', () => {
  it('finds mate in 1 (back rank)', () => {
    const r = best('6k1/5ppp/8/8/8/8/8/R5K1 w - - 0 1');
    expect(r.move).toBe('a1a8');
    expect(r.info.lines[0].mate).toBe(1);
  });
  it('finds mate in 2', () => {
    // Two-rook ladder: 1. Ra7 (cuts off the 7th rank) ... 2. Rb8#
    const r = best('7k/8/8/8/8/8/R7/1R4K1 w - - 0 1');
    expect(r.info.lines[0].mate).toBe(2);
  });
  it('wins a hanging queen', () => {
    expect(best('rnb1kbnr/pppp1ppp/8/4p1q1/4P3/3P4/PPP2PPP/RNBQKBNR w KQkq - 1 3').move).toBe('c1g5');
  });
  it('avoids stalemating when winning', () => {
    const r = best('7k/8/6Q1/8/8/8/8/6K1 w - - 0 1', 4);
    expect(r.info.lines[0].score).toBeGreaterThan(500);
  });
  it('reports multiple lines with multi-PV', () => {
    const pos = Position.fromFen(START_FEN);
    const r = new Searcher().search(pos, { maxDepth: 3, timeMs: 5000, multiPV: 3 });
    expect(r.info!.lines).toHaveLength(3);
    expect(new Set(r.info!.lines.map((l) => l.pv[0])).size).toBe(3);
    expect(pos.toFen()).toBe(START_FEN);
  });
});

describe('notation', () => {
  it('produces SAN with disambiguation, castling and checks', () => {
    const pos = Position.fromFen('r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1');
    const sans = pos.legalMoves().map((m) => pos.toSan(m));
    expect(sans).toContain('O-O');
    expect(sans).toContain('O-O-O');
    expect(sans).toContain('Rxa8+');
    const p2 = Position.fromFen('6k1/8/8/8/8/8/4K3/R6R w - - 0 1');
    const s2 = p2.legalMoves().map((m) => p2.toSan(m));
    expect(s2).toContain('Rad1');
    expect(s2).toContain('Rhd1');
  });
});

describe('trace', () => {
  it('records cutoffs and agrees on a capture', () => {
    const pos = Position.fromFen('rnb1kbnr/pppp1ppp/8/4p1q1/4P3/3P4/PPP2PPP/RNBQKBNR w KQkq - 1 3');
    const t = traceSearch(pos, 2);
    expect(t.bestSan).toBe('Bxg5');
    expect(t.children.some((c) => c.children.some((g) => g.outcome === 'cutoff'))).toBe(true);
  });
});
