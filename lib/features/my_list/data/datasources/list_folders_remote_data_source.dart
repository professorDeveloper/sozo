import 'package:dio/dio.dart';
import 'package:soplay/features/my_list/data/models/list_folder_model.dart';
import 'package:soplay/features/my_list/domain/entities/list_folder.dart';

/// The server is older than folders.
class ListFoldersNotDeployed implements Exception {
  const ListFoldersNotDeployed();
}

/// `/auth/list-folders`: both calls answer with the profile's whole set,
/// deletions among them.
class ListFoldersRemoteDataSource {
  const ListFoldersRemoteDataSource({required this.dio});

  final Dio dio;

  static const String _path = '/auth/list-folders';

  Future<List<ListFolder>> getAll() => _read(() => dio.get(_path));

  Future<List<ListFolder>> save(List<ListFolder> changed) => _read(
    () => dio.put(
      _path,
      data: {'folders': changed.map(ListFolderModel.toRemote).toList()},
    ),
  );

  Future<List<ListFolder>> _read(
    Future<Response<dynamic>> Function() call,
  ) async {
    final Response<dynamic> response;
    try {
      response = await call();
    } on DioException catch (e) {
      final data = e.response?.data;
      final known = data is Map && data['code'] != null;
      if (e.response?.statusCode == 404 && !known) {
        throw const ListFoldersNotDeployed();
      }
      rethrow;
    }
    final data = response.data;
    final folders = data is Map ? data['folders'] : null;
    if (folders is! List) throw const FormatException('no folders');
    return [
      for (final json in folders) ?ListFolderModel.fromJson(json, synced: true),
    ];
  }
}
