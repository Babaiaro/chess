// Entry point of the Flutter app.
//
// The chess engine itself is written in Java (engine/ at the repository root)
// and runs inside the Android app. The Dart code here is only the user
// interface; it talks to the engine through engine.dart.
import 'package:flutter/material.dart';

import 'home.dart';
import 'theme.dart';

void main() => runApp(const InsideChessApp());

/// Sets up the dark theme and opens the main screen.
class InsideChessApp extends StatelessWidget {
  const InsideChessApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Inside the Chess Engine',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: const HomePage(),
    );
  }
}
