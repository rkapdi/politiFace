import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/haptics/pf_haptics.dart';
import '../../curriculum/domain/curriculum.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../domain/round_state.dart';

/// Briefing phase of the daily round: today's lessons as swipeable readable
/// pages, each on its own panel. The teach step that precedes the cards. No
/// grading, no timer. The last page's button advances to the cards phase
/// via [DailyRoundController.completeBriefing].
class RoundBriefingPhase extends ConsumerStatefulWidget {
  const RoundBriefingPhase({required this.state, super.key});
  final DailyRoundState state;

  @override
  ConsumerState<RoundBriefingPhase> createState() => _RoundBriefingPhaseState();
}

class _RoundBriefingPhaseState extends ConsumerState<RoundBriefingPhase> {
  final _pageController = PageController();
  int _page = 0;

  List<Lesson> get _lessons => widget.state.lessons;
  bool get _onLastPage => _page >= _lessons.length - 1;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _advance() async {
    PfHaptics.tap();
    if (_onLastPage) {
      await ref.read(dailyRoundControllerProvider.notifier).completeBriefing();
      return;
    }
    if (MediaQuery.of(context).disableAnimations) {
      _pageController.jumpToPage(_page + 1);
      return;
    }
    await _pageController.nextPage(
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: PfSpace.page),
          child: Text(
            'Read first · ${_page + 1} of ${_lessons.length}',
            style: theme.textTheme.labelMedium?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        const SizedBox(height: PfSpace.md),
        Expanded(
          child: PageView.builder(
            controller: _pageController,
            itemCount: _lessons.length,
            onPageChanged: (i) => setState(() => _page = i),
            itemBuilder: (context, i) => _LessonPage(lesson: _lessons[i]),
          ),
        ),
        const SizedBox(height: PfSpace.md),
        // The page count above says where you are; the dots only echo it.
        ExcludeSemantics(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < _lessons.length; i++) ...[
                AnimatedContainer(
                  duration: reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 200),
                  width: i == _page ? 20 : 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: i == _page ? c.ink : c.lineStrong,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                if (i != _lessons.length - 1) const SizedBox(width: 6),
              ],
            ],
          ),
        ),
        const SizedBox(height: PfSpace.lg),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              PfSpace.page,
              0,
              PfSpace.page,
              PfSpace.md,
            ),
            child: PfButton(
              label: _onLastPage ? 'Start cards' : 'Next',
              trailingIcon: Icons.arrow_forward_rounded,
              onPressed: _advance,
            ),
          ),
        ),
      ],
    );
  }
}

class _LessonPage extends StatelessWidget {
  const _LessonPage({required this.lesson});
  final Lesson lesson;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: PfSpace.page),
      // Top-aligned so a short lesson is a short panel; a long one fills
      // the page and scrolls inside it.
      child: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: double.infinity,
          child: PfPanel(
            padding: EdgeInsets.zero,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(PfSpace.xl),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const PfPill(
                    label: 'Lesson',
                    icon: Icons.menu_book_outlined,
                  ),
                  const SizedBox(height: PfSpace.lg),
                  Text(lesson.title, style: theme.textTheme.headlineMedium),
                  const SizedBox(height: PfSpace.md),
                  Text(
                    lesson.body,
                    style: theme.textTheme.bodyLarge?.copyWith(height: 1.55),
                  ),
                  if (lesson.source != null) ...[
                    const SizedBox(height: PfSpace.lg),
                    Text(
                      'Source: ${Uri.tryParse(lesson.source!)?.host ?? lesson.source!}',
                      style: theme.textTheme.labelMedium?.copyWith(color: c.ink2),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
