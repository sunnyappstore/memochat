import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/config/app_branding.dart';
import '../../../../core/constants/app_assets.dart';
import '../../../../core/di/injection_container.dart';
import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/network/api_endpoints.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../shared/widgets/app_bottom_sheet.dart';
import '../../../hub/data/models/hub_models.dart';
import '../../../hub/presentation/bloc/hub_bloc.dart';
import '../../data/models/chat_models.dart';
import '../bloc/chat_bloc.dart';

class ChatPage extends StatefulWidget {
  final String userId;
  final String? initialPrompt;

  const ChatPage({super.key, required this.userId, this.initialPrompt});

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final _inputCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  bool _hasText = false;
  ChatAttachmentPayload? _pendingAttachment;

  bool get _canSend => _hasText || _pendingAttachment != null;

  @override
  void initState() {
    super.initState();
    _inputCtrl.addListener(() {
      final nonEmpty = _inputCtrl.text.trim().isNotEmpty;
      if (nonEmpty != _hasText) {
        setState(() => _hasText = nonEmpty);
      }
    });
    final prompt = widget.initialPrompt?.trim();
    if (prompt != null && prompt.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _send(prompt);
      });
    }
  }

  @override
  void dispose() {
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  static const int _maxAttachmentBytes = 3355443; // ~3.2 MB raw (~4.25 MB base64, under Vercel 4.5 MB limit)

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

  Future<void> _pickAttachment() async {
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
      if (!mounted) return;
      if (bytes == null || bytes.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not read the selected file. Please pick it from local storage.'),
            backgroundColor: AppColors.danger,
          ),
        );
        return;
      }
      if (bytes.length > _maxAttachmentBytes) {
        final mb = (bytes.length / (1024 * 1024)).toStringAsFixed(1);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('File is too large ($mb MB). Max allowed is 3.2 MB per attachment.'),
            backgroundColor: AppColors.danger,
          ),
        );
        return;
      }

      final ext = _resolveExtension(picked);
      final (kind, mime) = switch (ext) {
        'jpg' || 'jpeg' => ('image', 'image/jpeg'),
        'png' => ('image', 'image/png'),
        'webp' => ('image', 'image/webp'),
        'pdf' => ('pdf', 'application/pdf'),
        'mp3' => ('audio', 'audio/mpeg'),
        'wav' => ('audio', 'audio/wav'),
        'm4a' => ('audio', 'audio/mp4'),
        'ogg' => ('audio', 'audio/ogg'),
        _ => ('image', 'application/octet-stream'),
      };

      setState(() {
        _pendingAttachment = ChatAttachmentPayload(
          kind: kind,
          mimeType: mime,
          dataBase64: base64Encode(bytes!),
          filename: picked.name,
        );
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to attach file: $e'),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  void _send([String? preset]) {
    final text = (preset ?? _inputCtrl.text).trim();
    final att = preset == null ? _pendingAttachment : null;
    if (text.isEmpty && att == null) return;
    if (preset == null) {
      _inputCtrl.clear();
      setState(() => _pendingAttachment = null);
    }
    context.read<ChatBloc>().add(
          ChatSendMessageRequested(
            userId: widget.userId,
            message: text,
            attachments: att != null ? [att] : const [],
          ),
        );
    Future.delayed(const Duration(milliseconds: 120), () {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent + 160,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  Future<void> _onRefresh() async {
    final chatBloc = context.read<ChatBloc>();
    final hubBloc = context.read<HubBloc>();
    final doneFuture = chatBloc.stream
        .skipWhile((s) => !s.isLoading)
        .firstWhere((s) => !s.isLoading)
        .timeout(const Duration(seconds: 8), onTimeout: () => chatBloc.state);
    chatBloc.add(ChatLoadConversations(widget.userId));
    hubBloc.add(HubLoadRequested(widget.userId));
    await doneFuture;
  }

  void _copyMessage(BuildContext context, String text) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Copied to clipboard'),
        duration: Duration(seconds: 1),
      ),
    );
  }

  void _openReportSheet(BuildContext context, ChatMessageModel msg) {
    final detailsCtrl = TextEditingController();
    String selectedReason = 'inaccurate';

    showAppBottomSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AppSheetContainer(
          icon: Icons.flag_outlined,
          iconColor: AppColors.danger,
          title: ctx.l10n('chat_report_title'),
          subtitle: ctx.l10n('chat_report_sub'),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ('inaccurate', ctx.l10n('report_inaccurate')),
                  ('harmful', ctx.l10n('report_harmful')),
                  ('offensive', ctx.l10n('report_offensive')),
                  ('other', ctx.l10n('report_other')),
                ].map((entry) {
                  final (val, label) = entry;
                  return AppSheetPillChip(
                    label: label,
                    selected: selectedReason == val,
                    accent: AppColors.danger,
                    onTap: () => setModalState(() => selectedReason = val),
                  );
                }).toList(),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: detailsCtrl,
                maxLines: 2,
                maxLength: 300,
                decoration: InputDecoration(
                  hintText: ctx.l10n('sheet_fin_note'),
                ),
              ),
              const SizedBox(height: 16),
              AppSheetPrimaryButton(
                label: ctx.l10n('chat_report_submit'),
                icon: Icons.flag_rounded,
                isDanger: true,
                onPressed: () async {
                  Navigator.pop(ctx);
                  try {
                    await sl<DioClient>().post(
                      ApiEndpoints.reportAiMessage,
                      data: {
                        'messageId': msg.id,
                        'conversationId': msg.conversationId,
                        'reason': selectedReason,
                        'details': detailsCtrl.text.trim(),
                        'snippet': msg.content.length > 200
                            ? msg.content.substring(0, 200)
                            : msg.content,
                      },
                    );
                  } catch (_) {
                    // Graceful fallback if offline
                  }
                  if (mounted) {
                    ScaffoldMessenger.of(this.context).showSnackBar(
                      SnackBar(
                        content: Text(this.context.l10n('chat_report_thanks')),
                        backgroundColor: AppColors.emeraldPrimary,
                      ),
                    );
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openConversationsSheet(BuildContext context, ChatState state) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showAppBottomSheet<void>(
      context: context,
      builder: (ctx) => AppSheetContainer(
        icon: Icons.history_rounded,
        title: context.l10n('chat_conversations'),
        subtitle: '${state.conversations.length} saved thread${state.conversations.length == 1 ? '' : 's'}',
        trailingHeaderAction: FilledButton.icon(
          onPressed: () {
            Navigator.pop(ctx);
            context.read<ChatBloc>().add(ChatNewConversationRequested(widget.userId));
          },
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            minimumSize: Size.zero,
          ),
          icon: const Icon(Icons.add_rounded, size: 16),
          label: Text(context.l10n('chat_new'), style: const TextStyle(fontSize: 12)),
        ),
        child: state.conversations.isEmpty
            ? Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Column(
                  children: [
                    Text(
                      ctx.l10n('sheet_conv_empty'),
                      textAlign: TextAlign.center,
                      style: Theme.of(ctx).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 16),
                    AppSheetPrimaryButton(
                      label: ctx.l10n('sheet_conv_start'),
                      icon: Icons.add_comment_rounded,
                      onPressed: () {
                        Navigator.pop(ctx);
                        context.read<ChatBloc>().add(ChatNewConversationRequested(widget.userId));
                      },
                    ),
                  ],
                ),
              )
            : ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.48,
                ),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: state.conversations.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, idx) {
                    final c = state.conversations[idx];
                    final active = c.id == state.activeConversationId;
                    return Material(
                      color: active
                          ? (isDark ? AppColors.emeraldSoftDark : AppColors.emeraldSoft)
                          : (isDark ? AppColors.darkInput : const Color(0xFFF6F3EB)),
                      borderRadius: BorderRadius.circular(14),
                      child: ListTile(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: active
                              ? BorderSide(
                                  color: AppColors.emeraldPrimary.withValues(alpha: 0.4),
                                )
                              : BorderSide.none,
                        ),
                        leading: Icon(
                          active
                              ? Icons.chat_bubble_rounded
                              : Icons.chat_bubble_outline_rounded,
                          size: 19,
                          color: active
                              ? (isDark ? AppColors.emeraldLight : AppColors.emeraldPrimary)
                              : null,
                        ),
                        title: Text(
                          c.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                        trailing: active
                            ? const Icon(
                                Icons.check_circle_rounded,
                                size: 18,
                                color: AppColors.emeraldPrimary,
                              )
                            : const Icon(Icons.chevron_right_rounded, size: 18),
                        onTap: () {
                          Navigator.pop(ctx);
                          context.read<ChatBloc>().add(
                                ChatSelectConversation(
                                  userId: widget.userId,
                                  conversationId: c.id,
                                ),
                              );
                        },
                      ),
                    );
                  },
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
    final inkMuted = isDark ? AppColors.darkInkMuted : AppColors.lightInkMuted;

    return BlocConsumer<ChatBloc, ChatState>(
      listener: (context, state) {
        if (state.errorMessage != null && state.errorMessage!.isNotEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(state.errorMessage!), backgroundColor: AppColors.danger),
          );
        }
      },
      builder: (context, state) {
        return Scaffold(
          appBar: AppBar(
            titleSpacing: Navigator.of(context).canPop() ? 4 : 16,
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(11),
                    gradient: LinearGradient(
                      colors: [
                        AppColors.emeraldPrimary.withValues(alpha: 0.4),
                        AppColors.goldLight.withValues(alpha: 0.4),
                      ],
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(9),
                    child: Image.asset(AppAssets.logo, width: 32, height: 32, fit: BoxFit.cover),
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        AppBranding.appName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      Row(
                        children: [
                          Container(
                            width: 6.5,
                            height: 6.5,
                            decoration: const BoxDecoration(
                              color: AppColors.emeraldLight,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              AppBranding.appTagline,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontSize: 11,
                                color: inkMuted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            actions: [
              _HeaderIconButton(
                icon: Icons.history_rounded,
                tooltip: 'Conversations',
                isDark: isDark,
                onTap: () => _openConversationsSheet(context, state),
              ),
              const SizedBox(width: 6),
              _HeaderIconButton(
                icon: Icons.edit_square,
                tooltip: 'New Chat',
                isDark: isDark,
                onTap: () =>
                    context.read<ChatBloc>().add(ChatNewConversationRequested(widget.userId)),
              ),
              const SizedBox(width: 12),
            ],
          ),
          body: Column(
            children: [
              Expanded(
                child: ResponsiveContent(
                  maxWidth: 860,
                  child: state.isLoading && state.messages.isEmpty
                      ? const Center(child: CircularProgressIndicator())
                      : RefreshIndicator(
                          color: AppColors.emeraldPrimary,
                          onRefresh: _onRefresh,
                          child: state.messages.isEmpty
                              ? _buildWelcomeEmpty(context, isDark)
                              : ListView.builder(
                                  controller: _scrollCtrl,
                                  physics: const AlwaysScrollableScrollPhysics(),
                                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                                  itemCount: state.messages.length + (state.isSending ? 1 : 0),
                                  itemBuilder: (_, idx) {
                                    if (idx == state.messages.length) {
                                      return _ThinkingBubble(isDark: isDark);
                                    }
                                    final msg = state.messages[idx];
                                    final isUser = msg.role == 'user';
                                    if (isUser) {
                                      return _UserMessageBubble(content: msg.content);
                                    }
                                    return _AssistantMessageBubble(
                                      userId: widget.userId,
                                      content: msg.content,
                                      provider: msg.provider,
                                      latencyMs: msg.latencyMs,
                                      isDark: isDark,
                                      vaultFiles: context.watch<HubBloc>().state.overview.files,
                                      onCopy: () => _copyMessage(context, msg.content),
                                      onReport: () => _openReportSheet(context, msg),
                                    );
                                  },
                                ),
                        ),
                ),
              ),

              // Floating Capsule Composer with Attachment Support
              Container(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                decoration: BoxDecoration(
                  color: surface,
                  border: Border(top: BorderSide(color: border)),
                ),
                child: ResponsiveContent(
                  maxWidth: 860,
                  child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_pendingAttachment != null)
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                        decoration: BoxDecoration(
                          color: isDark ? AppColors.emeraldSoftDark : AppColors.emeraldSoft,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: AppColors.emeraldPrimary.withValues(alpha: 0.3),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _pendingAttachment!.kind == 'image'
                                  ? Icons.image_outlined
                                  : _pendingAttachment!.kind == 'pdf'
                                      ? Icons.picture_as_pdf_outlined
                                      : Icons.audiotrack_rounded,
                              size: 16,
                              color: AppColors.emeraldPrimary,
                            ),
                            const SizedBox(width: 7),
                            Flexible(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 210),
                                child: Text(
                                  _pendingAttachment!.filename,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: isDark ? AppColors.emeraldLight : AppColors.emeraldDark,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            GestureDetector(
                              onTap: () => setState(() => _pendingAttachment = null),
                              child: Icon(Icons.close_rounded, size: 15, color: inkMuted),
                            ),
                          ],
                        ),
                      ),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Material(
                          color: isDark ? AppColors.darkInput : const Color(0xFFF5F2EA),
                          shape: CircleBorder(side: BorderSide(color: border)),
                          child: IconButton(
                            onPressed: state.isSending ? null : _pickAttachment,
                            icon: Icon(Icons.attach_file_rounded, size: 20, color: inkMuted),
                            tooltip: 'Attach Image, PDF or Audio',
                            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                            padding: EdgeInsets.zero,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Container(
                            decoration: BoxDecoration(
                              color: isDark ? AppColors.darkInput : const Color(0xFFF5F2EA),
                              borderRadius: BorderRadius.circular(22),
                              border: Border.all(color: border),
                            ),
                            child: TextField(
                              controller: _inputCtrl,
                              minLines: 1,
                              maxLines: 4,
                              textInputAction: TextInputAction.send,
                              onSubmitted: (_) => _send(),
                              decoration: InputDecoration(
                                hintText: context.l10n('chat_composer_hint'),
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                filled: false,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 12,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: (_canSend && !state.isSending)
                                ? const LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [AppColors.emeraldPrimary, AppColors.emeraldDark],
                                  )
                                : null,
                            color: (_canSend && !state.isSending)
                                ? null
                                : (isDark ? AppColors.darkInput : AppColors.lightBorder),
                            boxShadow: (_canSend && !state.isSending)
                                ? [
                                    BoxShadow(
                                      color: AppColors.emeraldPrimary.withValues(alpha: 0.35),
                                      blurRadius: 12,
                                      offset: const Offset(0, 4),
                                    ),
                                  ]
                                : null,
                          ),
                          child: Material(
                            color: Colors.transparent,
                            shape: const CircleBorder(),
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: (state.isSending || !_canSend) ? null : () => _send(),
                              child: Center(
                                child: state.isSending
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : Icon(
                                        Icons.arrow_upward_rounded,
                                        size: 21,
                                        color: _canSend ? Colors.white : inkMuted,
                                      ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildWelcomeEmpty(BuildContext context, bool isDark) {
    final theme = Theme.of(context);
    final prompts = [
      (
        Icons.alarm_rounded,
        AppColors.goldPrimary,
        'Smart Reminder',
        'Remind me to drink water in 30 minutes',
      ),
      (
        Icons.receipt_long_rounded,
        AppColors.emeraldPrimary,
        'Log Expense',
        'Spent \$15 on lunch today',
      ),
      (
        Icons.psychology_rounded,
        AppColors.info,
        'Save Preference',
        'Remember I prefer concise bullet points',
      ),
      (
        Icons.auto_awesome_rounded,
        const Color(0xFF7C3AED),
        'Recall Memory',
        'What do you remember about me?',
      ),
    ];

    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;

    return LayoutBuilder(
      builder: (context, viewportConstraints) {
        return SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: (viewportConstraints.maxHeight - 44).clamp(0.0, double.infinity),
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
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
                            color: AppColors.emeraldPrimary.withValues(alpha: isDark ? 0.25 : 0.14),
                            blurRadius: 24,
                            offset: const Offset(0, 10),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(18),
                        child: Image.asset(AppAssets.logo, width: 64, height: 64, fit: BoxFit.cover),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      context.l10n('chat_help_today'),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.4,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      context.l10n('chat_welcome_sub'),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
                    ),
                    const SizedBox(height: 22),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final cols = constraints.maxWidth < 340 ? 1 : 2;
                        final cardExtent = (118 * textScale).clamp(118.0, 180.0);
                        return GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: prompts.length,
                          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: cols,
                            mainAxisSpacing: 10,
                            crossAxisSpacing: 10,
                            mainAxisExtent: cardExtent,
                          ),
                          itemBuilder: (_, idx) {
                            final (icon, accent, title, prompt) = prompts[idx];
                            return Material(
                              color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
                              borderRadius: BorderRadius.circular(18),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(18),
                                onTap: () => _send(prompt),
                                child: Container(
                                  padding: const EdgeInsets.all(13),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(
                                      color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.all(6),
                                        decoration: BoxDecoration(
                                          color: accent.withValues(alpha: 0.13),
                                          borderRadius: BorderRadius.circular(9),
                                        ),
                                        child: Icon(icon, size: 16, color: accent),
                                      ),
                                      const Spacer(),
                                      Text(
                                        title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.labelMedium?.copyWith(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        prompt,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.bodySmall?.copyWith(
                                          fontSize: 11,
                                          height: 1.3,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _HeaderIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool isDark;
  final VoidCallback onTap;

  const _HeaderIconButton({
    required this.icon,
    required this.tooltip,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
      shape: CircleBorder(
        side: BorderSide(color: isDark ? AppColors.darkBorder : AppColors.lightBorder),
      ),
      child: IconButton(
        onPressed: onTap,
        icon: Icon(icon, size: 19),
        tooltip: tooltip,
        constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
        padding: EdgeInsets.zero,
      ),
    );
  }
}

class _UserMessageBubble extends StatelessWidget {
  final String content;

  const _UserMessageBubble({required this.content});

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: (MediaQuery.sizeOf(context).width * 0.78).clamp(0.0, 560.0),
        ),
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [AppColors.emeraldPrimary, AppColors.emeraldDark],
          ),
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(18),
            topRight: Radius.circular(18),
            bottomLeft: Radius.circular(18),
            bottomRight: Radius.circular(5),
          ),
          boxShadow: [
            BoxShadow(
              color: AppColors.emeraldPrimary.withValues(alpha: 0.22),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: SelectableText(
          content,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 14.5,
            height: 1.45,
          ),
        ),
      ),
    );
  }
}

class _AssistantMessageBubble extends StatelessWidget {
  final String userId;
  final String content;
  final String? provider;
  final int? latencyMs;
  final bool isDark;
  final List<VaultFileModel> vaultFiles;
  final VoidCallback onCopy;
  final VoidCallback onReport;

  const _AssistantMessageBubble({
    required this.userId,
    required this.content,
    required this.provider,
    required this.latencyMs,
    required this.isDark,
    required this.vaultFiles,
    required this.onCopy,
    required this.onReport,
  });

  static final _vaultTagRegex = RegExp(
    r'\[\[\s*[A-Za-z_]*VAULT_FILE\s*:\s*([a-zA-Z0-9_-]+)\s*\]\]',
    caseSensitive: false,
  );

  void _openImageViewer(BuildContext context, String url, String filename) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.9),
      builder: (ctx) => Dialog.fullscreen(
        backgroundColor: Colors.transparent,
        child: Stack(
          children: [
            Center(
              child: InteractiveViewer(
                minScale: 0.8,
                maxScale: 4.0,
                child: Image.network(
                  url,
                  fit: BoxFit.contain,
                  loadingBuilder: (_, child, progress) {
                    if (progress == null) return child;
                    return const Center(
                      child: CircularProgressIndicator(color: AppColors.emeraldPrimary),
                    );
                  },
                  errorBuilder: (_, _, _) => const Icon(
                    Icons.broken_image_outlined,
                    color: Colors.white70,
                    size: 48,
                  ),
                ),
              ),
            ),
            Positioned(
              top: MediaQuery.paddingOf(ctx).top + 8,
              left: 12,
              right: 12,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      filename,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.open_in_new_rounded, color: Colors.white),
                    tooltip: 'Open externally',
                    onPressed: () {
                      final uri = Uri.tryParse(url);
                      if (uri != null) {
                        launchUrl(uri, mode: LaunchMode.externalApplication);
                      }
                    },
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final surface = isDark ? AppColors.darkSurface : AppColors.lightSurface;
    final border = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final muted = isDark ? AppColors.darkInkMuted : AppColors.lightInkMuted;

    final fileIds = _vaultTagRegex
        .allMatches(content)
        .map((m) => m.group(1)?.trim() ?? '')
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();
    final displayContent = content.replaceAll(_vaultTagRegex, '').trim();

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Image.asset(AppAssets.logo, width: 28, height: 28, fit: BoxFit.cover),
          ),
          const SizedBox(width: 9),
          Flexible(
            child: Container(
              constraints: BoxConstraints(
                maxWidth: (MediaQuery.sizeOf(context).width * 0.78).clamp(0.0, 580.0),
              ),
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
              decoration: BoxDecoration(
                color: surface,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(6),
                  topRight: Radius.circular(18),
                  bottomLeft: Radius.circular(18),
                  bottomRight: Radius.circular(18),
                ),
                border: Border.all(color: border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (displayContent.isNotEmpty)
                    SelectableText(
                      displayContent,
                      style: TextStyle(
                        fontSize: 14.5,
                        height: 1.5,
                        color: isDark ? AppColors.darkInkPrimary : AppColors.lightInkPrimary,
                      ),
                    ),
                  if (fileIds.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    ...fileIds.map((fileId) {
                      VaultFileModel? matched;
                      for (final f in vaultFiles) {
                        if (f.id == fileId) {
                          matched = f;
                          break;
                        }
                      }
                      final rawUrl = (matched != null && matched.downloadUrl.isNotEmpty)
                          ? matched.downloadUrl
                          : '${ApiEndpoints.baseUrl}/api/users/$userId/files/$fileId/download';
                      final url = rawUrl.startsWith('/') ? '${ApiEndpoints.baseUrl}$rawUrl' : rawUrl;
                      final filename = matched?.filename ?? 'Cloud Vault File';
                      final lowerName = filename.toLowerCase();
                      final isImage = matched?.kind == 'image' ||
                          (matched?.mimeType.startsWith('image/') ?? false) ||
                          lowerName.endsWith('.png') ||
                          lowerName.endsWith('.jpg') ||
                          lowerName.endsWith('.jpeg') ||
                          lowerName.endsWith('.webp') ||
                          lowerName.endsWith('.gif');

                      if (isImage) {
                        return Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(
                            color: isDark ? AppColors.darkInput : const Color(0xFFF6F3EB),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              GestureDetector(
                                onTap: () => _openImageViewer(context, url, filename),
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(maxHeight: 240),
                                  child: Image.network(
                                    url,
                                    fit: BoxFit.cover,
                                    loadingBuilder: (_, child, progress) {
                                      if (progress == null) return child;
                                      return const SizedBox(
                                        height: 150,
                                        child: Center(
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: AppColors.emeraldPrimary,
                                          ),
                                        ),
                                      );
                                    },
                                    errorBuilder: (_, _, _) => InkWell(
                                      onTap: () {
                                        final uri = Uri.tryParse(url);
                                        if (uri != null) {
                                          launchUrl(uri, mode: LaunchMode.externalApplication);
                                        }
                                      },
                                      child: const SizedBox(
                                        height: 90,
                                        child: Column(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          children: [
                                            Icon(Icons.image_outlined, size: 26, color: AppColors.emeraldPrimary),
                                            SizedBox(height: 4),
                                            Text('Tap to open image', style: TextStyle(fontSize: 11.5)),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.image_outlined,
                                      size: 14,
                                      color: AppColors.emeraldPrimary,
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        filename,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                                      ),
                                    ),
                                    InkWell(
                                      onTap: () {
                                        final uri = Uri.tryParse(url);
                                        if (uri != null) {
                                          launchUrl(uri, mode: LaunchMode.externalApplication);
                                        }
                                      },
                                      child: Icon(Icons.open_in_new_rounded, size: 15, color: muted),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      }

                      return Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        decoration: BoxDecoration(
                          color: isDark ? AppColors.darkInput : const Color(0xFFF6F3EB),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: border),
                        ),
                        child: ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                          leading: Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: AppColors.emeraldPrimary.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Icon(
                              Icons.cloud_download_outlined,
                              size: 16,
                              color: AppColors.emeraldPrimary,
                            ),
                          ),
                          title: Text(
                            filename,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                          ),
                          subtitle: const Text(
                            'Tap to open from Cloud Vault',
                            style: TextStyle(fontSize: 10.5),
                          ),
                          trailing: const Icon(Icons.open_in_new_rounded, size: 15),
                          onTap: () {
                            final uri = Uri.tryParse(url);
                            if (uri != null) {
                              launchUrl(uri, mode: LaunchMode.externalApplication);
                            }
                          },
                        ),
                      );
                    }),
                  ],
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 10,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (latencyMs != null)
                        Text(
                          '${provider ?? 'gemini'} · ${latencyMs}ms',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.mono(fontSize: 10.5, color: muted),
                        ),
                      GestureDetector(
                        onTap: onCopy,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.copy_rounded, size: 12.5, color: muted),
                            const SizedBox(width: 3),
                            Text(
                              context.l10n('chat_copy'),
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      GestureDetector(
                        onTap: onReport,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.flag_outlined, size: 12.5, color: muted),
                            const SizedBox(width: 3),
                            Text(
                              context.l10n('chat_report'),
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ThinkingBubble extends StatelessWidget {
  final bool isDark;

  const _ThinkingBubble({required this.isDark});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Image.asset(AppAssets.logo, width: 28, height: 28, fit: BoxFit.cover),
          ),
          const SizedBox(width: 9),
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.emeraldPrimary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      context.l10n('chat_thinking'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: isDark ? AppColors.darkInkSecondary : AppColors.lightInkSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
