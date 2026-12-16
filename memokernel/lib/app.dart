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
import 'shared/widgets/splash_page.dart';

class MemoKernelApp extends StatefulWidget {
  const MemoKernelApp({super.key});

  @override
  State<MemoKernelApp> createState() => _MemoKernelAppState();
}

class _MemoKernelAppState extends State<MemoKernelApp> {
  bool _minSplashDone = false;

  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _minSplashDone = true);
    });
  }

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
                    final Widget target = (!_minSplashDone || state is AuthInitial)
                        ? const SplashPage(key: ValueKey('splash'))
                        : switch (state) {
                            AuthAuthenticated(:final user) =>
                              AppShellPage(key: const ValueKey('shell'), user: user),
                            AuthInitial() => const SplashPage(key: ValueKey('splash')),
                            AuthLoading() || AuthUnauthenticated() =>
                              const AuthPage(key: ValueKey('auth')),
                          };
                    return AnimatedSwitcher(
                      duration: const Duration(milliseconds: 350),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      child: target,
                    );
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
