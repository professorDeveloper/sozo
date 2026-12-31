import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/player/media_controller.dart';
import 'package:video_player/video_player.dart' as vp;

class _Player extends vp.VideoPlayerController {
  _Player({this.supported = true, this.fails = false})
    : super.networkUrl(Uri.parse('https://example.com/a.m3u8'));

  final bool supported;
  final bool fails;
  String? picked;

  @override
  Future<void> initialize() async {}

  @override
  bool isAudioTrackSupportAvailable() => supported;

  @override
  Future<List<vp.VideoAudioTrack>> getAudioTracks() async {
    if (fails) throw StateError('no asset');
    return const [
      vp.VideoAudioTrack(
        id: '0',
        label: 'English',
        language: 'en',
        isSelected: true,
      ),
      vp.VideoAudioTrack(
        id: '1',
        label: null,
        language: 'it',
        isSelected: false,
      ),
    ];
  }

  @override
  Future<void> selectAudioTrack(String trackId) async {
    if (fails) throw StateError('refused');
    picked = trackId;
  }
}

void main() {
  test('a nameless track keeps one label in every language', () {
    // Stored as the title's subtitle choice and compared on the next open.
    const sub = PlayerSubtitleTrack(
      id: '3',
      title: null,
      language: null,
      ordinal: 2,
    );
    const audio = PlayerAudioTrack(id: '1', title: null, language: null);
    expect((sub.label, audio.label), ('Subtitle 2', 'Audio 1'));
  });

  test('the platform player lists its audio languages and switches', () async {
    final inner = _Player();
    final player = PlayerController.platform(inner);
    var told = 0;
    await player.initialize();
    player.addListener(() => told++);
    await pumpEventQueue();
    expect(player.audioTracks.map((t) => t.label), ['English', 'Italiano']);
    expect(player.activeAudioTrackId, '0');
    expect(told, 1);

    await player.setAudioTrack('1');
    expect(inner.picked, '1');
    expect(player.activeAudioTrackId, '1');
    await player.dispose();
  });

  test('a stream that will not say keeps playing with what it has', () async {
    final player = PlayerController.platform(_Player(fails: true));
    await player.initialize();
    await pumpEventQueue();
    expect(player.audioTracks, isEmpty);
    await player.setAudioTrack('1');
    expect(player.activeAudioTrackId, isNull);
    await player.dispose();
  });

  test('a platform without the feature is not asked', () async {
    final player = PlayerController.platform(
      _Player(supported: false, fails: true),
    );
    await player.initialize();
    expect(player.supportsAudioTracks, isFalse);
    expect(player.audioTracks, isEmpty);
    await player.dispose();
  });
}
