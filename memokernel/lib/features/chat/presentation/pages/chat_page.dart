import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/config/app_branding.dart';
import '../../../../core/constants/app_assets.dart';
import '../../../../core/theme/app_colors.dart';
import '../bloc/chat_bloc.dart';

class ChatPage extends StatefulWidget {
  final String userId;

  const ChatPage({super.key, required this.userId});

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final _inputCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();

  @override
  void dispose() {
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _send([String? preset]) {
    final text = (preset ?? _inputCtrl.text).trim();
    if (text.isEmpty) return;
    if (preset == null) _inputCtrl.clear();
    context.read<ChatBloc>().add(
          ChatSendMessageRequested(userId: widget.userId, message: text),
        );
    Future.delayed(const Duration(milliseconds: 120), () {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent + 120,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _openConversationsSheet(BuildContext context, ChatState state) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.add_comment_rounded, color: AppColors.emeraldPrimary),
              title: const Text('New Conversation', style: TextStyle(fontWeight: FontWeight.w600)),
              onTap: () {
                Navigator.pop(context);
                context.read<ChatBloc>().add(ChatNewConversationRequested(widget.userId));
              },
            ),
            const Divider(height: 1),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: state.conversations.length,
                itemBuilder: (_, idx) {
                  final c = state.conversations[idx];
                  final active = c.id == state.activeConversationId;
                  return ListTile(
                    selected: active,
                    leading: Icon(
                      active ? Icons.chat_bubble_rounded : Icons.chat_bubble_outline_rounded,
                    ),
                    title: Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                    onTap: () {
                      Navigator.pop(context);
                      context.read<ChatBloc>().add(
                            ChatSelectConversation(userId: widget.userId, conversationId: c.id),
                          );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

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
            title: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.asset(AppAssets.logo, width: 28, height: 28, fit: BoxFit.cover),
                ),
                const SizedBox(width: 10),
                const Text(AppBranding.appName),
              ],
            ),
            actions: [
              IconButton(
                onPressed: () => _openConversationsSheet(context, state),
                icon: const Icon(Icons.history_rounded),
                tooltip: 'Conversations',
              ),
              IconButton(
                onPressed: () =>
                    context.read<ChatBloc>().add(ChatNewConversationRequested(widget.userId)),
                icon: const Icon(Icons.add_rounded),
                tooltip: 'New Chat',
              ),
            ],
          ),
          body: Column(
            children: [
              Expanded(
                child: state.isLoading && state.messages.isEmpty
                    ? const Center(child: CircularProgressIndicator())
                    : state.messages.isEmpty
                        ? _buildWelcomeEmpty(context)
                        : ListView.builder(
                            controller: _scrollCtrl,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                            itemCount: state.messages.length + (state.isSending ? 1 : 0),
                            itemBuilder: (_, idx) {
                              if (idx == state.messages.length) {
                                return const Align(
                                  alignment: Alignment.centerLeft,
                                  child: Padding(
                                    padding: EdgeInsets.symmetric(vertical: 8),
                                    child: Text('Thinking...', style: TextStyle(fontSize: 12.5)),
                                  ),
                                );
                              }
                              final msg = state.messages[idx];
                              final isUser = msg.role == 'user';
                              return Align(
                                alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
                                child: Container(
                                  constraints: BoxConstraints(
                                    maxWidth: MediaQuery.of(context).size.width * 0.80,
                                  ),
                                  margin: const EdgeInsets.only(bottom: 10),
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                                  decoration: BoxDecoration(
                                    color: isUser
                                        ? AppColors.emeraldPrimary
                                        : (isDark ? AppColors.darkSurface : AppColors.lightSurface),
                                    borderRadius: BorderRadius.circular(15).copyWith(
                                      bottomRight: isUser ? const Radius.circular(4) : null,
                                      bottomLeft: !isUser ? const Radius.circular(4) : null,
                                    ),
                                    border: isUser
                                        ? null
                                        : Border.all(
                                            color: isDark
                                                ? AppColors.darkBorder
                                                : AppColors.lightBorder,
                                          ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      SelectableText(
                                        msg.content,
                                        style: TextStyle(
                                          color: isUser ? Colors.white : null,
                                          height: 1.45,
                                        ),
                                      ),
                                      if (!isUser && msg.latencyMs != null) ...[
                                        const SizedBox(height: 6),
                                        Text(
                                          '${msg.provider ?? 'gemini'} · ${msg.latencyMs}ms',
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            color: isDark
                                                ? AppColors.darkInkMuted
                                                : AppColors.lightInkMuted,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                decoration: BoxDecoration(
                  color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
                  border: Border(
                    top: BorderSide(color: isDark ? AppColors.darkBorder : AppColors.lightBorder),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _inputCtrl,
                        minLines: 1,
                        maxLines: 4,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _send(),
                        decoration: const InputDecoration(
                          hintText: 'Message MemoKernel...',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: state.isSending ? null : () => _send(),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.all(13),
                        minimumSize: const Size(46, 46),
                      ),
                      child: const Icon(Icons.send_rounded, size: 19),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildWelcomeEmpty(BuildContext context) {
    const prompts = [
      'Remind me to drink water in 30 minutes',
      'Spent \$15 on lunch today',
      'Remember I prefer concise bullet points',
      'What do you remember about me?',
    ];

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: Image.asset(AppAssets.logo, width: 64, height: 64, fit: BoxFit.cover),
            ),
            const SizedBox(height: 14),
            Text('Your AI Second Brain', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(
              'Chat naturally in English, বাংলা, or Banglish.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 18),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: prompts
                  .map(
                    (p) => ActionChip(
                      label: Text(p, style: const TextStyle(fontSize: 12)),
                      onPressed: () => _send(p),
                    ),
                  )
                  .toList(),
            ),
          ],
        ),
      ),
    );
  }
}
