import '../../core/services/haptics.dart';
import 'package:ascent/shared/icons/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../app/router.dart';
import '../../app/theme/glass_theme.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/providers/database_provider.dart';
import '../../core/services/plan_collection_service.dart';
import '../../shared/widgets/app_surfaces.dart';
import '../../shared/widgets/ascent_backdrop.dart';
import '../../shared/widgets/ascent_composer.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/ascent_segmented_control.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/history_action.dart';
import '../../shared/widgets/skeleton_shimmer.dart';
import 'plan_templates.dart';
import 'planning_providers.dart';
import 'widgets/plan_collection_detail.dart';
import 'widgets/plan_detail_sheet.dart';
import 'widgets/plan_generator_sheet.dart';
import 'widgets/plan_template_sheet.dart';

final allPlansStreamProvider = StreamProvider.autoDispose<List<PlanDefinition>>(
  (ref) => ref.watch(databaseProvider).planDao.watchAllPlans(),
);

/// Plans: start one from a template in a tap, then follow its progress.
class PlansScreen extends ConsumerStatefulWidget {
  const PlansScreen({super.key, this.initialPlanId});
  final String? initialPlanId;

  @override
  ConsumerState<PlansScreen> createState() => _PlansScreenState();
}

class _PlansScreenState extends ConsumerState<PlansScreen> {
  String _status = 'active';
  bool _handledInitialPlan = false;
  final _describe = TextEditingController();

  @override
  void dispose() {
    _describe.dispose();
    super.dispose();
  }

  /// "Study DSA 1 hour daily till 15 Jan" → the same review sheet, filled in.
  Future<void> _fromSentence(String text) async {
    if (text.trim().isEmpty) return;
    FocusScope.of(context).unfocus();
    final template = planFromSentence(text.trim(), DateTime.now());
    AscentHaptics.selectionClick();
    final id = await showPlanTemplateSheet(context, template);
    if (id == null || !mounted) return;
    _describe.clear();
    setState(() => _status = 'active');
    await showPlanCollectionDetail(context, id);
  }

  void _checkInitialPlan(List<PlanDefinition> plans) {
    if (_handledInitialPlan || widget.initialPlanId == null) return;
    _handledInitialPlan = true;
    final target = plans.where((p) => p.id == widget.initialPlanId).firstOrNull;
    if (target != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) showPlanDetailSheet(context, target);
      });
    }
  }

  Future<void> _generate(PlanKind kind) async {
    AscentHaptics.selectionClick();
    final id = await showPlanGeneratorSheet(context, kind);
    if (id == null || !mounted) return;
    setState(() => _status = 'active');
    await showPlanCollectionDetail(context, id);
  }

  Future<void> _startTemplate(PlanTemplate template) async {
    AscentHaptics.selectionClick();
    final id = await showPlanTemplateSheet(context, template);
    if (id == null || !mounted) return;
    setState(() => _status = 'active');
    await showPlanCollectionDetail(context, id);
  }

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final collections = ref.watch(planCollectionsProvider);
    final legacy = ref.watch(allPlansStreamProvider);
    if (legacy.value != null) _checkInitialPlan(legacy.value!);
    final known = collections.value ?? const <PlanCollectionView>[];
    String label(String status, String name) {
      final n = known.where((c) => c.status == status).length;
      return n > 0 ? '$name $n' : name;
    }

    // While loading, assume plans exist so the list (skeleton) leads.
    final hasPlans = !collections.hasValue || known.isNotEmpty;
    final create = <Widget>[
      SliverToBoxAdapter(child: _templates(g, heading: !hasPlans)),
      SliverToBoxAdapter(child: _makers(g)),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.s16,
            AppSpace.s8,
            AppSpace.s16,
            AppSpace.s12,
          ),
          child: Wrap(
            spacing: AppSpace.s8,
            runSpacing: AppSpace.s8,
            children: [
              AscentButton.tonal(
                key: const ValueKey('plans_blank'),
                label: 'Blank plan',
                icon: AppIcons.add,
                compact: true,
                onPressed: () => context.push(AscentRoutes.createPlan),
              ),
            ],
          ),
        ),
      ),
    ];
    final mine = <Widget>[
      if (hasPlans) ...[
        SliverToBoxAdapter(child: _heading(g, 'Your plans')),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.s16,
              AppSpace.s8,
              AppSpace.s16,
              AppSpace.s12,
            ),
            child: AscentSegmentedControl<String>(
              key: const ValueKey('plans_status'),
              selected: _status,
              onChanged: (s) => setState(() => _status = s),
              segments: [
                AscentSegment(
                  value: 'active',
                  label: label('active', 'Active'),
                ),
                AscentSegment(
                  value: 'paused',
                  label: label('paused', 'Paused'),
                ),
                AscentSegment(
                  value: 'archived',
                  label: label('archived', 'Archived'),
                ),
              ],
            ),
          ),
        ),
      ],
      ..._list(collections),
    ];

    return AscentBackdrop(
      tone: BackdropTone.things,
      child: AscentScaffold(
        title: 'Plans',
        backgroundColor: Colors.transparent,
        actions: const [HistoryAction(module: 'routines')],
        body: CustomScrollView(
          key: const ValueKey('plans_scroll'),
          physics: const BouncingScrollPhysics(),
          // Your plans come first once you have any; starting a new one
          // follows. With none yet, the ways to start lead.
          slivers: [
            if (hasPlans) ...[
              ...mine,
              SliverToBoxAdapter(child: _heading(g, 'Start another plan')),
              ...create,
            ] else ...[
              ...create,
              ...mine,
            ],
            const SliverToBoxAdapter(child: SizedBox(height: AppSpace.s40)),
          ],
        ),
      ),
    );
  }

  Widget _heading(AscentGlass g, String text) => Padding(
    padding: const EdgeInsets.fromLTRB(
      AppSpace.s16,
      AppSpace.s20,
      AppSpace.s16,
      AppSpace.s4,
    ),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: AscentTextStyles.homeTitle.copyWith(color: g.ink),
      ),
    ),
  );

  /// "Let Ascent make one": generated study and meal plans.
  Widget _makers(AscentGlass g) {
    Widget row(PlanKind kind, IconData icon, String title, String sub) =>
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpace.s8),
          child: AppCard(
            key: ValueKey('plan_make_${kind.name}'),
            padding: EdgeInsets.zero,
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () => _generate(kind),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 64),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpace.s16,
                    vertical: AppSpace.s12,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: g.actionInk.withValues(alpha: .12),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(icon, color: g.actionInk),
                      ),
                      const SizedBox(width: AppSpace.s12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: AscentTextStyles.homeHeadline.copyWith(
                                color: g.ink,
                              ),
                            ),
                            Text(
                              sub,
                              style: AscentTextStyles.caption.copyWith(
                                color: g.inkSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(AppIcons.autoAwesome, color: g.actionInk),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.s16,
        AppSpace.s16,
        AppSpace.s16,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpace.s8),
            child: Text(
              'Let Ascent make one',
              style: AscentTextStyles.homeTitle.copyWith(color: g.ink),
            ),
          ),
          row(
            PlanKind.study,
            AppIcons.school,
            'Study plan',
            'Pick a subject, get a topic for every day',
          ),
          row(
            PlanKind.meals,
            AppIcons.restaurant,
            'Meal plan',
            'Pick a goal, get a week of meals',
          ),
        ],
      ),
    );
  }

  Widget _templates(AscentGlass g, {bool heading = true}) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (heading)
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.s16,
            AppSpace.s8,
            AppSpace.s16,
            AppSpace.s8,
          ),
          child: Text(
            'Start a plan',
            style: AscentTextStyles.homeTitle.copyWith(color: g.ink),
          ),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.s16,
          0,
          AppSpace.s16,
          AppSpace.s12,
        ),
        child: AscentComposer(
          key: const ValueKey('plans_describe'),
          controller: _describe,
          hint: 'e.g. Study DSA 1 hour daily till 15 Jan',
          submitOnEnter: true,
          sendTooltip: 'Make a plan',
          sendKey: const ValueKey('plans_describe_send'),
          inputFormatters: const [],
          onSend: _fromSentence,
        ),
      ),
      SizedBox(
        height: 176,
        child: ListView.separated(
          key: const ValueKey('plan_templates'),
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: AppSpace.s16),
          itemCount: planTemplates.length,
          separatorBuilder: (_, _) => const SizedBox(width: AppSpace.s12),
          itemBuilder: (context, i) => _TemplateCard(
            template: planTemplates[i],
            onTap: () => _startTemplate(planTemplates[i]),
          ),
        ),
      ),
    ],
  );

  List<Widget> _list(AsyncValue<List<PlanCollectionView>> collections) {
    if (collections.isLoading && !collections.hasValue) {
      return [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpace.s16),
          sliver: SliverList.list(
            children: [
              for (var i = 0; i < 3; i++) ...[
                SkeletonShimmer.card(height: 96),
                const SizedBox(height: AppSpace.s12),
              ],
            ],
          ),
        ),
      ];
    }
    if (collections.hasError && !collections.hasValue) {
      return [
        SliverToBoxAdapter(
          child: EmptyState(
            icon: AppIcons.cloudOff,
            title: 'Could not load your plans',
            subtitle: 'Your plans have not been changed.',
            actionLabel: 'Retry',
            onAction: () => ref.invalidate(planCollectionsProvider),
          ),
        ),
      ];
    }
    final list = (collections.value ?? const <PlanCollectionView>[])
        .where((c) => c.status == _status)
        .toList();
    if (list.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: _status == 'active'
              ? EmptyState(
                  icon: AppIcons.eventRepeat,
                  title: 'Plan anything, one tap to start',
                  subtitle:
                      'Pick a routine above. Its steps show up in Things each day.',
                )
              : EmptyState(
                  icon: AppIcons.inventory2,
                  title: _status == 'paused'
                      ? 'No paused plans'
                      : 'Nothing archived',
                  subtitle: 'Plans you pause or finish are kept here.',
                ),
        ),
      ];
    }
    return [
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.s16),
        sliver: SliverList.builder(
          itemCount: list.length,
          itemBuilder: (context, i) => Padding(
            padding: const EdgeInsets.only(bottom: AppSpace.s12),
            child: _PlanCard(plan: list[i]),
          ),
        ),
      ),
    ];
  }
}

class _TemplateCard extends StatelessWidget {
  const _TemplateCard({required this.template, required this.onTap});
  final PlanTemplate template;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final t = template;
    final steps = t.steps.length;
    return SizedBox(
      width: 200,
      child: Semantics(
        button: true,
        label: 'Start ${t.title}',
        child: AppCard(
          key: ValueKey('plan_template_${t.id}'),
          padding: EdgeInsets.zero,
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(AppSpace.s16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: g.actionInk.withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(t.icon, color: g.actionInk),
                  ),
                  const SizedBox(height: AppSpace.s12),
                  Text(
                    t.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.homeHeadline.copyWith(color: g.ink),
                  ),
                  const SizedBox(height: AppSpace.s4),
                  Expanded(
                    child: Text(
                      t.blurb,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.caption.copyWith(
                        color: g.inkSecondary,
                      ),
                    ),
                  ),
                  Text(
                    '${t.weeks} weeks · $steps ${steps == 1 ? 'step' : 'steps'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.caption.copyWith(color: g.inkMuted),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({required this.plan});
  final PlanCollectionView plan;

  IconData get _icon {
    final text = '${plan.title} ${plan.description}'.toLowerCase();
    for (final t in planTemplates) {
      if (text.contains('${t.id} template')) return t.icon;
    }
    if (text.contains('study') || text.contains('dsa')) {
      return AppIcons.school;
    }
    if (text.contains('meal')) return AppIcons.restaurant;
    return plan.routines > 0 ? AppIcons.eventRepeat : AppIcons.checklist;
  }

  String _status(BuildContext context) {
    if (plan.total == 0) return 'No steps yet';
    final parts = <String>[
      '${plan.done} of ${plan.total} done',
      if (plan.overdue > 0) '${plan.overdue} overdue',
    ];
    final next = plan.nextAt;
    if (next != null) {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final day = DateTime(next.year, next.month, next.day);
      final when = day == today
          ? 'today'
          : day == today.add(const Duration(days: 1))
          ? 'tomorrow'
          : DateFormat('EEE').format(next);
      parts.add('next $when ${TimeOfDay.fromDateTime(next).format(context)}');
    }
    if (plan.pendingAlerts > 0) parts.add('alerts need attention');
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final g = context.glass;
    final progress = plan.total == 0 ? 0.0 : plan.done / plan.total;
    return AppCard(
      key: ValueKey('plan_card_${plan.id}'),
      padding: EdgeInsets.zero,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => showPlanCollectionDetail(context, plan.id),
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.s16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: g.actionInk.withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(_icon, size: 18, color: g.actionInk),
                  ),
                  const SizedBox(width: AppSpace.s12),
                  Expanded(
                    child: Text(
                      plan.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.homeHeadline.copyWith(
                        color: g.ink,
                      ),
                    ),
                  ),
                  IconButton(
                    key: ValueKey('plan_card_menu_${plan.id}'),
                    tooltip: 'Pause, resume, edit or delete ${plan.title}',
                    constraints: const BoxConstraints(
                      minWidth: 44,
                      minHeight: 44,
                    ),
                    padding: EdgeInsets.zero,
                    icon: Icon(AppIcons.moreHoriz, color: g.inkMuted),
                    onPressed: () => showPlanActionMenu(context, plan),
                  ),
                ],
              ),
              const SizedBox(height: AppSpace.s12),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 6,
                  color: g.actionInk,
                  backgroundColor: g.recessed,
                ),
              ),
              const SizedBox(height: AppSpace.s8),
              Text(
                _status(context),
                style: AscentTextStyles.caption.copyWith(
                  color: plan.pendingAlerts > 0 || plan.overdue > 0
                      ? g.coral
                      : g.inkSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
