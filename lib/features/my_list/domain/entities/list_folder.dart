import 'dart:math';

/// Why a folder could not be made, renamed or added to.
enum FolderIssue { blankName, longName, nameTaken, tooManyFolders, full }

/// A title in a folder. What it looks like is My List's to know.
typedef FolderItem = ({String provider, String contentUrl});

/// One of the viewer's own folders in My List.
class ListFolder {
  const ListFolder({
    required this.id,
    required this.name,
    required this.createdAt,
    required this.updatedAt,
    this.items = const [],
    this.deletedAt,
    this.synced = false,
  });

  static const int maxFolders = 50;
  static const int maxItems = 500;
  static const int maxName = 40;

  final String id;
  final String name;
  final List<FolderItem> items;
  final int createdAt;
  final int updatedAt;

  /// Set while the account has yet to hear that the folder is gone.
  final int? deletedAt;

  /// Whether the account has the folder as it is here.
  final bool synced;

  bool get isDeleted => deletedAt != null;
  bool get isFull => items.length >= maxItems;

  bool holds(Iterable<String> urls) =>
      items.any((item) => urls.contains(item.contentUrl));

  static String newId() {
    final random = Random.secure();
    return [
      for (var i = 0; i < 16; i++)
        random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
  }

  static String cleanName(String name) =>
      name.trim().replaceAll(RegExp(r'\s+'), ' ');

  static String nameKey(String name) => cleanName(name).toLowerCase();

  ListFolder copyWith({
    String? name,
    List<FolderItem>? items,
    int? updatedAt,
    int? deletedAt,
    bool? synced,
  }) => ListFolder(
    id: id,
    name: name ?? this.name,
    items: items ?? this.items,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    deletedAt: deletedAt ?? this.deletedAt,
    synced: synced ?? this.synced,
  );
}
