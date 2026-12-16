import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../shared/widgets/app_bottom_sheet.dart';
import '../../../../shared/widgets/app_tab_header.dart';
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

  String _categoryLabel(BuildContext context, String category) {
    final lower = category.toLowerCase();
    if (lower == 'all') return context.l10n('filter_all');
    final key = 'cat_$lower';
    final translated = context.l10n(key);
    return translated == key ? (category[0].toUpperCase() + category.substring(1)) : translated;
  }

  Color _categoryColor(String category, bool isDark) {
    return switch (category.toLowerCase()) {
      'fact' => AppColors.emeraldText(isDark),
      'preference' => AppColors.infoText(isDark),
      'goal' => AppColors.goldText(isDark),
      'constraint' => isDark ? AppColors.goldLight : AppColors.warning,
      'episodic' => isDark ? const Color(0xFFA78BFA) : const Color(0xFF7C3AED),
      _ => AppColors.emeraldText(isDark),
    };
  }

  void _showAddMemoryDialog(BuildContext context) {
    final formKey = GlobalKey<FormState>();
    final ctrl = TextEditingController();
    String category = 'fact';

    showAppBottomSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AppSheetContainer(
          icon: Icons.psychology_rounded,
          title: ctx.l10n('mem_save_title'),
          subtitle: ctx.l10n('sheet_mem_sub'),
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  ctx.l10n('sheet_mem_content'),
                  style: Theme.of(ctx).textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
                const SizedBox(height: 6),
                TextFormField(
                  controller: ctrl,
                  maxLines: 3,
                  autofocus: true,
                  decoration: InputDecoration(
                    hintText: ctx.l10n('sheet_mem_hint'),
                  ),
                  validator: (v) {
                    if (v == null || v.trim().length < 3) {
                      return 'Please enter at least 3 characters';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                Text(
                  ctx.l10n('sheet_category'),
                  style: Theme.of(ctx).textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _categories.where((c) => c != 'all').map((cat) {
                    return AppSheetPillChip(
                      label: _categoryLabel(ctx, cat),
                      selected: cat == category,
                      accent: _categoryColor(cat, Theme.of(ctx).brightness == Brightness.dark),
                      onTap: () => setModalState(() => category = cat),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 20),
                AppSheetPrimaryButton(
                  label: ctx.l10n('mem_save_btn'),
                  icon: Icons.check_rounded,
                  onPressed: () {
                    if (!(formKey.currentState?.validate() ?? false)) return;
                    context.read<MemoryBloc>().add(
                          MemoryCreateRequested(
                            userId: widget.userId,
                            content: ctrl.text.trim(),
                            category: category,
                          ),
                        );
                    Navigator.pop(ctx);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      appBar: AppTabAppBar(
        title: context.l10n('mem_title'),
        subtitle: context.l10n('mem_subtitle'),
        leadingIcon: Icons.psychology_rounded,
        accentColor: AppColors.emeraldText(isDark),
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'memories_add_fab',
        onPressed: () => _showAddMemoryDialog(context),
        backgroundColor: AppColors.emeraldPrimary,
        foregroundColor: Colors.white,
        elevation: 3,
        icon: const Icon(Icons.add_rounded),
        label: Text(context.l10n('mem_add'), style: const TextStyle(fontWeight: FontWeight.w700)),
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

          return ResponsiveContent(
            maxWidth: 920,
            child: Column(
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
                            label: context.l10n('mem_memories'),
                            value: '${state.memories.length}',
                            accent: AppColors.emeraldText(isDark),
                            isDark: isDark,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _MetricTile(
                            icon: Icons.hub_rounded,
                            label: context.l10n('mem_graph'),
                            value: '${state.entities.length}',
                            accent: AppColors.goldText(isDark),
                            isDark: isDark,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _PillTabBar(
                      activeIndex: _activeTab,
                      leftLabel: '${context.l10n('mem_memories')} (${state.memories.length})',
                      rightLabel: '${context.l10n('mem_graph')} (${state.entities.length})',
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
                          _categoryLabel(context, cat),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: selected ? Colors.white : null,
                          ),
                        ),
                        selected: selected,
                        selectedColor: AppColors.emeraldPrimary,
                        checkmarkColor: Colors.white,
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
          ),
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
          final accent = _categoryColor(m.category as String, isDark);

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
                                onPressed: () async {
                                  final ok = await showConfirmDeleteSheet(
                                    context: context,
                                    title: context.l10n('confirm_delete_memory'),
                                    message: m.content as String,
                                  );
                                  if (ok && context.mounted) {
                                    context.read<MemoryBloc>().add(
                                          MemoryDeleteRequested(
                                            userId: widget.userId,
                                            memoryId: m.id as String,
                                          ),
                                        );
                                  }
                                },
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
                  color: AppColors.emeraldText(isDark),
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
                        color: AppColors.goldText(isDark),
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
                  color: AppColors.infoText(isDark),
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
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        height: 1.1,
                      ),
                ),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 11),
                ),
              ],
            ),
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
            alignment:
                activeIndex == 0 ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd,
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
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text(
                        leftLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: activeIndex == 0 ? activeText : inactiveText,
                        ),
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
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text(
                        rightLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: activeIndex == 1 ? activeText : inactiveText,
                        ),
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
