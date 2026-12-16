import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../shared/widgets/app_bottom_sheet.dart';
import '../../../auth/data/models/user_model.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';

class ProfilePage extends StatelessWidget {
  final UserModel initialUser;

  const ProfilePage({super.key, required this.initialUser});

  static const _commonTimezones = [
    'Asia/Dhaka',
    'Asia/Kolkata',
    'Asia/Dubai',
    'Asia/Singapore',
    'Asia/Tokyo',
    'Europe/London',
    'Europe/Berlin',
    'America/New_York',
    'America/Chicago',
    'America/Los_Angeles',
    'Australia/Sydney',
    'UTC',
  ];

  void _openTimezonePickerSheet(BuildContext context, UserModel user) {
    String query = '';
    showAppBottomSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final filtered = _commonTimezones
              .where((tz) => tz.toLowerCase().contains(query.toLowerCase()))
              .toList();
          return AppSheetContainer(
            icon: Icons.public_rounded,
            title: ctx.l10n('profile_select_tz'),
            subtitle: ctx.l10n('sheet_tz_sub'),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  decoration: InputDecoration(
                    hintText: ctx.l10n('sheet_tz_search'),
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                  ),
                  onChanged: (v) => setModalState(() => query = v.trim()),
                ),
                const SizedBox(height: 12),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(ctx).size.height * 0.38,
                  ),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 6),
                    itemBuilder: (_, idx) {
                      final tz = filtered[idx];
                      final selected = tz == user.timezone;
                      return ListTile(
                        dense: true,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        selected: selected,
                        leading: Icon(
                          selected ? Icons.check_circle_rounded : Icons.schedule_rounded,
                          size: 18,
                          color: selected ? AppColors.emeraldPrimary : null,
                        ),
                        title: Text(
                          tz,
                          style: TextStyle(
                            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                        onTap: () {
                          Navigator.pop(ctx);
                          context.read<AuthBloc>().add(AuthTimezoneUpdateRequested(tz));
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _openEditProfileDialog(BuildContext context, UserModel user) {
    final nameCtrl = TextEditingController(text: user.name);
    final bioCtrl = TextEditingController(text: user.bio);
    final formKey = GlobalKey<FormState>();

    showAppBottomSheet<void>(
      context: context,
      builder: (ctx) => AppSheetContainer(
        icon: Icons.person_outline_rounded,
        title: ctx.l10n('sheet_profile_edit_title'),
        subtitle: ctx.l10n('sheet_profile_edit_sub'),
        child: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                ctx.l10n('sheet_profile_name'),
                style: Theme.of(ctx).textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
              ),
              const SizedBox(height: 6),
              TextFormField(
                controller: nameCtrl,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                  hintText: ctx.l10n('sheet_profile_name'),
                  prefixIcon: const Icon(Icons.person_outline_rounded, size: 20),
                ),
                validator: (v) {
                  if (v == null || v.trim().length < 2) {
                    return 'Name must be at least 2 characters';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),
              Text(
                ctx.l10n('sheet_profile_bio'),
                style: Theme.of(ctx).textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
              ),
              const SizedBox(height: 6),
              TextFormField(
                controller: bioCtrl,
                maxLines: 2,
                maxLength: 240,
                decoration: const InputDecoration(
                  hintText: 'Role, goals, or preferences for your AI',
                  prefixIcon: Icon(Icons.info_outline_rounded, size: 20),
                ),
              ),
              const SizedBox(height: 16),
              AppSheetPrimaryButton(
                label: context.l10n('save'),
                icon: Icons.check_rounded,
                onPressed: () {
                  if (!(formKey.currentState?.validate() ?? false)) return;
                  context.read<AuthBloc>().add(
                        AuthProfileUpdateRequested(
                          name: nameCtrl.text.trim(),
                          bio: bioCtrl.text.trim(),
                        ),
                      );
                  Navigator.pop(ctx);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final surface = isDark ? AppColors.darkSurface : AppColors.lightSurface;
    final border = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final inkPrimary = isDark ? AppColors.darkInkPrimary : AppColors.lightInkPrimary;
    final inkMuted = isDark ? AppColors.darkInkMuted : AppColors.lightInkMuted;

    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n('profile_title'), style: const TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: BlocConsumer<AuthBloc, AuthState>(
        listener: (context, authState) {
          if (authState is AuthAuthenticated) {
            if (authState.profileFeedback != null && authState.profileFeedback!.isNotEmpty) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(authState.profileFeedback!)),
              );
            } else if (authState.profileError != null && authState.profileError!.isNotEmpty) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(authState.profileError!),
                  backgroundColor: AppColors.danger,
                ),
              );
            }
          } else if (authState is AuthUnauthenticated) {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).popUntil((route) => route.isFirst);
            }
          }
        },
        builder: (context, authState) {
          final user = authState is AuthAuthenticated ? authState.user : initialUser;

          return ResponsiveContent(
            maxWidth: 720,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 36),
              children: [
                // Profile Identity Card
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: surface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: border),
                  ),
                  child: Column(
                    children: [
                      Container(
                        width: 72,
                        height: 72,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [AppColors.emeraldLight, AppColors.emeraldPrimary, AppColors.emeraldDeep],
                          ),
                        ),
                        child: Center(
                          child: Text(
                            user.initials,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 24,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        user.name,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: inkPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        user.email,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(color: inkMuted),
                      ),
                      if (user.bio.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(
                          user.bio,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium,
                        ),
                      ],
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: () => _openEditProfileDialog(context, user),
                        icon: const Icon(Icons.edit_outlined, size: 17),
                        label: Text(context.l10n('hub_edit')),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 16),

                // Account Preferences Card
                Material(
                  color: surface,
                  clipBehavior: Clip.antiAlias,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                    side: BorderSide(color: border),
                  ),
                  child: Column(
                    children: [
                      ListTile(
                        leading: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: AppColors.emeraldText(isDark).withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            Icons.public_rounded,
                            size: 18,
                            color: AppColors.emeraldText(isDark),
                          ),
                        ),
                        title: Text(context.l10n('profile_timezone'), style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(
                          user.timezone,
                          style: TextStyle(color: inkMuted, fontSize: 12.5),
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => _openTimezonePickerSheet(context, user),
                      ),
                      Divider(height: 1, color: border),
                      ListTile(
                        leading: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: AppColors.infoText(isDark).withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            Icons.person_outline_rounded,
                            size: 18,
                            color: AppColors.infoText(isDark),
                          ),
                        ),
                        title: Text(context.l10n('profile_name_bio'), style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(
                          context.l10n('profile_name_bio_sub'),
                          style: TextStyle(color: inkMuted, fontSize: 12.5),
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => _openEditProfileDialog(context, user),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 16),

                // Sign Out Card
                Material(
                  color: surface,
                  clipBehavior: Clip.antiAlias,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                    side: BorderSide(color: border),
                  ),
                  child: ListTile(
                    leading: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.dangerText(isDark).withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        Icons.logout_rounded,
                        size: 18,
                        color: AppColors.dangerText(isDark),
                      ),
                    ),
                    title: Text(
                      context.l10n('hub_sign_out'),
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: AppColors.dangerText(isDark),
                      ),
                    ),
                    subtitle: Text(
                      context.l10n('profile_sign_out_sub'),
                      style: TextStyle(color: inkMuted, fontSize: 12),
                    ),
                    onTap: () {
                      context.read<AuthBloc>().add(const AuthLogoutRequested());
                    },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
