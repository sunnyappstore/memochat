import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/network/api_endpoints.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../shared/widgets/app_bottom_sheet.dart';
import '../../../../shared/widgets/state_views.dart';
import '../bloc/hub_bloc.dart';

class VaultPage extends StatelessWidget {
  final String userId;

  const VaultPage({super.key, required this.userId});

  String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  IconData _kindIcon(String kind) {
    return switch (kind.toLowerCase()) {
      'image' => Icons.image_outlined,
      'pdf' => Icons.picture_as_pdf_outlined,
      'audio' => Icons.audiotrack_rounded,
      _ => Icons.insert_drive_file_outlined,
    };
  }

  Color _kindColor(String kind, bool isDark) {
    return switch (kind.toLowerCase()) {
      'image' => AppColors.emeraldText(isDark),
      'pdf' => AppColors.dangerText(isDark),
      'audio' => isDark ? const Color(0xFFA78BFA) : const Color(0xFF7C3AED),
      _ => AppColors.infoText(isDark),
    };
  }

  static const int _maxUploadBytes = 3355443; // ~3.2 MB raw (~4.25 MB base64, safely under Vercel 4.5 MB limit)

  String _resolveExtension(PlatformFile picked) {
    final direct = (picked.extension ?? '').trim().toLowerCase();
    if (direct.isNotEmpty) return direct;
    final name = picked.name.trim();
    final dot = name.lastIndexOf('.');
    if (dot != -1 && dot < name.length - 1) {
      return name.substring(dot + 1).toLowerCase();
    }
    return '';
  }

  Future<void> _pickAndUpload(BuildContext context) async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['jpg', 'jpeg', 'png', 'webp', 'pdf', 'mp3', 'wav', 'm4a', 'ogg'],
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final picked = result.files.first;
      Uint8List? bytes = picked.bytes;
      if (bytes == null && picked.path != null) {
        bytes = await File(picked.path!).readAsBytes();
      }
      if (!context.mounted) return;
      if (bytes == null || bytes.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not read the selected file. Please pick it from local storage.'),
            backgroundColor: AppColors.danger,
          ),
        );
        return;
      }
      if (bytes.length > _maxUploadBytes) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'File is too large (${_formatSize(bytes.length)}). Max allowed is 3.2 MB per upload.',
            ),
            backgroundColor: AppColors.danger,
          ),
        );
        return;
      }

      final ext = _resolveExtension(picked);
      final mime = switch (ext) {
        'jpg' || 'jpeg' => 'image/jpeg',
        'png' => 'image/png',
        'webp' => 'image/webp',
        'pdf' => 'application/pdf',
        'mp3' => 'audio/mpeg',
        'wav' => 'audio/wav',
        'm4a' => 'audio/mp4',
        'ogg' => 'audio/ogg',
        _ => 'application/octet-stream',
      };

      context.read<HubBloc>().add(
            HubVaultUploadRequested(
              userId: userId,
              filename: picked.name,
              mimeType: mime,
              dataBase64: base64Encode(bytes),
            ),
          );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to select file: $e'),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final surface = isDark ? AppColors.darkSurface : AppColors.lightSurface;
    final border = isDark ? AppColors.darkBorder : AppColors.lightBorder;

    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n('vault_title')),
      ),
      floatingActionButton: BlocBuilder<HubBloc, HubState>(
        builder: (context, state) {
          return FloatingActionButton.extended(
            heroTag: 'vault_upload_fab',
            onPressed: state.isLoading ? null : () => _pickAndUpload(context),
            backgroundColor: AppColors.emeraldPrimary,
            foregroundColor: Colors.white,
            icon: state.isLoading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : const Icon(Icons.cloud_upload_outlined),
            label: Text(
              state.isLoading ? context.l10n('vault_uploading') : context.l10n('vault_upload'),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          );
        },
      ),
      body: BlocConsumer<HubBloc, HubState>(
        listenWhen: (prev, curr) =>
            (curr.errorMessage != null && curr.errorMessage != prev.errorMessage) ||
            (curr.infoMessage != null && curr.infoMessage != prev.infoMessage),
        listener: (context, state) {
          if (state.errorMessage != null && state.errorMessage!.isNotEmpty) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(state.errorMessage!),
                backgroundColor: AppColors.danger,
              ),
            );
          } else if (state.infoMessage != null && state.infoMessage!.isNotEmpty) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(state.infoMessage!),
                backgroundColor: AppColors.emeraldPrimary,
              ),
            );
          }
        },
        builder: (context, state) {
          final files = state.overview.files;
          final totalBytes = files.fold<int>(0, (sum, f) => sum + f.sizeBytes);

          if (state.isLoading && files.isEmpty) {
            return const Center(child: CircularProgressIndicator());
          }

          return ResponsiveContent(
            maxWidth: 920,
            child: Column(
              children: [
                if (state.isLoading)
                  const LinearProgressIndicator(
                    minHeight: 3,
                    color: AppColors.emeraldPrimary,
                  ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: border),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          color: AppColors.info.withValues(alpha: 0.13),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(Icons.cloud_done_outlined, color: AppColors.info),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${files.length} Archived File${files.length == 1 ? '' : 's'}',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              'Total size: ${_formatSize(totalBytes)} · Indexed for AI recall',
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      if (state.isLoading)
                        const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: files.isEmpty
                    ? AppEmptyView(
                        icon: Icons.cloud_upload_outlined,
                        title: 'Your Cloud Vault is Empty',
                        subtitle:
                            'Upload receipts, PDFs, photos, or voice notes so MemoKernel can archive and recall them anytime.',
                        actionLabel: 'Upload First File',
                        onAction: () => _pickAndUpload(context),
                      )
                    : RefreshIndicator(
                        onRefresh: () async =>
                            context.read<HubBloc>().add(HubLoadRequested(userId)),
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 6, 16, 96),
                          itemCount: files.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 10),
                          itemBuilder: (_, idx) {
                            final f = files[idx];
                            final accent = _kindColor(f.kind, isDark);
                            final url = f.downloadUrl.isNotEmpty
                                ? f.downloadUrl
                                : '${ApiEndpoints.baseUrl}/api/users/$userId/files/${f.id}/download';

                            return Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: surface,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: border),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.all(9),
                                        decoration: BoxDecoration(
                                          color: accent.withValues(alpha: 0.13),
                                          borderRadius: BorderRadius.circular(11),
                                        ),
                                        child: Icon(_kindIcon(f.kind), size: 19, color: accent),
                                      ),
                                      const SizedBox(width: 11),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              f.filename,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: theme.textTheme.titleSmall?.copyWith(
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            Text(
                                              '${_formatSize(f.sizeBytes)} · ${DateFormat('MMM d, y').format(f.createdAt.toLocal())}',
                                              style: theme.textTheme.bodySmall,
                                            ),
                                          ],
                                        ),
                                      ),
                                      IconButton(
                                        onPressed: () {
                                          final uri = Uri.tryParse(url);
                                          if (uri != null) {
                                            launchUrl(uri, mode: LaunchMode.externalApplication);
                                          }
                                        },
                                        icon: const Icon(Icons.open_in_new_rounded, size: 19),
                                        tooltip: 'Open File',
                                      ),
                                      IconButton(
                                        onPressed: () async {
                                          final ok = await showConfirmDeleteSheet(
                                            context: context,
                                            title: context.l10n('confirm_delete_file'),
                                            message: f.filename,
                                          );
                                          if (ok && context.mounted) {
                                            context.read<HubBloc>().add(
                                                  HubVaultDeleteRequested(
                                                    userId: userId,
                                                    fileId: f.id,
                                                  ),
                                                );
                                          }
                                        },
                                        icon: Icon(
                                          Icons.delete_outline_rounded,
                                          size: 19,
                                          color: AppColors.danger.withValues(alpha: 0.85),
                                        ),
                                        tooltip: 'Delete File',
                                      ),
                                    ],
                                  ),
                                  if (f.extractedSummary.isNotEmpty) ...[
                                    const SizedBox(height: 8),
                                    Container(
                                      width: double.infinity,
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                        color: isDark
                                            ? AppColors.darkInput
                                            : const Color(0xFFF6F3EB),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Text(
                                        f.extractedSummary,
                                        maxLines: 3,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.bodySmall?.copyWith(height: 1.4),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            );
                          },
                        ),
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
