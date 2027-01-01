class BaseEvent {
  BaseEvent(this.eventType, {this.eventProperties});
  final String eventType;
  final Map<String, dynamic>? eventProperties;
}
