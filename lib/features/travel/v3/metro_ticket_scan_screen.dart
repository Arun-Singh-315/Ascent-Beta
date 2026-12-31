import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/booking_providers.dart';
import '../../../core/travel/booking_service.dart';
import '../../../core/travel/metro_ticket_parser.dart';
import '../../../core/travel/ticket_parser.dart';
import '../../../core/travel/ticket_reader.dart';
import '../../../core/travel/travel_providers.dart';
import '../../../core/travel/travel_split.dart' show BillCategory;
import '../../../core/travel/trip_itinerary.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_button.dart';
import '../../../shared/widgets/ascent_card.dart';
import '../../../shared/widgets/ascent_segmented_control.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import 'travel_v3_ui.dart';

/// Focused Metro Ticket Extractor & Quick Cab/Transit Bill Screen
/// Unified Metro / Cab / Fuel / Toll offline receipt scanner (opened from `/travel/scan`):
/// - Pick PDF / Camera / Gallery / Paste SMS of an Indian Metro QR ticket.
/// - Auto-extracts operator, from → to station, fare, passengers & ref via
///   [parseMetroTicket] — **every field remains 100% editable**.
/// - Saves to **Bills** (synced to `Ascent Money` via `TravelService`) and,
///   for Metro tickets with a file/route, also saves a `BookingKind.metro`
///   ticket entry offline!
class MetroTicketScanScreen extends ConsumerStatefulWidget {
  const MetroTicketScanScreen({
    super.key,
    required this.tripId,
    this.initialKind = TripTransitKind.metro,
    this.promptId,
    this.prefillAmount,
    this.prefillFrom,
    this.prefillTo,
    this.prefillOperator,
  });

  final String tripId;
  final TripTransitKind initialKind;
  final String? promptId;
  final double? prefillAmount;
  final String? prefillFrom;
  final String? prefillTo;
  final String? prefillOperator;

  @override
  ConsumerState<MetroTicketScanScreen> createState() =>
      _MetroTicketScanScreenState();
}

class _MetroTicketScanScreenState extends ConsumerState<MetroTicketScanScreen> {
  late TripTransitKind _kind = widget.initialKind;
  final _fromCtrl = TextEditingController();
  final _toCtrl = TextEditingController();
  final _operatorCtrl = TextEditingController();
  final _fareCtrl = TextEditingController();
  final _refCtrl = TextEditingController();
  final _pasteCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  int _passengers = 1;
  bool _alsoSaveTicket = true;
  bool _reading = false;
  bool _saving = false;
  final List<TicketFile> _attachedFiles = [];
  String? _statusNote;

  @override
  void initState() {
    super.initState();
    _fromCtrl.text = widget.prefillFrom ?? '';
    _toCtrl.text = widget.prefillTo ?? '';
    _operatorCtrl.text = widget.prefillOperator ?? '';
    if (widget.prefillAmount != null && widget.prefillAmount! > 0) {
      _fareCtrl.text = widget.prefillAmount!.toStringAsFixed(
        widget.prefillAmount! % 1 == 0 ? 0 : 2,
      );
    }
    _alsoSaveTicket = widget.initialKind == TripTransitKind.metro;
  }

  @override
  void dispose() {
    _fromCtrl.dispose();
    _toCtrl.dispose();
    _operatorCtrl.dispose();
    _fareCtrl.dispose();
    _refCtrl.dispose();
    _pasteCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  void _applyExtracted(MetroTicketData data, {String? sourceLabel}) {
    setState(() {
      if (data.fromStation != null) _fromCtrl.text = data.fromStation!;
      if (data.toStation != null) _toCtrl.text = data.toStation!;
      if (data.operatorName != null) {
        _operatorCtrl.text = data.operatorName!;
      } else if (data.lineName != null) {
        _operatorCtrl.text = data.lineName!;
      }
      if (data.fare != null && data.fare! > 0) {
        _fareCtrl.text = data.fare!.toStringAsFixed(
          data.fare! % 1 == 0 ? 0 : 2,
        );
      }
      if (data.ticketRef != null) _refCtrl.text = data.ticketRef!;
      _passengers = data.passengers;
      _statusNote = data.hasUsefulData
          ? 'Extracted from ${sourceLabel ?? 'ticket'} — review & edit anything below.'
          : 'Could not read all fields automatically — fill in manually below.';
    });
  }

  Future<void> _scanFromFile({required bool camera}) async {
    setState(() => _reading = true);
    try {
      final src = ref.read(ticketSourceProvider);
      final paths = camera ? await _captureSingle(src) : await src.pick();
      if (paths.isEmpty || !mounted) return;
      final file = await src.load(paths.first);
      final rawText = await src.read(paths.first);
      if (!mounted) return;
      setState(() {
        _attachedFiles
          ..clear()
          ..add(file);
        _kind = TripTransitKind.metro;
        _alsoSaveTicket = true;
      });
      final parsed = parseMetroTicket(rawText, now: DateTime.now());
      _applyExtracted(parsed, sourceLabel: camera ? 'camera scan' : 'file');
      AscentHaptics.lightImpact();
    } on PlatformException {
      if (mounted) {
        AscentSnackBar.error(
          context,
          message: 'Could not access files/camera.',
        );
      }
    } catch (_) {
      if (mounted) {
        AscentSnackBar.error(
          context,
          message: 'Could not read ticket text — enter details manually.',
        );
      }
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  Future<List<String>> _captureSingle(TicketSource src) async {
    final p = await src.camera();
    return p == null ? const [] : [p];
  }

  void _extractPasted() {
    final raw = _pasteCtrl.text.trim();
    if (raw.isEmpty) return;
    final parsed = parseMetroTicket(raw, now: DateTime.now());
    _applyExtracted(parsed, sourceLabel: 'pasted text');
    AscentHaptics.lightImpact();
  }

  Future<void> _save() async {
    if (_saving) return;
    final fare = double.tryParse(_fareCtrl.text.replaceAll(',', '').trim());
    if (fare == null || fare <= 0) {
      AscentSnackBar.show(context, message: 'Enter the fare amount in ₹.');
      return;
    }
    setState(() => _saving = true);
    try {
      final from = _fromCtrl.text.trim();
      final to = _toCtrl.text.trim();
      final op = _operatorCtrl.text.trim();
      final title = from.isNotEmpty && to.isNotEmpty
          ? '${_kind.label}: $from → $to'
          : (op.isNotEmpty ? '$op (${_kind.label})' : '${_kind.label} fare');
      final now = DateTime.now();

      final travel = ref.read(travelServiceProvider);
      final trip = ref.read(tripProvider(widget.tripId)).value;
      final meId = trip?.me?.id;
      await travel.addBill(
        tripId: widget.tripId,
        title: title,
        amount: fare,
        paidBy: meId,
        category: BillCategory.transport,
        at: now,
        sharedWith: [?meId],
      );

      if (_alsoSaveTicket &&
          (_kind == TripTransitKind.metro || _kind == TripTransitKind.cab)) {
        final draft = TicketDraft(
          kind: _kind == TripTransitKind.metro
              ? BookingKind.metro
              : BookingKind.cab,
          title: title,
          number: op.isEmpty ? null : op,
          ref: _refCtrl.text.trim().isEmpty ? null : _refCtrl.text.trim(),
          from: from.isEmpty ? null : from,
          to: to.isEmpty ? null : to,
          price: fare,
          start: now,
          startTimed: true,
          note: _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim(),
        );
        await ref
            .read(bookingServiceProvider)
            .save(
              draft,
              tripId: widget.tripId,
              files: _attachedFiles,
              addBill: false,
            );
        ref.invalidate(tripBookingsProvider(widget.tripId));
      }

      if (widget.promptId != null && widget.promptId!.isNotEmpty) {
        await ref
            .read(tripItineraryProvider(widget.tripId).notifier)
            .setTransitPromptStatus(
              widget.promptId!,
              TripTransitPromptStatus.logged,
            );
      }
      ref.invalidate(tripProvider(widget.tripId));
      if (!mounted) return;
      AscentHaptics.mediumImpact();
      AscentSnackBar.show(
        context,
        message: 'Added ₹${fare.round()} $title to trip.',
      );
      Navigator.of(context).maybePop();
    } catch (_) {
      if (mounted) {
        AscentSnackBar.error(context, message: 'Could not save entry.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final trip = ref.watch(tripProvider(widget.tripId)).value;

    return TravelV3Scaffold(
      eyebrow: trip?.trip.name ?? 'Live trip',
      title: _kind == TripTransitKind.metro
          ? 'Metro ticket & bill'
          : 'Log ${_kind.label.toLowerCase()} bill',
      subtitle:
          'Scan or paste a Metro ticket to extract fare & stations — edit anything before saving.',
      footer: AscentButton.primary(
        label: _saving ? 'Saving…' : 'Save to trip bill',
        onPressed: _saving ? null : _save,
      ),
      children: [
        AscentSegmentedControl<TripTransitKind>(
          segments: const [
            AscentSegment(value: TripTransitKind.metro, label: 'Metro'),
            AscentSegment(value: TripTransitKind.cab, label: 'Cab'),
            AscentSegment(value: TripTransitKind.fuel, label: 'Fuel'),
            AscentSegment(value: TripTransitKind.toll, label: 'Toll'),
          ],
          selected: _kind,
          onChanged: (v) => setState(() {
            _kind = v;
            _alsoSaveTicket = v == TripTransitKind.metro;
          }),
        ),
        const SizedBox(height: AppSpace.s16),
        if (_kind == TripTransitKind.metro) ...[
          AscentCard(
            padding: const EdgeInsets.all(AppSpace.s16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Extract Metro ticket data',
                  style: AscentTextStyles.cardTitle.copyWith(
                    color: t.label,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Works offline on DMRC, Namma Metro, Mumbai, Hyderabad, Chennai, Pune, Kochi, Noida, Paytm/PhonePe/WhatsApp QR PDFs & screenshots.',
                  style: AscentTextStyles.bodySmall.copyWith(
                    color: t.labelSecondary,
                  ),
                ),
                const SizedBox(height: AppSpace.s12),
                Row(
                  children: [
                    Expanded(
                      child: AscentButton.primary(
                        label: _reading ? 'Reading…' : 'Pick PDF / Image',
                        onPressed: _reading
                            ? null
                            : () => _scanFromFile(camera: false),
                      ),
                    ),
                    const SizedBox(width: AppSpace.s8),
                    AscentButton.tonal(
                      label: 'Camera',
                      onPressed: _reading
                          ? null
                          : () => _scanFromFile(camera: true),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.s12),
                TextField(
                  controller: _pasteCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Or paste SMS / ticket text',
                    hintText:
                        'e.g. DMRC QR from Rajiv Chowk to Hauz Khas Fare Rs 40',
                  ),
                ),
                const SizedBox(height: AppSpace.s8),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: _extractPasted,
                    icon: const Icon(AppIcons.autoAwesome, size: 16),
                    label: const Text('Extract data'),
                  ),
                ),
                if (_statusNote != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    _statusNote!,
                    style: AscentTextStyles.bodySmall.copyWith(
                      color: t.action,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                if (_attachedFiles.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  TravelV3Pill(
                    label: '${_attachedFiles.length} file attached offline',
                    icon: AppIcons.attachFile,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpace.s16),
        ],
        AscentCard(
          padding: const EdgeInsets.all(AppSpace.s16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Review & edit details',
                style: AscentTextStyles.cardTitle.copyWith(
                  color: t.label,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: AppSpace.s12),
              TextField(
                controller: _fareCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Fare amount (₹) *',
                  hintText: 'e.g. 40, 240',
                ),
              ),
              const SizedBox(height: AppSpace.s12),
              TextField(
                controller: _fromCtrl,
                decoration: InputDecoration(
                  labelText: _kind == TripTransitKind.metro
                      ? 'From station'
                      : 'Pickup / start',
                ),
              ),
              const SizedBox(height: AppSpace.s12),
              TextField(
                controller: _toCtrl,
                decoration: InputDecoration(
                  labelText: _kind == TripTransitKind.metro
                      ? 'To station'
                      : 'Drop / destination',
                ),
              ),
              const SizedBox(height: AppSpace.s12),
              TextField(
                controller: _operatorCtrl,
                decoration: InputDecoration(
                  labelText: _kind == TripTransitKind.metro
                      ? 'Metro / line (e.g. DMRC Yellow Line)'
                      : 'App / operator (e.g. Uber, Ola, Rapido)',
                ),
              ),
              const SizedBox(height: AppSpace.s12),
              TextField(
                controller: _refCtrl,
                decoration: const InputDecoration(
                  labelText: 'Ticket / QR / trip ref (optional)',
                ),
              ),
              if (_kind == TripTransitKind.metro) ...[
                const SizedBox(height: AppSpace.s8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Passengers',
                        style: AscentTextStyles.bodyMedium.copyWith(
                          color: t.label,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: _passengers > 1
                          ? () => setState(() => _passengers--)
                          : null,
                      icon: const Icon(AppIcons.remove),
                    ),
                    Text(
                      '$_passengers',
                      style: AscentTextStyles.cardTitle.copyWith(
                        color: t.label,
                      ),
                    ),
                    IconButton(
                      onPressed: () => setState(() => _passengers++),
                      icon: const Icon(AppIcons.add),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: AppSpace.s8),
              TextField(
                controller: _noteCtrl,
                decoration: const InputDecoration(labelText: 'Note (optional)'),
              ),
              if (_kind == TripTransitKind.metro ||
                  _kind == TripTransitKind.cab)
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Also keep in Journeys & tickets'),
                  value: _alsoSaveTicket,
                  onChanged: (v) => setState(() => _alsoSaveTicket = v),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
