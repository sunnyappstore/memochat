import '../../../../core/network/api_result.dart';
import '../../data/models/memory_models.dart';

abstract interface class MemoryRepository {
  Future<ApiResult<MemoryOverviewModel>> loadMemories(
    String userId, {
    bool includeInactive = false,
  });
  Future<ApiResult<MemoryModel>> createMemory({
    required String userId,
    required String content,
    String category = 'fact',
    String memoryType = 'semantic',
  });
  Future<ApiResult<void>> deleteMemory(String userId, String memoryId);
}
