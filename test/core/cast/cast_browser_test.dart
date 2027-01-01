import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/cast/cast_browser.dart';

void main() {
  test('what Bonjour says becomes a device', () {
    final device = castServiceFrom({
      'name': 'Chromecast-abc',
      'host': '192.168.1.20',
      'port': 8009,
      'txt': {'id': 'abc', 'fn': 'Living room', 'md': 'Chromecast'},
    })!.toChromecastDevice();
    expect(device.id, 'abc');
    expect(device.name, 'Living room');
    expect(device.address.address, '192.168.1.20');
    expect(device.port, 8009);
  });

  test('devices without an id stay apart', () {
    final ids = {
      for (final name in ['TV 1', 'TV 2'])
        castServiceFrom({
          'name': name,
          'host': '192.168.1.20',
          'port': 8009,
          'txt': <Object?, Object?>{},
        })!.deviceId,
    };
    expect(ids, hasLength(2));
  });

  test('an announcement without an address is not a device', () {
    expect(castServiceFrom({'name': 'TV', 'port': 8009}), isNull);
    expect(castServiceFrom(null), isNull);
  });
}
