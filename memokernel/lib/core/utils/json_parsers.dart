/// Defensive null-safe JSON parsing utilities.
/// Prevents runtime TypeError crashes when backend fields are null, missing, or differently typed.
abstract final class JsonParsers {
  static String safeString(dynamic value, {String fallback = ''}) {
    if (value == null) return fallback;
    if (value is String) return value;
    return value.toString();
  }

  static String? safeNullableString(dynamic value) {
    if (value == null) return null;
    final str = value is String ? value : value.toString();
    return str.isEmpty ? null : str;
  }

  static int safeInt(dynamic value, {int fallback = 0}) {
    if (value == null) return fallback;
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value.toString()) ?? fallback;
  }

  static double safeDouble(dynamic value, {double fallback = 0.0}) {
    if (value == null) return fallback;
    if (value is double) return value;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString()) ?? fallback;
  }

  static bool safeBool(dynamic value, {bool fallback = false}) {
    if (value == null) return fallback;
    if (value is bool) return value;
    if (value is String) {
      final lower = value.toLowerCase();
      if (lower == 'true' || lower == '1') return true;
      if (lower == 'false' || lower == '0') return false;
    }
    return fallback;
  }

  static DateTime safeDateTime(dynamic value, {DateTime? fallback}) {
    if (value is DateTime) return value;
    if (value is String && value.isNotEmpty) {
      final parsed = DateTime.tryParse(value);
      if (parsed != null) return parsed;
    }
    return fallback ?? DateTime.now().toUtc();
  }

  static DateTime? safeNullableDateTime(dynamic value) {
    if (value == null) return null;
    if (value is DateTime) return value;
    if (value is String && value.isNotEmpty) {
      return DateTime.tryParse(value);
    }
    return null;
  }

  static Map<String, dynamic> safeMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map((k, v) => MapEntry(k.toString(), v));
    }
    return const <String, dynamic>{};
  }

  static List<T> safeList<T>(
    dynamic value,
    T Function(Map<String, dynamic> json) fromJson,
  ) {
    if (value is! List) return <T>[];
    final result = <T>[];
    for (final item in value) {
      if (item is Map) {
        result.add(fromJson(safeMap(item)));
      }
    }
    return result;
  }

  static List<String> safeStringList(dynamic value) {
    if (value is! List) return const <String>[];
    return value.where((e) => e != null).map((e) => e.toString()).toList();
  }
}
