import { useCallback, useEffect, useRef, useState } from 'react';
import type { SearchRequest, WireInfo, WorkerMessage } from '../engine/worker';

export interface EngineSearch {
  fen: string;
  moves: string[];
  side: number;
  maxDepth: number;
  timeMs: number;
  multiPV: number;
}

/**
 * Owns the engine Web Worker. The search is synchronous inside the worker, so
 * "stop" terminates it and starts a fresh one (the engine's memory is lost,
 * which is fine for this app).
 */
export function useEngine() {
  const worker = useRef<Worker | null>(null);
  const currentId = useRef(0);
  const onDone = useRef<((best: string | null, info: WireInfo | null) => void) | null>(null);
  const [thinking, setThinking] = useState(false);
  const [info, setInfo] = useState<WireInfo | null>(null);
  const [depthLog, setDepthLog] = useState<WireInfo[]>([]);
  const [searchSide, setSearchSide] = useState(0);
  const thinkingRef = useRef(false);

  const spawn = useCallback(() => {
    const w = new Worker(new URL('../engine/worker.ts', import.meta.url), { type: 'module' });
    w.onmessage = (e: MessageEvent<WorkerMessage>) => {
      const msg = e.data;
      if (msg.id !== currentId.current) return; // stale result from an old search
      if (msg.type === 'info') {
        setInfo(msg.info);
        setDepthLog((log) => [...log, msg.info]);
      } else {
        if (msg.info) setInfo(msg.info);
        thinkingRef.current = false;
        setThinking(false);
        const cb = onDone.current;
        onDone.current = null;
        cb?.(msg.bestMove, msg.info);
      }
    };
    worker.current = w;
  }, []);

  useEffect(() => {
    spawn();
    return () => worker.current?.terminate();
  }, [spawn]);

  const stop = useCallback(() => {
    currentId.current++;
    onDone.current = null;
    if (thinkingRef.current) {
      worker.current?.terminate();
      spawn();
    }
    thinkingRef.current = false;
    setThinking(false);
  }, [spawn]);

  const start = useCallback(
    (s: EngineSearch, done?: (best: string | null, info: WireInfo | null) => void) => {
      stop();
      const id = ++currentId.current;
      onDone.current = done ?? null;
      setInfo(null);
      setDepthLog([]);
      setSearchSide(s.side);
      setThinking(true);
      thinkingRef.current = true;
      const req: SearchRequest = { type: 'search', id, fen: s.fen, moves: s.moves, maxDepth: s.maxDepth, timeMs: s.timeMs, multiPV: s.multiPV };
      worker.current!.postMessage(req);
    },
    [stop],
  );

  const reset = useCallback(() => {
    stop();
    setInfo(null);
    setDepthLog([]);
  }, [stop]);

  return { thinking, info, depthLog, searchSide, start, stop, reset };
}
