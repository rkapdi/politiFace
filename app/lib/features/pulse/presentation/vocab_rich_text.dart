// lib/features/pulse/presentation/vocab_rich_text.dart
//
// Text with Atlas vocabulary terms rendered as tappable spans. Tapping a
// term opens a bottom sheet with the existing cited definition; no new
// content is authored here. Matching is whole-word, case-insensitive,
// longest term first, first occurrence per term only.
//
// A linked term is heavier and has a dotted underline, so it reads as
// tappable without a second colour.

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/haptics/pf_haptics.dart';
import '../../../core/reports/content_report.dart';
import '../../atlas/data/atlas_reference_loader.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../../shared/widgets/report_problem_button.dart';

class VocabRichText extends StatefulWidget {
  const VocabRichText({
    required this.text,
    required this.terms,
    super.key,
    this.style,
  });

  final String text;
  final List<CivicTerm> terms;
  final TextStyle? style;

  @override
  State<VocabRichText> createState() => _VocabRichTextState();
}

class _TermMatch {
  const _TermMatch(this.start, this.end, this.term);

  final int start;
  final int end;
  final CivicTerm term;
}

class _VocabRichTextState extends State<VocabRichText> {
  final List<TapGestureRecognizer> _recognizers = [];

  void _disposeRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  List<_TermMatch> _matches() {
    final sorted = [...widget.terms]
      ..sort((a, b) => b.term.length.compareTo(a.term.length));
    final claimed = <_TermMatch>[];
    for (final term in sorted) {
      if (term.term.trim().isEmpty) continue;
      final pattern = RegExp(
        '\\b${RegExp.escape(term.term)}\\b',
        caseSensitive: false,
      );
      final match = pattern.firstMatch(widget.text);
      if (match == null) continue;
      final overlaps =
          claimed.any((c) => match.start < c.end && match.end > c.start);
      if (overlaps) continue;
      claimed.add(_TermMatch(match.start, match.end, term));
    }
    claimed.sort((a, b) => a.start.compareTo(b.start));
    return claimed;
  }

  void _showTerm(CivicTerm term) {
    PfHaptics.select();
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) {
        final theme = Theme.of(context);
        final c = context.pf;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              PfSpace.page,
              PfSpace.xs,
              PfSpace.page,
              PfSpace.xl,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child:
                            Text(term.term, style: theme.textTheme.titleLarge),
                      ),
                    ),
                    ReportProblemButton(
                      target: ContentReportTarget(
                        type: ReportContentType.vocabulary,
                        id: term.id,
                        surface: 'vocab_sheet',
                        version: contentHash([term.term, term.definition]),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: PfSpace.sm),
                Text(term.definition, style: theme.textTheme.bodyLarge),
                const SizedBox(height: PfSpace.sm),
                Semantics(
                  link: true,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(PfRadius.sm),
                    onTap: () => launchUrl(
                      Uri.parse(term.citation),
                      mode: LaunchMode.externalApplication,
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 44),
                      child: Row(
                        children: [
                          Icon(Icons.link_rounded, size: 16, color: c.ink2),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Source: ${Uri.parse(term.citation).host}',
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: c.ink,
                                decoration: TextDecoration.underline,
                                decorationColor: c.fieldLine,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    _disposeRecognizers();
    final theme = Theme.of(context);
    final c = context.pf;
    final style = widget.style ?? theme.textTheme.bodyLarge;
    final matches = _matches();

    final spans = <TextSpan>[];
    var cursor = 0;
    for (final m in matches) {
      if (m.start > cursor) {
        spans.add(TextSpan(text: widget.text.substring(cursor, m.start)));
      }
      final recognizer = TapGestureRecognizer()
        ..onTap = () => _showTerm(m.term);
      _recognizers.add(recognizer);
      spans.add(
        TextSpan(
          text: widget.text.substring(m.start, m.end),
          style: (style ?? const TextStyle()).copyWith(
            color: c.ink,
            fontWeight: FontWeight.w700,
            decoration: TextDecoration.underline,
            decorationStyle: TextDecorationStyle.dotted,
            decorationColor: c.ink,
          ),
          recognizer: recognizer,
          semanticsLabel: '${m.term.term}, tap for definition',
        ),
      );
      cursor = m.end;
    }
    if (cursor < widget.text.length) {
      spans.add(TextSpan(text: widget.text.substring(cursor)));
    }

    return Text.rich(TextSpan(style: style, children: spans));
  }
}
