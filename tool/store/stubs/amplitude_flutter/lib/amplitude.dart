import 'configuration.dart';
import 'events/base_event.dart';

class Amplitude {
  Amplitude(this.configuration);
  final Configuration configuration;
  Future<bool> get isBuilt async => false;
  Future<void> track(BaseEvent event) async {}
  Future<void> setUserId(String? userId) async {}
  Future<void> flush() async {}
}
