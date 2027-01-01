// Two videos must never be heard at once on a phone: the corner player and a
// Short, or a quiz clip.
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/player/phone_audio.dart';
import 'package:soplay/core/player/player_dock.dart';
import 'package:soplay/core/player/solo_sound.dart';

class _StartsInBuild extends StatefulWidget {
  const _StartsInBuild();

  @override
  State<_StartsInBuild> createState() => _StartsInBuildState();
}

class _StartsInBuildState extends State<_StartsInBuild> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    SoloSound.take(this, () {});
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SoloSound.debugReset();
    PlayerDock.debugOnPhone = true;
  });
  tearDown(() {
    SoloSound.debugReset();
    PlayerDock.debugOnPhone = null;
  });

  test('whoever starts pauses whoever was playing', () {
    final heard = <String>[];
    final player = Object(), short = Object();
    SoloSound.take(player, () => heard.add('player paused'));
    expect(heard, isEmpty);
    SoloSound.take(short, () => heard.add('short paused'));
    expect(heard, ['player paused']);
    SoloSound.take(player, () => heard.add('player paused'));
    expect(heard, ['player paused', 'short paused']);
  });

  test('starting again does not pause itself', () {
    var paused = 0;
    final player = Object();
    SoloSound.take(player, () => paused++);
    SoloSound.take(player, () => paused++);
    expect(paused, 0);
  });

  test('one that is gone is not called', () {
    var paused = 0;
    final short = Object();
    SoloSound.take(short, () => paused++);
    SoloSound.release(short);
    SoloSound.take(Object(), () {});
    expect(paused, 0);
  });

  test('leaving does not silence the one that took over', () {
    var paused = 0;
    final short = Object(), player = Object();
    SoloSound.take(short, () {});
    SoloSound.take(player, () => paused++);
    SoloSound.release(short);
    SoloSound.take(Object(), () {});
    expect(paused, 1);
  });

  test('the desktop is left as it was', () {
    PlayerDock.debugOnPhone = false;
    var paused = 0;
    SoloSound.take(Object(), () => paused++);
    SoloSound.take(Object(), () {});
    expect(paused, 0);
  });

  testWidgets('one starting from its own build may rebuild the other', (
    tester,
  ) async {
    late StateSetter rebuild;
    var paused = false;
    var second = false;
    late StateSetter showSecond;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Column(
          children: [
            StatefulBuilder(
              builder: (_, set) {
                rebuild = set;
                return Text(paused ? 'paused' : 'playing');
              },
            ),
            StatefulBuilder(
              builder: (_, set) {
                showSecond = set;
                return second ? const _StartsInBuild() : const SizedBox();
              },
            ),
          ],
        ),
      ),
    );
    SoloSound.take(Object(), () => rebuild(() => paused = true));
    showSecond(() => second = true);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('paused'), findsOneWidget);
  });

  // Audio focus used to be asked for on iOS only, which left the Android
  // Shorts feed, hero trailer and quiz clips playing over the user's music.
  group('audio focus', () {
    const channel = MethodChannel('soplay/player_system');
    late List<String> calls;

    setUp(() {
      calls = <String>[];
      PhoneAudio.debugOnPhone = true;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call.method);
            return true;
          });
    });

    tearDown(() {
      PhoneAudio.debugOnPhone = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('taking the sound asks the platform for focus', () async {
      SoloSound.take(Object(), () {});
      await null;
      expect(calls, ['requestAudioFocus']);
    });

    test('an engine that asks by itself is not asked over', () async {
      var paused = 0;
      SoloSound.take(Object(), () => paused++);
      calls.clear();
      SoloSound.take(Object(), () {}, engineTakesFocus: true);
      await null;
      expect(calls, isEmpty);
      expect(paused, 1);
    });

    test('the last speaker leaving hands the focus back', () async {
      final short = Object();
      SoloSound.take(short, () {});
      SoloSound.release(short);
      await null;
      expect(calls, ['requestAudioFocus', 'releaseAudio']);
    });

    test('off a phone nothing is sent', () async {
      PhoneAudio.debugOnPhone = false;
      SoloSound.take(Object(), () {});
      await null;
      expect(calls, isEmpty);
    });
  });
}
