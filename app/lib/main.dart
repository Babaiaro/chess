import 'package:flutter/material.dart';

import 'home.dart';
import 'theme.dart';

void main() => runApp(const InsideChessApp());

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
