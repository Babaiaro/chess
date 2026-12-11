// The Learn screen: every lesson, grouped by type (Openings, Tactics, ...),
// with a filter to show one type at a time. Tapping a lesson opens it.
import 'package:flutter/material.dart';

import '../panels/common.dart';
import '../theme.dart';
import 'lesson_page.dart';
import 'lessons.dart';

class LearnPage extends StatefulWidget {
  const LearnPage({super.key});

  @override
  State<LearnPage> createState() => _LearnPageState();
}

class _LearnPageState extends State<LearnPage> {
  final progress = LessonProgress.instance;
  late final Future<LessonBook> _book = LessonBook.load();

  /// The type shown, or null for all of them.
  String? filter;

  @override
  void initState() {
    super.initState();
    progress.addListener(_redraw);
  }

  @override
  void dispose() {
    progress.removeListener(_redraw);
    super.dispose();
  }

  void _redraw() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Learn'), backgroundColor: AppColors.bg),
      body: FutureBuilder<LessonBook>(
        future: _book,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text('Could not load lessons: ${snap.error}'));
          final book = snap.data;
          if (book == null) return const Center(child: CircularProgressIndicator());
          final shown = book.types.where((t) => filter == null || t.id == filter);
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 820),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                children: [
                  Text(
                    '${progress.doneIn(book.lessons)} of ${book.lessons.length} lessons done',
                    style: mutedStyle,
                  ),
                  const SizedBox(height: 10),
                  Segmented<String?>(
                    options: [
                      (null, 'All'),
                      for (final t in book.types) (t.id, t.name),
                    ],
                    value: filter,
                    onChanged: (v) => setState(() => filter = v),
                  ),
                  for (final type in shown) ..._section(book, type),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// A heading for one lesson type, then a card per lesson.
  List<Widget> _section(LessonBook book, LessonType type) {
    final lessons = book.ofType(type.id);
    return [
      const SizedBox(height: 18),
      Row(children: [
        Expanded(child: Text(type.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
        Text('${progress.doneIn(lessons)}/${lessons.length}', style: mutedStyle),
      ]),
      const SizedBox(height: 2),
      Text(type.blurb, style: hintStyle),
      const SizedBox(height: 8),
      for (final lesson in lessons) _LessonCard(lesson: lesson, done: progress.isDone(lesson.id)),
    ];
  }
}

class _LessonCard extends StatelessWidget {
  const _LessonCard({required this.lesson, required this.done});

  final Lesson lesson;
  final bool done;

  @override
  Widget build(BuildContext context) {
    final steps = lesson.steps.length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: AppColors.panel,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => LessonPage(lesson: lesson))),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              border: Border.all(color: done ? AppColors.pos.withAlpha(120) : AppColors.line),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(children: [
              Icon(
                done ? Icons.check_circle : Icons.school_outlined,
                color: done ? AppColors.pos : AppColors.muted,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(lesson.title, style: headingStyle),
                  const SizedBox(height: 2),
                  Text(lesson.summary, style: hintStyle),
                  if (lesson.game case final g?) ...[
                    const SizedBox(height: 4),
                    Text(g.short, style: const TextStyle(color: AppColors.accent, fontSize: 12, fontWeight: FontWeight.w600)),
                  ],
                ]),
              ),
              const SizedBox(width: 8),
              Text(steps == 1 ? '1 move' : '$steps moves', style: mutedStyle),
              const Icon(Icons.chevron_right, color: AppColors.muted),
            ]),
          ),
        ),
      ),
    );
  }
}
