import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme/surface_tokens.dart';
import '../../app/theme/travel_palette.dart';
import '../../core/database/app_database.dart';
import '../../core/services/haptics.dart';
import '../../core/travel/ticket_reader.dart';
import '../../core/travel/travel_providers.dart';
import '../../core/travel/travel_service.dart';
import '../../core/travel/travel_split.dart';
import '../../core/travel/trip_itinerary.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/share/share_out.dart';
import '../../shared/widgets/ascent_action_menu.dart';
import '../../shared/widgets/ascent_dialog.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import 'booking/travel_look.dart';
import 'travel_ui.dart';

/// One page for a bill: how much, who paid, and how it splits, with every
/// person's part moving as you choose. Only the amount is needed. With
/// [editing] it opens a saved bill to change it.
Future<void> showBillSheet(
  BuildContext context, {
  String? tripId,
  String? visitId,
  String title = '',
  double? initialAmount,
  String? initialPaidBy,
  Set<String>? initialShared,
  TripExpenseRow? editing,
  FinanceTransaction? from,
}) => Navigator.of(context, rootNavigator: true).push<void>(
  MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => BillSheet(
      tripId: editing?.tripId ?? tripId,
      visitId: editing?.visitId ?? visitId,
      title: editing?.title ?? from?.title ?? title,
      initialAmount: initialAmount,
      initialPaidBy: initialPaidBy,
      initialShared: initialShared,
      editing: editing,
      from: from,
    ),
  ),
);

double? _money(String s) =>
    double.tryParse(s.replaceAll(RegExp(r'[₹,\s]'), ''));
String _typed(double? v) => v == null
    ? ''
    : v == v.roundToDouble()
    ? '${v.round()}'
    : v.toStringAsFixed(2);

/// Best-effort total extracted on-device from a scanned restaurant/cab bill.
/// Skips subtotal and tax lines when a total line is present.
double? extractReceiptAmount(String text) {
  final numRe = RegExp(
    r'(?:₹|rs\.?|inr)?\s*(\d{1,3}(?:,\d{2,3})*(?:\.\d{1,2})?|\d+(?:\.\d{1,2})?)',
    caseSensitive: false,
  );
  final skipRe = RegExp(
    r'\b(sub\s*total|subtotal|cgst|sgst|igst|gst|vat|tax|service)\b',
    caseSensitive: false,
  );
  final totalRe = RegExp(
    r'\b(grand\s*total|net\s*payable|amount\s*payable|total\s*payable|bill\s*total|total\s*amount|total)\b',
    caseSensitive: false,
  );
  double? parseMatch(RegExpMatch m) =>
      double.tryParse((m.group(1) ?? '').replaceAll(',', ''));

  double? bestTotal;
  for (final raw in text.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty || skipRe.hasMatch(line) || !totalRe.hasMatch(line)) {
      continue;
    }
    final matches = numRe.allMatches(line).toList();
    if (matches.isEmpty) continue;
    final value = parseMatch(matches.last);
    if (value != null && value > 0 && value < 1000000) {
      bestTotal = value;
    }
  }
  if (bestTotal != null) return bestTotal;

  final rupeeRe = RegExp(
    r'(?:₹|rs\.?|inr)\s*(\d{1,3}(?:,\d{2,3})*(?:\.\d{1,2})?|\d+(?:\.\d{1,2})?)',
    caseSensitive: false,
  );
  double? largest;
  for (final m in rupeeRe.allMatches(text)) {
    final v = parseMatch(m);
    if (v != null && v > 0 && v < 1000000 && (largest == null || v > largest)) {
      largest = v;
    }
  }
  return largest;
}

class _DishBox {
  _DishBox([String name = '', double? amount, Set<String>? who])
    : name = TextEditingController(text: name),
      amount = TextEditingController(text: _typed(amount)),
      who = {...?who};
  final TextEditingController name, amount;

  /// Empty means everyone had it.
  final Set<String> who;
  void dispose() {
    name.dispose();
    amount.dispose();
  }
}

class BillSheet extends ConsumerStatefulWidget {
  const BillSheet({
    super.key,
    this.tripId,
    this.visitId,
    this.title = '',
    this.initialAmount,
    this.initialPaidBy,
    this.initialShared,
    this.editing,
    this.from,
  });
  final String? tripId, visitId;
  final String title;
  final double? initialAmount;
  final String? initialPaidBy;
  final Set<String>? initialShared;
  final TripExpenseRow? editing;

  /// A payment Money saw, being turned into a bill.
  final FinanceTransaction? from;

  @override
  ConsumerState<BillSheet> createState() => _BillSheetState();
}

class _BillSheetState extends ConsumerState<BillSheet> {
  late final _was = BillDetail.parse(widget.editing?.detail);
  late final _amount = TextEditingController(
    text: _typed(
      widget.editing?.amount ?? widget.from?.amount ?? widget.initialAmount,
    ),
  );
  late final _title = TextEditingController(text: widget.title);
  late final _veg = TextEditingController(
    text: _typed(widget.editing?.vegPart),
  );
  late final _wine = TextEditingController(text: _typed(_was.drinksPart));
  final _custom = <String, TextEditingController>{};
  late final _dishes = [
    for (final d in _was.dishes) _DishBox(d.name, d.amount, d.who),
  ];
  late final _diet = {..._was.diet};
  late final _drinks = {..._was.drinks};
  late BillCategory? _category =
      BillCategory.from(widget.editing?.category) ??
      guessBillCategory(widget.title);
  late bool _picked = widget.editing?.category != null;
  late String? _paidBy = widget.editing?.paidBy ?? widget.initialPaidBy;
  late DateTime _at = widget.editing?.at ?? widget.from?.date ?? DateTime.now();
  late Set<String>? _shared = widget.initialShared == null
      ? null
      : {...widget.initialShared!};
  late SplitMode? _mode = SplitMode.from(widget.editing?.splitMode);
  late bool _more = const [SplitMode.drinks, SplitMode.nights].contains(_mode);
  String? _error;
  bool _saving = false;
  bool _scanning = false;
  String _dietFilter = 'all';

  @override
  void initState() {
    super.initState();
    for (final e in _was.custom.entries) {
      _customFor(e.key).text = _typed(e.value);
    }
  }

  @override
  void dispose() {
    for (final c in [_amount, _title, _veg, _wine, ..._custom.values]) {
      c.dispose();
    }
    for (final d in _dishes) {
      d.dispose();
    }
    super.dispose();
  }

  TextEditingController _customFor(String id) =>
      _custom.putIfAbsent(id, TextEditingController.new);

  List<TripPersonRow> _sharers(TripView trip) {
    final e = widget.editing;
    final ids = _shared ??=
        (e != null
                ? trip.shares
                      .where((s) => s.expenseId == e.id)
                      .map((s) => s.personId)
                      // Someone at the table with nothing to pay still sat
                      // there.
                      .followedBy(_was.diet.keys)
                      .followedBy(_was.drinks.keys)
                : (widget.visitId == null
                          ? trip.people
                          : trip.peopleAt(widget.visitId!))
                      .map((p) => p.id))
            .toSet();
    return trip.people.where((p) => ids.contains(p.id)).toList();
  }

  BillDetail _detail(TripView? trip) {
    final mode = trip == null ? null : _modeFor(trip);
    return BillDetail(
      drinksPart: mode == SplitMode.diet ? _money(_wine.text) : null,
      diet: mode == SplitMode.diet ? _diet : const {},
      drinks: mode == SplitMode.diet || mode == SplitMode.drinks
          ? _drinks
          : const {},
      dishes: [
        if (mode == SplitMode.dish)
          for (final d in _dishes)
            if ((_money(d.amount.text) ?? 0) > 0)
              Dish(
                d.name.text.trim().isEmpty ? 'Dish' : d.name.text.trim(),
                _money(d.amount.text)!,
                d.who,
              ),
      ],
      custom: {
        if (mode == SplitMode.custom)
          for (final e in _custom.entries) e.key: ?_money(e.value.text),
      },
    );
  }

  List<SplitPerson> _people(TripView trip) {
    final d = BillDetail(diet: _diet, drinks: _drinks);
    return [for (final p in trip.splitPeople(_sharers(trip))) d.of(p)];
  }

  SplitMode _modeFor(TripView trip) =>
      _mode ?? defaultSplitMode(_category, _people(trip));

  /// Every sharer's part, or the reason it can't be split yet.
  (Map<String, double>?, String?) _preview(TripView trip) {
    final amount = _money(_amount.text);
    if (amount == null || amount <= 0) return (null, null);
    if (_sharers(trip).isEmpty) return (null, 'Choose who shares this bill.');
    final d = _detail(trip);
    try {
      return (
        computeSplit(
          amount: amount,
          people: _people(trip),
          mode: _modeFor(trip),
          vegPart: _money(_veg.text),
          drinksPart: d.drinksPart,
          dishes: d.dishes,
          custom: d.custom,
          tripNights: trip.nights,
        ),
        null,
      );
    } on ArgumentError catch (e) {
      return (null, '${e.message}');
    }
  }

  Future<void> _save(TripView? trip) async {
    final amount = _money(_amount.text);
    if (amount == null || amount <= 0) {
      setState(() => _error = 'How much was it?');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final travel = ref.read(travelServiceProvider);
    final old = widget.editing;
    final mine = trip == null || (_paidBy ?? trip.me?.id) == trip.me?.id;
    try {
      final id = await travel.addBill(
        id: old?.id,
        tripId: widget.tripId,
        visitId: widget.visitId,
        title: _title.text.trim().isEmpty
            ? (_category?.label ?? 'Bill')
            : _title.text,
        amount: amount,
        category: _category,
        paidBy: _paidBy ?? trip?.me?.id,
        at: _at,
        sharedWith: trip == null
            ? null
            : _sharers(trip).map((p) => p.id).toList(),
        splitMode: trip == null ? null : _modeFor(trip),
        vegPart: _money(_veg.text),
        detail: _detail(trip),
        moneyId: widget.from?.id,
      );
      AscentHaptics.lightImpact();
      if (widget.visitId != null) await travel.settleVisit(widget.visitId!);
      if (!mounted) return;
      final root = Navigator.of(context, rootNavigator: true).context;
      Navigator.of(context).pop();
      if (!root.mounted) return;
      if (old != null) {
        AscentSnackBar.show(root, message: 'Bill changed');
      } else {
        AscentSnackBar.undo(
          root,
          message: mine
              ? 'Bill added: ${rupees(amount)}. It’s in Money too'
              : 'Bill added: ${rupees(amount)}',
          onUndo: () => travel.deleteBill(id),
        );
      }
    } on ArgumentError catch (e) {
      if (mounted) setState(() => _error = '${e.message}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final ok = await AscentDialog.confirm(
      context: context,
      title: 'Remove this bill?',
      content: 'You can undo right after removing it.',
      confirmLabel: 'Remove',
      isDestructive: true,
    );
    if (ok != true || !mounted) return;
    final travel = ref.read(travelServiceProvider);
    final id = widget.editing!.id;
    await travel.deleteBill(id);
    if (!mounted) return;
    final root = Navigator.of(context, rootNavigator: true).context;
    Navigator.of(context).pop();
    if (root.mounted) {
      AscentSnackBar.undo(
        root,
        message: 'Bill removed',
        onUndo: () => travel.deleteBill(id, undo: true),
      );
    }
  }

  Future<void> _day(TripView? trip) async {
    final now = DateTime.now();
    final start = trip?.trip.startDay;
    final from = start == null || start.isAfter(_at)
        ? DateTime(_at.year - 1)
        : start.subtract(const Duration(days: 60));
    final last = DateTime(now.year + 2);
    final initial = _at.isBefore(from)
        ? from
        : _at.isAfter(last)
        ? last
        : _at;
    final d = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: from,
      lastDate: last,
    );
    if (d != null) {
      setState(
        () => _at = DateTime(d.year, d.month, d.day, _at.hour, _at.minute),
      );
    }
  }

  void _tap(VoidCallback change) {
    AscentHaptics.selectionClick();
    setState(change);
  }

  Future<void> _scanBill() async {
    final choice = await showAscentActionMenu<String>(
      context: context,
      title: 'Scan bill',
      actions: const [
        AscentAction('camera', 'Take photo of bill', AppIcons.cameraAlt),
        AscentAction('file', 'Choose screenshot or PDF', AppIcons.filePdf),
      ],
    );
    if (!mounted || choice == null) return;
    final src = ref.read(ticketSourceProvider);
    setState(() {
      _scanning = true;
      _error = null;
    });
    try {
      String? path;
      if (choice == 'camera') {
        path = await src.camera();
      } else {
        final picked = await src.pick();
        path = picked.isEmpty ? null : picked.first;
      }
      if (!mounted || path == null) return;
      final text = await src.read(path);
      if (!mounted) return;
      final amount = extractReceiptAmount(text);
      if (amount != null && amount > 0) {
        _amount.text = _typed(amount);
        AscentHaptics.lightImpact();
        AscentSnackBar.show(
          context,
          message:
              'Picked up ${rupees(amount)} from bill — double check before saving',
        );
      } else {
        AscentSnackBar.show(
          context,
          message:
              'Couldn’t spot a total on that photo. Type the amount directly.',
        );
      }
      setState(() {});
    } on PlatformException {
      if (mounted) {
        AscentSnackBar.error(
          context,
          message: 'Couldn’t open the camera or files.',
        );
      }
    } on TicketUnreadable catch (e) {
      if (mounted) AscentSnackBar.error(context, message: e.reason);
    } on TicketLocked {
      if (mounted) {
        AscentSnackBar.show(
          context,
          message: 'This PDF is password-locked. Type the total directly.',
        );
      }
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  void _applyDietFilter(TripView trip, String next) {
    AscentHaptics.selectionClick();
    if (next == 'all') {
      setState(() {
        _dietFilter = 'all';
        _shared = trip.people.map((p) => p.id).toSet();
      });
      return;
    }
    final wantVeg = next == 'veg';
    final matched = trip.people
        .where((p) {
          final isVeg = (_diet[p.id] ?? Diet.from(p.diet))?.vegOnly ?? false;
          return wantVeg ? isVeg : !isVeg;
        })
        .map((p) => p.id)
        .toSet();
    if (matched.isEmpty) {
      AscentSnackBar.show(
        context,
        message: wantVeg
            ? 'No one is marked Veg yet — tap Veg/Non-veg under a friend.'
            : 'No one is marked Non-veg yet — tap Veg/Non-veg under a friend.',
      );
      return;
    }
    setState(() {
      _dietFilter = next;
      _shared = matched;
    });
  }

  String _owesSummary(TripView trip, Map<String, double> parts) {
    final payerId = _paidBy ?? trip.me?.id;
    final payer = trip.people.where((p) => p.id == payerId).firstOrNull;
    final payerName = payer == null
        ? 'Paid'
        : payer.isMe
        ? 'You'
        : payer.name;
    final items = <String>[
      for (final p in trip.people)
        if (p.id != payerId && (parts[p.id] ?? 0) > .5)
          '${p.isMe ? 'You owe' : '${p.name} owes'} ${rupees(parts[p.id]!)}',
    ];
    if (items.isEmpty) return '$payerName paid · nobody owes anything';
    return '$payerName paid · ${items.join(' · ')}';
  }

  void _shareBreakdown(TripView trip, Map<String, double> parts) {
    final total = _money(_amount.text) ?? 0;
    final payerId = _paidBy ?? trip.me?.id;
    final payer = trip.people.where((p) => p.id == payerId).firstOrNull;
    final payerName = payer == null
        ? 'Someone'
        : payer.isMe
        ? 'Me'
        : payer.name;
    final mode = _modeFor(trip);
    final label = mode == SplitMode.custom ? 'By person' : mode.label;
    final title = _title.text.trim().isEmpty
        ? (_category?.label ?? 'Bill')
        : _title.text.trim();
    final lines = <String>[
      '*$title* · ${rupees(total)}',
      'Paid by: $payerName',
      'Date: ${DateFormat('EEE d MMM').format(_at)}',
      'Split: $label',
      '',
      for (final p in trip.people)
        if ((parts[p.id] ?? 0) > .5)
          '• ${p.isMe ? 'Me' : p.name}: ${rupees(parts[p.id]!)}',
      '',
      _owesSummary(trip, parts),
    ];
    showShareMenu(context, lines.join('\n'), title: 'Share bill breakdown');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.travel;
    final trip = widget.tripId == null
        ? null
        : ref.watch(tripProvider(widget.tripId!)).value;
    final currencyCode = widget.tripId == null
        ? 'INR'
        : ref.watch(tripItineraryProvider(widget.tripId!)).currencyCode;
    final currencySym = tripCurrencySymbol(currencyCode);
    final group = trip != null && trip.people.length > 1;
    final (parts, problem) = group ? _preview(trip) : (null, null);
    final now = DateTime.now();
    final today =
        _at.year == now.year && _at.month == now.month && _at.day == now.day;
    final ok = (_money(_amount.text) ?? 0) > 0 && problem == null;
    Widget label(String t) => Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Text(t, style: travelSmall(context)),
    );
    return TravelPage(
      actions: [
        if (group && parts != null && (_money(_amount.text) ?? 0) > 0)
          TravelRoundButton(
            key: const ValueKey('bill_share_btn'),
            icon: AppIcons.share,
            label: 'Share breakdown',
            onTap: () => _shareBreakdown(trip, parts),
          ),
        if (widget.editing != null)
          TravelRoundButton(
            key: const ValueKey('bill_delete'),
            icon: AppIcons.deleteOutline,
            label: 'Remove this bill',
            onTap: _delete,
          ),
      ],
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_error ?? problem case final e?)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                e,
                key: const ValueKey('bill_error'),
                textAlign: TextAlign.center,
                style: travelSmall(
                  context,
                ).copyWith(color: c.clay, fontWeight: FontWeight.w600),
              ),
            )
          else if (group && parts != null && (_money(_amount.text) ?? 0) > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                _owesSummary(trip, parts),
                key: const ValueKey('bill_owes_summary'),
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: travelSmall(context).copyWith(color: c.ink),
              ),
            ),
          TravelButton(
            widget.editing == null ? 'Save bill' : 'Save changes',
            key: const ValueKey('bill_save'),
            busy: _saving,
            onTap: ok && (widget.tripId == null || trip != null)
                ? () => _save(trip)
                : null,
          ),
        ],
      ),
      children: [
        TextField(
          key: const ValueKey('bill_amount'),
          controller: _amount,
          autofocus: widget.editing == null && widget.from == null,
          textAlign: TextAlign.center,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textInputAction: TextInputAction.next,
          cursorColor: c.leafInk,
          style: travelHead(context, size: 48),
          decoration: InputDecoration(
            hintText: '${currencySym}0',
            hintStyle: travelHead(context, size: 48).copyWith(color: c.line),
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            filled: false,
            isDense: true,
          ),
          onChanged: (_) => setState(() => _error = null),
        ),
        Center(
          child: Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 4),
            child: TravelChip(
              _scanning ? 'Reading bill…' : 'Scan / Photo bill',
              key: const ValueKey('bill_scan'),
              icon: AppIcons.cameraAlt,
              onTap: () {
                if (!_scanning) _scanBill();
              },
            ),
          ),
        ),
        if (group &&
            (_category == BillCategory.food ||
                _modeFor(trip) == SplitMode.diet)) ...[
          const SizedBox(height: 10),
          _DietQuickBar(
            value: _dietFilter,
            onChanged: (next) => _applyDietFilter(trip, next),
          ),
        ],
        const SizedBox(height: 12),
        TravelField(
          key: const ValueKey('bill_title'),
          controller: _title,
          hint: 'What for? Dinner, cab, room',
          onChanged: (_) => setState(() {
            if (!_picked) _category = guessBillCategory(_title.text);
          }),
        ),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          child: Row(
            children: [
              TravelChip(
                today ? 'Today' : DateFormat('EEE d MMM').format(_at),
                key: const ValueKey('bill_day'),
                icon: AppIcons.calendarToday,
                onTap: () => _day(trip),
              ),
              for (final x in BillCategory.values) ...[
                const SizedBox(width: 8),
                TravelChip(
                  x.label,
                  key: ValueKey('bill_category_${x.name}'),
                  icon: billIcon(x.name),
                  on: _category == x,
                  onTap: () => _tap(() {
                    _category = x;
                    _picked = true;
                  }),
                ),
              ],
            ],
          ),
        ),
        if (group) ...[
          label('Who paid?'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in trip.people)
                TravelChip(
                  p.name,
                  key: ValueKey('bill_payer_${p.name}'),
                  on: (_paidBy ?? trip.me?.id) == p.id,
                  onTap: () => _tap(() => _paidBy = p.id),
                ),
            ],
          ),
          label('How to split it'),
          _modes(trip),
          ..._extra(trip),
          const SizedBox(height: 8),
          for (final (i, p) in trip.people.indexed)
            _person(trip, p, i, parts?[p.id]),
          Text('Tap a face to leave someone out.', style: travelSmall(context)),
        ],
      ],
    );
  }

  Widget _modes(TripView trip) {
    final mode = _modeFor(trip);
    final me = trip.me?.id;
    final ids = _sharers(trip).map((p) => p.id).toSet();
    final own = ids.length == 1 && ids.single == me;
    TravelChip chip(SplitMode m, [String? label]) => TravelChip(
      label ?? m.label,
      key: ValueKey('bill_mode_${m.name}'),
      on: !own && mode == m,
      onTap: () => _tap(() {
        if (own) _shared = trip.people.map((p) => p.id).toSet();
        _mode = m;
        if (m == SplitMode.dish && _dishes.isEmpty) _dishes.add(_DishBox());
      }),
    );
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        chip(SplitMode.diet),
        chip(SplitMode.equal),
        chip(SplitMode.custom, 'By person'),
        chip(SplitMode.dish),
        if (me != null)
          TravelChip(
            'Only me',
            key: const ValueKey('bill_only_me'),
            on: own,
            onTap: () => _tap(() {
              _shared = {me};
              _paidBy = me;
              _mode = SplitMode.equal;
            }),
          ),
        if (_more) ...[
          chip(SplitMode.drinks),
          chip(SplitMode.nights),
        ] else
          TravelChip(
            'More',
            key: const ValueKey('bill_mode_more'),
            onTap: () => _tap(() => _more = true),
          ),
      ],
    );
  }

  List<Widget> _extra(TripView trip) {
    final total = _money(_amount.text) ?? 0;
    switch (_modeFor(trip)) {
      case SplitMode.diet:
        final veg = _money(_veg.text), wine = _money(_wine.text);
        final rest = total - (veg ?? 0) - (wine ?? 0);
        return [
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: TravelField(
                  key: const ValueKey('bill_veg_part'),
                  controller: _veg,
                  hint: 'Veg part',
                  named: true,
                  money: true,
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TravelField(
                  key: const ValueKey('bill_drinks_part'),
                  controller: _wine,
                  hint: 'Drinks',
                  named: true,
                  money: true,
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            veg == null && wine == null
                ? 'Put in the veg part or drinks. Until then it splits equally.'
                : veg == null
                ? 'Everyone shares the food, ${rupees(rest)}. Drinks go to those who drank.'
                : 'Everyone shares the veg. Non-veg is ${rupees(rest < 0 ? 0 : rest)}, only for those who ate it.',
            key: const ValueKey('bill_food_note'),
            style: travelSmall(context),
          ),
        ];
      case SplitMode.dish:
        final sum = _dishes.fold<double>(
          0,
          (a, d) => a + (_money(d.amount.text) ?? 0),
        );
        return [
          for (final (i, d) in _dishes.indexed) _dish(trip, i, d),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: TravelChip(
              'Add a dish',
              key: const ValueKey('bill_add_dish'),
              icon: AppIcons.add,
              onTap: () => _tap(() => _dishes.add(_DishBox())),
            ),
          ),
          if (total - sum > .5 && sum > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'The other ${rupees(total - sum)}, like tax, follows what each person had.',
                style: travelSmall(context),
              ),
            ),
        ];
      case SplitMode.custom:
        final sharerIds = _sharers(trip).map((p) => p.id).toSet();
        var typed = 0.0;
        var anyTyped = false;
        for (final id in sharerIds) {
          final v = _money(_custom[id]?.text ?? '');
          if (v != null) {
            typed += v;
            anyTyped = true;
          }
        }
        final left = total - typed;
        final status = total <= 0
            ? 'Type exact amounts for each person below.'
            : !anyTyped
            ? 'Type any person’s exact amount. Unfilled friends split the rest.'
            : left.abs() < 0.5
            ? 'Matches ${rupees(total)} exactly.'
            : left > 0
            ? 'Assigned ${rupees(typed)} of ${rupees(total)} · ${rupees(left)} left'
            : 'Assigned ${rupees(typed)} · over by ${rupees(-left)}';
        final c = context.travel;
        return [
          const SizedBox(height: 10),
          Container(
            key: const ValueKey('bill_custom_status'),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: AppPalette.transparent,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: left < -0.5 ? c.clay : c.line),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    status,
                    style: travelSmall(context).copyWith(
                      color: left < -0.5
                          ? c.clay
                          : (anyTyped && left.abs() < 0.5 ? c.leafInk : c.soft),
                    ),
                  ),
                ),
                if (anyTyped)
                  TextButton(
                    key: const ValueKey('bill_custom_clear'),
                    onPressed: () => _tap(() {
                      for (final ctrl in _custom.values) {
                        ctrl.clear();
                      }
                    }),
                    style: TextButton.styleFrom(
                      foregroundColor: c.soft,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 32),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('Clear'),
                  ),
              ],
            ),
          ),
        ];
      case _:
        return const [];
    }
  }

  Widget _dish(TripView trip, int i, _DishBox d) => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              flex: 3,
              child: TravelField(
                key: ValueKey('bill_dish_$i'),
                controller: d.name,
                hint: 'Dish',
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: TravelField(
                key: ValueKey('bill_dish_amount_$i'),
                controller: d.amount,
                hint: '0',
                money: true,
                onChanged: (_) => setState(() {}),
              ),
            ),
            TravelRoundButton(
              icon: AppIcons.close,
              label: 'Remove this dish',
              onTap: () => setState(() => _dishes.removeAt(i).dispose()),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final p in _sharers(trip))
              TravelChip(
                p.name,
                key: ValueKey('bill_dish_${i}_${p.name}'),
                on: d.who.isEmpty || d.who.contains(p.id),
                onTap: () => _tap(() {
                  final all = _sharers(trip).map((x) => x.id);
                  if (d.who.isEmpty) {
                    // The first tap says who it was for.
                    d.who.add(p.id);
                  } else if (!d.who.remove(p.id)) {
                    d.who.add(p.id);
                  }
                  if (d.who.length == all.length) d.who.clear();
                }),
              ),
          ],
        ),
      ],
    ),
  );

  Widget _person(TripView trip, TripPersonRow p, int i, double? part) {
    final c = context.travel;
    final mode = _modeFor(trip);
    final inIt = _sharers(trip).any((x) => x.id == p.id);
    final meat = !((_diet[p.id] ?? Diet.from(p.diet))?.vegOnly ?? false);
    final drinks = _drinks[p.id] ?? p.drinks;
    final toggles = [
      if (inIt && mode == SplitMode.diet)
        TravelChip(
          meat ? 'Non-veg' : 'Veg',
          key: ValueKey('bill_eats_${p.name}'),
          on: meat,
          onTap: () => _tap(() => _diet[p.id] = meat ? Diet.veg : Diet.nonveg),
        ),
      if (inIt && (mode == SplitMode.diet || mode == SplitMode.drinks))
        TravelChip(
          drinks ? 'Drinks' : 'No drinks',
          key: ValueKey('bill_drinks_${p.name}'),
          on: drinks,
          onTap: () => _tap(() => _drinks[p.id] = !drinks),
        ),
    ];
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Row(
        children: [
          Semantics(
            button: true,
            selected: inIt,
            label: inIt
                ? 'Leave ${p.isMe ? 'yourself' : p.name} out'
                : 'Add ${p.isMe ? 'yourself' : p.name} back',
            child: InkResponse(
              key: ValueKey('bill_share_${p.name}'),
              radius: 28,
              onTap: () => _tap(() {
                final next = _sharers(trip).map((x) => x.id).toSet();
                if (!next.remove(p.id)) next.add(p.id);
                _shared = next;
              }),
              child: SizedBox.square(
                dimension: 46,
                child: Center(
                  child: Opacity(
                    opacity: inIt ? 1 : .35,
                    child: TravelFace(p.name, i, size: 42),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  inIt ? p.name : '${p.name}, not in this one',
                  style: travelStrong(
                    context,
                  ).copyWith(color: inIt ? c.ink : c.soft),
                ),
                if (toggles.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Wrap(spacing: 6, runSpacing: 6, children: toggles),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (inIt && mode == SplitMode.custom)
            SizedBox(
              width: 112,
              child: TravelField(
                key: ValueKey('bill_custom_${p.name}'),
                controller: _customFor(p.id),
                hint: part == null ? '0' : '${part.round()}',
                money: true,
                onChanged: (_) => setState(() {}),
              ),
            )
          else if (inIt)
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => _tap(() {
                _mode = SplitMode.custom;
                final ctrl = _customFor(p.id);
                if (ctrl.text.trim().isEmpty && part != null && part > 0) {
                  ctrl.text = _typed(part);
                }
              }),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Text(
                  rupees(part),
                  key: ValueKey('bill_part_${p.name}'),
                  style: travelHead(context, size: 20),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Calm 3-option quick filter (`All | Veg | Non-veg`) for food bills.
/// Uses transparent-inner bordered styling so dark mode never glares.
class _DietQuickBar extends StatelessWidget {
  const _DietQuickBar({required this.value, required this.onChanged});
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.travel;
    const options = [('all', 'All'), ('veg', 'Veg'), ('nonveg', 'Non-veg')];
    return Row(
      children: [
        for (final (i, (id, label)) in options.indexed) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: InkWell(
              key: ValueKey('bill_diet_filter_$id'),
              borderRadius: BorderRadius.circular(12),
              onTap: () => onChanged(id),
              child: Container(
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppPalette.transparent,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: value == id ? c.leafInk : c.line,
                    width: value == id ? 1.4 : 1,
                  ),
                ),
                child: Text(
                  label,
                  style: travelSmall(context).copyWith(
                    color: value == id ? c.leafInk : c.soft,
                    fontWeight: value == id ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
