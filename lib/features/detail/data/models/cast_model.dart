import 'package:soplay/core/js/js_value.dart';
import 'package:soplay/features/detail/domain/entities/cast_entity.dart';

class CastModel extends CastEntity {
  const CastModel({
    required super.id,
    required super.name,
    required super.image,
    super.tmdbPersonId,
  });

  factory CastModel.fromJson(
    Map<String, dynamic> json, {
    bool fromTmdb = false,
  }) => CastModel(
    id: jsonText(json['id']) ?? '',
    name: jsonText(json['name']) ?? '',
    image: jsonText(json['image'] ?? json['avatar'] ?? json['photo']) ?? '',
    tmdbPersonId: fromTmdb ? jsonInt(json['id']) : null,
  );

  /// A cast entry as a map or as a bare name; null for anything else.
  static CastModel? tryParse(Object? raw, {bool fromTmdb = false}) {
    final map = jsonMap(raw);
    if (map != null) return CastModel.fromJson(map, fromTmdb: fromTmdb);
    final name = jsonText(raw);
    return name == null ? null : CastModel(id: '', name: name, image: '');
  }
}
