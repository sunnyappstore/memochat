import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'core/config/app_branding.dart';
import 'core/di/injection_container.dart';
import 'core/l10n/app_localizations.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/presentation/bloc/auth_bloc.dart';
import 'features/auth/presentation/pages/auth_page.dart';
import 'shared/bloc/locale_cubit.dart';
import 'shared/bloc/theme_cubit.dart';
import 'shared/widgets/app_shell_page.dart';

class MemoKernelApp extends StatelessWidget {
  const MemoKernelApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider(create: (_) => sl<ThemeCubit>()..loadSavedTheme()),
        BlocProvider(create: (_) => sl<LocaleCubit>()),
        BlocProvider(create: (_) => sl<AuthBloc>()..add(const AuthCheckRequested())),
      ],
      child: BlocBuilder<ThemeCubit, ThemeMode>(
        builder: (context, themeMode) {
          return BlocBuilder<LocaleCubit, Locale?>(
            builder: (context, locale) {
              final effectiveLang =
                  locale?.languageCode ?? WidgetsBinding.instance.platformDispatcher.locale.languageCode;
              return MaterialApp(
                title: AppBranding.appName,
                debugShowCheckedModeBanner: false,
                theme: AppTheme.lightTheme(localeCode: effectiveLang),
                darkTheme: AppTheme.darkTheme(localeCode: effectiveLang),
                themeMode: themeMode,
                locale: locale,
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: const [
                  GlobalMaterialLocalizations.delegate,
                  GlobalWidgetsLocalizations.delegate,
                  GlobalCupertinoLocalizations.delegate,
                ],
                home: BlocBuilder<AuthBloc, AuthState>(
                  builder: (context, state) {
                    return switch (state) {
                      AuthInitial() => const Scaffold(
                          body: Center(child: CircularProgressIndicator()),
                        ),
                      AuthAuthenticated(:final user) => AppShellPage(user: user),
                      AuthLoading() || AuthUnauthenticated() => const AuthPage(),
                    };
                  },
                ),
              );
            },
          );
        },
      ),
    );
  }
}
