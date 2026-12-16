import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../features/auth/data/repositories/auth_repository_impl.dart';
import '../../features/auth/domain/repositories/auth_repository.dart';
import '../../features/auth/presentation/bloc/auth_bloc.dart';
import '../../features/chat/data/repositories/chat_repository_impl.dart';
import '../../features/chat/domain/repositories/chat_repository.dart';
import '../../features/chat/presentation/bloc/chat_bloc.dart';
import '../../features/hub/data/repositories/hub_repository_impl.dart';
import '../../features/hub/domain/repositories/hub_repository.dart';
import '../../features/hub/presentation/bloc/hub_bloc.dart';
import '../../features/memories/data/repositories/memory_repository_impl.dart';
import '../../features/memories/domain/repositories/memory_repository.dart';
import '../../features/memories/presentation/bloc/memory_bloc.dart';
import '../../features/reminders/data/repositories/reminder_repository_impl.dart';
import '../../features/reminders/domain/repositories/reminder_repository.dart';
import '../../features/reminders/presentation/bloc/reminder_bloc.dart';
import '../../shared/bloc/locale_cubit.dart';
import '../../shared/bloc/theme_cubit.dart';
import '../network/dio_client.dart';
import '../network/network_info.dart';
import '../services/revenuecat_service.dart';
import '../storage/token_storage.dart';

final sl = GetIt.instance;

Future<void> initDependencies() async {
  // External
  final prefs = await SharedPreferences.getInstance();
  sl.registerLazySingleton<SharedPreferences>(() => prefs);
  sl.registerLazySingleton<FlutterSecureStorage>(() => const FlutterSecureStorage());
  sl.registerLazySingleton<Connectivity>(() => Connectivity());

  // Core
  sl.registerLazySingleton<TokenStorage>(() => TokenStorageImpl(sl(), sl()));
  sl.registerLazySingleton<NetworkInfo>(() => NetworkInfoImpl(sl()));
  sl.registerLazySingleton<RevenueCatService>(() => RevenueCatService());
  sl.registerLazySingleton<DioClient>(
    () => DioClient(networkInfo: sl(), tokenStorage: sl()),
  );

  // Repositories
  sl.registerLazySingleton<AuthRepository>(
    () => AuthRepositoryImpl(dioClient: sl(), tokenStorage: sl(), revenueCat: sl()),
  );
  sl.registerLazySingleton<ChatRepository>(() => ChatRepositoryImpl(sl()));
  sl.registerLazySingleton<MemoryRepository>(() => MemoryRepositoryImpl(sl()));
  sl.registerLazySingleton<ReminderRepository>(() => ReminderRepositoryImpl(sl()));
  sl.registerLazySingleton<HubRepository>(() => HubRepositoryImpl(sl()));

  // BLoCs & Cubits
  sl.registerFactory<ThemeCubit>(() => ThemeCubit(sl()));
  sl.registerFactory<LocaleCubit>(() => LocaleCubit());
  sl.registerFactory<AuthBloc>(() => AuthBloc(sl()));
  sl.registerFactory<ChatBloc>(() => ChatBloc(sl()));
  sl.registerFactory<MemoryBloc>(() => MemoryBloc(sl()));
  sl.registerFactory<ReminderBloc>(() => ReminderBloc(sl()));
  sl.registerFactory<HubBloc>(() => HubBloc(sl(), sl()));

  // Initialize RevenueCat SDK safely
  await sl<RevenueCatService>().initialize();
}
