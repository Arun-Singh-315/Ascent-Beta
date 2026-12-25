import '../../core/services/haptics.dart';
import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/app_navigation.dart';
import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/buddy/day_state.dart';
import '../../core/database/app_database.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../buddy/day_check.dart';
import '../../core/medicine/medicine_service.dart';
import '../../core/providers/database_provider.dart';
import '../../core/travel/booking_providers.dart';
import '../../core/travel/booking_service.dart';
import '../../core/travel/ticket_parser.dart';
import '../../core/utils/human_time.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/utils/thought_format.dart';
import '../../shared/widgets/ascent_backdrop.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_segmented_control.dart';
import '../../shared/widgets/ascent_scaffold.dart';
import '../../shared/widgets/icon_tile.dart';
import '../../shared/widgets/row_chevron.dart';
import '../today/add_activity_sheet.dart';
import '../travel/booking/travel_look.dart' show bookingIcon;
import '../../shared/widgets/ascent_action_menu.dart';
import '../reminders/widgets/ios_reminder_dialog.dart';
import 'calendar_event_sheet.dart';
import 'multi_day_todo_sheet.dart';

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
    this.bookings = const [],
  });
  final int waterMl, focusMinutes, doses, dosesTaken;
  final int promisesKept, promisesAnswered;
  final double spent;
  final Set<int> medicineTaskIds;
  final List<VisitRow> places;

  /// Journeys and rooms that start or end on this day.
  final List<BookingView> bookings;
}

final dayExtrasProvider = FutureProvider.autoDispose
    .family<DayExtras, DateTime>((ref, day) async {
      final db = ref.watch(databaseProvider);
      ref.watch(bookingChangesProvider);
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
      final bookings = [
        for (final b in await ref.watch(bookingServiceProvider).bookings())
          if (!b.cancelled &&
              !isDocBooking(b) &&
              (_same(b.row.startAt, start) ||
                  (b.row.endAt != null && _same(b.row.endAt!, start))))
            b,
      ];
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
        bookings: bookings,
      );
    });

/// Opens the full-screen calendar on [day] (today by default).
Future<void> showYourDays(BuildContext context, {DateTime? day}) =>
    Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(builder: (_) => YourDaysScreen(initial: day)),
    );

int _key(DateTime d) => d.year * 10000 + d.month * 100 + d.day;

/// What one day holds, for the dots under its date.
bool _isDose(Reminder r) =>
    MedicineService.isDoseReminder(r.title, r.linkedTaskId);

class _Marks {
  int things = 0, done = 0, reminders = 0, thoughts = 0;
  bool get any => things + reminders + thoughts > 0;
}

/// The calendar: a month (or week) you swipe through with coloured dots for
/// things, reminders and thoughts, then the chosen day's summary and its
/// agenda in time order. Dots are counted in one pass over the data, so
/// paging stays smooth with thousands of items.
class YourDaysScreen extends ConsumerStatefulWidget {
  const YourDaysScreen({super.key, this.initial});
  final DateTime? initial;

  @override
  ConsumerState<YourDaysScreen> createState() => _YourDaysScreenState();
}

class _YourDaysScreenState extends ConsumerState<YourDaysScreen> {
  static const _origin = 1200;
  final DateTime _today = _d0(DateTime.now());
  late DateTime _day = _d0(widget.initial ?? DateTime.now());
  bool _week = false;
  late PageController _pages = PageController(initialPage: _pageOf(_day));
  late int _page = _pageOf(_day);

  /// Select days: tap several, then add one to-do to all of them.
  bool _multi = false;
  final Set<DateTime> _picked = {};

  // The day index, rebuilt only when the data lists change.
  List<Task>? _srcTasks;
  List<Reminder>? _srcReminders;
  List<Thought>? _srcThoughts;
  int _srcMedicine = -1;
  Map<int, _Marks> _marks = const {};

  static DateTime _mondayOf(DateTime d) =>
      _d0(d).subtract(Duration(days: d.weekday - DateTime.monday));

  int _pageOf(DateTime d) => _week
      ? _origin + _mondayOf(d).difference(_mondayOf(_today)).inDays ~/ 7
      : _origin + (d.year - _today.year) * 12 + d.month - _today.month;

  DateTime _monthOf(int page) =>
      DateTime(_today.year, _today.month + page - _origin);

  DateTime _weekOf(int page) =>
      _mondayOf(_today).add(Duration(days: (page - _origin) * 7));

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _pick(DateTime d) {
    AscentHaptics.selectionClick();
    if (_multi) {
      setState(() {
        final k = _d0(d);
        if (!_picked.remove(k)) _picked.add(k);
      });
      return;
    }
    setState(() => _day = _d0(d));
    final target = _pageOf(_day);
    if (target != _page && _pages.hasClients) _go(target);
  }

  void _go(int page) {
    if (MediaQuery.disableAnimationsOf(context)) {
      _pages.jumpToPage(page);
    } else {
      _pages.animateToPage(
        page,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _startMulti() {
    AscentHaptics.selectionClick();
    setState(() {
      _multi = true;
      _picked
        ..clear()
        ..add(_day);
    });
  }

  Future<void> _addToPicked() async {
    if (_picked.isEmpty) return;
    final added = await showMultiDayTodoSheet(context, _picked.toList());
    if (added == true && mounted) {
      setState(() {
        _multi = false;
        _picked.clear();
      });
    }
  }

  void _setWeek(bool week) {
    if (week == _week) return;
    AscentHaptics.selectionClick();
    setState(() {
      _week = week;
      _page = _pageOf(_day);
      _pages.dispose();
      _pages = PageController(initialPage: _page);
    });
  }

  void _index(
    List<Task> tasks,
    List<Reminder> reminders,
    List<Thought> thoughts,
    Set<int> medicine,
  ) {
    if (identical(_srcTasks, tasks) &&
        identical(_srcReminders, reminders) &&
        identical(_srcThoughts, thoughts) &&
        _srcMedicine == medicine.length) {
      return;
    }
    _srcTasks = tasks;
    _srcReminders = reminders;
    _srcThoughts = thoughts;
    _srcMedicine = medicine.length;
    final m = <int, _Marks>{};
    _Marks at(DateTime d) => m.putIfAbsent(_key(d), _Marks.new);
    for (final x in tasks) {
      final d = x.plannedDate;
      if (d == null || medicine.contains(x.id)) continue;
      final k = at(d);
      k.things++;
      if (x.actualCompletedDate != null) k.done++;
    }
    for (final r in reminders) {
      // Dose alarms are counted as doses, not as reminders.
      if (r.isActive && !_isDose(r)) at(r.scheduledAt).reminders++;
    }
    for (final x in thoughts) {
      at(calendarDayOf(x)).thoughts++;
    }
    _marks = m;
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
    final rest = ref.watch(restDaysProvider).value ?? const {};
    final medicine = extras?.medicineTaskIds ?? const <int>{};
    _index(tasks, reminders, thoughts, medicine);

    final shown = _week ? _weekOf(_page) : _monthOf(_page);
    final title = _week
        ? DateFormat('MMMM y').format(shown.add(const Duration(days: 3)))
        : DateFormat('MMMM y').format(shown);
    final onToday = _same(_day, _today) && _page == _pageOf(_today);

    return AscentBackdrop(
      tone: BackdropTone.things,
      child: AscentScaffold(
        title: 'Calendar',
        backgroundColor: Colors.transparent,
        actions: [
          if (!_multi)
            AscentButton.icon(
              key: const ValueKey('days_select'),
              icon: AppIcons.doneAll,
              tooltip: 'Select days',
              onPressed: _startMulti,
            ),
          if (!onToday)
            AscentButton.ghost(
              key: const ValueKey('days_today'),
              label: 'Today',
              compact: true,
              onPressed: () => _pick(_today),
            ),
        ],
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 12, 4),
              child: Row(
                children: [
                  AscentButton.icon(
                    key: const ValueKey('days_prev'),
                    icon: AppIcons.chevronLeft,
                    tooltip: _week ? 'Previous week' : 'Previous month',
                    onPressed: () => _go(_page - 1),
                  ),
                  Expanded(
                    child: Text(
                      title,
                      key: const ValueKey('days_month_title'),
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.homeTitle.copyWith(
                        color: t.label,
                      ),
                    ),
                  ),
                  AscentButton.icon(
                    key: const ValueKey('days_next'),
                    icon: AppIcons.chevronRight,
                    tooltip: _week ? 'Next week' : 'Next month',
                    onPressed: () => _go(_page + 1),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: AscentSegmentedControl<bool>(
                key: const ValueKey('days_month_toggle'),
                slim: true,
                selected: _week,
                onChanged: _setWeek,
                segments: const [
                  AscentSegment(value: false, label: 'Month'),
                  AscentSegment(value: true, label: 'Week'),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  for (final w in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
                    Expanded(
                      child: Text(
                        w,
                        textAlign: TextAlign.center,
                        style: AscentTextStyles.caption.copyWith(
                          color: t.labelTertiary,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            // The grid grows and shrinks smoothly between 1, 5 and 6 rows.
            AnimatedSize(
              duration: Duration(
                milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 260,
              ),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: SizedBox(
                height: _rows(shown) * _cellH(context),
                child: PageView.builder(
                  key: ValueKey('days_pages_$_week'),
                  controller: _pages,
                  onPageChanged: (p) {
                    AscentHaptics.selectionClick();
                    setState(() => _page = p);
                  },
                  itemBuilder: (_, page) => RepaintBoundary(
                    child: _Grid(
                      start: _week ? _weekOf(page) : _gridStart(_monthOf(page)),
                      rows: _week ? 1 : _rows(_monthOf(page)),
                      month: _week ? null : _monthOf(page).month,
                      cellH: _cellH(context),
                      today: _today,
                      selected: _day,
                      picked: _multi ? _picked : null,
                      marks: _marks,
                      rest: rest,
                      onPick: _pick,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Divider(height: 1, color: t.separator),
            if (_multi)
              _MultiBar(
                count: _picked.length,
                onCancel: () => setState(() {
                  _multi = false;
                  _picked.clear();
                }),
                onAdd: _addToPicked,
              ),
            Expanded(
              child: _DayAgenda(
                key: ValueKey('agenda_${_key(_day)}'),
                day: _day,
                tasks: tasks,
                reminders: reminders,
                thoughts: thoughts,
                extras: extras,
                rest: rest[_key(_day)],
              ),
            ),
          ],
        ),
      ),
    );
  }

  int _rows(DateTime month) {
    if (_week) return 1;
    final first = DateTime(month.year, month.month);
    final days = DateTime(month.year, month.month + 1, 0).day;
    final lead = first.weekday - DateTime.monday;
    return ((lead + days) / 7).ceil();
  }

  static DateTime _gridStart(DateTime month) =>
      _mondayOf(DateTime(month.year, month.month));

  static double _cellH(BuildContext context) =>
      44 + 12 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6);
}

class _Grid extends StatelessWidget {
  const _Grid({
    required this.start,
    required this.rows,
    required this.month,
    required this.cellH,
    required this.today,
    required this.selected,
    required this.marks,
    required this.rest,
    required this.onPick,
    this.picked,
  });
  final DateTime start, today, selected;
  final Set<DateTime>? picked;
  final int rows;
  final int? month;
  final double cellH;
  final Map<int, _Marks> marks;
  final Map<int, DayStateRow> rest;
  final ValueChanged<DateTime> onPick;

  @override
  // Months have 5 or 6 rows; while the height animates between them a
  // neighbouring month is clipped instead of overflowing.
  Widget build(BuildContext context) => ClipRect(
    child: OverflowBox(
      alignment: Alignment.topCenter,
      minHeight: 0,
      maxHeight: double.infinity,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var r = 0; r < rows; r++)
              SizedBox(
                height: cellH,
                child: Row(
                  children: [
                    for (var c = 0; c < 7; c++)
                      Expanded(
                        child: () {
                          final d = DateTime(
                            start.year,
                            start.month,
                            start.day + r * 7 + c,
                          );
                          return _DayCell(
                            day: d,
                            selected: picked == null
                                ? _same(d, selected)
                                : picked!.contains(d),
                            today: _same(d, today),
                            outside: month != null && d.month != month,
                            marks: marks[_key(d)],
                            rest: rest[_key(d)]?.what,
                            onTap: () => onPick(d),
                          );
                        }(),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.selected,
    required this.today,
    required this.outside,
    required this.marks,
    required this.onTap,
    this.rest,
  });
  final DateTime day;
  final bool selected, today, outside;
  final _Marks? marks;

  /// Why this was a rest day, when it was one.
  final DayKind? rest;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final m = marks;
    final allDone = m != null && m.things > 0 && m.done == m.things;
    final dots = <Color>[
      if (m != null && m.things > 0) allDone ? t.success : t.action,
      if (m != null && m.reminders > 0) t.warning,
      if (m != null && m.thoughts > 0) t.think,
    ];
    final ink = selected
        ? t.onAction
        : outside
        ? t.labelTertiary.withValues(alpha: .6)
        : today
        ? t.action
        : t.label;
    return Semantics(
      button: true,
      selected: selected,
      label: [
        DateFormat('EEEE d MMMM').format(day),
        if (m != null && m.things > 0)
          '${m.things} ${m.things == 1 ? 'thing' : 'things'}',
        if (m != null && m.reminders > 0)
          '${m.reminders} ${m.reminders == 1 ? 'reminder' : 'reminders'}',
        if (rest != null) 'Rest day, ${rest!.label}',
      ].join(', '),
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('days_cell_${DateFormat('yyyy-MM-dd').format(day)}'),
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  // A rest day keeps a soft wash of its own.
                  color: selected
                      ? t.actionFill
                      : rest == null
                      ? Colors.transparent
                      : (rest!.isSick ? t.care : t.think).withValues(
                          alpha: .16,
                        ),
                  shape: BoxShape.circle,
                  border: today && !selected
                      ? Border.all(color: t.action, width: 1.5)
                      : null,
                ),
                child: Text(
                  '${day.day}',
                  style: AscentTextStyles.label.copyWith(
                    color: ink,
                    fontWeight: today || selected
                        ? FontWeight.w700
                        : FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(height: 3),
              SizedBox(
                height: 6,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final c in dots)
                      Container(
                        width: 5,
                        height: 5,
                        margin: const EdgeInsets.symmetric(horizontal: 1.5),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: outside ? c.withValues(alpha: .4) : c,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The chosen day: its title, summary tiles, Add, then one agenda in time
/// order (things and reminders together), places and thoughts.
class _DayAgenda extends StatelessWidget {
  const _DayAgenda({
    super.key,
    required this.day,
    required this.tasks,
    required this.reminders,
    required this.thoughts,
    required this.extras,
    this.rest,
  });
  final DateTime day;
  final List<Task> tasks;
  final List<Reminder> reminders;
  final List<Thought> thoughts;
  final DayExtras? extras;
  final DayStateRow? rest;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final medicine = extras?.medicineTaskIds ?? const <int>{};
    final dayTasks = tasks
        .where(
          (x) =>
              x.plannedDate != null &&
              _same(x.plannedDate!, day) &&
              !medicine.contains(x.id),
        )
        .toList();
    final done = dayTasks.where((x) => x.actualCompletedDate != null).length;
    final allDayReminders = reminders
        .where((r) => _same(r.scheduledAt, day))
        .toList();
    final dayReminders = allDayReminders.where((r) => !_isDose(r)).toList();
    // Dose alarms collapse into one row per time slot ("Medicine · 3 doses").
    final doseSlots = <DateTime, List<Reminder>>{};
    for (final r in allDayReminders.where(_isDose)) {
      doseSlots.putIfAbsent(r.scheduledAt, () => []).add(r);
    }
    final dayThoughts = thoughts
        .where((x) => _same(calendarDayOf(x), day))
        .toList();
    final e = extras;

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
      if ((e?.doses ?? 0) > 0)
        (AppIcons.medication, t.care, '${e!.dosesTaken}/${e.doses}', 'doses'),
      if ((e?.waterMl ?? 0) > 0)
        (
          AppIcons.waterDrop,
          t.water,
          '${(e!.waterMl / 1000).toStringAsFixed(1)} L',
          'water',
        ),
      if ((e?.spent ?? 0) > 0)
        (
          AppIcons.accountBalanceWallet,
          t.money,
          NumberFormat.currency(
            locale: 'en_IN',
            symbol: '₹',
            decimalDigits: 0,
          ).format(e!.spent),
          'spent',
        ),
      if ((e?.focusMinutes ?? 0) > 0)
        (AppIcons.timer, t.focus, '${e!.focusMinutes} min', 'focus'),
      if ((e?.promisesAnswered ?? 0) > 0)
        (
          AppIcons.verifiedUser,
          t.commit,
          '${e!.promisesKept}/${e.promisesAnswered}',
          'promises kept',
        ),
      if ((e?.places.length ?? 0) > 0)
        (
          AppIcons.place,
          t.water,
          '${e!.places.length}',
          e.places.length == 1 ? 'place' : 'places',
        ),
      if (dayThoughts.isNotEmpty)
        (
          AppIcons.lightbulbOutline,
          t.think,
          '${dayThoughts.length}',
          dayThoughts.length == 1 ? 'thought' : 'thoughts',
        ),
    ];

    final timeF = DateFormat('h:mm a');
    bool hasTime(DateTime d) => !(d.hour == 0 && d.minute == 0);
    // One agenda: things and reminders together, all-day first, then time.
    final agenda =
        <(DateTime?, Widget)>[
          for (final x in dayTasks)
            (
              hasTime(x.plannedDate!) ? x.plannedDate : null,
              _AgendaRow(
                time: hasTime(x.plannedDate!)
                    ? timeF.format(x.plannedDate!)
                    : null,
                tint: x.actualCompletedDate != null ? t.success : t.action,
                icon: x.actualCompletedDate != null
                    ? AppIcons.checkCircle
                    : AppIcons.checkCircleOutline,
                title: x.title,
                done: x.actualCompletedDate != null,
                onTap: () => context.open('/things?focus=${x.id}'),
              ),
            ),
          for (final r in dayReminders)
            (
              r.scheduledAt,
              _AgendaRow(
                time: timeF.format(r.scheduledAt),
                tint: t.warning,
                icon: AppIcons.notificationsNone,
                title: r.title,
                done: !r.isActive,
                onTap: () => context.open('/reminders?reminder=${r.id}'),
              ),
            ),
          for (final b in e?.bookings ?? const <BookingView>[])
            for (final end in [false, true])
              if ((end ? b.row.endAt : b.row.startAt) case final at?
                  when _same(at, day))
                () {
                  final timed = end ? b.row.endTimed : b.row.startTimed;
                  return (
                    timed ? at : null,
                    _AgendaRow(
                      time: timed ? timeF.format(at) : null,
                      tint: t.water,
                      icon: bookingIcon(b.kind),
                      title: switch (b.kind) {
                        BookingKind.stay =>
                          '${end ? 'Check out' : 'Check in'}: ${b.row.title}',
                        _ when b.kind.moves =>
                          end
                              ? 'Reach ${b.row.toPlace ?? 'there'}'
                              : b.headline,
                        _ => end ? '${b.row.title} ends' : b.row.title,
                      },
                      onTap: () => context.open('/travel/booking?id=${b.id}'),
                    ),
                  );
                }(),
          for (final MapEntry(key: at, value: slot) in doseSlots.entries)
            (
              at,
              _AgendaRow(
                time: timeF.format(at),
                tint: t.care,
                icon: AppIcons.medication,
                title: slot.length == 1
                    ? 'Medicine · 1 dose'
                    : 'Medicine · ${slot.length} doses',
                done: slot.every((r) => !r.isActive),
                onTap: () => context.open('/medicine'),
              ),
            ),
        ]..sort((a, b) {
          if (a.$1 == null) return b.$1 == null ? 0 : -1;
          if (b.$1 == null) return 1;
          return a.$1!.compareTo(b.$1!);
        });

    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 4),
      child: Text(
        text,
        style: AscentTextStyles.label.copyWith(color: t.labelSecondary),
      ),
    );

    return ListView(
      key: const ValueKey('days_list'),
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    humanDay(day),
                    key: const ValueKey('days_title'),
                    style: AscentTextStyles.homeTitle.copyWith(color: t.label),
                  ),
                  Text(
                    DateFormat('EEEE, d MMMM y').format(day),
                    style: AscentTextStyles.meta.copyWith(
                      color: t.labelSecondary,
                    ),
                  ),
                ],
              ),
            ),
            AscentButton.tonal(
              key: const ValueKey('days_add'),
              label: 'Add',
              icon: AppIcons.add,
              compact: true,
              onPressed: () => _addOn(context, day),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (rest != null) ...[
          _RestRow(rest: rest!),
          const SizedBox(height: 12),
        ],
        if (tiles.isEmpty && rest == null)
          Text(
            'Nothing on this day yet.',
            style: AscentTextStyles.row.copyWith(color: t.labelSecondary),
          )
        else if (tiles.isNotEmpty)
          Wrap(
            key: const ValueKey('days_summary'),
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (icon, tint, value, label) in tiles)
                _Tile(icon: icon, tint: tint, value: value, label: label),
            ],
          ),
        if (agenda.isNotEmpty) ...[
          heading('Agenda'),
          for (final a in agenda) a.$2,
        ],
        if ((e?.places ?? const <VisitRow>[]).isNotEmpty) ...[
          heading('Places'),
          for (final v in e!.places)
            _AgendaRow(
              time: timeF.format(v.at),
              tint: t.water,
              icon: AppIcons.place,
              title: v.name,
              onTap: () => context.open('/travel'),
            ),
        ],
        if (dayThoughts.isNotEmpty) ...[
          heading('Thoughts'),
          for (final x in dayThoughts)
            _AgendaRow(
              tint: t.think,
              icon: AppIcons.lightbulbOutline,
              title: ThoughtFormat.plain(x.content).trim().split('\n').first,
              onTap: () => context.open('/thought-wall?thought=${x.id}'),
            ),
        ],
      ],
    );
  }
}

class _AgendaRow extends StatelessWidget {
  const _AgendaRow({
    required this.tint,
    required this.icon,
    required this.title,
    required this.onTap,
    this.time,
    this.done = false,
  });
  final Color tint;
  final IconData icon;
  final String title;
  final String? time;
  final bool done;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              SizedBox(
                width: 66,
                child: Text(
                  time?.toLowerCase() ?? 'All day',
                  maxLines: 1,
                  overflow: TextOverflow.fade,
                  softWrap: false,
                  style: AscentTextStyles.meta.copyWith(
                    color: t.labelTertiary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              Container(
                width: 3,
                height: 28,
                decoration: BoxDecoration(
                  color: tint,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              const SizedBox(width: 10),
              Icon(icon, size: 18, color: tint),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AscentTextStyles.row.copyWith(
                    color: done ? t.labelTertiary : t.label,
                    decoration: done ? TextDecoration.lineThrough : null,
                  ),
                ),
              ),
              const RowChevron(),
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

/// The day's rest record ("Down with fever"): tap to change or remove it.
class _RestRow extends ConsumerWidget {
  const _RestRow({required this.rest});
  final DayStateRow rest;

  Future<void> _edit(BuildContext context, WidgetRef ref) async {
    final days = ref.read(dayStatesProvider);
    final pick = await showAscentActionMenu<String>(
      context: context,
      title: rest.what.label,
      actions: const [
        AscentAction('change', 'Change the reason', AppIcons.edit),
        AscentAction(
          'remove',
          'Not a rest day',
          AppIcons.deleteOutline,
          destructive: true,
        ),
      ],
    );
    if (pick == null || !context.mounted) return;
    if (pick == 'change') {
      final kind = await pickRestReason(context);
      if (kind != null) await days.rename(rest.id, kind);
      return;
    }
    final today = _same(rest.day, DateTime.now()) && rest.endedAt == null;
    await days.remove(rest);
    if (!context.mounted) return;
    AscentSnackBar.undo(
      context,
      message: 'Rest day removed',
      onUndo: () => today ? days.takeOff(rest.what) : days.restore(rest),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final kind = rest.what;
    final n = rest.movedTasks.length;
    return Semantics(
      button: true,
      child: InkWell(
        key: const ValueKey('days_rest'),
        borderRadius: BorderRadius.circular(16),
        onTap: () => _edit(context, ref),
        child: Ink(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            color: t.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: t.separator),
          ),
          child: Row(
            children: [
              IconTile(
                icon: restIcon(kind),
                tint: kind.isSick ? t.care : t.think,
                size: 30,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      kind.label,
                      style: AscentTextStyles.label.copyWith(color: t.label),
                    ),
                    Text(
                      [
                        'Rest day',
                        if (n > 0) '$n moved to the next day',
                        if (rest.endedAt != null)
                          'felt better at ${DateFormat('h:mm a').format(rest.endedAt!).toLowerCase()}',
                      ].join(' · '),
                      style: AscentTextStyles.meta.copyWith(
                        color: t.labelSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const RowChevron(),
            ],
          ),
        ),
      ),
    );
  }
}

/// Add to a day: a thing, an event (one or many days), a reminder or a rest
/// day.
Future<void> _addOn(BuildContext context, DateTime day) async {
  final today = _d0(DateTime.now());
  final pick = await showAscentActionMenu<String>(
    context: context,
    title: 'Add to ${DateFormat('EEE d MMM').format(day)}',
    actions: [
      const AscentAction('thing', 'Thing or activity', AppIcons.addTask),
      const AscentAction(
        'event',
        'Event, one or more days',
        AppIcons.eventAvailable,
      ),
      const AscentAction('reminder', 'Reminder', AppIcons.notificationsNone),
      // Today can be cleared; a past day is only noted.
      if (!day.isAfter(today))
        const AscentAction('rest', 'Rest day', AppIcons.spa),
    ],
  );
  if (!context.mounted || pick == null) return;
  switch (pick) {
    case 'thing':
      await AddActivitySheet.show(context, initialDate: day);
    case 'event':
      await showCalendarEventSheet(context, day);
    case 'rest':
      final days = ProviderScope.containerOf(
        context,
        listen: false,
      ).read(dayStatesProvider);
      final kind = await pickRestReason(context);
      if (kind == null || !context.mounted) return;
      if (_same(day, today)) {
        await takeDayOff(context, kind);
      } else {
        await days.record(day, kind);
      }
    case 'reminder':
      await showIOSReminderDialog(
        context,
        initialDate: DateTime(day.year, day.month, day.day, 9),
      );
  }
}

class _MultiBar extends StatelessWidget {
  const _MultiBar({
    required this.count,
    required this.onCancel,
    required this.onAdd,
  });
  final int count;
  final VoidCallback onCancel, onAdd;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      key: const ValueKey('days_multi_bar'),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              count == 1 ? '1 day selected' : '$count days selected',
              style: AscentTextStyles.label.copyWith(color: t.label),
            ),
          ),
          AscentButton.secondary(
            label: 'Cancel',
            compact: true,
            onPressed: onCancel,
          ),
          const SizedBox(width: 8),
          AscentButton.primary(
            key: const ValueKey('days_add_to_days'),
            label: 'Add to-do',
            icon: AppIcons.add,
            compact: true,
            onPressed: count == 0 ? null : onAdd,
          ),
        ],
      ),
    );
  }
}
