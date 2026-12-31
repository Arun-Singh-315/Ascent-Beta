import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import '../../../app/theme/travel_palette.dart';
import '../../../core/actions/open_apps.dart';
import '../../../core/providers/settings_provider.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/travel_providers.dart';
import '../../../core/travel/travel_service.dart';
import '../../../core/travel/travel_story.dart';
import '../../../core/travel/trip_money.dart';
import '../../../core/travel/trip_share.dart';
import '../../../core/utils/qr_code.dart';
import '../../../core/validation/input_validators.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/share/share_out.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../booking/travel_look.dart';
import '../travel_ui.dart';
import '../trip_builder.dart';

const _myUpiKey = 'travel_my_upi';

const _numbers = ['No', 'One', 'Two', 'Three', 'Four', 'Five'];

/// The fewest payments that make everyone even, each with its own button.
class SettleScreen extends ConsumerWidget {
  const SettleScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) => TripBuilder(
    id: id,
    builder: (context, t) {
      final c = context.travel;
      final todo = t.settlements;
      final me = t.me?.id;
      final travel = ref.read(travelServiceProvider);
      int at(String id) => t.people.indexWhere((p) => p.id == id);
      String who(String id) => id == me ? 'You' : t.nameOf(id);
      final bills = t.expenses.where((e) => e.kind == 'expense').length;
      Future<void> paid(Settlement s) async {
        final row = await travel.markPaid(t.id, s);
        AscentHaptics.lightImpact();
        if (!context.mounted) return;
        AscentSnackBar.undo(
          context,
          message: '${who(s.from)} paid ${s.to == me ? 'you' : who(s.to)}',
          onUndo: () => travel.deleteBill(row),
        );
      }

      return TravelPage(
        title: todo.isEmpty
            ? 'Everyone is even'
            : '${todo.length < _numbers.length ? _numbers[todo.length] : todo.length} '
                  '${todo.length == 1 ? 'payment' : 'payments'} and everyone is even',
        lead:
            '$bills ${bills == 1 ? 'bill' : 'bills'}, ${inr(t.total)} together.'
            '${todo.length > 1 ? ' This is the fewest payments it can take.' : ''}',
        footer: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (todo.isEmpty) ...[
              TravelButton(
                'Done',
                key: const ValueKey('settle_done'),
                onTap: () => Navigator.of(context).maybePop(),
              ),
              const SizedBox(height: 8),
            ],
            TravelButton(
              'Send everyone their bill',
              key: const ValueKey('settle_send'),
              look: todo.isEmpty
                  ? TravelButtonLook.honey
                  : TravelButtonLook.leaf,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => BillsScreen(id: t.id)),
              ),
            ),
            if (todo.isNotEmpty) ...[
              const SizedBox(height: 6),
              TravelButton(
                'All settled',
                key: const ValueKey('trip_settle'),
                look: TravelButtonLook.plain,
                onTap: () async {
                  final ids = await travel.markSettled(t.id);
                  if (!context.mounted) return;
                  AscentSnackBar.undo(
                    context,
                    message: 'Marked settled',
                    onUndo: () async {
                      for (final id in ids) {
                        await travel.deleteBill(id);
                      }
                    },
                  );
                },
              ),
            ],
          ],
        ),
        children: [
          for (final s in todo)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: c.card,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: c.line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      TravelFace(t.nameOf(s.from), at(s.from), size: 40),
                      Icon(AppIcons.arrowForward, size: 18, color: c.soft),
                      TravelFace(t.nameOf(s.to), at(s.to), size: 40),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              inr(s.amount),
                              style: travelHead(context, size: 22),
                            ),
                            Text(
                              '${who(s.from)} to ${s.to == me ? 'you' : who(s.to)}',
                              style: travelSmall(context),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (s.from == me)
                        TravelChip(
                          'Pay now',
                          key: ValueKey('settle_pay_${s.to}'),
                          icon: AppIcons.payments,
                          on: true,
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => PayScreen(id: t.id, to: s.to),
                            ),
                          ),
                        )
                      else
                        TravelChip(
                          s.to == me
                              ? 'Ask ${t.nameOf(s.from)}'
                              : 'Tell ${t.nameOf(s.from)}',
                          key: ValueKey('settle_ask_${s.from}'),
                          icon: AppIcons.share,
                          on: true,
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  BillsScreen(id: t.id, who: s.from),
                            ),
                          ),
                        ),
                      TravelChip(
                        s.to == me ? 'I got it' : 'It’s paid',
                        key: ValueKey('trip_paid_${s.from}_${s.to}'),
                        icon: AppIcons.check,
                        onTap: () => paid(s),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          if (todo.isEmpty)
            Text(
              bills == 0 ? 'There are no bills yet.' : 'Nothing left to pay.',
              style: travelBody(context),
            ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: TravelChip(
              'Who pays whom, for the group',
              key: const ValueKey('trip_share_text'),
              icon: AppIcons.iosShare,
              onTap: () => showShareMenu(
                context,
                tripSummaryText(t, me: ref.read(myNameProvider).value ?? 'me'),
                title: 'Share with the group',
              ),
            ),
          ),
        ],
      );
    },
  );
}

// ── Pay someone ───────────────────────────────────────────────────────────

/// Pays one person from any UPI app. Ascent only opens the app with the sum
/// filled in; the money moves there.
class PayScreen extends ConsumerStatefulWidget {
  const PayScreen({super.key, required this.id, required this.to});
  final String id, to;
  @override
  ConsumerState<PayScreen> createState() => _PayScreenState();
}

class _PayScreenState extends ConsumerState<PayScreen> {
  final _upi = TextEditingController();
  bool _filled = false, _went = false;
  String? _error;

  @override
  void dispose() {
    _upi.dispose();
    super.dispose();
  }

  Future<bool> _keep() async {
    final v = _upi.text.trim();
    if (!upiShape.hasMatch(v)) {
      setState(() => _error = 'A UPI ID looks like ravi@okaxis.');
      return false;
    }
    setState(() => _error = null);
    await ref.read(travelServiceProvider).editPerson(widget.to, upi: Value(v));
    return true;
  }

  @override
  Widget build(BuildContext context) => TripBuilder(
    id: widget.id,
    builder: (context, t) {
      final c = context.travel;
      final s = t.settlements
          .where((s) => s.from == t.me?.id && s.to == widget.to)
          .firstOrNull;
      final name = t.nameOf(widget.to);
      if (s == null) {
        return TravelPage(
          title: 'You’re even with $name',
          lead: 'Nothing left to pay here.',
          children: const [],
        );
      }
      if (!_filled) {
        _filled = true;
        // The same friend on an earlier trip already told us.
        final known =
            t.people.where((p) => p.id == widget.to).firstOrNull?.upi ??
            [
              for (final x
                  in ref.read(tripsProvider).value ?? const <TripView>[])
                for (final p in x.people)
                  if (p.name.toLowerCase() == name.toLowerCase()) ?p.upi,
            ].firstOrNull;
        _upi.text = known ?? '';
      }
      return TravelPage(
        title: 'Pay $name ${inr(s.amount)}',
        lead: _went
            ? 'Did it go through?'
            : 'Opens your UPI app with the amount filled in. You pay there.',
        footer: TravelButtons([
          TravelButton(
            'It’s paid',
            key: const ValueKey('pay_done'),
            look: _went ? TravelButtonLook.leaf : TravelButtonLook.honey,
            onTap: () async {
              final travel = ref.read(travelServiceProvider);
              final row = await travel.markPaid(t.id, s);
              if (!context.mounted) return;
              Navigator.of(context).maybePop();
              AscentSnackBar.undo(
                context,
                message: 'You paid $name ${inr(s.amount)}',
                onUndo: () => travel.deleteBill(row),
              );
            },
          ),
          TravelButton(
            _went ? 'Open it again' : 'Open UPI app',
            key: const ValueKey('pay_open'),
            look: _went ? TravelButtonLook.honey : TravelButtonLook.leaf,
            onTap: () async {
              if (!await _keep() || !context.mounted) return;
              final ok = await ref
                  .read(openAppsProvider)
                  .view(
                    Uri.parse(
                      upiLink(
                        to: _upi.text,
                        name: name,
                        amount: s.amount,
                        note: t.trip.name,
                      ),
                    ),
                  );
              if (!context.mounted) return;
              if (ok) {
                setState(() => _went = true);
              } else {
                AscentSnackBar.error(
                  context,
                  message: 'No UPI app opened. Copy the ID and pay from yours.',
                );
              }
            },
          ),
        ]),
        children: [
          Text('$name’s UPI ID', style: travelSmall(context)),
          const SizedBox(height: 8),
          TravelField(
            key: const ValueKey('pay_upi'),
            controller: _upi,
            hint: 'name@bank',
            id: true,
            onChanged: (_) => setState(() => _error = null),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _error!,
                style: travelSmall(context).copyWith(color: c.clay),
              ),
            ),
          const SizedBox(height: 16),
          Text(
            'Some apps refuse a payment another app started. Then copy the ID '
            'and pay ${inr(s.amount)} there.',
            style: travelSmall(context),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: TravelChip(
              'Copy the ID',
              key: const ValueKey('pay_copy'),
              icon: AppIcons.copy,
              onTap: () async {
                if (!await _keep()) return;
                await Clipboard.setData(ClipboardData(text: _upi.text.trim()));
                if (context.mounted) {
                  setState(() => _went = true);
                  AscentSnackBar.show(context, message: 'Copied');
                }
              },
            ),
          ),
        ],
      );
    },
  );
}

// ── Each person's bill ────────────────────────────────────────────────────

/// One friend's bill as they will see it, ready to send.
class BillsScreen extends ConsumerStatefulWidget {
  const BillsScreen({super.key, required this.id, this.who});
  final String id;
  final String? who;
  @override
  ConsumerState<BillsScreen> createState() => _BillsScreenState();
}

class _BillsScreenState extends ConsumerState<BillsScreen> {
  late String? _who = widget.who;
  bool _whole = false, _busy = false, _askUpi = false;
  final _paper = GlobalKey();
  final _upi = TextEditingController();

  @override
  void initState() {
    super.initState();
    _upi.text = _myUpi ?? '';
  }

  @override
  void dispose() {
    _upi.dispose();
    super.dispose();
  }

  String? get _myUpi {
    final v = ref.read(sharedPreferencesProvider).getString(_myUpiKey);
    return v == null || v.isEmpty ? null : v;
  }

  Future<void> _file(Future<String?> Function() make) async {
    if (_busy) return;
    setState(() => _busy = true);
    String? made;
    try {
      made = await make();
    } catch (_) {
      made = null;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (made == null) {
      AscentSnackBar.error(
        context,
        message: 'That couldn’t be made. Send it as a message instead.',
      );
      return;
    }
    await ref.read(tripFilesProvider).send(made);
  }

  Future<String> _save(String name, Uint8List bytes) async {
    final dir = Directory(
      path.join((await getTemporaryDirectory()).path, 'trip_bills'),
    );
    await dir.create(recursive: true);
    final f = File(path.join(dir.path, name));
    await f.writeAsBytes(bytes);
    return f.path;
  }

  @override
  Widget build(BuildContext context) => TripBuilder(
    id: widget.id,
    builder: (context, t) {
      final c = context.travel;
      final friends = t.people.where((p) => !p.isMe).toList();
      final everyone = t.people;
      if (friends.isEmpty) {
        return const TravelPage(
          title: 'Just you on this trip',
          lead: 'Add people to the trip to send them their part.',
          children: [],
        );
      }
      final who = everyone.firstWhere(
        (p) => p.id == _who,
        orElse: () => friends.first,
      );
      final b = personBill(t, who.id);
      final me = ref.watch(myNameProvider).value ?? 'me';
      final toMe = b.todo.where((s) => b.owes(s) && s.to == t.me?.id);
      final upi = _myUpi;
      final link = upi == null || toMe.isEmpty
          ? null
          : upiLink(
              to: upi,
              name: me == 'me' ? 'Friend' : me,
              amount: toMe.first.amount,
              note: t.trip.name,
            );
      final text = billText(t, b, me: me, upi: upi, whole: _whole);
      return TravelPage(
        title: 'Send each person their bill',
        footer: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TravelButton(
              'Send on WhatsApp',
              key: const ValueKey('bills_whatsapp'),
              icon: AppIcons.whatsapp,
              onTap: () => shareToWhatsApp(text),
            ),
            const SizedBox(height: 8),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                TravelChip(
                  'Copy',
                  key: const ValueKey('bills_copy'),
                  icon: AppIcons.copy,
                  onTap: () async {
                    await Clipboard.setData(ClipboardData(text: text));
                    if (context.mounted) {
                      AscentSnackBar.show(context, message: 'Copied');
                    }
                  },
                ),
                TravelChip(
                  'Picture',
                  key: const ValueKey('bills_picture'),
                  icon: AppIcons.image,
                  onTap: () => _file(() async {
                    final box =
                        _paper.currentContext?.findRenderObject()
                            as RenderRepaintBoundary?;
                    if (box == null) return null;
                    final im = await box.toImage(pixelRatio: 3);
                    final d = await im.toByteData(
                      format: ui.ImageByteFormat.png,
                    );
                    im.dispose();
                    if (d == null) return null;
                    return _save(
                      'bill-${who.id}-${DateTime.now().millisecondsSinceEpoch}.png',
                      d.buffer.asUint8List(),
                    );
                  }),
                ),
                TravelChip(
                  'PDF',
                  key: const ValueKey('bills_pdf'),
                  icon: AppIcons.filePdf,
                  onTap: () => _file(() async {
                    final qr = link == null ? null : await qrPng(link);
                    return ref
                        .read(tripFilesProvider)
                        .pdf(
                          '${t.trip.name} bill ${who.name}',
                          billPdf(
                            t,
                            b,
                            me: me,
                            whole: _whole,
                            qr: qr == null
                                ? null
                                : await _save(
                                    'qr-${who.id}-${DateTime.now().millisecondsSinceEpoch}.png',
                                    qr,
                                  ),
                          ),
                        );
                  }),
                ),
              ],
            ),
          ],
        ),
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in everyone)
                TravelChip(
                  p.isMe ? 'You' : p.name,
                  key: ValueKey('bills_who_${p.name}'),
                  on: p.id == who.id,
                  onTap: () => setState(() => _who = p.id),
                ),
            ],
          ),
          const SizedBox(height: 14),
          RepaintBoundary(
            key: _paper,
            child: BillPaper(
              trip: t,
              bill: b,
              me: me,
              link: link,
              whole: _whole,
            ),
          ),
          const SizedBox(height: 10),
          TravelRow(
            key: const ValueKey('bills_whole'),
            line: false,
            leading: TravelTick(_whole),
            title: 'Show every expense of the trip',
            sub: 'Costs that were only yours stay out',
            onTap: () => setState(() => _whole = !_whole),
          ),
          if (toMe.isNotEmpty && (upi == null || _askUpi)) ...[
            const SizedBox(height: 10),
            TravelNote(
              tone: TravelTone.honey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Add your UPI ID and they can scan to pay',
                    style: travelStrong(context),
                  ),
                  const SizedBox(height: 8),
                  TravelField(
                    key: const ValueKey('bills_my_upi'),
                    controller: _upi,
                    hint: 'name@bank',
                    id: true,
                    onDone: _keepUpi,
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TravelChip(
                      'Use this ID',
                      key: const ValueKey('bills_upi_save'),
                      on: true,
                      onTap: _keepUpi,
                    ),
                  ),
                ],
              ),
            ),
          ] else if (upi != null && toMe.isNotEmpty)
            TravelRow(
              key: const ValueKey('bills_upi'),
              line: false,
              leading: Icon(AppIcons.payments, color: c.soft),
              title: 'They pay to $upi',
              end: Text('Change', style: travelSmall(context)),
              onTap: () => setState(() => _askUpi = true),
            ),
        ],
      );
    },
  );

  Future<void> _keepUpi() async {
    final v = _upi.text.trim();
    if (v.isNotEmpty) {
      final err = validateUpiId(v);
      if (err != null) {
        AscentSnackBar.error(context, message: err);
        return;
      }
    }
    await ref.read(sharedPreferencesProvider).setString(_myUpiKey, v);
    if (mounted) setState(() => _askUpi = false);
  }
}

/// The bill on paper: what to do first, then why. Always light, because it
/// is also the picture that gets sent.
class BillPaper extends StatelessWidget {
  const BillPaper({
    super.key,
    required this.trip,
    required this.bill,
    required this.me,
    this.link,
    this.whole = false,
  });
  final TripView trip;
  final PersonBill bill;
  final String me;
  final String? link;
  final bool whole;

  @override
  Widget build(BuildContext context) {
    const c = TravelPalette.light;
    final name = bill.who.name;
    String who(String id) => id == trip.me?.id ? me : trip.nameOf(id);
    final small = travelSmall(context).copyWith(color: c.soft);
    final strong = travelStrong(context).copyWith(color: c.ink);
    Widget line(String a, String v, {bool bold = false, String? sub}) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      a,
                      style: bold
                          ? strong
                          : travelBody(context).copyWith(color: c.ink),
                    ),
                    if (sub != null) Text(sub, style: small),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Text(v, style: strong),
            ],
          ),
        );
    final line0 = Divider(color: c.line, height: 18, thickness: 1);
    final all =
        trip.expenses
            .where((e) => e.kind == 'expense' && !onlyFor(trip, e, e.paidBy))
            .toList()
          ..sort((a, b) => a.at.compareTo(b.at));
    return Container(
      key: const ValueKey('bill_paper'),
      decoration: BoxDecoration(
        color: c.page,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: c.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: bill.todo.isEmpty ? c.leafTint : c.honeyTint,
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  [
                    trip.trip.name,
                    ?tripDates(trip.trip.startDay, trip.trip.endDay),
                  ].join(', '),
                  style: small,
                ),
                const SizedBox(height: 4),
                if (bill.todo.isEmpty)
                  Text(
                    '$name is even',
                    style: travelHead(context, size: 23).copyWith(color: c.ink),
                  ),
                for (final s in bill.todo)
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.end,
                    spacing: 12,
                    children: [
                      Text(
                        bill.owes(s)
                            ? '$name pays ${who(s.to)}'
                            : '$name gets from ${who(s.from)}',
                        style: strong,
                      ),
                      Text(
                        inr(s.amount),
                        style: travelHead(
                          context,
                          size: 28,
                        ).copyWith(color: c.ink),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final l in bill.lines) line(l.bill.title, inr(l.part)),
                if (bill.lines.isEmpty) Text('No bills yet.', style: small),
                line0,
                line('$name’s share', inr(bill.share), bold: true),
                if (bill.paid > .5) line('Already paid', inr(bill.paid)),
                if (bill.given > .5) line('Paid back', inr(bill.given)),
                if (bill.got > .5) line('Got back', inr(bill.got)),
                if (whole) ...[
                  line0,
                  Text('Every expense', style: strong),
                  for (final e in all)
                    line(
                      e.title,
                      inr(e.amount),
                      sub: '${who(e.paidBy ?? '')} paid',
                    ),
                ],
                if (link != null) ...[
                  line0,
                  Wrap(
                    spacing: 14,
                    runSpacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      QrView(link!, size: 128),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 150),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Scan to pay $me', style: strong),
                            Text('Any UPI app', style: small),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A payment code, dark on white with its quiet border.
class QrView extends StatelessWidget {
  const QrView(this.text, {super.key, required this.size});
  final String text;
  final double size;

  @override
  Widget build(BuildContext context) {
    final q = QrCode.of(text);
    if (q == null) return const SizedBox.shrink();
    return Semantics(
      image: true,
      label: 'Code to scan and pay',
      child: CustomPaint(size: Size.square(size), painter: _Qr(q)),
    );
  }
}

class _Qr extends CustomPainter {
  const _Qr(this.q);
  final QrCode q;

  @override
  void paint(Canvas canvas, Size size) {
    final ink = Paint()
      ..color = TravelPalette.codeInk
      ..isAntiAlias = false;
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = TravelPalette.codePaper,
    );
    final s = size.width / (q.size + 8);
    for (var y = 0; y < q.size; y++) {
      for (var x = 0; x < q.size; x++) {
        if (!q.at(x, y)) continue;
        canvas.drawRect(
          Rect.fromLTRB(
            (x + 4) * s,
            (y + 4) * s,
            (x + 5) * s + .2,
            (y + 5) * s + .2,
          ),
          ink,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_Qr old) => old.q != q;
}

/// The code as a picture for the PDF, ten dots to a square.
Future<Uint8List?> qrPng(String text) async {
  final q = QrCode.of(text);
  if (q == null) return null;
  final side = (q.size + 8) * 10;
  final rec = ui.PictureRecorder();
  _Qr(q).paint(Canvas(rec), Size.square(side.toDouble()));
  final im = await rec.endRecording().toImage(side, side);
  final d = await im.toByteData(format: ui.ImageByteFormat.png);
  im.dispose();
  return d?.buffer.asUint8List();
}
