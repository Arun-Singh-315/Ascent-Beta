import '../../core/services/haptics.dart';
import 'package:ascent/shared/icons/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../shared/widgets/app_chip.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/grouped_list.dart';
import '../../shared/widgets/scroll_card.dart';
import 'models/vault_item_model.dart';
import 'providers/vault_providers.dart';
import 'widgets/vault_item_detail_sheet.dart';
import 'widgets/vault_item_editor.dart';
import 'widgets/vault_lock_view.dart';

class VaultScreen extends ConsumerStatefulWidget {
  const VaultScreen({super.key});

  @override
  ConsumerState<VaultScreen> createState() => _VaultScreenState();
}

class _VaultScreenState extends ConsumerState<VaultScreen>
    with WidgetsBindingObserver {
  final _searchController = TextEditingController();
  VaultSessionUnlockedNotifier? _vaultSessionUnlockedNotifier;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _vaultSessionUnlockedNotifier = ref.read(
      vaultSessionUnlockedProvider.notifier,
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _vaultSessionUnlockedNotifier?.lock();
    _searchController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Auto-lock vault when app is backgrounded or hidden
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _vaultSessionUnlockedNotifier?.lock();
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final isUnlocked = ref.watch(vaultSessionUnlockedProvider);
    return AscentScaffold(
      title: 'Ascent Vault',
      backgroundColor: t.canvas,
      showFeatureHelp: false,
      actions: [
        if (isUnlocked)
          AscentButton.icon(
            key: const ValueKey('vault_lock_now'),
            icon: AppIcons.lockOutline,
            tooltip: 'Lock vault now',
            onPressed: () {
              AscentHaptics.mediumImpact();
              ref.read(vaultSessionUnlockedProvider.notifier).lock();
            },
          ),
      ],
      floatingActionButton: isUnlocked
          ? AscentButton.primary(
              key: const ValueKey('vault_add'),
              label: 'Add',
              icon: AppIcons.add,
              onPressed: () => VaultItemEditor.show(
                context,
                category:
                    ref.read(vaultCategoryFilterProvider) ?? VaultCategory.card,
              ),
            )
          : null,
      body: isUnlocked
          ? _buildUnlockedVault(context)
          : VaultLockView(onUnlocked: () => setState(() {})),
    );
  }

  /// One search field, one row of kinds, then everything in one card,
  /// grouped by kind, that scrolls inside. Each row copies its secret in
  /// one tap; opening it shows the full card or document.
  Widget _buildUnlockedVault(BuildContext context) {
    final t = context.tokens;
    final items = ref.watch(vaultFilteredItemsProvider);
    final all = ref.watch(vaultItemsStreamProvider).value ?? const [];
    final selected = ref.watch(vaultCategoryFilterProvider);
    final query = ref.watch(vaultSearchQueryProvider).trim();
    final entries = <Object>[];
    for (final cat in VaultCategory.values) {
      final list = items.where((i) => i.category == cat).toList();
      if (list.isEmpty) continue;
      entries
        ..add((cat, list.length))
        ..addAll(list);
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 88),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppTextField(
            key: const ValueKey('vault_search'),
            controller: _searchController,
            hintText: 'Search cards, IDs, logins…',
            prefixIcon: Icon(AppIcons.search, color: t.labelTertiary),
            onChanged: (v) =>
                ref.read(vaultSearchQueryProvider.notifier).setQuery(v),
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            child: Row(
              children: [
                AppChip(
                  key: const ValueKey('vault_filter_all'),
                  label: 'All ${all.isEmpty ? '' : all.length}'.trim(),
                  isSelected: selected == null,
                  onTap: () => ref
                      .read(vaultCategoryFilterProvider.notifier)
                      .setCategory(null),
                ),
                for (final cat in VaultCategory.values) ...[
                  const SizedBox(width: 8),
                  AppChip(
                    key: ValueKey('vault_filter_${cat.name}'),
                    label: cat.shortName,
                    icon: _icon(cat),
                    isSelected: selected == cat,
                    onTap: () => ref
                        .read(vaultCategoryFilterProvider.notifier)
                        .setCategory(selected == cat ? null : cat),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: items.isEmpty
                ? SingleChildScrollView(
                    child: _buildEmptyState(context, selected, query),
                  )
                : ScrollCard(
                    key: const ValueKey('vault_list'),
                    fill: true,
                    dividerIndent: 64,
                    itemCount: entries.length,
                    itemBuilder: (ctx, i) {
                      final e = entries[i];
                      if (e is (VaultCategory, int)) {
                        return ScrollCardSection(
                          title: e.$1.displayName,
                          count: e.$2,
                          icon: _icon(e.$1),
                        );
                      }
                      final item = e as VaultItem;
                      final secret = _secret(item);
                      return GroupedRow(
                        key: ValueKey('vault_item_${item.id}'),
                        leading: GroupedRow.tile(
                          ctx,
                          _icon(item.category),
                          color: t.action,
                        ),
                        title: item.title,
                        subtitle: item.subtitle,
                        onTap: () => VaultItemDetailSheet.show(context, item),
                        trailing: secret == null
                            ? Icon(
                                AppIcons.chevronRight,
                                color: t.labelTertiary,
                              )
                            : AscentButton.icon(
                                key: ValueKey('vault_copy_${item.id}'),
                                icon: AppIcons.copy,
                                tooltip: 'Copy ${secret.$1}',
                                onPressed: () {
                                  AscentHaptics.lightImpact();
                                  Clipboard.setData(
                                    ClipboardData(text: secret.$2),
                                  );
                                  AscentSnackBar.show(
                                    context,
                                    message: '${secret.$1} copied',
                                  );
                                },
                              ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  static IconData _icon(VaultCategory c) => switch (c) {
    VaultCategory.card => AppIcons.creditCard,
    VaultCategory.idDoc => AppIcons.badge,
    VaultCategory.login => AppIcons.key,
    VaultCategory.document => AppIcons.folder,
    VaultCategory.note => AppIcons.stickyNote2,
  };

  /// What a row copies: the card number, ID number, password or note.
  static (String, String)? _secret(VaultItem i) {
    String? f(String k) {
      final v = (i.fields[k] as String?)?.trim();
      return v == null || v.isEmpty ? null : v;
    }

    final v = switch (i.category) {
      VaultCategory.card => f('cardNumber').let((x) => ('Card number', x)),
      VaultCategory.idDoc => f('docNumber').let((x) => ('Number', x)),
      VaultCategory.login => f('password').let((x) => ('Password', x)),
      VaultCategory.note => f('content').let((x) => ('Note', x)),
      VaultCategory.document => null,
    };
    return v;
  }

  Widget _buildEmptyState(
    BuildContext context,
    VaultCategory? category,
    String query,
  ) {
    if (query.isNotEmpty) {
      return EmptyState.inline(
        icon: AppIcons.search,
        title: 'Nothing matches “$query”',
      );
    }
    return EmptyState(
      key: const ValueKey('vault_empty'),
      icon: AppIcons.enhancedEncryption,
      title: category == null
          ? 'Your private things, locked'
          : 'No ${category.shortName.toLowerCase()} yet',
      subtitle:
          'Cards, IDs, passwords and notes, encrypted on this phone. '
          'Add one in a few seconds.',
      actionLabel: 'Add ${category?.shortName.toLowerCase() ?? 'your first'}',
      onAction: () => VaultItemEditor.show(
        context,
        category: category ?? VaultCategory.card,
      ),
    );
  }
}

extension<T extends Object> on T? {
  R? let<R>(R Function(T) f) {
    final v = this;
    return v == null ? null : f(v);
  }
}
