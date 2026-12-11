# Inside the Chess Engine

A chess engine written from scratch in **Java**, with a **Flutter** app that lets you **watch it think**: the moves it
is considering, how deep it is looking, how it scores a position, and which branches of the search tree it throws away.

Everything runs on the device. There are no servers and no external chess libraries.

```
engine/   the chess engine: plain Java, no dependencies (also runs on a desktop JVM)
app/      the Flutter app (Android); its MainActivity.java runs the engine
```

## Run it

You need the [Flutter SDK](https://docs.flutter.dev/get-started/install) with the Android toolchain, and an Android
device or emulator.

```bash
cd app
flutter pub get
flutter run           # debug build
flutter run --release # much faster engine
flutter test          # Dart unit tests
```

The Android build compiles `engine/src/main/java` straight into the app (see `app/android/app/build.gradle`). If
Flutter complains about missing Android project files, run `flutter create --platforms=android .` inside `app/`. It
adds missing files and leaves the existing ones alone.

Engine tests need only a JDK (11 or newer):

```bash
engine/test.sh        # perft + search, evaluation, notation, tree tracer and app-bridge tests
```

## What you can see

| Tab | What it shows |
|---|---|
| **Search** | Live candidate lines (multi-PV), the iterative-deepening table (depth, best move, score, nodes, branching factor) and counters for every search technique: move-ordering quality, transposition-table hits, null-move cutoffs, late-move reductions, quiescence share. |
| **Evaluation** | The static score split into its terms (material, piece-square tables, pawn structure, mobility, king safety, bishop pair, rooks on open files), the game phase, and board heatmaps for piece placement and square control. |
| **Search tree** | A fully recorded 1–3 ply alpha-beta search. Expand any move to see the replies, the [α, β] window, which move caused a **cutoff**, and how many sibling moves were **skipped** as a result. |
| **Moves & FEN** | Move list in algebraic notation, FEN copy/load, and preset positions. |

Modes: **Play vs engine** (either colour), **Analyze** (you move both sides; the engine analyzes continuously) and
**Engine vs engine**. Arrows on the board show the engine's current top moves. Move by tapping or dragging pieces.

### Learn

The **Learn** button opens lessons grouped by type: **Openings**, **Tactics**, **Checkmates**, **Endgames** and
**Strategy**, plus combinations from famous games by Tal, Fischer, Morphy and Anderssen, grouped as **Sacrifices**,
**Queen sacrifices** and **Discovered attacks**. Those start from the real game position, and you find the master's moves. In each lesson you find the moves yourself on the board. A wrong move isn't played, **Hint** highlights the
piece to move (press again to see the move), and after each right move you get an explanation and the opponent's reply.

Lessons are plain data in `app/assets/lessons.json`. To add one, add an entry with a `type`, a start `fen` and a list of
`steps` (`prompt`, `move` in UCI, optional `also` for equally good moves, `reply`, `explain`; `mate: true` accepts any
checkmate; `best: true` asks the engine tests to confirm it's the engine's choice too). A new type only needs an entry in
`types`. For a position from a real game, give the game's moves so far in `setup` (UCI) and the players in `game`.

## How it fits together

```
Flutter UI (Dart)                    Android (Java)
lib/home.dart ── MethodChannel ───▶  MainActivity.java ──▶ EngineApi.describe / trace / startSearch
lib/engine.dart ◀── EventChannel ──  search "info" and "done" events (streamed from the engine thread)
```

The Dart side holds no chess rules: it sends the start FEN plus the moves played, and the engine answers with the
board, legal moves, notation, game status and evaluation. Searches run on their own thread in Java and stream progress
back to the UI, so the board never freezes.

## How the engine works

```
engine/src/main/java/com/insidechess/engine/
  Position.java   board, move generation, make/unmake, Zobrist hashing, FEN, SAN
  Evaluate.java   tapered static evaluation with a per-term breakdown
  Search.java     iterative deepening alpha-beta search
  Trace.java      small recorded alpha-beta search for the tree view
  Perft.java      move-generator correctness test
  EngineApi.java  the app-facing API (plain maps and lists, runs searches on a background thread)
```

- **Board: 0x88.** 128 squares, of which 64 are real. `sq & 0x88` is non-zero exactly when a square is off the board, so
  sliding pieces stop at the edge with one bit test.
- **Moves** are packed into one `int` (from, to, promotion, flags). Make/unmake uses array-based undo stacks, so no
  objects are allocated per move.
- **Zobrist hashing** gives every position a 64-bit fingerprint that is updated incrementally. It is used by the
  transposition table and for repetition detection.
- **Search:** negamax alpha-beta with iterative deepening, principal variation search, a 1M-entry transposition table,
  MVV-LVA capture ordering, killer moves, the history heuristic, null-move pruning, late move reductions, check
  extensions and a quiescence search over captures. Multi-PV re-searches the root while excluding the moves already found.
- **Evaluation:** material plus piece-square tables, blended between middlegame and endgame values by game phase. On
  top of that: pawn structure (doubled, isolated, passed), mobility, king pawn shield, bishop pair and rook files.

## Correctness

`engine/test.sh` runs **perft**, which counts every legal move sequence to a fixed depth and compares the total with
published reference numbers. It covers five standard test positions, including "Kiwipete", which exercises castling,
en passant and promotions. Further tests check mate finding, tactics, evaluation symmetry, notation, the tree tracer,
and the app bridge (position description, streaming search, stopping). It then plays through every lesson in
`app/assets/lessons.json` and fails if a move is illegal, a "mate" isn't checkmate, or a `best` move isn't what the
engine would play.
