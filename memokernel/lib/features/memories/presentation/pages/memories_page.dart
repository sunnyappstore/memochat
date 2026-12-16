import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../shared/widgets/state_views.dart';
import '../bloc/memory_bloc.dart';

class MemoriesPage extends StatelessWidget {
  final String userId;

  const MemoriesPage({super.key, required this.userId});

  void _showAddMemoryDialog(BuildContext context) {
    final ctrl = TextEditingController();
    String category = 'fact';

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(20, 8, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
        child: StatefulBuilder(
          builder: (ctx, setState) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Save Persistent Memory', style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  hintText: 'e.g. I prefer concise bullet-point answers',
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: category,
                decoration: const InputDecoration(labelText: 'Category'),
                items: const [
                  DropdownMenuItem(value: 'fact', child: Text('Fact')),
                  DropdownMenuItem(value: 'preference', child: Text('Preference')),
                  DropdownMenuItem(value: 'goal', child: Text('Goal')),
                  DropdownMenuItem(value: 'constraint', child: Text('Constraint')),
                  DropdownMenuItem(value: 'episodic', child: Text('Episodic')),
                ],
                onChanged: (v) => setState(() => category = v ?? 'fact'),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () {
                  final text = ctrl.text.trim();
                  if (text.length < 3) return;
                  context.read<MemoryBloc>().add(
                        MemoryCreateRequested(userId: userId, content: text, category: category),
                      );
                  Navigator.pop(ctx);
                },
                child: const Text('Save Memory'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Memory & Graph'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Memories'),
              Tab(text: 'Knowledge Graph'),
            ],
          ),
          actions: [
            IconButton(
              onPressed: () => context.read<MemoryBloc>().add(MemoryLoadRequested(userId)),
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _showAddMemoryDialog(context),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Add Memory'),
        ),
        body: BlocBuilder<MemoryBloc, MemoryState>(
          builder: (context, state) {
            if (state.isLoading && state.memories.isEmpty) {
              return const Center(child: CircularProgressIndicator());
            }
            if (state.errorMessage != null && state.memories.isEmpty) {
              return AppErrorView(
                message: state.errorMessage!,
                onRetry: () => context.read<MemoryBloc>().add(MemoryLoadRequested(userId)),
              );
            }

            return TabBarView(
              children: [
                state.memories.isEmpty
                    ? const AppEmptyView(
                        icon: Icons.psychology_outlined,
                        title: 'No Memories Yet',
                        subtitle: 'Chat with MemoKernel or tap + Add Memory to build your Second Brain.',
                      )
                    : RefreshIndicator(
                        onRefresh: () async =>
                            context.read<MemoryBloc>().add(MemoryLoadRequested(userId)),
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(14, 14, 14, 90),
                          itemCount: state.memories.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 10),
                          itemBuilder: (_, idx) {
                            final m = state.memories[idx];
                            return Card(
                              child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Chip(
                                          label: Text(
                                            m.category.toUpperCase(),
                                            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700),
                                          ),
                                          visualDensity: VisualDensity.compact,
                                        ),
                                        const SizedBox(width: 6),
                                        Chip(
                                          label: Text(
                                            m.memoryType.toUpperCase(),
                                            style: const TextStyle(fontSize: 10),
                                          ),
                                          visualDensity: VisualDensity.compact,
                                        ),
                                        const Spacer(),
                                        IconButton(
                                          icon: const Icon(
                                            Icons.delete_outline_rounded,
                                            color: AppColors.danger,
                                            size: 20,
                                          ),
                                          onPressed: () => context.read<MemoryBloc>().add(
                                                MemoryDeleteRequested(
                                                  userId: userId,
                                                  memoryId: m.id,
                                                ),
                                              ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Text(m.content, style: Theme.of(context).textTheme.bodyLarge),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                state.entities.isEmpty
                    ? const AppEmptyView(
                        icon: Icons.hub_outlined,
                        title: 'No Knowledge Graph Entities',
                        subtitle: 'Structured relationships are extracted automatically from chats.',
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(14),
                        itemCount: state.entities.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) {
                          final e = state.entities[idx];
                          return Card(
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Text(
                                '(${e.subject}) --[${e.predicate}]--> (${e.object})',
                                style: AppTypography.mono(
                                  fontSize: 12.5,
                                  color: AppColors.emeraldPrimary,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ],
            );
          },
        ),
      ),
    );
  }
}
