import 'dart:async';

import 'package:easy_localization/src/localization.dart';
import 'package:flutter/widgets.dart';

/// Tests read translation keys instead of words. `.tr()` gives a key with
/// nothing loaded; `.plural()` needs to know the language first.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  Localization.load(const Locale('en'));
  await testMain();
}
