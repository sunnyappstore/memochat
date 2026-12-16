import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../shared/widgets/state_views.dart';
import '../bloc/memory_bloc.dart';

class MemoriesPage extends StatefulWidget {
  final String userId;

  const MemoriesPage({super.key, required this.userId});

  @override
  State<MemoriesPage> createState() => _MemoriesPageState();
}

class _MemoriesPageState extends State<MemoriesPage> {
  int _activeTab = 0; // 0 = Memories, 1 = Knowledge Graph
  String _selectedCategory = 'all';

  static const _categories = ['all', 'fact', 'preference', 'goal', 'constraint', 'episodic'];

  Color _categoryColor(String category) {
    return switch (category.toLowerCase()) {
      'fact' => AppColors.emeraldPrimary,
      'preference' => AppColors.info,
      'goal' => AppColors.goldPrimary,
      'constraint' => AppColors.warning,
      'episodic' => const Color(0xFF7C3AED),
      _ => AppColors.emeraldPrimary,
    };
  }

  void _showAddMemoryDialog(BuildContext context) {
    final ctrl = TextEditingController();
    String category = 'fact';
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: isDark ? AppColors.darkSurface : AppColors.lightSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(20, 6, 20, MediaQuery.of(ctx).viewInsets.bottom + 22),
        child: StatefulBuilder(
          builder: (ctx, setModalState) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.emeraldPrimary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: const Icon(
                      Icons.psychology_rounded,
                      color: AppColors.emeraldPrimary,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Save Persistent Memory',
                    style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                controller: ctrl,
                maxLines: 3,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'e.g. I prefer concise bullet-point answers and work in UTC+6.',
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Category',
                style: Theme.of(ctx).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _categories.where((c) => c != 'all').map((cat) {
                  final selected = cat == category;
                  final accent = _categoryColor(cat);
                  return ChoiceChip(
                    label: Text(
                      cat[0].toUpperCase() + cat.substring(1),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: selected ? Colors.white : null,
                      ),
                    ),
                    selected: selected,
                    selectedColor: accent,
                    onSelected: (_) => setModalState(() => category = cat),
                  );
                }).toList(),
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: () {
                  final text = ctrl.text.trim();
                  if (text.length < 3) return;
                  context.read<MemoryBloc>().add(
                        MemoryCreateRequested(
                          userId: widget.userId,
                          content: text,
                          category: category,
                        ),
                      );
                  Navigator.pop(ctx);
                },
                icon: const Icon(Icons.check_rounded, size: 18),
                label: const Text('Save to Second Brain'),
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

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Memory & Graph',
              style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
            ),
            Text(
              'Structured long-term context',
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Material(
              color: surface,
              shape: CircleBorder(side: BorderSide(color: border)),
              child: IconButton(
                onPressed: () =>
                    context.read<MemoryBloc>().add(MemoryLoadRequested(widget.userId)),
                icon: const Icon(Icons.refresh_rounded, size: 19),
                tooltip: 'Refresh',
                constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
                padding: EdgeInsets.zero,
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'memories_add_fab',
        onPressed: () => _showAddMemoryDialog(context),
        backgroundColor: AppColors.emeraldPrimary,
        foregroundColor: Colors.white,
        elevation: 3,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add Memory', style: TextStyle(fontWeight: FontWeight.w700)),
      ),
      body: BlocBuilder<MemoryBloc, MemoryState>(
        builder: (context, state) {
          if (state.isLoading && state.memories.isEmpty) {
            return const Center(child: CircularProgressIndicator());
          }
          if (state.errorMessage != null && state.memories.isEmpty) {
            return AppErrorView(
              message: state.errorMessage!,
              onRetry: () => context.read<MemoryBloc>().add(MemoryLoadRequested(widget.userId)),
            );
          }

          final filteredMemories = _selectedCategory == 'all'
              ? state.memories
              : state.memories
                  .where((m) => m.category.toLowerCase() == _selectedCategory)
                  .toList();

          return Column(
            children: [
              // Stats + Pill Tab Switcher Header
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _MetricTile(
                            icon: Icons.psychology_rounded,
                            label: 'Memories',
                            value: '${state.memories.length}',
                            accent: AppColors.emeraldPrimary,
                            isDark: isDark,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _MetricTile(
                            icon: Icons.hub_rounded,
                            label: 'Graph Links',
                            value: '${state.entities.length}',
                            accent: AppColors.goldPrimary,
                            isDark: isDark,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _PillTabBar(
                      activeIndex: _activeTab,
                      leftLabel: 'Memories (${state.memories.length})',
                      rightLabel: 'Knowledge Graph (${state.entities.length})',
                      isDark: isDark,
                      onChanged: (idx) => setState(() => _activeTab = idx),
                    ),
                  ],
                ),
              ),

              // Category Filter Strip (Memories Tab Only)
              if (_activeTab == 0 && state.memories.isNotEmpty)
                SizedBox(
                  height: 40,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: _categories.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (_, idx) {
                      final cat = _categories[idx];
                      final selected = cat == _selectedCategory;
                      return ChoiceChip(
                        label: Text(
                          cat == 'all' ? 'All' : cat[0].toUpperCase() + cat.substring(1),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: selected ? Colors.white : null,
                          ),
                        ),
                        selected: selected,
                        selectedColor: AppColors.emeraldPrimary,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) => setState(() => _selectedCategory = cat),
                      );
                    },
                  ),
                ),

              const SizedBox(height: 6),

              // Active Tab Content
              Expanded(
                child: _activeTab == 0
                    ? _buildMemoriesList(context, filteredMemories, isDark)
                    : _buildGraphList(context, state, isDark),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildMemoriesList(BuildContext context, List<dynamic> memories, bool isDark) {
    if (memories.isEmpty) {
      return AppEmptyView(
        icon: Icons.psychology_outlined,
        title: _selectedCategory == 'all' ? 'No Memories Yet' : 'No $_selectedCategory memories',
        subtitle: _selectedCategory == 'all'
            ? 'Chat with MemoKernel or save a memory manually to build your Second Brain.'
            : 'Try selecting another category or add a new memory.',
        actionLabel: _selectedCategory == 'all' ? 'Add First Memory' : null,
        onAction: _selectedCategory == 'all' ? () => _showAddMemoryDialog(context) : null,
      );
    }

    final surface = isDark ? AppColors.darkSurface : AppColors.lightSurface;
    final border = isDark ? AppColors.darkBorder : AppColors.lightBorder;

    return RefreshIndicator(
      onRefresh: () async => context.read<MemoryBloc>().add(MemoryLoadRequested(widget.userId)),
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        itemCount: memories.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (_, idx) {
          final m = memories[idx];
          final accent = _categoryColor(m.category as String);

          return Container(
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: border),
            ),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    width: 4,
                    decoration: BoxDecoration(
                      color: accent,
                      borderRadius: const BorderRadius.horizontal(left: Radius.circular(18)),
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 10, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                                decoration: BoxDecoration(
                                  color: accent.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  (m.category as String).toUpperCase(),
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    color: accent,
                                    letterSpacing: 0.4,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: isDark ? AppColors.darkInput : const Color(0xFFF3EFE6),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  (m.memoryType as String).toUpperCase(),
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    color: isDark
                                        ? AppColors.darkInkSecondary
                                        : AppColors.lightInkSecondary,
                                  ),
                                ),
                              ),
                              const Spacer(),
                              IconButton(
                                icon: Icon(
                                  Icons.delete_outline_rounded,
                                  color: AppColors.danger.withValues(alpha: 0.85),
                                  size: 19,
                                ),
                                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                padding: EdgeInsets.zero,
                                tooltip: 'Delete Memory',
                                onPressed: () => context.read<MemoryBloc>().add(
                                      MemoryDeleteRequested(
                                        userId: widget.userId,
                                        memoryId: m.id as String,
                                      ),
                                    ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            m.content as String,
                            style: Theme.of(context).textTheme.bodyLarge?.copyWith(height: 1.45),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildGraphList(BuildContext context, MemoryState state, bool isDark) {
    if (state.entities.isEmpty) {
      return const AppEmptyView(
        icon: Icons.hub_outlined,
        title: 'No Knowledge Graph Yet',
        subtitle: 'Structured relationships between people, goals, and facts appear here automatically as you chat.',
      );
    }

    final surface = isDark ? AppColors.darkSurface : AppColors.lightSurface;
    final border = isDark ? AppColors.darkBorder : AppColors.lightBorder;

    return RefreshIndicator(
      onRefresh: () async => context.read<MemoryBloc>().add(MemoryLoadRequested(widget.userId)),
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        itemCount: state.entities.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (_, idx) {
          final e = state.entities[idx];
          return Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: border),
            ),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                _GraphNodePill(
                  label: e.subject,
                  color: AppColors.emeraldPrimary,
                  isDark: isDark,
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.arrow_forward_rounded,
                      size: 14,
                      color: isDark ? AppColors.darkInkMuted : AppColors.lightInkMuted,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      e.predicate,
                      style: AppTypography.mono(
                        fontSize: 11.5,
                        color: AppColors.goldPrimary,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.arrow_forward_rounded,
                      size: 14,
                      color: isDark ? AppColors.darkInkMuted : AppColors.lightInkMuted,
                    ),
                  ],
                ),
                _GraphNodePill(
                  label: e.object,
                  color: AppColors.info,
                  isDark: isDark,
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color accent;
  final bool isDark;

  const _MetricTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.accent,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: isDark ? AppColors.darkBorder : AppColors.lightBorder),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.13),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, size: 18, color: accent),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      height: 1.1,
                    ),
              ),
              Text(
                label,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 11),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PillTabBar extends StatelessWidget {
  final int activeIndex;
  final String leftLabel;
  final String rightLabel;
  final bool isDark;
  final ValueChanged<int> onChanged;

  const _PillTabBar({
    required this.activeIndex,
    required this.leftLabel,
    required this.rightLabel,
    required this.isDark,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final track = isDark ? AppColors.darkInput : const Color(0xFFF0ECE1);
    final activePill = isDark ? AppColors.emeraldPrimary : AppColors.lightSurface;
    final activeText = isDark ? Colors.white : AppColors.emeraldDark;
    final inactiveText = isDark ? AppColors.darkInkMuted : AppColors.lightInkSecondary;

    return Container(
      height: 42,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: track,
        borderRadius: BorderRadius.circular(13),
      ),
      child: Stack(
        children: [
          AnimatedAlign(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: activeIndex == 0 ? Alignment.centerLeft : Alignment.centerRight,
            child: FractionallySizedBox(
              widthFactor: 0.5,
              heightFactor: 1,
              child: Container(
                decoration: BoxDecoration(
                  color: activePill,
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.22 : 0.07),
                      blurRadius: 6,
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
                  onTap: () => onChanged(0),
                  child: Center(
                    child: Text(
                      leftLabel,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: activeIndex == 0 ? activeText : inactiveText,
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onChanged(1),
                  child: Center(
                    child: Text(
                      rightLabel,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: activeIndex == 1 ? activeText : inactiveText,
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

class _GraphNodePill extends StatelessWidget {
  final String label;
  final Color color;
  final bool isDark;

  const _GraphNodePill({
    required this.label,
    required this.color,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.2 : 0.11),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: isDark ? Colors.white : color,
        ),
      ),
    );
  }
}
