import 'package:ascent/app/theme/surface_tokens.dart';
import 'package:ascent/shared/widgets/app_surfaces.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/theme/glass_theme.dart';
import '../../app/theme/text_styles.dart';
import '../../core/providers/home_layout_provider.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_dialog.dart';
import '../../shared/widgets/ascent_switch_row.dart';
import 'package:ascent/shared/widgets/ascent_sheet.dart';

Future<void> showHomeCustomization(BuildContext context) => showAscentSheet(
  context: context,
  framed: false,
  isDismissible: false,
  enableDrag: false,
  builder: (_) => const HomeCustomizationSheet(),
);

class HomeCustomizationSheet extends ConsumerStatefulWidget {
  const HomeCustomizationSheet({super.key});
  @override
  ConsumerState<HomeCustomizationSheet> createState() =>
      _HomeCustomizationSheetState();
}

class _HomeCustomizationSheetState
    extends ConsumerState<HomeCustomizationSheet> {
  final _scrollController = ScrollController();
  late HomeLayout _draft = ref
      .read(homeLayoutProvider)
      .copyWith(
        visible: {...ref.read(homeLayoutProvider).visible}
          ..removeWhere(
            (id) => id == 'streak' && !ref.read(homeStreakVisibleProvider),
          ),
      );
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _toggle(String id) {
    final visible = {..._draft.visible};
    if (!visible.remove(id)) visible.add(id);
    setState(() => _draft = _draft.copyWith(visible: visible));
  }

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    return PopScope(
      canPop: !_saving,
      child: Container(
        height: MediaQuery.sizeOf(context).height * .9,
        padding: EdgeInsets.fromLTRB(
          AppSpace.s20,
          AppSpace.s20,
          AppSpace.s20,
          MediaQuery.paddingOf(context).bottom > 0
              ? MediaQuery.paddingOf(context).bottom + AppSpace.s8
              : AppSpace.s16,
        ),
        decoration: BoxDecoration(
          color: g.elevated,
          borderRadius: const BorderRadius.vertical(top: AppGeometry.radiusr24),
          border: Border.all(color: g.edge),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Your Home',
                style: AscentTextStyles.interfaceDisplay.copyWith(color: g.ink),
              ),
              const SizedBox(height: 6),
              Text(
                'Choose what appears. Hiding a card keeps its records, alerts and timers intact.',
                style: AscentTextStyles.interfaceSupporting.copyWith(
                  color: g.inkMuted,
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: Scrollbar(
                  controller: _scrollController,
                  thumbVisibility: true,
                  radius: const Radius.circular(4),
                  thickness: 4.0,
                  child: ListView(
                    controller: _scrollController,
                    children: [
                      Text(
                        'Home sections',
                        style: AscentTextStyles.labelMedium.copyWith(
                          color: g.ink,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Dayboard leads your day. Supporting cards appear when relevant; hidden tools remain available from More.',
                        style: AscentTextStyles.interfaceSupporting.copyWith(
                          color: g.inkMuted,
                        ),
                      ),
                      const SizedBox(height: 12),
                      for (var i = 0; i < _draft.order.length; i++)
                        Container(
                          key: ValueKey('home_editor_${_draft.order[i]}'),
                          margin: const EdgeInsets.only(bottom: 8),
                          decoration: BoxDecoration(
                            color: g.fill,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: g.edge),
                          ),
                          padding: const EdgeInsets.symmetric(
                            vertical: AppSpace.s6,
                            horizontal: AppSpace.s6,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Checkbox(
                                    value: _draft.visible.contains(
                                      _draft.order[i],
                                    ),
                                    onChanged: _saving
                                        ? null
                                        : (_) => _toggle(_draft.order[i]),
                                  ),
                                  Expanded(
                                    child: Text(
                                      homeSections[_draft.order[i]]!,
                                      style: AscentTextStyles.interfaceBody
                                          .copyWith(
                                            color: g.ink,
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                                  ),
                                ],
                              ),
                              if (_draft.order[i] == 'mind')
                                Padding(
                                  padding: const EdgeInsets.only(
                                    left: AppSpace.s14,
                                    bottom: AppSpace.s6,
                                  ),
                                  child: Text(
                                    'A writing space with your most recent thought.',
                                    style: AscentTextStyles.captionMedium
                                        .copyWith(color: g.inkMuted),
                                  ),
                                ),
                              if (_draft.order[i] == 'today')
                                AscentSwitchRow(
                                  title: 'Compact preview',
                                  value: _draft.compact.contains(
                                    _draft.order[i],
                                  ),
                                  enabled: !_saving,
                                  onChanged: (compact) {
                                    final ids = {..._draft.compact};
                                    compact
                                        ? ids.add(_draft.order[i])
                                        : ids.remove(_draft.order[i]);
                                    setState(
                                      () => _draft = _draft.copyWith(
                                        compact: ids,
                                      ),
                                    );
                                  },
                                ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 18),
                      Text(
                        'Daily rhythm tools',
                        style: AscentTextStyles.labelMedium.copyWith(
                          color: g.ink,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: homeTools.entries
                            .map(
                              (tool) => AppPill.filter(
                                label: Text(tool.value),
                                selected: _draft.tools.contains(tool.key),
                                onSelected: _saving
                                    ? null
                                    : (selected) {
                                        final tools = {..._draft.tools};
                                        selected
                                            ? tools.add(tool.key)
                                            : tools.remove(tool.key);
                                        setState(
                                          () => _draft = _draft.copyWith(
                                            tools: tools,
                                          ),
                                        );
                                      },
                              ),
                            )
                            .toList(),
                      ),
                      const SizedBox(height: 14),
                      TextButton(
                        onPressed: _saving
                            ? null
                            : () async {
                                final reset = await AscentDialog.confirm(
                                  context: context,
                                  title: 'Restore default Home?',
                                  content:
                                      'Only the layout changes. Your records and preferences stay intact.',
                                );
                                if (mounted && reset == true) {
                                  setState(
                                    () => _draft = HomeLayout.defaults(),
                                  );
                                }
                              },
                        child: const Text('Restore default layout'),
                      ),
                    ],
                  ),
                ),
              ),
              if (_error != null)
                Text(
                  _error!,
                  style: AscentTextStyles.interfaceSupporting.copyWith(
                    color: g.coral,
                  ),
                ),
              const SizedBox(height: 10),
              AscentButton.primary(
                label: _saving ? 'Saving…' : 'Save changes',
                expanded: true,
                onPressed: _saving
                    ? null
                    : () async {
                        setState(() {
                          _saving = true;
                          _error = null;
                        });
                        try {
                          await ref
                              .read(homeLayoutProvider.notifier)
                              .save(_draft);
                          if (!context.mounted) return;
                          final messenger = ScaffoldMessenger.of(context);
                          Navigator.pop(context);
                          messenger.showSnackBar(
                            const SnackBar(content: Text('Home layout saved.')),
                          );
                        } catch (_) {
                          if (mounted) {
                            setState(() {
                              _saving = false;
                              _error =
                                  'Could not save. Your current Home is unchanged.';
                            });
                          }
                        }
                      },
              ),
              TextButton(
                onPressed: _saving ? null : () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
