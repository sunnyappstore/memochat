import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/theme/app_colors.dart';
import '../bloc/locale_cubit.dart';
import 'app_bottom_sheet.dart';

void showLanguagePickerSheet(BuildContext context) {
  final currentLocale = context.read<LocaleCubit>().state;
  final currentCode = currentLocale?.languageCode;

  showAppBottomSheet<void>(
    context: context,
    builder: (ctx) => AppSheetContainer(
      icon: Icons.translate_rounded,
      title: context.l10n('hub_language'),
      subtitle: context.l10n('hub_language_sub'),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(ctx).size.height * 0.52,
        ),
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              dense: true,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              selected: currentCode == null,
              leading: Icon(
                currentCode == null ? Icons.check_circle_rounded : Icons.auto_awesome_rounded,
                size: 19,
                color: currentCode == null ? AppColors.emeraldPrimary : null,
              ),
              title: Text(
                context.l10n('hub_language_auto'),
                style: TextStyle(
                  fontWeight: currentCode == null ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
              onTap: () {
                context.read<LocaleCubit>().setLocale(null);
                Navigator.pop(ctx);
              },
            ),
            const SizedBox(height: 4),
            ...AppLocalizations.supportedLanguages.map((lang) {
              final selected = currentCode == lang.code;
              return ListTile(
                dense: true,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                selected: selected,
                leading: Icon(
                  selected ? Icons.check_circle_rounded : Icons.language_rounded,
                  size: 19,
                  color: selected ? AppColors.emeraldPrimary : null,
                ),
                title: Text(
                  lang.nativeName,
                  style: TextStyle(
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
                subtitle: Text(lang.englishName, style: const TextStyle(fontSize: 11.5)),
                trailing: Text(
                  lang.code.toUpperCase(),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: selected ? AppColors.emeraldPrimary : null,
                  ),
                ),
                onTap: () {
                  context.read<LocaleCubit>().setLocale(lang.code);
                  Navigator.pop(ctx);
                },
              );
            }),
          ],
        ),
      ),
    ),
  );
}
