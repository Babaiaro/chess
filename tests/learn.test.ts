import { describe, expect, it } from 'vitest';
import { Position, START_FEN, moveToUci } from '../src/engine/position';
import { Searcher } from '../src/engine/search';
import { LEARN } from '../src/ui/learn';

const items = LEARN.flatMap((g) => g.items.map((it) => ({ group: g.id, ...it })));

describe('learn tabs', () => {
  it('has the four tabs in order', () => {
    expect(LEARN.map((g) => g.tab)).toEqual(['Openings', 'Defenses', 'Tactics', 'Strategy & Endgame']);
  });

  for (const it_ of items) {
    it(`${it_.name}: position and moves are legal`, () => {
      const p = Position.fromFen(it_.fen ?? START_FEN);
      expect(p.legalMoves().length).toBeGreaterThan(0);
      for (const u of it_.moves ?? []) {
        const m = p.parseUci(u);
        expect(m, `${u} is legal`).not.toBe(0);
        p.makeMove(m);
      }
      if (it_.key) expect(p.parseUci(it_.key), `${it_.key} is legal`).not.toBe(0);
    });
  }

  for (const it_ of items.filter((i) => i.key)) {
    it(`${it_.name}: engine agrees the key move ${it_.key} is best`, () => {
      const pos = Position.fromFen(it_.fen!);
      const r = new Searcher().search(pos, { maxDepth: 6, timeMs: 5000, multiPV: 1 });
      expect(moveToUci(r.bestMove)).toBe(it_.key);
    });
  }
});
