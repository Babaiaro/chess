// Small widgets shared by the tabs: headings, tables, segmented buttons and tags.
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

import '../theme.dart';

/// A heading inside a tab, with space above it.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 4),
        child: Text(text, style: headingStyle),
      );
}

/// "Label value" pair with a bold label, as used in the search header.
class KeyValue extends StatelessWidget {
  const KeyValue(this.label, this.value, {super.key});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Text.rich(TextSpan(children: [
        TextSpan(text: '$label ', style: const TextStyle(fontWeight: FontWeight.w700)),
        TextSpan(text: value),
      ]));
}

/// A muted column heading for the tables in the tabs.
class TableHeader extends StatelessWidget {
  const TableHeader(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Text(text, style: const TextStyle(color: AppColors.muted, fontSize: 12, fontWeight: FontWeight.w600)),
      );
}

/// A table cell. Uses fixed-width digits so numbers line up in columns.
class TableText extends StatelessWidget {
  const TableText(this.text, {super.key, this.muted = false, this.color});

  final String text;
  final bool muted;
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 13,
            color: color ?? (muted ? AppColors.muted : AppColors.text),
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      );
}

/// A row of buttons where exactly one is active (mode, tab or view pickers).
class Segmented<T> extends StatelessWidget {
  const Segmented({super.key, required this.options, required this.value, required this.onChanged});

  final List<(T, String)> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        for (final (v, label) in options)
          InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: () => onChanged(v),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: v == value ? AppColors.accent : AppColors.panel,
                border: Border.all(color: v == value ? AppColors.accent : AppColors.line),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: v == value ? const Color(0xFF1A1300) : AppColors.text,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Small coloured label, e.g. "cutoff" or "skipped" in the search tree.
class Tag extends StatelessWidget {
  const Tag(this.text, this.color, {super.key});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(
          color: color.withAlpha(40),
          border: Border.all(color: color.withAlpha(140)),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(text, style: TextStyle(fontSize: 11.5, color: color, fontWeight: FontWeight.w600)),
      );
}
