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

### In a browser

You need Flutter and a JDK (11 or newer). From the repository root:

```bash
./run-web.sh              # builds the web app, then serves it at http://localhost:8080
./run-web.sh --no-build   # restart without rebuilding the Flutter app
```

On Android the engine runs inside the app. In a browser it runs in a small local Java server instead
(`engine/src/server/java/.../WebServer.java`), which serves the web build and answers the same calls over
HTTP. It listens only on this computer. Stop it with Ctrl+C.

### Play a friend online

**Play online** lets two people play each other from different devices. The engine server hosts the
game: it keeps the moves, checks that each one is legal and that it is the sender's turn, and passes
it to the other player.

1. Start the server so other devices can reach it: `HOST=0.0.0.0 ./run-web.sh`. It prints the
   addresses to use, for example `http://192.168.1.20:8080/`.
2. Open the app, choose **Play online**, pick a time control and a colour, and press **Create game**.
   With a clock, White's time starts running when your friend joins, the increment is added after
   each move, and whoever runs out of time loses. The server keeps the official time.
3. Press **Copy invite link** and send it to your friend, or tell them the five-letter game code
   so they can type it under **Play online** and press **Join**.

A friend on the same Wi-Fi can open the printed address. A friend somewhere else can't reach your
computer directly. To play them, put the server behind a tunnel, such as
`cloudflared tunnel --url http://localhost:8080`, `ngrok http 8080` or Tailscale, and send them
the address the tunnel gives you.
Anyone with that address can also use the engine, so stop the server when you're done.
Games are kept in memory only: restarting the server ends them, and reloading the page gives up
your seat. Online play needs the server, so it isn't in the Android app.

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

Modes: **Play vs engine** (either colour), **Play vs yourself** (you move both sides; the engine stays quiet), **Analyze** (you move both sides; the engine analyzes continuously) and
**Engine vs engine**. Arrows on the board show the engine's current top moves. Move by tapping or dragging pieces.

**Appearance** (the palette button next to the title) switches between dark and light colours, and lets you pick
the board colours, the piece style (Classic, Diagram or Letters) and whether to show coordinates, legal-move hints
and the last-move highlight. Your choices are saved on the device.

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
and the app bridge (position description, streaming search, stopping).
