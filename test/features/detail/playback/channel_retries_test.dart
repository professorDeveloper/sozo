import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/detail/domain/playback/channel_retries.dart';

void main() {
  late ChannelRetries channel;
  var now = Duration.zero;

  setUp(() {
    channel = ChannelRetries();
    now = Duration.zero;
  });

  void watch(Duration how) {
    for (var t = Duration.zero; t <= how; t += const Duration(seconds: 1)) {
      channel.observe(position: now, playing: true, now: now);
      now += const Duration(seconds: 1);
    }
  }

  test('a channel that shows nothing is given up on after a few opens', () {
    var opens = 0;
    while (channel.again()) {
      opens++;
      expect(opens, lessThan(20));
    }
    expect(opens, ChannelRetries.silentOpens);
  });

  test('one that drops for a few seconds keeps coming back', () {
    for (var i = 0; i < 200; i++) {
      watch(const Duration(seconds: 20));
      expect(channel.again(), isTrue);
      expect(channel.attempt, 1);
    }
  });

  test('one that was watched is waited for longer', () {
    watch(const Duration(minutes: 1));
    var opens = 0;
    while (channel.again()) {
      opens++;
    }
    expect(opens, ChannelRetries.silentOpensOnceShown);
  });

  test('a single frame is not a picture', () {
    var opens = 0;
    while (channel.again()) {
      opens++;
      watch(const Duration(seconds: 1));
    }
    expect(opens, ChannelRetries.silentOpens);
  });

  test('a playhead that stands still is not one either', () {
    for (var i = 0; i < 30; i++) {
      channel.observe(
        position: const Duration(seconds: 4),
        playing: true,
        now: Duration(seconds: i),
      );
    }
    channel.again();
    expect(channel.attempt, 1);
    channel.again();
    expect(channel.attempt, 2);
  });

  test('only the first reopen trusts the old address', () {
    channel.again();
    expect(channel.wantsNewLink, isFalse);
    channel.again();
    expect(channel.wantsNewLink, isTrue);
  });

  test('Try again starts the count over', () {
    while (channel.again()) {}
    channel.reset();
    expect(channel.again(), isTrue);
  });
}
