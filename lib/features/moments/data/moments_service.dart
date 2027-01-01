import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:path_provider/path_provider.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/edition/edition.dart';
import 'package:soplay/core/storage/profile_scope.dart';
import 'package:soplay/features/moments/domain/moment.dart';

/// The scenes this profile saved, newest first, each with the frame that was
/// on screen where the player could give one. On this device only.
class MomentsService {
  MomentsService({Future<Directory> Function()? pictures})
    : _pictures = pictures ?? _ownFolder;

  static const String storageKey = 'moments';
  static const int most = 300;
  static const int _pictureWidth = 480;

  final ValueNotifier<int> revision = ValueNotifier<int>(0);
  final Future<Directory> Function() _pictures;
  Directory? _folder;

  static Future<Directory> _ownFolder() async =>
      Directory('${(await getApplicationSupportDirectory()).path}/moments');

  Box get _box => Hive.box(AppConstants.settingsBox);

  List<Moment> all() {
    final raw = _box.get(ProfileScope.key(storageKey));
    return [
      if (raw is List)
        for (final row in raw) ?Moment.fromJson(row),
    ];
  }

  /// What the page of every moment shows: nothing of a title kept in the
  /// private list, which has to be unlocked to be seen.
  List<Moment> visible({
    required bool Function(String contentUrl) isPrivate,
    Edition edition = Edition.app,
  }) => [
    for (final m in edition.only(all(), (m) => m.provider))
      if (!isPrivate(m.contentUrl)) m,
  ];

  /// The ones of one title, in the order they come in it.
  List<Moment> of(Set<String> urls) =>
      [
        for (final m in all())
          if (urls.contains(m.contentUrl)) m,
      ]..sort((a, b) {
        final byEpisode = (a.episode ?? 0).compareTo(b.episode ?? 0);
        return byEpisode != 0
            ? byEpisode
            : a.positionMs.compareTo(b.positionMs);
      });

  /// Saves [moment], in place of one of the same scene.
  Future<void> save(Moment moment) async {
    final kept = <Moment>[];
    final dropped = <Moment>[];
    for (final m in all()) {
      (m.isSamePlaceAs(moment) || kept.length >= most - 1 ? dropped : kept).add(
        m,
      );
    }
    await _write([moment, ...kept]);
    for (final m in dropped) {
      if (m.id != moment.id) await _forgetPicture(m.id);
    }
  }

  Future<void> remove(String id) async {
    await _write([
      for (final m in all())
        if (m.id != id) m,
    ]);
    await _forgetPicture(id);
  }

  /// Signing out: a saved scene says what was watched as plainly as history.
  Future<void> clear() async {
    final gone = all();
    await _box.delete(ProfileScope.key(storageKey));
    revision.value++;
    for (final m in gone) {
      await _forgetPicture(m.id);
    }
  }

  Future<void> _write(List<Moment> moments) async {
    await _box.put(ProfileScope.key(storageKey), [
      for (final m in moments) m.toJson(),
    ]);
    revision.value++;
  }

  /// Keeps [bytes] as the picture of moment [id], shrunk to what a card needs.
  Future<void> keepPicture(String id, Uint8List bytes) async {
    try {
      final file = await _fileOf(id);
      await file.parent.create(recursive: true);
      await file.writeAsBytes(await _shrunk(bytes), flush: true);
      if (!all().any((m) => m.id == id)) {
        await _forgetPicture(id);
        return;
      }
      revision.value++;
    } catch (e) {
      debugPrint('[moments] no picture kept: $e');
    }
  }

  static Future<Uint8List> _shrunk(Uint8List bytes) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final image = await ui.ImageDescriptor.encoded(buffer);
    if (image.width <= _pictureWidth) return bytes;
    final codec = await image.instantiateCodec(targetWidth: _pictureWidth);
    final frame = (await codec.getNextFrame()).image;
    final png = await frame.toByteData(format: ui.ImageByteFormat.png);
    frame.dispose();
    codec.dispose();
    return png!.buffer.asUint8List();
  }

  Future<File> _fileOf(String id) async =>
      File('${(_folder ??= await _pictures()).path}/$id');

  /// Null until [open] has found the folder, and where there is no picture.
  File? pictureOf(String id) {
    final folder = _folder;
    if (folder == null) return null;
    final file = File('${folder.path}/$id');
    return file.existsSync() ? file : null;
  }

  Future<void> open() async {
    if (_folder != null) return;
    _folder = await _pictures();
    await _dropStrays();
  }

  /// Pictures of moments no profile has any more: a profile that was deleted
  /// takes its list along, not its files.
  Future<void> _dropStrays() async {
    final folder = _folder;
    if (folder == null || !folder.existsSync()) return;
    final known = <String>{
      for (final key in _box.keys)
        if (key == storageKey || '$key'.startsWith('$storageKey@p_'))
          if (_box.get(key) case final List rows)
            for (final row in rows) ?Moment.fromJson(row)?.id,
    };
    for (final file in folder.listSync().whereType<File>()) {
      final id = file.uri.pathSegments.last;
      if (!known.contains(id)) await _forgetPicture(id);
    }
  }

  Future<void> _forgetPicture(String id) async {
    try {
      await (await _fileOf(id)).delete();
    } on FileSystemException {
      // Had none.
    }
  }
}
