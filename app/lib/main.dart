// Entry point of the Flutter app.
//
// The chess engine itself is written in Java (engine/ at the repository root)
// and runs inside the Android app. The Dart code here is only the user
// interface; it talks to the engine through engine.dart.
import 'package:flutter/material.dart';

import 'appearance.dart';
import 'home.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Restore the saved look before the first frame, so the app doesn't flash the default colours.
  await appearance.load();
  runApp(const InsideChessApp());
}

/// Sets up the theme and opens the main screen. Redraws everything when the appearance changes.
class InsideChessApp extends StatefulWidget {
  const InsideChessApp({super.key});

  @override
  State<InsideChessApp> createState() => _InsideChessAppState();
}

class _InsideChessAppState extends State<InsideChessApp> {
  @override
  void initState() {
    super.initState();
    appearance.addListener(_onAppearance);
  }

  @override
  void dispose() {
    appearance.removeListener(_onAppearance);
    super.dispose();
  }

  void _onAppearance() {
    setState(() {});
    // Many widgets read AppColors directly instead of through the theme, and const widgets
    // are never rebuilt by their parents, so mark every widget for a rebuild (the same thing
    // a hot reload does). It only happens when the user changes a setting.
    void rebuild(Element e) {
      e.markNeedsBuild();
      e.visitChildren(rebuild);
    }

    (context as Element).visitChildren(rebuild);
  }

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
