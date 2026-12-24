import 'package:politiface/core/audio/sound_service.dart';

/// Records every [play] call instead of touching the (absent, in tests)
/// audio plugin. Override [soundServiceProvider] with an instance of this
/// to assert which sound effects a screen fired, and in what order.
class FakeSoundService extends SoundService {
  final List<SoundEffect> played = [];

  /// Setup calls in order ('init', 'loadDuel').
  final List<String> setup = [];

  /// The real init subscribes to the plugin's global event channel, which
  /// has no implementation under flutter test.
  @override
  Future<void> init() async => setup.add('init');

  @override
  Future<void> loadDuel() async => setup.add('loadDuel');

  @override
  void play(SoundEffect effect) => played.add(effect);
}
