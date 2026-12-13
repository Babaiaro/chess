// Content for the Learn tabs. Each item can be shown on the board:
//  - `moves` (UCI, from the start position) for openings and defenses
//  - `fen` for a position that shows a tactic or a concept
// `key` is the winning first move (UCI). tests/learn.test.ts checks that every move is legal
// and that the engine agrees with every `key`.

export interface LearnItem {
  name: string;
  /** The moves as people write them, shown next to the name. */
  line?: string;
  about: string;
  moves?: string[];
  fen?: string;
  /** For puzzles: the first move of the solution, in UCI. */
  key?: string;
  /** For puzzles: the solution in words, hidden until asked for. */
  answer?: string;
  /** 'play': you play the side to move against the engine. 'analyze' (default): you move both sides. */
  how?: 'play' | 'analyze';
}

export interface LearnGroup {
  id: 'openings' | 'defenses' | 'tactics' | 'strategy';
  tab: string;
  title: string;
  intro: string;
  items: LearnItem[];
}

export const LEARN: LearnGroup[] = [
  {
    id: 'openings',
    tab: 'Openings',
    title: 'Popular openings (for White)',
    intro: 'Press "Show on board" to play the moves. The engine then analyzes the position, and you can keep moving both sides.',
    items: [
      {
        name: 'Italian Game',
        line: '1.e4 e5 2.Nf3 Nc6 3.Bc4',
        about: "Classic, easy-to-learn development aiming quickly at the center and Black's weak f7 square.",
        moves: ['e2e4', 'e7e5', 'g1f3', 'b8c6', 'f1c4'],
      },
      {
        name: 'Ruy Lopez',
        line: '1.e4 e5 2.Nf3 Nc6 3.Bb5',
        about: "One of the deepest, most respected openings in chess, putting long-term pressure on Black's center.",
        moves: ['e2e4', 'e7e5', 'g1f3', 'b8c6', 'f1b5'],
      },
      {
        name: "Queen's Gambit",
        line: '1.d4 d5 2.c4',
        about: 'Offers a flank pawn to gain central control; leads to rich strategic games.',
        moves: ['d2d4', 'd7d5', 'c2c4'],
      },
      {
        name: 'London System',
        line: '1.d4 d5 2.Bf4 Nf6 3.e3',
        about: 'A solid, repeatable setup (d4, Bf4, e3) you can play against almost anything Black tries.',
        moves: ['d2d4', 'd7d5', 'c1f4', 'g8f6', 'e2e3'],
      },
      {
        name: 'English Opening',
        line: '1.c4',
        about: 'A flexible flank opening that controls d5 from the side and often transposes into 1.d4 setups.',
        moves: ['c2c4'],
      },
      {
        name: 'Vienna Game',
        line: '1.e4 e5 2.Nc3',
        about: 'A solid alternative to the Italian that prepares an aggressive f4 pawn push.',
        moves: ['e2e4', 'e7e5', 'b1c3'],
      },
    ],
  },
  {
    id: 'defenses',
    tab: 'Defenses',
    title: 'Popular defenses (for Black)',
    intro: 'Press "Show on board" to play the moves. Flip the board to see it from Black\'s side.',
    items: [
      {
        name: 'Sicilian Defense',
        line: '1.e4 c5',
        about: 'The most popular, aggressive response to 1.e4, creating asymmetrical positions where Black fights for counterattacks.',
        moves: ['e2e4', 'c7c5'],
      },
      {
        name: 'Caro-Kann Defense',
        line: '1.e4 c6',
        about: 'Solid and reliable, aiming for a strong pawn structure without blocking in your light-squared bishop.',
        moves: ['e2e4', 'c7c6'],
      },
      {
        name: 'French Defense',
        line: '1.e4 e6',
        about: "Resilient and counterattacking, leading to locked pawn chains where Black attacks White's base.",
        moves: ['e2e4', 'e7e6'],
      },
      {
        name: "Queen's Gambit Declined",
        line: '1.d4 d5 2.c4 e6',
        about: 'Classical, rock-solid defense against 1.d4.',
        moves: ['d2d4', 'd7d5', 'c2c4', 'e7e6'],
      },
      {
        name: "King's Indian Defense",
        line: '1.d4 Nf6 2.c4 g6',
        about: 'Hypermodern defense where Black lets White take the center early, then strikes back with sharp kingside attacks.',
        moves: ['d2d4', 'g8f6', 'c2c4', 'g7g6'],
      },
      {
        name: 'Nimzo-Indian Defense',
        line: '1.d4 Nf6 2.c4 e6 3.Nc3 Bb4',
        about: "Flexible, high-level defense that pins White's knight and fights for control of e4.",
        moves: ['d2d4', 'g8f6', 'c2c4', 'e7e6', 'b1c3', 'f8b4'],
      },
    ],
  },
  {
    id: 'tactics',
    tab: 'Tactics',
    title: 'Essential tactics (patterns to spot)',
    intro: 'Each puzzle puts the pattern on the board. You play White against the engine: find the move, then check the answer.',
    items: [
      {
        name: 'Fork',
        about: 'One piece (often a knight or pawn) attacks two or more enemy pieces at once.',
        fen: 'r3k3/8/8/1N6/8/8/8/4K3 w - - 0 1',
        key: 'b5c7',
        answer: 'Nc7+ checks the king and attacks the rook on a8 at the same time. After the king moves, Nxa8.',
        how: 'play',
      },
      {
        name: 'Pin',
        about: 'An attacking piece traps a defender in front of a more valuable piece (or the king).',
        fen: '7k/8/8/B3r3/8/8/8/6K1 w - - 0 1',
        key: 'a5c3',
        answer: 'Bc3 pins the rook to the king on h8. A rook cannot move along a diagonal, so it is lost: Bxe5+ next.',
        how: 'play',
      },
      {
        name: 'Skewer',
        about: 'The reverse of a pin: a high-value piece is attacked and forced to move, exposing a piece behind it.',
        fen: '8/8/3k2q1/8/8/8/8/R6K w - - 0 1',
        key: 'a1a6',
        answer: 'Ra6+ checks the king along the 6th rank. Once the king steps away, Rxg6 takes the queen behind it.',
        how: 'play',
      },
      {
        name: 'Discovered attack / check',
        about: 'Moving one piece uncovers an attack from a bishop, rook, or queen behind it.',
        fen: '8/4k1q1/8/8/3N4/8/1B6/7K w - - 0 1',
        key: 'd4f5',
        answer: 'Nf5+ checks the king and uncovers the bishop on b2, which now attacks the queen on g7. Black must deal with the check, then Bxg7.',
        how: 'play',
      },
      {
        name: 'Back-rank mate',
        about: "Delivering checkmate on the first or eighth rank when the enemy king is trapped behind its own pawns.",
        fen: '6k1/5ppp/8/8/8/8/5PPP/4R1K1 w - - 0 1',
        key: 'e1e8',
        answer: 'Re8#. The king cannot escape because its own pawns on f7, g7 and h7 block every square.',
        how: 'play',
      },
      {
        name: 'Removal of the defender',
        about: "Capturing or chasing away the key piece protecting an opponent's square or piece.",
        fen: '6k1/6p1/5n2/3b2B1/8/8/8/3R2K1 w - - 0 1',
        key: 'g5f6',
        answer: 'Bxf6 removes the knight that defends the bishop on d5. After gxf6, Rxd5 wins the bishop.',
        how: 'play',
      },
    ],
  },
  {
    id: 'strategy',
    tab: 'Strategy & Endgame',
    title: 'Core strategic & endgame concepts',
    intro: 'Each example sets up a position that shows the idea. The engine analyzes it, and you can try the moves yourself.',
    items: [
      {
        name: 'Pawn structures',
        about: 'Understanding isolated pawns, doubled pawns, passed pawns, and pawn chains.',
        fen: '4k3/p4ppp/8/8/3P4/5P2/PP3P1P/4K3 w - - 0 1',
        answer: "White's d4 pawn is isolated (no white pawns on the c- or e-file) and passed (no black pawn can stop it). The f2 and f3 pawns are doubled.",
      },
      {
        name: 'Outposts',
        about: 'Strong squares (usually in the center) where your knight cannot be chased away by enemy pawns.',
        fen: 'r4rk1/pp3ppp/3p4/3Np3/4P3/8/PPP2PPP/R4RK1 w - - 0 1',
        answer: 'The knight on d5 is on an outpost: Black has no c- or e-pawn that could ever attack it.',
      },
      {
        name: 'Open & semi-open files',
        about: "Placing rooks on columns with no pawns (or only enemy pawns) to infiltrate the opponent's camp.",
        fen: '2r3k1/pp3ppp/8/8/8/8/PP3PPP/3R2K1 w - - 0 1',
        answer: 'The d-file has no pawns on it. Rd7 puts the rook on the 7th rank, where it attacks the pawns on b7 and f7.',
      },
      {
        name: 'Opposition & king activity',
        about: 'Using your king actively in the endgame to escort passed pawns to promotion.',
        fen: '4k3/8/4K3/4P3/8/8/8/8 w - - 0 1',
        answer: 'Kd6! keeps the kings facing each other. After Kd8, e6 Ke8, e7 the pawn promotes, because White\'s king controls the squares in front of it.',
      },
      {
        name: 'Basic checkmate: Queen + King',
        about: 'Use the queen to box the king in toward the edge, then bring your king up to help deliver mate.',
        fen: '8/8/8/4k3/8/8/8/3QK3 w - - 0 1',
        how: 'play',
      },
      {
        name: 'Basic checkmate: Rook + King',
        about: 'Cut the king off with the rook, use your king to take away squares, and push it to the edge.',
        fen: '8/8/8/4k3/8/8/8/R3K3 w - - 0 1',
        how: 'play',
      },
      {
        name: 'Basic checkmate: Two Rooks + King',
        about: 'The "ladder": the rooks take turns checking and cutting off one rank at a time until the king reaches the edge.',
        fen: '8/8/8/4k3/8/8/8/R3K2R w - - 0 1',
        how: 'play',
      },
    ],
  },
];
