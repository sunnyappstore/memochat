import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/config/app_branding.dart';
import '../../../../core/constants/app_assets.dart';
import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../shared/bloc/theme_cubit.dart';
import '../../../../shared/widgets/language_picker_sheet.dart';
import '../bloc/auth_bloc.dart';

class AuthPage extends StatefulWidget {
  const AuthPage({super.key});

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  final _formKey = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  bool _isRegister = false;
  bool _obscurePassword = true;
  String _passwordValue = '';

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  void _switchMode(bool register) {
    if (_isRegister == register) return;
    FocusScope.of(context).unfocus();
    setState(() => _isRegister = register);
  }

  void _submit() {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final bloc = context.read<AuthBloc>();
    if (_isRegister) {
      bloc.add(
        AuthRegisterRequested(
          email: _emailCtrl.text.trim(),
          password: _passwordCtrl.text,
        ),
      );
    } else {
      bloc.add(
        AuthLoginRequested(
          email: _emailCtrl.text.trim(),
          password: _passwordCtrl.text,
        ),
      );
    }
  }

  Future<void> _openUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  int _passwordStrengthScore(String password) {
    if (password.isEmpty) return 0;
    var score = 0;
    if (password.length >= 8) score++;
    if (RegExp(r'[A-Z]').hasMatch(password) && RegExp(r'[a-z]').hasMatch(password)) {
      score++;
    }
    if (RegExp(r'[0-9]').hasMatch(password) ||
        RegExp(r'[!@#\$%^&*(),.?":{}|<>]').hasMatch(password)) {
      score++;
    }
    return score;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final surfaceColor = isDark ? AppColors.darkSurface : AppColors.lightSurface;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final inkPrimary = isDark ? AppColors.darkInkPrimary : AppColors.lightInkPrimary;
    final inkSecondary = isDark ? AppColors.darkInkSecondary : AppColors.lightInkSecondary;
    final inkMuted = isDark ? AppColors.darkInkMuted : AppColors.lightInkMuted;

    return Scaffold(
      body: Stack(
        children: [
          // Ambient Emerald & Warm Gold Background Orbs
          Positioned(
            top: -110,
            right: -90,
            child: IgnorePointer(
              child: Container(
                width: 280,
                height: 280,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      AppColors.emeraldPrimary.withValues(alpha: isDark ? 0.24 : 0.14),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            bottom: -120,
            left: -100,
            child: IgnorePointer(
              child: Container(
                width: 300,
                height: 300,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      AppColors.goldLight.withValues(alpha: isDark ? 0.14 : 0.15),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Main Foreground Content
          SafeArea(
            child: Column(
              children: [
                // Top Bar with Tagline Pill & Theme Toggle
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 16, 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: isDark ? AppColors.emeraldSoftDark : AppColors.emeraldSoft,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: AppColors.emeraldPrimary.withValues(alpha: 0.28),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.auto_awesome_rounded,
                              size: 14,
                              color: AppColors.emeraldPrimary,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              AppBranding.appTagline,
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: isDark
                                    ? AppColors.emeraldLight
                                    : AppColors.emeraldDark,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.2,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Material(
                            color: surfaceColor,
                            shape: CircleBorder(side: BorderSide(color: borderColor)),
                            child: IconButton(
                              onPressed: () => showLanguagePickerSheet(context),
                              icon: Icon(
                                Icons.translate_rounded,
                                size: 19,
                                color: inkPrimary,
                              ),
                              tooltip: context.l10n('hub_language'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Material(
                            color: surfaceColor,
                            shape: CircleBorder(side: BorderSide(color: borderColor)),
                            child: IconButton(
                              onPressed: () => context.read<ThemeCubit>().toggleTheme(),
                              icon: Icon(
                                isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                                size: 20,
                                color: inkPrimary,
                              ),
                              tooltip: isDark ? 'Switch to Light Mode' : 'Switch to Dark Mode',
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                Expanded(
                  child: Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 430),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Hero Brand Header
                            Center(
                              child: Container(
                                padding: const EdgeInsets.all(4),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(22),
                                  gradient: LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [
                                      AppColors.emeraldPrimary.withValues(alpha: 0.35),
                                      AppColors.goldLight.withValues(alpha: 0.35),
                                    ],
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: AppColors.emeraldPrimary.withValues(
                                        alpha: isDark ? 0.25 : 0.16,
                                      ),
                                      blurRadius: 24,
                                      offset: const Offset(0, 10),
                                    ),
                                  ],
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(18),
                                  child: Image.asset(
                                    AppAssets.logo,
                                    width: 68,
                                    height: 68,
                                    fit: BoxFit.cover,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),
                            AnimatedSwitcher(
                              duration: const Duration(milliseconds: 220),
                              child: Column(
                                key: ValueKey(_isRegister),
                                children: [
                                  Text(
                                    _isRegister
                                        ? context.l10n('auth_create_title')
                                        : context.l10n('auth_welcome_back'),
                                    textAlign: TextAlign.center,
                                    style: theme.textTheme.headlineMedium?.copyWith(
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.5,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    _isRegister
                                        ? context.l10n('auth_signup_sub')
                                        : context.l10n('auth_signin_sub'),
                                    textAlign: TextAlign.center,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: inkSecondary,
                                      height: 1.4,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 22),

                            // Elevated Auth Form Card
                            Container(
                              decoration: BoxDecoration(
                                color: surfaceColor,
                                borderRadius: BorderRadius.circular(24),
                                border: Border.all(color: borderColor),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(
                                      alpha: isDark ? 0.32 : 0.06,
                                    ),
                                    blurRadius: 28,
                                    offset: const Offset(0, 12),
                                  ),
                                ],
                              ),
                              padding: const EdgeInsets.all(22),
                              child: BlocBuilder<AuthBloc, AuthState>(
                                builder: (context, state) {
                                  final isLoading = state is AuthLoading;
                                  final errorMsg = state is AuthUnauthenticated
                                      ? state.errorMessage
                                      : null;

                                  return AutofillGroup(
                                    child: Form(
                                      key: _formKey,
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.stretch,
                                        children: [
                                          // Sleek Animated Mode Switcher
                                          _AuthModeToggle(
                                            isRegister: _isRegister,
                                            isDark: isDark,
                                            enabled: !isLoading,
                                            onChanged: _switchMode,
                                          ),
                                          const SizedBox(height: 20),

                                          // Email Field
                                          _FieldLabel(
                                            label: context.l10n('auth_email'),
                                            color: inkSecondary,
                                          ),
                                          const SizedBox(height: 6),
                                          TextFormField(
                                            controller: _emailCtrl,
                                            enabled: !isLoading,
                                            autofillHints: const [AutofillHints.email],
                                            keyboardType: TextInputType.emailAddress,
                                            textInputAction: TextInputAction.next,
                                            decoration: const InputDecoration(
                                              hintText: 'you@example.com',
                                              prefixIcon: Icon(
                                                Icons.mail_outline_rounded,
                                                size: 20,
                                              ),
                                            ),
                                            validator: (v) {
                                              final trimmed = v?.trim() ?? '';
                                              if (trimmed.isEmpty ||
                                                  !trimmed.contains('@') ||
                                                  !trimmed.contains('.')) {
                                                return 'Please enter a valid email address';
                                              }
                                              return null;
                                            },
                                          ),
                                          const SizedBox(height: 14),

                                          // Password Field
                                          _FieldLabel(
                                            label: context.l10n('auth_password'),
                                            color: inkSecondary,
                                          ),
                                          const SizedBox(height: 6),
                                          TextFormField(
                                            controller: _passwordCtrl,
                                            enabled: !isLoading,
                                            obscureText: _obscurePassword,
                                            autofillHints: _isRegister
                                                ? const [AutofillHints.newPassword]
                                                : const [AutofillHints.password],
                                            textInputAction: TextInputAction.done,
                                            onChanged: (v) {
                                              if (_isRegister) {
                                                setState(() => _passwordValue = v);
                                              }
                                            },
                                            onFieldSubmitted: (_) => _submit(),
                                            decoration: InputDecoration(
                                              hintText: _isRegister
                                                  ? 'Minimum 8 characters'
                                                  : 'Enter your password',
                                              prefixIcon: const Icon(
                                                Icons.lock_outline_rounded,
                                                size: 20,
                                              ),
                                              suffixIcon: IconButton(
                                                onPressed: () => setState(
                                                  () => _obscurePassword = !_obscurePassword,
                                                ),
                                                icon: Icon(
                                                  _obscurePassword
                                                      ? Icons.visibility_outlined
                                                      : Icons.visibility_off_outlined,
                                                  size: 20,
                                                ),
                                              ),
                                            ),
                                            validator: (v) {
                                              if (v == null || v.length < 8) {
                                                return 'Password must be at least 8 characters';
                                              }
                                              return null;
                                            },
                                          ),

                                          // Password Strength Bar (Register mode only)
                                          if (_isRegister && _passwordValue.isNotEmpty) ...[
                                            const SizedBox(height: 10),
                                            _PasswordStrengthBar(
                                              score: _passwordStrengthScore(_passwordValue),
                                              isDark: isDark,
                                            ),
                                          ],
                                          if (_isRegister) ...[
                                            const SizedBox(height: 10),
                                            Row(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Padding(
                                                  padding: const EdgeInsets.only(top: 1.5),
                                                  child: Icon(
                                                    Icons.verified_user_outlined,
                                                    size: 14,
                                                    color: inkMuted,
                                                  ),
                                                ),
                                                const SizedBox(width: 6),
                                                Expanded(
                                                  child: Text(
                                                    context.l10n('auth_password_tip'),
                                                    style: theme.textTheme.bodySmall?.copyWith(
                                                      color: inkMuted,
                                                      fontSize: 11.5,
                                                      height: 1.35,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],

                                          // Inline Error Alert
                                          if (errorMsg != null && errorMsg.isNotEmpty) ...[
                                            const SizedBox(height: 14),
                                            Container(
                                              padding: const EdgeInsets.symmetric(
                                                horizontal: 12,
                                                vertical: 11,
                                              ),
                                              decoration: BoxDecoration(
                                                color: AppColors.danger.withValues(alpha: 0.1),
                                                borderRadius: BorderRadius.circular(12),
                                                border: Border.all(
                                                  color:
                                                      AppColors.danger.withValues(alpha: 0.35),
                                                ),
                                              ),
                                              child: Row(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  const Icon(
                                                    Icons.error_outline_rounded,
                                                    color: AppColors.danger,
                                                    size: 18,
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Expanded(
                                                    child: Text(
                                                      errorMsg,
                                                      style: const TextStyle(
                                                        color: AppColors.danger,
                                                        fontSize: 12.5,
                                                        fontWeight: FontWeight.w500,
                                                        height: 1.35,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],

                                          const SizedBox(height: 20),

                                          // Gradient Primary CTA Button
                                          _GradientAuthButton(
                                            label: _isRegister
                                                ? context.l10n('auth_signup')
                                                : context.l10n('auth_signin'),
                                            isLoading: isLoading,
                                            onPressed: _submit,
                                          ),

                                          const SizedBox(height: 16),

                                          // Bottom Mode Switch Prompt
                                          Row(
                                            mainAxisAlignment: MainAxisAlignment.center,
                                            children: [
                                              Text(
                                                _isRegister
                                                    ? context.l10n('auth_already_have')
                                                    : context.l10n('auth_new_here'),
                                                style: theme.textTheme.bodySmall?.copyWith(
                                                  color: inkSecondary,
                                                ),
                                              ),
                                              TextButton(
                                                onPressed: isLoading
                                                    ? null
                                                    : () => _switchMode(!_isRegister),
                                                style: TextButton.styleFrom(
                                                  padding: const EdgeInsets.symmetric(
                                                    horizontal: 6,
                                                    vertical: 2,
                                                  ),
                                                  minimumSize: Size.zero,
                                                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                                ),
                                                child: Text(
                                                  _isRegister
                                                      ? context.l10n('auth_signin')
                                                      : context.l10n('auth_signup'),
                                                  style: TextStyle(
                                                    color: isDark
                                                        ? AppColors.emeraldLight
                                                        : AppColors.emeraldPrimary,
                                                    fontWeight: FontWeight.w700,
                                                    fontSize: 13,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),

                            const SizedBox(height: 20),

                            // Trust Feature Pills
                            Wrap(
                              alignment: WrapAlignment.center,
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                _TrustPill(
                                  icon: Icons.shield_outlined,
                                  label: 'Private Vault',
                                  isDark: isDark,
                                ),
                                _TrustPill(
                                  icon: Icons.notifications_active_outlined,
                                  label: 'Smart Reminders',
                                  isDark: isDark,
                                ),
                                _TrustPill(
                                  icon: Icons.send_rounded,
                                  label: 'Telegram Sync',
                                  isDark: isDark,
                                ),
                              ],
                            ),

                            const SizedBox(height: 16),

                            // Legal Links Footer
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                GestureDetector(
                                  onTap: () => _openUrl(AppBranding.privacyPolicyUrl),
                                  child: Text(
                                    'Privacy Policy',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: inkMuted,
                                      decoration: TextDecoration.underline,
                                      decorationColor: inkMuted,
                                    ),
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 10),
                                  child: Text(
                                    '•',
                                    style: TextStyle(color: inkMuted),
                                  ),
                                ),
                                GestureDetector(
                                  onTap: () => _openUrl(AppBranding.termsOfServiceUrl),
                                  child: Text(
                                    'Terms of Service',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: inkMuted,
                                      decoration: TextDecoration.underline,
                                      decorationColor: inkMuted,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: Theme.of(context).textTheme.labelMedium?.copyWith(
        color: color,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

class _AuthModeToggle extends StatelessWidget {
  const _AuthModeToggle({
    required this.isRegister,
    required this.isDark,
    required this.enabled,
    required this.onChanged,
  });

  final bool isRegister;
  final bool isDark;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final trackColor = isDark ? AppColors.darkInput : const Color(0xFFF3EFE6);
    final activePillColor = isDark ? AppColors.emeraldPrimary : AppColors.lightSurface;
    final activeTextColor = isDark ? Colors.white : AppColors.emeraldDark;
    final inactiveTextColor = isDark ? AppColors.darkInkMuted : AppColors.lightInkSecondary;

    return Container(
      height: 46,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: trackColor,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Stack(
        children: [
          AnimatedAlign(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            alignment: isRegister
                ? AlignmentDirectional.centerEnd
                : AlignmentDirectional.centerStart,
            child: FractionallySizedBox(
              widthFactor: 0.5,
              heightFactor: 1,
              child: Container(
                decoration: BoxDecoration(
                  color: activePillColor,
                  borderRadius: BorderRadius.circular(11),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.08),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Row(
            children: [
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: enabled ? () => onChanged(false) : null,
                  child: Center(
                    child: Text(
                      context.l10n('auth_signin'),
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: !isRegister ? activeTextColor : inactiveTextColor,
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: enabled ? () => onChanged(true) : null,
                  child: Center(
                    child: Text(
                      context.l10n('auth_signup'),
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: isRegister ? activeTextColor : inactiveTextColor,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PasswordStrengthBar extends StatelessWidget {
  const _PasswordStrengthBar({required this.score, required this.isDark});

  final int score;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (score) {
      <= 1 => ('Weak password', AppColors.danger),
      2 => ('Fair password', AppColors.warning),
      _ => ('Strong password', AppColors.emeraldPrimary),
    };

    final inactiveColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: List.generate(3, (index) {
            final filled = index < score;
            return Expanded(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                height: 4,
                margin: EdgeInsets.only(right: index < 2 ? 6 : 0),
                decoration: BoxDecoration(
                  color: filled ? color : inactiveColor,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            );
          }),
        ),
        const SizedBox(height: 5),
        Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
      ],
    );
  }
}

class _GradientAuthButton extends StatelessWidget {
  const _GradientAuthButton({
    required this.label,
    required this.isLoading,
    required this.onPressed,
  });

  final String label;
  final bool isLoading;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 52,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isLoading
              ? [
                  AppColors.emeraldPrimary.withValues(alpha: 0.65),
                  AppColors.emeraldDark.withValues(alpha: 0.65),
                ]
              : const [
                  AppColors.emeraldPrimary,
                  AppColors.emeraldDark,
                ],
        ),
        boxShadow: isLoading
            ? null
            : [
                BoxShadow(
                  color: AppColors.emeraldPrimary.withValues(alpha: 0.32),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: isLoading ? null : onPressed,
          child: Center(
            child: isLoading
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: Colors.white,
                    ),
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.2,
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Icon(
                        Icons.arrow_forward_rounded,
                        color: Colors.white,
                        size: 18,
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class _TrustPill extends StatelessWidget {
  const _TrustPill({
    required this.icon,
    required this.label,
    required this.isDark,
  });

  final IconData icon;
  final String label;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 13.5,
            color: isDark ? AppColors.emeraldLight : AppColors.emeraldPrimary,
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: isDark ? AppColors.darkInkSecondary : AppColors.lightInkSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
