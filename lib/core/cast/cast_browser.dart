import 'dart:io';

import 'package:dart_cast/dart_cast.dart';
import 'package:flutter/services.dart';

const EventChannel _channel = EventChannel('soplay/cast_browser');

/// How this device looks for Chromecasts: through the system on an iPhone,
/// which does not let an app send the packets itself (CastBrowser.swift).
MdnsLookup? get systemCastLookup =>
    Platform.isIOS ? lookUpThroughBonjour : null;

Stream<MdnsServiceInfo> lookUpThroughBonjour(String _) => _channel
    .receiveBroadcastStream()
    .map(castServiceFrom)
    .where((info) => info != null)
    .cast();

/// Null for an announcement that names no device to connect to.
MdnsServiceInfo? castServiceFrom(Object? event) {
  if (event is! Map) return null;
  final host = event['host'];
  final port = event['port'];
  final name = event['name'];
  if (host is! String || port is! int || name is! String) return null;
  final txt = {
    for (final e in (event['txt'] as Map? ?? const {}).entries)
      '${e.key}': '${e.value}',
  };
  // Devices are told apart by id, and an old receiver may not send one.
  return MdnsServiceInfo(
    name: name,
    host: host,
    port: port,
    txtRecords: {...txt, 'id': txt['id'] ?? name},
  );
}
