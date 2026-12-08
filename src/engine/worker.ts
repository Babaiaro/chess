/// <reference lib="webworker" />
// Runs the engine off the main thread so the board stays responsive.
import { Position, moveToUci } from './position';
import { Searcher, pvToSan, type SearchInfo } from './search';

export interface SearchRequest {
  type: 'search';
  id: number;
  fen: string;
  moves: string[]; // UCI moves played from `fen` (needed for repetition detection)
  maxDepth: number;
  timeMs: number;
  multiPV: number;
}

export interface WireLine { score: number; mate: number | null; pv: string[]; san: string[] }
export interface WireInfo extends Omit<SearchInfo, 'lines'> { lines: WireLine[] }

export type WorkerMessage =
  | { type: 'info'; id: number; info: WireInfo }
  | { type: 'done'; id: number; bestMove: string | null; info: WireInfo | null };

const searcher = new Searcher();

function toWire(pos: Position, info: SearchInfo): WireInfo {
  return {
    ...info,
    lines: info.lines.map((l) => ({ score: l.score, mate: l.mate, pv: l.pv.map(moveToUci), san: pvToSan(pos, l.pv) })),
  };
}

self.onmessage = (e: MessageEvent<SearchRequest | { type: 'clear' }>) => {
  const msg = e.data;
  if (msg.type === 'clear') {
    searcher.clear();
    return;
  }
  const pos = Position.fromFen(msg.fen);
  for (const u of msg.moves) {
    const m = pos.parseUci(u);
    if (!m) break;
    pos.makeMove(m);
  }
  const root = pos.clone();
  const result = searcher.search(pos, {
    maxDepth: msg.maxDepth,
    timeMs: msg.timeMs,
    multiPV: msg.multiPV,
    onInfo: (info) => postMessage({ type: 'info', id: msg.id, info: toWire(root, info) } satisfies WorkerMessage),
  });
  postMessage({
    type: 'done',
    id: msg.id,
    bestMove: result.bestMove ? moveToUci(result.bestMove) : null,
    info: result.info ? toWire(root, result.info) : null,
  } satisfies WorkerMessage);
};
