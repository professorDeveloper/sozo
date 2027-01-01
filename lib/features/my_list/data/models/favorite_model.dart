import 'package:soplay/features/my_list/domain/entities/favorite_entity.dart';

class FavoriteModel extends FavoriteEntity {
  const FavoriteModel({
    required super.provider,
    required super.contentUrl,
    required super.title,
    required super.thumbnail,
    super.description,
    this.addedAt = 0,
    this.synced = false,
  });

  final int addedAt;

  final bool synced;

  factory FavoriteModel.fromJson(Map<String, dynamic> json) => FavoriteModel(
    provider: json['provider'] as String? ?? '',
    contentUrl: json['contentUrl'] as String? ?? '',
    title: json['title'] as String? ?? '',
    thumbnail: json['thumbnail'] as String? ?? '',
    description: json['description'] as String? ?? '',
    addedAt: _when(json['addedAt']),
    synced: json['synced'] == true,
  );

  /// Milliseconds in what the device keeps, a date in what the account's
  /// lists answer with.
  static int _when(Object? raw) => switch (raw) {
    num ms => ms.toInt(),
    String date => DateTime.tryParse(date)?.millisecondsSinceEpoch ?? 0,
    _ => 0,
  };

  Map<String, dynamic> toJson() => {
    'provider': provider,
    'contentUrl': contentUrl,
    'title': title,
    'thumbnail': thumbnail,
    'description': description,
    'addedAt': addedAt,
    'synced': synced,
  };
}
