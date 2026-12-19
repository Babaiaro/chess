// How the app looks: light or dark colours, the board's colours, the piece
// style and a few board display options. The user picks them in the
// Appearance dialog (appearance_dialog.dart); they are saved on the device and
// restored the next time the app starts.
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One set of board colours.
class BoardTheme {
  const BoardTheme(this.id, this.name, this.light, this.dark);

  /// Stored in the saved settings; never change an existing id.
  final String id;
  final String name;
  final Color light;
  final Color dark;
}

const boardThemes = [
  BoardTheme('green', 'Green', Color(0xFFE8E2D0), Color(0xFF7D9A76)),
  BoardTheme('brown', 'Wood', Color(0xFFF0D9B5), Color(0xFFB58863)),
  BoardTheme('blue', 'Blue', Color(0xFFDEE3E6), Color(0xFF8CA2AD)),
  BoardTheme('slate', 'Slate', Color(0xFFD5D9DF), Color(0xFF6E7B8D)),
  BoardTheme('purple', 'Purple', Color(0xFFE7E1EF), Color(0xFF9A7FB5)),
  BoardTheme('coral', 'Coral', Color(0xFFF3E6DC), Color(0xFFCF8B70)),
];

BoardTheme boardThemeById(String id) => boardThemes.firstWhere((t) => t.id == id, orElse: () => boardThemes.first);

/// How the pieces are drawn (see PieceGlyph in board.dart).
enum PieceStyle {
  /// Solid shapes for both sides, each with an outline.
  classic('Classic'),

  /// Like a printed diagram: White's pieces are white with black outlines.
  diagram('Diagram'),

  /// A disc with the piece's letter (K, Q, R, B, N, P).
  letters('Letters');

  const PieceStyle(this.label);
  final String label;
}

/// The user's appearance choices. Listen to it to redraw when they change.
class Appearance extends ChangeNotifier {
  bool _dark = true;
  String _boardId = boardThemes.first.id;
  PieceStyle _pieces = PieceStyle.classic;
  bool _coordinates = true;
  bool _legalMoves = true;
  bool _lastMove = true;

  SharedPreferences? _prefs;

  /// Dark app colours (true) or light ones.
  bool get dark => _dark;
  set dark(bool v) => _set(() => _dark = v);

  BoardTheme get board => boardThemeById(_boardId);
  set board(BoardTheme t) => _set(() => _boardId = t.id);

  PieceStyle get pieces => _pieces;
  set pieces(PieceStyle s) => _set(() => _pieces = s);

  /// Show the files and ranks (a–h, 1–8) along the board's edges.
  bool get coordinates => _coordinates;
  set coordinates(bool v) => _set(() => _coordinates = v);

  /// Mark the squares the picked-up piece can move to.
  bool get legalMoves => _legalMoves;
  set legalMoves(bool v) => _set(() => _legalMoves = v);

  /// Highlight the from and to squares of the last move.
  bool get lastMove => _lastMove;
  set lastMove(bool v) => _set(() => _lastMove = v);

  void _set(VoidCallback change) {
    change();
    notifyListeners();
    _save();
  }

  /// Back to how the app looked out of the box.
  void reset() {
    _dark = true;
    _boardId = boardThemes.first.id;
    _pieces = PieceStyle.classic;
    _coordinates = _legalMoves = _lastMove = true;
    notifyListeners();
    _save();
  }

  /// Reads the saved choices. Missing or unknown values keep their defaults.
  Future<void> load() async {
    try {
      final p = _prefs = await SharedPreferences.getInstance();
      _dark = p.getBool('appearance.dark') ?? _dark;
      _boardId = boardThemeById(p.getString('appearance.board') ?? _boardId).id;
      _pieces = PieceStyle.values.asNameMap()[p.getString('appearance.pieces')] ?? _pieces;
      _coordinates = p.getBool('appearance.coordinates') ?? _coordinates;
      _legalMoves = p.getBool('appearance.legalMoves') ?? _legalMoves;
      _lastMove = p.getBool('appearance.lastMove') ?? _lastMove;
      notifyListeners();
    } catch (_) {
      // No storage (e.g. blocked in the browser): keep the defaults for this session.
    }
  }

  Future<void> _save() async {
    final p = _prefs;
    if (p == null) return;
    await p.setBool('appearance.dark', _dark);
    await p.setString('appearance.board', _boardId);
    await p.setString('appearance.pieces', _pieces.name);
    await p.setBool('appearance.coordinates', _coordinates);
    await p.setBool('appearance.legalMoves', _legalMoves);
    await p.setBool('appearance.lastMove', _lastMove);
  }
}

/// The app's one set of appearance choices.
final appearance = Appearance();
