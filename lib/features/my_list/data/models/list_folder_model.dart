import 'package:soplay/features/my_list/domain/entities/list_folder.dart';

/// [ListFolder] as the device keeps it and as the account speaks of it. The
/// two differ in how they write a date, and in what only the device knows.
abstract final class ListFolderModel {
  static const int _maxProvider = 120;
  static const int _maxUrl = 2048;

  /// Whether the account can take [item]. An extension may use an address of
  /// any length, and such a title stays in its folder on this device alone.
  static bool travels(FolderItem item) =>
      item.provider.trim().isNotEmpty &&
      item.provider.length <= _maxProvider &&
      item.contentUrl.length <= _maxUrl;

  static Map<String, dynamic> toLocal(ListFolder folder) => {
    ..._shared(folder, folder.items),
    'createdAt': folder.createdAt,
    'updatedAt': folder.updatedAt,
    'deletedAt': ?folder.deletedAt,
    'synced': folder.synced,
  };

  static Map<String, dynamic> toRemote(ListFolder folder) => {
    ..._shared(folder, folder.items.where(travels)),
    'createdAt': _iso(folder.createdAt),
    'updatedAt': _iso(folder.updatedAt),
    if (folder.deletedAt case final int at) 'deletedAt': _iso(at),
  };

  static Map<String, dynamic> _shared(
    ListFolder folder,
    Iterable<FolderItem> items,
  ) => {
    'id': folder.id,
    'name': folder.name,
    'items': [
      for (final item in items)
        {'provider': item.provider, 'contentUrl': item.contentUrl},
    ],
  };

  static String _iso(int ms) =>
      DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toIso8601String();

  /// Null for what is not a folder.
  static ListFolder? fromJson(Object? json, {bool? synced}) {
    if (json is! Map) return null;
    final id = json['id'];
    final updatedAt = _ms(json['updatedAt']);
    if (id is! String || id.isEmpty || updatedAt == null) return null;
    final items = json['items'];
    final seen = <String>{};
    return ListFolder(
      id: id,
      name: ListFolder.cleanName('${json['name'] ?? ''}'),
      items: [
        if (items is List)
          for (final item in items)
            if (item is Map &&
                '${item['contentUrl'] ?? ''}'.isNotEmpty &&
                seen.add('${item['contentUrl']}'))
              (
                provider: '${item['provider'] ?? ''}',
                contentUrl: '${item['contentUrl']}',
              ),
      ],
      createdAt: _ms(json['createdAt']) ?? updatedAt,
      updatedAt: updatedAt,
      deletedAt: _ms(json['deletedAt']),
      synced: synced ?? json['synced'] == true,
    );
  }

  static int? _ms(Object? value) => switch (value) {
    final num n => n.toInt(),
    final String s => DateTime.tryParse(s)?.millisecondsSinceEpoch,
    _ => null,
  };
}
