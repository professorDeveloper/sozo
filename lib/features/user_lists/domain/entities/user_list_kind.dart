import 'package:flutter/material.dart';

/// The user-curated lists the backend exposes at `/auth/lists/<slug>`.
///
/// One enum drives every layer (data source, repository, UI tabs) so adding a
/// third list is a single entry here plus a registry line on the server — never
/// a parallel copy of the feature. [slug] MUST match the server's registry in
/// `authService.USER_LISTS`.
enum UserListKind {
  watchLater('watch-later', 'Watch Later'),
  watched('watched', 'Watched'),
  watching('watching', 'Watching'),
  dropped('dropped', 'Dropped');

  const UserListKind(this.slug, this.label);

  /// URL segment — the server validates this and 400s on anything unknown.
  final String slug;

  /// Human label for tabs and buttons.
  final String label;

  /// The order they are offered in.
  static const List<UserListKind> shown = [
    watching,
    watchLater,
    watched,
    dropped,
  ];

  String get labelKey => switch (this) {
    watchLater => 'detail.watch_later',
    watched => 'detail.watched',
    watching => 'detail.watching',
    dropped => 'detail.dropped',
  };

  IconData get icon => switch (this) {
    watchLater => Icons.watch_later_rounded,
    watched => Icons.visibility_rounded,
    watching => Icons.play_circle_rounded,
    dropped => Icons.cancel_rounded,
  };

  /// The lists a title leaves when it joins this one: it has one status. The
  /// server's `LIST_REPLACES`, which must say the same.
  Set<UserListKind> get replaces => switch (this) {
    watchLater => const {watching, dropped},
    watched => const {watchLater, watching, dropped},
    watching => const {watchLater, watched, dropped},
    dropped => const {watchLater, watched, watching},
  };
}
