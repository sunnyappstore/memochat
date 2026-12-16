import '../../../../core/network/api_endpoints.dart';
import '../../../../core/network/api_exceptions.dart';
import '../../../../core/network/api_result.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/utils/json_parsers.dart';
import '../../domain/repositories/memory_repository.dart';
import '../models/memory_models.dart';

class MemoryRepositoryImpl implements MemoryRepository {
  final DioClient _dioClient;

  MemoryRepositoryImpl(this._dioClient);

  @override
  Future<ApiResult<MemoryOverviewModel>> loadMemories(
    String userId, {
    bool includeInactive = false,
  }) async {
    try {
      final data = await _dioClient.get(
        ApiEndpoints.memories(userId),
        queryParameters: {'includeInactive': includeInactive},
      );
      return ApiSuccess(
        MemoryOverviewModel(
          memories: JsonParsers.safeList(data['memories'], MemoryModel.fromJson),
          entities: JsonParsers.safeList(data['entities'], MemoryEntityModel.fromJson),
        ),
      );
    } on ApiException catch (e) {
      return ApiFailure(e);
    } catch (e) {
      return ApiFailure(UnknownNetworkException(message: e.toString()));
    }
  }

  @override
  Future<ApiResult<MemoryModel>> createMemory({
    required String userId,
    required String content,
    String category = 'fact',
    String memoryType = 'semantic',
  }) async {
    try {
      final data = await _dioClient.post(
        ApiEndpoints.memories(userId),
        data: {
          'content': content.trim(),
          'category': category,
          'memoryType': memoryType,
        },
      );
      return ApiSuccess(MemoryModel.fromJson(JsonParsers.safeMap(data['memory'])));
    } on ApiException catch (e) {
      return ApiFailure(e);
    } catch (e) {
      return ApiFailure(UnknownNetworkException(message: e.toString()));
    }
  }

  @override
  Future<ApiResult<void>> deleteMemory(String userId, String memoryId) async {
    try {
      await _dioClient.delete(ApiEndpoints.memoryById(userId, memoryId));
      return const ApiSuccess<void>(null);
    } on ApiException catch (e) {
      return ApiFailure(e);
    } catch (e) {
      return ApiFailure(UnknownNetworkException(message: e.toString()));
    }
  }
}
