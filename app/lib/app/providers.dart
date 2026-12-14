import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthState, Supabase;

import '../core/database/drift/app_database.dart';
import '../core/sync/auth_service.dart';
import '../core/sync/restore_service.dart';
import '../core/sync/supabase_config.dart';
import '../core/sync/sync_engine.dart';
import '../features/atlas/data/branch_info_loader.dart';
import '../features/atlas/data/wikipedia_bio_service.dart';
import '../features/benchmark/data/benchmark_loader.dart';
import '../features/benchmark/domain/benchmark.dart';
import '../features/curriculum/data/chapter_deck_progress.dart';
import '../features/curriculum/data/chapter_progress_service.dart';
import '../features/curriculum/data/content_linker.dart';
import '../features/curriculum/data/curriculum_loader.dart';
import '../features/curriculum/domain/curriculum.dart';
import '../features/government/data/node_unlock_service.dart';
import '../features/profile/data/profile_service.dart';
import '../features/round/application/daily_round_controller.dart';
import '../features/round/data/chapter_content_sampler.dart';
import '../features/round/domain/round_state.dart';
import '../features/session/data/card_review_repository.dart';
import '../features/session/data/pending_session_store.dart';
import '../features/session/domain/fsrs_algorithm.dart';
import 'router.dart';

final databaseProvider = Provider<AppDatabase>((ref) {
  throw UnimplementedError(
    'databaseProvider must be overridden in ProviderScope (set in main.dart).',
  );
});

final fsrsProvider = Provider<FSRS>((ref) => const FSRS());

// ── Backend (optional; absent config = fully offline, exactly like v1) ──────

/// Null when the build carries no backend config or the user is signed out
/// of everything Supabase. All sync features no-op through this null.
final authServiceProvider = Provider<AuthService?>(
  (ref) => SupabaseConfig.isConfigured
      ? AuthService(Supabase.instance.client)
      : null,
);

final authStateProvider = StreamProvider<AuthState>((ref) {
  final auth = ref.watch(authServiceProvider);
  return auth == null ? const Stream.empty() : auth.onAuthStateChange;
});

/// The signed-in user's id, or null. Derived with select() so dependents
/// rebuild only when the IDENTITY changes (sign in, sign out, account
/// switch), never on routine token refreshes. Watching the raw auth stream
/// here once silently replaced an in-progress Mock FCLE mid-exam when the
/// hourly JWT refresh fired.
final authUserIdProvider = Provider<String?>(
  (ref) => ref.watch(
    authStateProvider.select((s) => s.valueOrNull?.session?.user.id),
  ),
);

final syncEngineProvider = Provider<SyncEngine>((ref) {
  // Recreate only when the signed-in identity changes, so isActive
  // reflects the current session without churning on token refreshes.
  ref.watch(authUserIdProvider);
  final transport = SupabaseConfig.isConfigured
      ? SupabaseTransport(Supabase.instance.client)
      : null;
  return SyncEngine(ref.watch(databaseProvider), transport);
});

/// Cross-device restore: pulls server card/app state and merges it locally.
/// Every call no-ops when the build is unconfigured or the user signed out.
final restoreServiceProvider = Provider<RestoreService>(
  (ref) => RestoreService(
    db: ref.watch(databaseProvider),
    api: SupabaseConfig.isConfigured
        ? SupabaseRestoreApi(Supabase.instance.client)
        : null,
    sync: ref.watch(syncEngineProvider),
    loadCurriculum: () => ref.read(curriculumProvider.future),
    ensureProfile: () async =>
        await ref.read(authServiceProvider)?.ensureProfile(),
  ),
);

final profileServiceProvider = Provider<ProfileService>(
  (ref) => ProfileService(ref.watch(databaseProvider)),
);

final cardReviewRepositoryProvider = Provider<CardReviewRepository>(
  (ref) => CardReviewRepository(
    ref.watch(databaseProvider),
    ref.watch(fsrsProvider),
    ref.watch(profileServiceProvider),
    ref.watch(syncEngineProvider),
  ),
);

final profileProvider = FutureProvider<UserProfile>((ref) async {
  // Watching the session controller forces a refetch after every review.
  ref.watch(sessionTickProvider);
  return ref.watch(profileServiceProvider).load();
});

/// Bumped by SessionController after each grade so [profileProvider] refetches.
final sessionTickProvider = StateProvider<int>((ref) => 0);

final nodeUnlockServiceProvider = Provider<NodeUnlockService>(
  (ref) => NodeUnlockService(ref.watch(databaseProvider)),
);

final pendingSessionStoreProvider = Provider<PendingSessionStore>(
  (ref) => PendingSessionStore(ref.watch(databaseProvider)),
);

/// Initial route, set in main() based on the onboarding flag.
final initialRouteProvider = Provider<String>((ref) => '/');

/// Controls MaterialApp.themeMode. With no saved choice the app follows
/// the phone's light or dark setting; the Settings screen can pin it to
/// either and persists the choice.
final themeModeProvider = StateNotifierProvider<ThemeModeNotifier, ThemeMode>(
  (ref) => ThemeModeNotifier(ref.read(databaseProvider)),
);

class ThemeModeNotifier extends StateNotifier<ThemeMode> {
  ThemeModeNotifier(this._db) : super(ThemeMode.system) {
    _load();
  }

  final AppDatabase _db;

  Future<void> _load() async {
    final raw = await _db.metaDao.get('settings.theme_mode');
    switch (raw) {
      case 'light':
        state = ThemeMode.light;
      case 'dark':
        state = ThemeMode.dark;
      default:
        // Nothing saved, or "system": follow the phone.
        state = ThemeMode.system;
    }
  }

  Future<void> set(ThemeMode mode) async {
    state = mode;
    final wire = switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
    await _db.metaDao.set('settings.theme_mode', wire);
  }
}

final routerProvider = Provider<GoRouter>(
  (ref) => buildRouter(initialLocation: ref.read(initialRouteProvider)),
);

// Null = global session (FSRS-driven across all decks).
// Set by NodeDetailScreen before navigating to /session.
final activeSessionDeckIdProvider = StateProvider<String?>((ref) => null);

/// Explicit card list for the next session — takes precedence over deck scope.
/// Set by ChapterInfoSheet's replay CTA (a practice pass over a completed
/// chapter's card pool). Non-due cards load too: the FSRS practice path in
/// CardReviewRepository keeps replays from corrupting the memory model.
final activeSessionCardIdsProvider =
    StateProvider<List<String>?>((ref) => null);

/// Whether the current card's answer is revealed. Resets to false when
/// SessionController advances to the next card.
final cardRevealedProvider = StateProvider<bool>((ref) => false);

// The Learn tab now renders a single OSINT-style progression tree
// (OrgChartMap). The previous Path / System toggle and its provider have
// been retired.

// ── Curriculum (chapter-aware daily round) ──────────────────────────────────

final curriculumLoaderProvider =
    Provider<CurriculumLoader>((_) => CurriculumLoader());

/// Parsed `us_civics.yaml`. Loaded once per app launch; cached for the
/// lifetime of the Riverpod scope.
final curriculumProvider = FutureProvider<Curriculum>(
  (ref) async => ref.watch(curriculumLoaderProvider).load(),
);

/// Parsed national civics-knowledge benchmarks shown at round end.
final benchmarkLoaderProvider =
    Provider<BenchmarkLoader>((_) => BenchmarkLoader());

final benchmarksProvider = FutureProvider<Benchmarks>(
  (ref) async => ref.watch(benchmarkLoaderProvider).load(),
);

final chapterProgressServiceProvider = Provider<ChapterProgressService>(
  (ref) => ChapterProgressService(ref.watch(databaseProvider)),
);

final chapterDeckProgressServiceProvider = Provider<ChapterDeckProgressService>(
  (ref) => ChapterDeckProgressService(ref.watch(databaseProvider)),
);

/// Per-deck progress for one chapter (keyed by chapter id). Refetches
/// when [sessionTickProvider] bumps so grading updates the sheet live.
final chapterDeckProgressProvider = FutureProvider.autoDispose
    .family<List<ChapterDeckProgress>, String>((ref, chapterId) async {
  ref.watch(sessionTickProvider);
  final curriculum = await ref.watch(curriculumProvider.future);
  final chapter = curriculum.chapterById(chapterId);
  if (chapter == null) return const [];
  return ref.watch(chapterDeckProgressServiceProvider).forChapter(chapter);
});

final contentLinkerProvider = Provider<ContentLinker>(
  (ref) => ContentLinker(ref.watch(databaseProvider)),
);

/// The user's current in-progress chapter entry, or null when the season is
/// done. Returns null while [curriculumProvider] is still loading.
///
/// Drives the home-screen "Today's Round: Chapter X · Day Y of Z" CTA.
/// Refetches when [sessionTickProvider] bumps (so completing a round
/// immediately reflects in the UI).
final currentChapterProgressProvider =
    FutureProvider<ChapterProgressEntry?>((ref) async {
  ref.watch(sessionTickProvider);
  final curriculum = await ref.watch(curriculumProvider.future);
  return ref.watch(chapterProgressServiceProvider).currentProgress(curriculum);
});

/// All chapter entries for the active season (in-progress + completed),
/// ordered by start time. Drives the Season Spine widget on home.
final seasonProgressProvider =
    FutureProvider<List<ChapterProgressEntry>>((ref) async {
  ref.watch(sessionTickProvider);
  final curriculum = await ref.watch(curriculumProvider.future);
  return ref
      .watch(chapterProgressServiceProvider)
      .seasonProgress(curriculum.season.id);
});

// ── Atlas branch info (library blurbs) ──────────────────────────────────────

final branchInfoLibraryProvider =
    FutureProvider<BranchInfoLibrary>((ref) => BranchInfoLoader().load());

// ── Wikipedia bio service + per-card bio stream ─────────────────────────────

final wikipediaBioServiceProvider = Provider<WikipediaBioService>(
  (ref) => WikipediaBioService(ref.watch(databaseProvider)),
);

/// Reactive bio for a single card. Subscribes to PoliticianBios row
/// updates so the screen rebuilds when a fetch completes. Also triggers
/// `ensureBio` once on first watch — fire-and-forget.
final politicianBioProvider =
    StreamProvider.family<PoliticianBio?, String>((ref, cardId) {
  final service = ref.watch(wikipediaBioServiceProvider);
  // Fire-and-forget — DB watch picks up the row when fetch lands.
  unawaited(service.ensureBio(cardId));
  return ref.watch(databaseProvider).politicianBiosDao.watch(cardId);
});

// ── Daily Round (chapter-aware ritual) ──────────────────────────────────────

final chapterContentSamplerProvider = Provider<ChapterContentSampler>(
  (ref) => ChapterContentSampler(
    ref.watch(databaseProvider),
    ref.watch(contentLinkerProvider),
  ),
);

/// The active round for today. Loads existing (mid-flight) or creates a new
/// one on first read for the current date.
final dailyRoundControllerProvider =
    AsyncNotifierProvider<DailyRoundController, DailyRoundState>(
  DailyRoundController.new,
);

/// Lightweight check: has today's round been completed yet? Reads the
/// `daily_rounds` DAO directly so home can render a "Played" badge
/// without triggering the heavier round-controller build (which would
/// sample + persist a fresh round just from visiting home).
final todayRoundPlayedProvider = FutureProvider<bool>((ref) async {
  ref.watch(sessionTickProvider);
  final db = ref.watch(databaseProvider);
  final now = DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  final today = '${now.year}-${two(now.month)}-${two(now.day)}';
  final row = await db.dailyRoundsDao.get(
    userId: ChapterProgressService.defaultUserId,
    dateIso: today,
  );
  return row?.completedAt != null;
});

/// Id of the most recent completed daily-round run, used by "Review today"
/// on the home card to deep-link into that run's review. Null when no round
/// has been completed (in which case home shows "Play", not "Review").
/// Most-recent `round` run is today's whenever [todayRoundPlayedProvider] is
/// true, so this resolves to today's run wherever the Review button shows.
final todayRoundRunIdProvider = FutureProvider<String?>((ref) async {
  ref.watch(sessionTickProvider);
  final db = ref.watch(databaseProvider);
  final runs = await db.completedRunsDao.recent(mode: 'round', limit: 1);
  return runs.isEmpty ? null : runs.first.id;
});
