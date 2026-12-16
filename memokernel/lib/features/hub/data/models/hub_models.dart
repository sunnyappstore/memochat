import 'package:equatable/equatable.dart';
import '../../../../core/utils/json_parsers.dart';

class ChannelLinkModel extends Equatable {
  final String id;
  final String platform;
  final String externalId;
  final String displayName;

  const ChannelLinkModel({
    required this.id,
    required this.platform,
    required this.externalId,
    required this.displayName,
  });

  factory ChannelLinkModel.fromJson(Map<String, dynamic> json) {
    return ChannelLinkModel(
      id: JsonParsers.safeString(json['id']),
      platform: JsonParsers.safeString(json['platform'], fallback: 'telegram'),
      externalId: JsonParsers.safeString(json['externalId']),
      displayName: JsonParsers.safeString(json['displayName']),
    );
  }

  @override
  List<Object?> get props => [id, platform, externalId, displayName];
}

class SubscriptionModel extends Equatable {
  final String plan;
  final String status;
  final String provider;
  final DateTime? currentPeriodEnd;

  const SubscriptionModel({
    required this.plan,
    required this.status,
    required this.provider,
    this.currentPeriodEnd,
  });

  factory SubscriptionModel.fromJson(Map<String, dynamic> json) {
    return SubscriptionModel(
      plan: JsonParsers.safeString(json['plan'], fallback: 'free'),
      status: JsonParsers.safeString(json['status'], fallback: 'active'),
      provider: JsonParsers.safeString(json['provider'], fallback: 'none'),
      currentPeriodEnd: JsonParsers.safeNullableDateTime(json['currentPeriodEnd']),
    );
  }

  bool get isPro => plan != 'free' && status == 'active';

  @override
  List<Object?> get props => [plan, status, provider, currentPeriodEnd];
}

class CalendarStatusModel extends Equatable {
  final bool configured;
  final bool connected;
  final String? googleEmail;
  final DateTime? lastSyncedAt;

  const CalendarStatusModel({
    this.configured = false,
    this.connected = false,
    this.googleEmail,
    this.lastSyncedAt,
  });

  factory CalendarStatusModel.fromJson(Map<String, dynamic> json) {
    return CalendarStatusModel(
      configured: JsonParsers.safeBool(json['configured']),
      connected: JsonParsers.safeBool(json['connected']),
      googleEmail: JsonParsers.safeNullableString(json['googleEmail']),
      lastSyncedAt: JsonParsers.safeNullableDateTime(json['lastSyncedAt']),
    );
  }

  @override
  List<Object?> get props => [configured, connected, googleEmail, lastSyncedAt];
}

class VaultFileModel extends Equatable {
  final String id;
  final String filename;
  final String mimeType;
  final String kind;
  final int sizeBytes;
  final String downloadUrl;
  final String extractedSummary;
  final DateTime createdAt;

  const VaultFileModel({
    required this.id,
    required this.filename,
    required this.mimeType,
    required this.kind,
    required this.sizeBytes,
    required this.downloadUrl,
    required this.extractedSummary,
    required this.createdAt,
  });

  factory VaultFileModel.fromJson(Map<String, dynamic> json) {
    return VaultFileModel(
      id: JsonParsers.safeString(json['id']),
      filename: JsonParsers.safeString(json['filename'], fallback: 'file'),
      mimeType: JsonParsers.safeString(json['mimeType'], fallback: 'application/octet-stream'),
      kind: JsonParsers.safeString(json['kind'], fallback: 'other'),
      sizeBytes: JsonParsers.safeInt(json['sizeBytes']),
      downloadUrl: JsonParsers.safeString(json['downloadUrl']),
      extractedSummary: JsonParsers.safeString(json['extractedSummary']),
      createdAt: JsonParsers.safeDateTime(json['createdAt']),
    );
  }

  @override
  List<Object?> get props => [
        id,
        filename,
        mimeType,
        kind,
        sizeBytes,
        downloadUrl,
        extractedSummary,
        createdAt,
      ];
}

class FinanceSummaryModel extends Equatable {
  final String currency;
  final double totalExpense;
  final double totalIncome;
  final double netBalance;
  final double totalLent;
  final double totalBorrowed;
  final int count;

  const FinanceSummaryModel({
    this.currency = 'USD',
    this.totalExpense = 0,
    this.totalIncome = 0,
    this.netBalance = 0,
    this.totalLent = 0,
    this.totalBorrowed = 0,
    this.count = 0,
  });

  factory FinanceSummaryModel.fromJson(Map<String, dynamic> json) {
    return FinanceSummaryModel(
      currency: JsonParsers.safeString(json['currency'], fallback: 'USD'),
      totalExpense: JsonParsers.safeDouble(json['totalExpense']),
      totalIncome: JsonParsers.safeDouble(json['totalIncome']),
      netBalance: JsonParsers.safeDouble(json['netBalance']),
      totalLent: JsonParsers.safeDouble(json['totalLent']),
      totalBorrowed: JsonParsers.safeDouble(json['totalBorrowed']),
      count: JsonParsers.safeInt(json['count']),
    );
  }

  @override
  List<Object?> get props => [
        currency,
        totalExpense,
        totalIncome,
        netBalance,
        totalLent,
        totalBorrowed,
        count,
      ];
}

class FinanceTransactionModel extends Equatable {
  final String id;
  final String type; // 'expense' | 'income' | 'lent' | 'borrowed'
  final double amount;
  final String currency;
  final String category;
  final String counterparty;
  final String note;
  final DateTime occurredAt;

  const FinanceTransactionModel({
    required this.id,
    required this.type,
    required this.amount,
    required this.currency,
    required this.category,
    required this.counterparty,
    required this.note,
    required this.occurredAt,
  });

  factory FinanceTransactionModel.fromJson(Map<String, dynamic> json) {
    return FinanceTransactionModel(
      id: JsonParsers.safeString(json['id']),
      type: JsonParsers.safeString(json['type'], fallback: 'expense'),
      amount: JsonParsers.safeDouble(json['amount']),
      currency: JsonParsers.safeString(json['currency'], fallback: 'USD'),
      category: JsonParsers.safeString(json['category'], fallback: 'other'),
      counterparty: JsonParsers.safeString(json['counterparty']),
      note: JsonParsers.safeString(json['note']),
      occurredAt: JsonParsers.safeDateTime(json['occurredAt']),
    );
  }

  @override
  List<Object?> get props => [
        id,
        type,
        amount,
        currency,
        category,
        counterparty,
        note,
        occurredAt,
      ];
}

class HubOverviewModel extends Equatable {
  final List<ChannelLinkModel> channels;
  final SubscriptionModel subscription;
  final CalendarStatusModel calendar;
  final List<VaultFileModel> files;
  final FinanceSummaryModel finance;
  final List<FinanceTransactionModel> transactions;

  const HubOverviewModel({
    this.channels = const [],
    this.subscription = const SubscriptionModel(plan: 'free', status: 'active', provider: 'none'),
    this.calendar = const CalendarStatusModel(),
    this.files = const [],
    this.finance = const FinanceSummaryModel(),
    this.transactions = const [],
  });

  HubOverviewModel copyWith({
    List<ChannelLinkModel>? channels,
    SubscriptionModel? subscription,
    CalendarStatusModel? calendar,
    List<VaultFileModel>? files,
    FinanceSummaryModel? finance,
    List<FinanceTransactionModel>? transactions,
  }) {
    return HubOverviewModel(
      channels: channels ?? this.channels,
      subscription: subscription ?? this.subscription,
      calendar: calendar ?? this.calendar,
      files: files ?? this.files,
      finance: finance ?? this.finance,
      transactions: transactions ?? this.transactions,
    );
  }

  @override
  List<Object?> get props => [channels, subscription, calendar, files, finance, transactions];
}
