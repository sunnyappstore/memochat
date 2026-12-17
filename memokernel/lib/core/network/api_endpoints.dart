/// Single source of truth for MemoKernel REST API Base URL and endpoints.
/// Override BASE_URL via `--dart-define=API_BASE_URL=https://...` for staging/local dev.
abstract final class ApiEndpoints {
  static const String baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://memokernel.vercel.app',
  );

  // Meta
  static const String health = '/api/health';

  // Auth
  static const String register = '/api/auth/register';
  static const String login = '/api/auth/login';
  static const String googleAuth = '/api/auth/google';
  static const String forgotPassword = '/api/auth/forgot-password';
  static const String resetPassword = '/api/auth/reset-password';
  static const String me = '/api/auth/me';
  static const String updateTimezone = '/api/auth/me/timezone';

  // Chat
  static const String chat = '/api/chat';
  static const String reportAiMessage = '/api/chat/report';
  static String conversations(String userId) => '/api/users/$userId/conversations';
  static String conversationMessages(String userId, String conversationId) =>
      '/api/users/$userId/conversations/$conversationId/messages';

  // Memories & Knowledge Graph
  static String memories(String userId) => '/api/users/$userId/memories';
  static String compactMemories(String userId) => '/api/users/$userId/memories/compact';
  static String memoryById(String userId, String memoryId) =>
      '/api/users/$userId/memories/$memoryId';
  static String entityById(String userId, String entityId) =>
      '/api/users/$userId/entities/$entityId';

  // Reminders
  static String reminders(String userId) => '/api/users/$userId/reminders';
  static String reminderById(String userId, String reminderId) =>
      '/api/users/$userId/reminders/$reminderId';
  static String snoozeReminder(String userId, String reminderId) =>
      '/api/users/$userId/reminders/$reminderId/snooze';
  static String completeReminder(String userId, String reminderId) =>
      '/api/users/$userId/reminders/$reminderId/complete';

  // Vault Files & URL Ingestion
  static String files(String userId) => '/api/users/$userId/files';
  static String fileById(String userId, String fileId) => '/api/users/$userId/files/$fileId';
  static String ingestUrl(String userId) => '/api/users/$userId/ingest/url';

  // Finance
  static String finance(String userId) => '/api/users/$userId/finance';
  static String transactionById(String userId, String txId) => '/api/users/$userId/finance/$txId';

  // Hub: Channels, Google Calendar, Subscription
  static String channels(String userId) => '/api/users/$userId/channels';
  static String linkChannel(String userId) => '/api/users/$userId/channels/link';
  static String telegramConnectLink(String userId) =>
      '/api/users/$userId/channels/telegram/connect-link';
  static String disconnectChannel(String userId, String platform) =>
      '/api/users/$userId/channels/$platform';
  static String calendarStatus(String userId) => '/api/users/$userId/calendar/status';
  static String calendarAuthUrl(String userId) => '/api/users/$userId/calendar/auth-url';
  static String calendarSync(String userId) => '/api/users/$userId/calendar/sync';
  static String calendarDisconnect(String userId) => '/api/users/$userId/calendar';
  static String subscription(String userId) => '/api/users/$userId/subscription';
  static String notifications(String userId) => '/api/users/$userId/notifications';
}
