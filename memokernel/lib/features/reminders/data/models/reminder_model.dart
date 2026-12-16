import 'package:equatable/equatable.dart';
import '../../../../core/utils/json_parsers.dart';

class ReminderModel extends Equatable {
  final String id;
  final String userId;
  final String title;
  final String notes;
  final DateTime dueAt;
  final String timezone;
  final String recurrence;
  final String status;
  final String channel;

  const ReminderModel({
    required this.id,
    required this.userId,
    required this.title,
    required this.notes,
    required this.dueAt,
    required this.timezone,
    required this.recurrence,
    required this.status,
    required this.channel,
  });

  factory ReminderModel.fromJson(Map<String, dynamic> json) {
    return ReminderModel(
      id: JsonParsers.safeString(json['id']),
      userId: JsonParsers.safeString(json['userId']),
      title: JsonParsers.safeString(json['title']),
      notes: JsonParsers.safeString(json['notes']),
      dueAt: JsonParsers.safeDateTime(json['dueAt']),
      timezone: JsonParsers.safeString(json['timezone'], fallback: 'UTC'),
      recurrence: JsonParsers.safeString(json['recurrence'], fallback: 'none'),
      status: JsonParsers.safeString(json['status'], fallback: 'pending'),
      channel: JsonParsers.safeString(json['channel'], fallback: 'web'),
    );
  }

  @override
  List<Object?> get props => [id, userId, title, notes, dueAt, timezone, recurrence, status, channel];
}
