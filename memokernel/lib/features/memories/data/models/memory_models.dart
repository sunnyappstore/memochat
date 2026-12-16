import 'package:equatable/equatable.dart';
import '../../../../core/utils/json_parsers.dart';

class MemoryModel extends Equatable {
  final String id;
  final String userId;
  final String category;
  final String memoryType;
  final String content;
  final double importance;
  final String status;
  final int accessCount;
  final DateTime createdAt;
  final DateTime updatedAt;

  const MemoryModel({
    required this.id,
    required this.userId,
    required this.category,
    required this.memoryType,
    required this.content,
    required this.importance,
    required this.status,
    required this.accessCount,
    required this.createdAt,
    required this.updatedAt,
  });

  factory MemoryModel.fromJson(Map<String, dynamic> json) {
    return MemoryModel(
      id: JsonParsers.safeString(json['id']),
      userId: JsonParsers.safeString(json['userId']),
      category: JsonParsers.safeString(json['category'], fallback: 'fact'),
      memoryType: JsonParsers.safeString(json['memoryType'], fallback: 'semantic'),
      content: JsonParsers.safeString(json['content']),
      importance: JsonParsers.safeDouble(json['importance'], fallback: 0.7),
      status: JsonParsers.safeString(json['status'], fallback: 'active'),
      accessCount: JsonParsers.safeInt(json['accessCount']),
      createdAt: JsonParsers.safeDateTime(json['createdAt']),
      updatedAt: JsonParsers.safeDateTime(json['updatedAt']),
    );
  }

  @override
  List<Object?> get props => [
        id,
        userId,
        category,
        memoryType,
        content,
        importance,
        status,
        accessCount,
        createdAt,
        updatedAt,
      ];
}

class MemoryEntityModel extends Equatable {
  final String id;
  final String subject;
  final String predicate;
  final String object;
  final double confidence;

  const MemoryEntityModel({
    required this.id,
    required this.subject,
    required this.predicate,
    required this.object,
    required this.confidence,
  });

  factory MemoryEntityModel.fromJson(Map<String, dynamic> json) {
    return MemoryEntityModel(
      id: JsonParsers.safeString(json['id']),
      subject: JsonParsers.safeString(json['subject']),
      predicate: JsonParsers.safeString(json['predicate']),
      object: JsonParsers.safeString(json['object']),
      confidence: JsonParsers.safeDouble(json['confidence'], fallback: 0.9),
    );
  }

  @override
  List<Object?> get props => [id, subject, predicate, object, confidence];
}

class MemoryOverviewModel extends Equatable {
  final List<MemoryModel> memories;
  final List<MemoryEntityModel> entities;

  const MemoryOverviewModel({
    this.memories = const [],
    this.entities = const [],
  });

  @override
  List<Object?> get props => [memories, entities];
}
