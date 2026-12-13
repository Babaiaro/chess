// One Learn tab: a list of openings, defenses, puzzles or concepts, each with a
// button that sets it up on the board.
import 'package:flutter/material.dart';

import '../learn.dart';
import '../theme.dart';

class LearnPanel extends StatelessWidget {
  const LearnPanel({super.key, required this.group, required this.onShow});

  final LearnGroup group;
  final ValueChanged<LearnItem> onShow;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(group.title, style: headingStyle),
        const SizedBox(height: 4),
        Text(group.intro, style: hintStyle),
        const SizedBox(height: 8),
        for (final item in group.items) _LearnCard(item: item, onShow: () => onShow(item)),
      ],
    );
  }
}

class _LearnCard extends StatefulWidget {
  const _LearnCard({required this.item, required this.onShow});

  final LearnItem item;
  final VoidCallback onShow;

  @override
  State<_LearnCard> createState() => _LearnCardState();
}

class _LearnCardState extends State<_LearnCard> {
  bool open = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.line),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
              child: Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text(item.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                if (item.line != null) Text(item.line!, style: mutedStyle),
              ]),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: widget.onShow,
              child: Text(item.play ? 'Try it' : 'Show on board'),
            ),
          ]),
          const SizedBox(height: 4),
          Text(item.about, style: const TextStyle(fontSize: 13.5, height: 1.35)),
          if (item.answer != null) ...[
            TextButton.icon(
              onPressed: () => setState(() => open = !open),
              icon: Icon(open ? Icons.expand_less : Icons.expand_more, size: 18),
              label: Text(item.key != null
                  ? (open ? 'Hide the answer' : 'Show the answer')
                  : (open ? 'Hide' : 'What to look for')),
              style: TextButton.styleFrom(padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
            ),
            if (open) Text(item.answer!, style: hintStyle),
          ],
        ],
      ),
    );
  }
}
