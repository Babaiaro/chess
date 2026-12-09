# Inside the Chess Engine

A chess engine written from scratch in TypeScript, with a web app that lets you **watch it think**: the moves it is
considering, how deep it is looking, how it scores a position, and which branches of the search tree it throws away.

The engine runs entirely in the browser, with no external chess libraries. Optional online play (accounts, games
against friends, saved games) uses [Supabase](https://supabase.com); without it the app works offline exactly as before.

## Run it

```bash
npm install
npm run dev      # open http://localhost:5173
npm test         # perft + engine tests
npm run build    # production build in dist/
```

## Online play and deployment

**Play online** lets two people play over the internet: one creates a game and sends the link, and moves arrive live
through Supabase Realtime. Players sign in with email and password or join as a guest. Finished games against the
engine are saved for signed-in players, and every game can be reopened in the analysis board.

### 1. Supabase

1. Create a project at [supabase.com](https://supabase.com).
2. In **SQL Editor**, run [`supabase/migrations/20261209000000_online_play.sql`](supabase/migrations/20261209000000_online_play.sql)
   (or `supabase db push` with the Supabase CLI).
3. **Authentication → Sign In / Providers**: keep Email on, and turn on **Allow anonymous sign-ins** for guest play.
4. **Authentication → URL Configuration**: set **Site URL** to your Vercel address and add it under
   **Redirect URLs** as `https://your-app.vercel.app/**` (and `http://localhost:5173/**` for development).
5. **Project Settings → API Keys**: copy the project URL and the **publishable** (or legacy `anon`) key.

### 2. Vercel

1. Import this GitHub repo at [vercel.com/new](https://vercel.com/new). Vercel detects Vite; no settings to change.
2. Add the environment variables `VITE_SUPABASE_URL` and `VITE_SUPABASE_PUBLISHABLE_KEY` (see `.env.example`).
3. Deploy. Every push to `main` deploys again; pull requests get preview links.

For local development, copy `.env.example` to `.env.local` and fill it in.

### How it is secured

Players never write to a live game directly. Each action (create, join, move, resign, draw) is a Postgres function
that checks the caller is a player and that it is their turn; row-level security hides other people's games.
Move legality is checked by both players' apps, not by the database, and there are no clocks yet.

## What you can see

| Tab | What it shows |
|---|---|
| **Search** | Live candidate lines (multi-PV), the iterative-deepening table (depth, best move, score, nodes, branching factor) and counters for every search technique: move-ordering quality, transposition-table hits, null-move cutoffs, late-move reductions, quiescence share. |
| **Evaluation** | The static score split into its terms (material, piece-square tables, pawn structure, mobility, king safety, bishop pair, rooks on open files), the game phase, and board heatmaps for piece placement and square control. |
| **Search tree** | A fully recorded 1–3 ply alpha-beta search. Expand any move to see the replies, the [α, β] window, which move caused a **cutoff**, and how many sibling moves were **skipped** as a result. |
| **Moves & FEN** | Move list in algebraic notation, FEN copy/load, and preset positions. |

Modes: **Play vs engine** (either colour), **Analyze** (you move both sides; the engine analyzes continuously) and
**Engine vs engine**. Arrows on the board show the engine's current top moves.

## How the engine works

```
src/engine/
  position.ts   board, move generation, make/unmake, Zobrist hashing, FEN, SAN
  evaluate.ts   tapered static evaluation with a per-term breakdown
  search.ts     iterative deepening alpha-beta search
  trace.ts      small recorded alpha-beta search for the tree view
  perft.ts      move-generator correctness test
  worker.ts     runs the search in a Web Worker so the UI never freezes
```

- **Board: 0x88.** 128 squares, of which 64 are real. `sq & 0x88` is non-zero exactly when a square is off the board, so
  sliding pieces stop at the edge with one bit test.
- **Moves** are packed into one integer (from, to, promotion, flags). Make/unmake uses a typed-array undo stack.
- **Zobrist hashing** gives every position a 64-bit fingerprint that is updated incrementally. It is used by the
  transposition table and for repetition detection.
- **Search:** negamax alpha-beta with iterative deepening, principal variation search, a 1M-entry transposition table,
  MVV-LVA capture ordering, killer moves, the history heuristic, null-move pruning, late move reductions, check
  extensions and a quiescence search over captures. Multi-PV re-searches the root while excluding the moves already found.
- **Evaluation:** material plus piece-square tables, blended between middlegame and endgame values by game phase. On
  top of that: pawn structure (doubled, isolated, passed), mobility, king pawn shield, bishop pair and rook files.

## Correctness

`npm test` runs **perft**, which counts every legal move sequence to a fixed depth and compares the total with
published reference numbers. It covers five standard test positions, including "Kiwipete", which exercises castling,
en passant and promotions. Further tests check mate finding, tactics, evaluation symmetry, notation and the tree tracer.

Speed: roughly 100–400k nodes per second in the browser, which reaches about 7–9 plies in a few seconds from the
opening.
