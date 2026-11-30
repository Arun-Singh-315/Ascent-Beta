import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/app_navigation.dart';
import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/providers/database_provider.dart';
import '../../core/utils/human_time.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/utils/thought_format.dart';
import '../../shared/widgets/ascent_backdrop.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/icon_tile.dart';
import '../../shared/widgets/row_chevron.dart';
import '../today/add_activity_sheet.dart';
import 'multi_day_todo_sheet.dart' show calendarThoughtsProvider, calendarDayOf;

DateTime _d0(DateTime t) => DateTime(t.year, t.month, t.day);
bool _same(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// Everything about one day beyond Things and Reminders: water, money,
/// focus, medicine, promise answers and places visited.
class DayExtras {
  const DayExtras({
    this.waterMl = 0,
    this.spent = 0,
    this.focusMinutes = 0,
    this.doses = 0,
    this.dosesTaken = 0,
    this.medicineTaskIds = const {},
    this.promisesKept = 0,
    this.promisesAnswered = 0,
    this.places = const [],
  });
  final int waterMl, focusMinutes, doses, dosesTaken;
  final int promisesKept, promisesAnswered;
  final double spent;
  final Set<int> medicineTaskIds;
  final List<VisitRow> places;
}

final dayExtrasProvider = FutureProvider.autoDispose
    .family<DayExtras, DateTime>((ref, day) async {
      final db = ref.watch(databaseProvider);
      final start = _d0(day);
      final end = start.add(const Duration(days: 1));
      final water = await (db.select(
        db.waterLogTable,
      )..where((w) => w.date.equals(start))).get();
      final money =
          await (db.select(db.financeTransactionTable)..where(
                (f) =>
                    f.date.isBetweenValues(start, end) &
                    f.type.equals('expense'),
              ))
              .get();
      final sessions = await (db.select(
        db.timeSessionTable,
      )..where((s) => s.startedAt.isBetweenValues(start, end))).get();
      final key = DateFormat('yyyy-MM-dd').format(start);
      final doses = await (db.select(
        db.medicineLogTable,
      )..where((m) => m.dateStr.equals(key))).get();
      final checks = await (db.select(
        db.promiseCheckInTable,
      )..where((c) => c.day.equals(start) & c.deletedAt.isNull())).get();
      final places =
          await (db.select(db.visitTable)
                ..where(
                  (v) =>
                      v.at.isBetweenValues(start, end) & v.deletedAt.isNull(),
                )
                ..orderBy([(v) => OrderingTerm.asc(v.at)]))
              .get();
      var focus = 0;
      for (final s in sessions) {
        final stop = s.endedAt ?? DateTime.now();
        focus += stop.difference(s.startedAt).inMinutes;
      }
      return DayExtras(
        waterMl: water.fold(0, (a, w) => a + w.amountMl),
        spent: money.fold(0, (a, f) => a + f.amount),
        focusMinutes: focus,
        doses: doses.length,
        dosesTaken: doses.where((d) => d.isTaken).length,
        medicineTaskIds: {for (final d in doses) ?d.linkedTaskId},
        promisesKept: checks.where((c) => c.result == 'kept').length,
        promisesAnswered: checks.length,
        places: places,
      );
    });

/// Opens the full-screen calendar on [day] (today by default).
Future<void> showYourDays(BuildContext context, {DateTime? day}) =>
    Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(builder: (_) => YourDaysScreen(initial: day)),
    );

/// "Your days": a week strip you swipe (or a month to pick from), the
/// chosen day's summary in tiles, and everything on it grouped by kind,
/// with "Add to this day".
class YourDaysScreen extends ConsumerStatefulWidget {
  const YourDaysScreen({super.key, this.initial});
  final DateTime? initial;

  @override
  ConsumerState<YourDaysScreen> createState() => _YourDaysScreenState();
}

class _YourDaysScreenState extends ConsumerState<YourDaysScreen> {
  late DateTime _day = _d0(widget.initial ?? DateTime.now());
  bool _month = false;
  static const _origin = 5000;
  late final _weeks = PageController(initialPage: _origin);
  late final DateTime _week0 = _mondayOf(_d0(DateTime.now()));

  static DateTime _mondayOf(DateTime d) =>
      d.subtract(Duration(days: d.weekday - DateTime.monday));

  void _pick(DateTime d) {
    HapticFeedback.selectionClick();
    setState(() => _day = _d0(d));
    final weeks = _mondayOf(_day).difference(_week0).inDays ~/ 7;
    if (_weeks.hasClients && _weeks.page?.round() != _origin + weeks) {
      _weeks.jumpToPage(_origin + weeks);
    }
  }

  @override
  void dispose() {
    _weeks.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tasks = ref.watch(allTasksStreamProvider).value ?? const <Task>[];
    final reminders =
        ref.watch(allRemindersProvider).value ?? const <Reminder>[];
    final thoughts =
        ref.watch(calendarThoughtsProvider).value ?? const <Thought>[];
    final extras = ref.watch(dayExtrasProvider(_day)).value;
    final medicine = extras?.medicineTaskIds ?? const <int>{};

    int countOn(DateTime d) =>
        tasks
            .where(
              (x) =>
                  x.plannedDate != null &&
                  _same(x.plannedDate!, d) &&
                  !medicine.contains(x.id),
            )
            .length +
        reminders.where((r) => r.isActive && _same(r.scheduledAt, d)).length;

    final dayTasks =
        tasks
            .where(
              (x) =>
                  x.plannedDate != null &&
                  _same(x.plannedDate!, _day) &&
                  !medicine.contains(x.id),
            )
            .toList()
          ..sort((a, b) => a.plannedDate!.compareTo(b.plannedDate!));
    final done = dayTasks.where((x) => x.actualCompletedDate != null).length;
    final dayReminders =
        reminders.where((r) => _same(r.scheduledAt, _day)).toList()
          ..sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));
    final dayThoughts = thoughts
        .where((x) => _same(calendarDayOf(x), _day))
        .toList();

    final tiles = <(IconData, Color, String, String)>[
      if (dayTasks.isNotEmpty)
        (
          AppIcons.checkCircleOutline,
          t.action,
          '$done/${dayTasks.length}',
          'things done',
        ),
      if (dayReminders.isNotEmpty)
        (
          AppIcons.notificationsNone,
          t.warning,
          '${dayReminders.length}',
          dayReminders.length == 1 ? 'reminder' : 'reminders',
        ),
      if ((extras?.doses ?? 0) > 0)
        (
          AppIcons.medication,
          t.care,
          '${extras!.dosesTaken}/${extras.doses}',
          'doses taken',
        ),
      if ((extras?.waterMl ?? 0) > 0)
        (
          AppIcons.waterDrop,
          t.water,
          '${(extras!.waterMl / 1000).toStringAsFixed(1)} L',
          'water',
        ),
      if ((extras?.spent ?? 0) > 0)
        (
          AppIcons.accountBalanceWallet,
          t.money,
          NumberFormat.currency(
            locale: 'en_IN',
            symbol: '₹',
            decimalDigits: 0,
          ).format(extras!.spent),
          'spent',
        ),
      if ((extras?.focusMinutes ?? 0) > 0)
        (AppIcons.timer, t.focus, '${extras!.focusMinutes} min', 'focus'),
      if ((extras?.promisesAnswered ?? 0) > 0)
        (
          AppIcons.verifiedUser,
          t.commit,
          '${extras!.promisesKept}/${extras.promisesAnswered}',
          'promises kept',
        ),
      if ((extras?.places.length ?? 0) > 0)
        (
          AppIcons.place,
          t.water,
          '${extras!.places.length}',
          extras.places.length == 1 ? 'place' : 'places',
        ),
      if (dayThoughts.isNotEmpty)
        (
          AppIcons.lightbulbOutline,
          t.think,
          '${dayThoughts.length}',
          dayThoughts.length == 1 ? 'thought' : 'thoughts',
        ),
    ];

    Widget section(String title, List<Widget> rows) => rows.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  title,
                  style: AscentTextStyles.homeTitle.copyWith(color: t.label),
                ),
                const SizedBox(height: 6),
                ...rows,
              ],
            ),
          );

    Widget row(
      IconData icon,
      Color tint,
      String title,
      String? meta,
      String route, {
      bool done = false,
    }) => InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => context.open(route),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            IconTile(icon: icon, tint: tint, size: 30),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.row.copyWith(
                      color: done ? t.labelTertiary : t.label,
                      decoration: done ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  if (meta != null)
                    Text(
                      meta,
                      style: AscentTextStyles.meta.copyWith(
                        color: t.labelTertiary,
                      ),
                    ),
                ],
              ),
            ),
            const RowChevron(),
          ],
        ),
      ),
    );

    final timeF = DateFormat('h:mm a');
    String? timeOf(DateTime d) =>
        d.hour == 0 && d.minute == 0 ? null : timeF.format(d);

    return AscentBackdrop(
      tone: BackdropTone.things,
      child: AscentScaffold(
        title: 'Your days',
        backgroundColor: Colors.transparent,
        actions: [
          AscentButton.ghost(
            key: const ValueKey('days_month_toggle'),
            label: _month ? 'Week' : 'Month',
            icon: AppIcons.calendarMonth,
            compact: true,
            onPressed: () => setState(() => _month = !_month),
          ),
        ],
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_month)
              CalendarDatePicker(
                key: ValueKey('days_month_$_day'),
                initialDate: _day,
                firstDate: DateTime(2020),
                lastDate: DateTime(DateTime.now().year + 3, 12, 31),
                onDateChanged: (d) {
                  _pick(d);
                  setState(() => _month = false);
                },
              )
            else
              SizedBox(
                height: 84,
                child: PageView.builder(
                  key: const ValueKey('days_week_strip'),
                  controller: _weeks,
                  itemBuilder: (_, page) {
                    final monday = _week0.add(
                      Duration(days: (page - _origin) * 7),
                    );
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Row(
                        children: [
                          for (var i = 0; i < 7; i++)
                            Expanded(
                              child: _DayCell(
                                day: monday.add(Duration(days: i)),
                                selected: _same(
                                  monday.add(Duration(days: i)),
                                  _day,
                                ),
                                count: countOn(monday.add(Duration(days: i))),
                                onTap: () =>
                                    _pick(monday.add(Duration(days: i))),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            Expanded(
              child: ListView(
                key: const ValueKey('days_list'),
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                children: [
                  Text(
                    humanDay(_day),
                    key: const ValueKey('days_title'),
                    style: AscentTextStyles.greeting.copyWith(
                      color: t.label,
                      fontSize: 26,
                    ),
                  ),
                  Text(
                    DateFormat('EEEE, d MMMM y').format(_day),
                    style: AscentTextStyles.meta.copyWith(
                      color: t.labelSecondary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (tiles.isEmpty)
                    Text(
                      'Nothing on this day yet.',
                      style: AscentTextStyles.row.copyWith(
                        color: t.labelSecondary,
                      ),
                    )
                  else
                    Wrap(
                      key: const ValueKey('days_summary'),
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        for (final (icon, tint, value, label) in tiles)
                          _Tile(
                            icon: icon,
                            tint: tint,
                            value: value,
                            label: label,
                          ),
                      ],
                    ),
                  const SizedBox(height: 16),
                  AscentButton.tonal(
                    key: const ValueKey('days_add'),
                    label: 'Add to this day',
                    icon: AppIcons.add,
                    expanded: true,
                    onPressed: () =>
                        AddActivitySheet.show(context, initialDate: _day),
                  ),
                  section('Things', [
                    for (final x in dayTasks)
                      row(
                        x.actualCompletedDate != null
                            ? AppIcons.checkCircle
                            : AppIcons.checkCircleOutline,
                        t.action,
                        x.title,
                        timeOf(x.plannedDate!),
                        '/today?task=${x.id}',
                        done: x.actualCompletedDate != null,
                      ),
                  ]),
                  section('Reminders', [
                    for (final r in dayReminders)
                      row(
                        AppIcons.notificationsNone,
                        t.warning,
                        r.title,
                        timeF.format(r.scheduledAt),
                        '/reminders?reminder=${r.id}',
                        done: !r.isActive,
                      ),
                  ]),
                  section('Places', [
                    for (final v in extras?.places ?? const <VisitRow>[])
                      row(
                        AppIcons.place,
                        t.water,
                        v.name,
                        humanWhen(v.at),
                        '/travel',
                      ),
                  ]),
                  section('Thoughts', [
                    for (final x in dayThoughts)
                      row(
                        AppIcons.lightbulbOutline,
                        t.think,
                        ThoughtFormat.plain(x.content).trim().split('\n').first,
                        null,
                        '/thought-wall?thought=${x.id}',
                      ),
                  ]),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.selected,
    required this.count,
    required this.onTap,
  });
  final DateTime day;
  final bool selected;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final today = _same(day, DateTime.now());
    return Semantics(
      button: true,
      selected: selected,
      label: '${DateFormat('EEEE d MMMM').format(day)}, $count',
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('days_cell_${DateFormat('yyyy-MM-dd').format(day)}'),
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        // Shrinks as one block with very large text, never overflowing.
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                DateFormat('E').format(day).substring(0, 1),
                style: AscentTextStyles.meta.copyWith(
                  color: today ? t.action : t.labelTertiary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: selected ? t.actionFill : Colors.transparent,
                  shape: BoxShape.circle,
                  border: today && !selected
                      ? Border.all(color: t.action, width: 1.5)
                      : null,
                ),
                child: Text(
                  '${day.day}',
                  style: AscentTextStyles.label.copyWith(
                    color: selected ? t.onAction : t.label,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Container(
                width: 5,
                height: 5,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: count > 0 ? t.action : Colors.transparent,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.icon,
    required this.tint,
    required this.value,
    required this.label,
  });
  final IconData icon;
  final Color tint;
  final String value, label;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 104),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
        decoration: BoxDecoration(
          color: t.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: t.separator),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconTile(icon: icon, tint: tint, size: 30),
            const SizedBox(width: 10),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value,
                    style: AscentTextStyles.value.copyWith(
                      color: t.label,
                      fontSize: 16,
                    ),
                  ),
                  Text(
                    label,
                    style: AscentTextStyles.meta.copyWith(
                      color: t.labelSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
