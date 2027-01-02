import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/notifications/travel_checklist_alerts.dart';
import '../../../core/providers/database_provider.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/booking_providers.dart';
import '../../../core/travel/booking_service.dart';
import '../../../core/travel/doc_validation.dart';
import '../../../core/travel/ticket_reader.dart';
import '../../../core/travel/travel_providers.dart';
import '../../../core/travel/travel_vault_bridge.dart';
import '../../../core/travel/trip_itinerary.dart';
import '../../../core/validation/input_validators.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../features/vault/services/vault_pattern_extractor.dart';
import '../../../shared/widgets/app_text_field.dart';
import '../../../shared/widgets/ascent_action_menu.dart';
import '../../../shared/widgets/ascent_button.dart';
import '../../../shared/widgets/ascent_dialog.dart';
import '../../../shared/widgets/ascent_segmented_control.dart';
import '../../../shared/widgets/ascent_sheet.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../booking/booking_screen.dart' show openOriginalTicket;
import 'travel_chrome.dart';

enum _DocsTab { vault, files }

/// Unified, validated & Vault-authenticated Documents screen (`/travel/docs?id=`):
/// - Segmented `IDs & Vault | Trip files` (0 scroll for typical trips).
/// - Validates format (`PDF/JPG/PNG/WebP`), non-empty, size (`≤ 25 MB`), and
///   expiry (Passport 6-month rule / 30-day warning).
/// - Government IDs (`Aadhaar`, `PAN`, `DL`, `Passport`, `Visa`) auto-lock by
///   default behind biometrics / Vault PIN (`ensureVaultAccess`) with masked
///   previews (`•••• 4821`) and **auto-relock** on screen exit.
class TripDocsScreen extends ConsumerStatefulWidget {
  const TripDocsScreen({super.key, required this.tripId});
  final String tripId;

  @override
  ConsumerState<TripDocsScreen> createState() => _TripDocsScreenState();
}

class _TripDocsScreenState extends ConsumerState<TripDocsScreen> {
  _DocsTab _tab = _DocsTab.vault;
  final Set<String> _unlockedKeys = {};

  @override
  void dispose() {
    // Auto-relock revealed previews whenever leaving Documents.
    _unlockedKeys.clear();
    super.dispose();
  }

  Future<bool> _authenticate(String key) async {
    final ok = await ensureVaultAccess(context, ref);
    if (!ok || !mounted) return false;
    setState(() => _unlockedKeys.add(key));
    return true;
  }

  Future<void> _attachValidated(
    StructuredDocSlot slot,
    TripItinerary it,
  ) async {
    if (it.isDocLocked(slot) && !_unlockedKeys.contains(slot.key)) {
      if (!await _authenticate(slot.key)) return;
      if (!mounted) return;
    }
    final src = ref.read(ticketSourceProvider);
    final List<String> paths;
    try {
      paths = await src.pick();
    } on PlatformException {
      if (mounted) {
        AscentSnackBar.error(context, message: 'Could not open your files.');
      }
      return;
    }
    if (paths.isEmpty || !mounted) return;

    final loaded = <TicketFile>[];
    for (final p in paths) {
      final check = await validateLocalDocPath(p);
      if (!check.ok) {
        if (mounted) {
          AscentSnackBar.error(
            context,
            message: check.error ?? 'Invalid document file.',
          );
        }
        return;
      }
      try {
        loaded.add(await src.load(p));
      } catch (_) {
        if (mounted) {
          AscentSnackBar.error(
            context,
            message: 'Could not read selected file.',
          );
        }
        return;
      }
    }
    if (!mounted || loaded.isEmpty) return;

    await ref
        .read(bookingServiceProvider)
        .attachTripDocument(
          tripId: widget.tripId,
          docKey: slot.key,
          title: slot.title,
          files: loaded,
        );
    await ref
        .read(tripItineraryProvider(widget.tripId).notifier)
        .setDocStatus(slot.key, checked: true, skipped: false);
    ref.invalidate(tripBookingsProvider(widget.tripId));
    TravelChecklistAlerts.syncSoon(ref.read(databaseProvider));
    if (mounted) {
      AscentHaptics.lightImpact();
      AscentSnackBar.show(
        context,
        message: '${slot.title} validated & saved offline.',
      );
    }
  }

  Future<void> _editMeta(StructuredDocSlot slot, TripItinerary it) async {
    if (it.isDocLocked(slot) && !_unlockedKeys.contains(slot.key)) {
      if (!await _authenticate(slot.key)) return;
      if (!mounted) return;
    }
    final existing = it.docMeta[slot.key] ?? const TripDocMeta();
    final saved = await showAscentSheet<TripDocMeta>(
      context: context,
      builder: (_) => _DocMetaPanel(
        title: slot.title,
        existing: existing,
        isLocked: it.isDocLocked(slot),
      ),
    );
    if (saved == null) return;
    final notifier = ref.read(tripItineraryProvider(widget.tripId).notifier);
    await notifier.setDocMeta(slot.key, saved);
    if (slot.key == 'passport' && saved.expiry != null) {
      await notifier.setPassportExpiry(saved.expiry);
    }
  }

  Future<void> _addCustomDoc() async {
    final ctrl = TextEditingController();
    String? errorText;
    final existing = ref.read(tripItineraryProvider(widget.tripId)).customDocs;
    final name = await showAscentFrostedDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AscentDialog(
          title: 'Add custom document',
          contentWidget: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppTextField(
                controller: ctrl,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                labelText: 'Document name',
                hintText: 'e.g. Event pass, Work badge, Car RC',
                onChanged: (_) {
                  if (errorText != null) setLocal(() => errorText = null);
                },
              ),
              if (errorText != null) ...[
                const SizedBox(height: 6),
                Text(
                  errorText!,
                  style: AscentTextStyles.meta.copyWith(
                    color: ctx.tokens.danger,
                  ),
                ),
              ],
            ],
          ),
          actions: [
            AscentButton.outlined(
              label: 'Cancel',
              compact: true,
              onPressed: () => Navigator.pop(ctx),
            ),
            AscentButton.primary(
              label: 'Add',
              compact: true,
              onPressed: () {
                final n = ctrl.text.trim();
                final err =
                    validateTitle(n, field: 'Document name', maxLen: 40) ??
                    validateUniqueName(n, existing, field: 'Document');
                if (err != null) {
                  setLocal(() => errorText = err);
                  return;
                }
                Navigator.pop(ctx, n);
              },
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
    if (name == null || !mounted) return;
    await ref
        .read(tripItineraryProvider(widget.tripId).notifier)
        .addCustomDoc(name);
    if (mounted) {
      AscentHaptics.lightImpact();
      AscentSnackBar.show(context, message: 'Added "$name".');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final trip = ref.watch(tripProvider(widget.tripId)).value;
    final it = ref.watch(tripItineraryProvider(widget.tripId));
    final notifier = ref.read(tripItineraryProvider(widget.tripId).notifier);
    final bookings =
        ref.watch(tripBookingsProvider(widget.tripId)).value ?? const [];
    final refDate = trip?.trip.endDay ?? trip?.trip.startDay ?? DateTime.now();

    final slots = structuredDocsForTrip(
      scope: it.scope,
      purpose: it.purpose,
      customDocs: it.customDocs,
    );
    final allFiles = [
      for (final b in bookings)
        if (!b.cancelled)
          for (final f in b.files) (booking: b, file: f),
    ];

    final tr = context.travel;
    final readyCount = slots.where((slot) {
      final db = matchDocBooking(slot.key, bookings);
      return ((db?.files.isNotEmpty) ?? false) ||
          it.vaultDocLinks.containsKey(slot.key) ||
          it.checkedDocs.contains(slot.key);
    }).length;

    return TravelPageShell(
      eyebrow: trip?.trip.name ?? 'Travel',
      title: 'Documents',
      scrollable: true,
      trailing: [
        IconButton(
          key: const ValueKey('docs_add_custom_btn'),
          tooltip: 'Add custom document',
          icon: Icon(AppIcons.add, color: t.action),
          style: IconButton.styleFrom(minimumSize: const Size(44, 44)),
          onPressed: _addCustomDoc,
        ),
        if (_unlockedKeys.isNotEmpty)
          IconButton(
            tooltip: 'Lock now',
            icon: Icon(AppIcons.lock, color: t.action),
            style: IconButton.styleFrom(minimumSize: const Size(44, 44)),
            onPressed: () {
              AscentHaptics.selectionClick();
              setState(() => _unlockedKeys.clear());
            },
          ),
      ],
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: AppSpace.s6),
          TravelWhiteCard(
            tinted: true,
            padding: const EdgeInsets.all(AppSpace.s14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(AppIcons.shield, size: 18, color: t.success),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '$readyCount of ${slots.length} safe offline',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AscentTextStyles.label.copyWith(
                          color: t.label,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpace.s6),
                    const TravelTag(
                      label: 'Locked',
                      tone: TravelTagTone.success,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.s8),
                TravelMiniProgress(
                  value: slots.isEmpty ? 0 : readyCount / slots.length,
                  color: readyCount == slots.length && slots.isNotEmpty
                      ? t.success
                      : t.action,
                  height: 6,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.s12),
          AscentSegmentedControl<_DocsTab>(
            selected: _tab,
            onChanged: (v) {
              AscentHaptics.selectionClick();
              setState(() => _tab = v);
            },
            segments: [
              AscentSegment(
                value: _DocsTab.vault,
                label: it.isInternational ? 'Intl & IDs' : 'IDs & Vault',
              ),
              AscentSegment(
                value: _DocsTab.files,
                label: 'Files (${allFiles.length})',
              ),
            ],
          ),
          const SizedBox(height: AppSpace.s12),
          if (_tab == _DocsTab.vault) ...[
            TravelWhiteCard(
              padding: const EdgeInsets.symmetric(vertical: AppSpace.s4),
              child: Column(
                children: [
                  for (final (i, slot) in slots.indexed) ...[
                    if (i > 0) Divider(height: 1, color: tr.line),
                    Builder(
                      builder: (_) {
                        final locked = it.isDocLocked(slot);
                        final revealed =
                            !locked || _unlockedKeys.contains(slot.key);
                        final meta = it.docMeta[slot.key];
                        final docBooking = matchDocBooking(slot.key, bookings);
                        final hasFile = (docBooking?.files.isNotEmpty) ?? false;
                        final inVault = it.vaultDocLinks.containsKey(slot.key);
                        final ready =
                            hasFile ||
                            inVault ||
                            it.checkedDocs.contains(slot.key);

                        final expiry = slot.key == 'passport'
                            ? (it.passportExpiry ?? meta?.expiry)
                            : meta?.expiry;
                        final health = checkDocExpiry(
                          docKey: slot.key,
                          expiry: expiry,
                          refDate: refDate,
                        );
                        final warning = docExpiryMessage(slot.key, health);
                        final refPreview = maskReference(
                          meta?.refNumber,
                          revealed: revealed,
                        );

                        final subtitleParts = <String>[
                          if (warning != null)
                            warning
                          else if (refPreview.isNotEmpty)
                            refPreview
                          else if (hasFile)
                            'PDF / photo verified offline'
                          else if (inVault)
                            'Linked from Ascent Vault'
                          else if (locked)
                            'Auto-locked · tap to unlock & attach'
                          else
                            'Optional · tap to attach',
                        ];

                        return InkWell(
                          onTap: () async {
                            if (locked && !revealed) {
                              if (!await _authenticate(slot.key)) return;
                              if (!mounted) return;
                            }
                            if (hasFile && docBooking != null) {
                              if (!context.mounted) return;
                              await openOriginalTicket(
                                context,
                                ref,
                                docBooking.files.first,
                              );
                            } else {
                              await _attachValidated(slot, it);
                            }
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpace.s12,
                              vertical: AppSpace.s10,
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 36,
                                  height: 36,
                                  decoration: BoxDecoration(
                                    color: warning != null
                                        ? t.danger.withValues(alpha: 0.14)
                                        : ready
                                        ? t.success.withValues(alpha: 0.14)
                                        : t.actionTint,
                                    borderRadius: AppGeometry.roundedr10,
                                  ),
                                  child: Icon(
                                    locked && !revealed
                                        ? AppIcons.lock
                                        : ready
                                        ? AppIcons.checkCircle
                                        : AppIcons.description,
                                    size: 18,
                                    color: warning != null
                                        ? t.danger
                                        : ready
                                        ? t.success
                                        : t.action,
                                  ),
                                ),
                                const SizedBox(width: AppSpace.s12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        slot.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AscentTextStyles.label.copyWith(
                                          color: t.label,
                                        ),
                                      ),
                                      Text(
                                        subtitleParts.join(' · '),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AscentTextStyles.meta.copyWith(
                                          color: warning != null
                                              ? t.danger
                                              : t.labelSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                TravelTag(
                                  label: warning != null
                                      ? 'Alert'
                                      : ready
                                      ? 'Ready'
                                      : locked && !revealed
                                      ? 'Locked'
                                      : 'Add',
                                  tone: warning != null
                                      ? TravelTagTone.danger
                                      : ready
                                      ? TravelTagTone.success
                                      : TravelTagTone.neutral,
                                ),
                                IconButton(
                                  tooltip: 'More options',
                                  constraints: const BoxConstraints(
                                    minWidth: 36,
                                    minHeight: 36,
                                  ),
                                  padding: const EdgeInsets.all(4),
                                  icon: Icon(
                                    AppIcons.moreHoriz,
                                    size: 19,
                                    color: t.labelSecondary,
                                  ),
                                  onPressed: () async {
                                    final choice =
                                        await showAscentActionMenu<String>(
                                          context: context,
                                          title: slot.title,
                                          actions: [
                                            AscentAction(
                                              'attach',
                                              hasFile
                                                  ? 'Replace / add file'
                                                  : 'Attach PDF or photo',
                                              AppIcons.filePdf,
                                            ),
                                            AscentAction(
                                              'vault',
                                              inVault
                                                  ? 'Re-link from Vault'
                                                  : 'Link from Ascent Vault',
                                              AppIcons.shield,
                                            ),
                                            const AscentAction(
                                              'edit',
                                              'Edit details & expiry',
                                              AppIcons.edit,
                                            ),
                                            AscentAction(
                                              'lock',
                                              locked
                                                  ? 'Unlock slot'
                                                  : 'Lock slot',
                                              locked
                                                  ? AppIcons.lockOpen
                                                  : AppIcons.lock,
                                            ),
                                          ],
                                        );
                                    if (!context.mounted || choice == null) {
                                      return;
                                    }
                                    switch (choice) {
                                      case 'attach':
                                        await _attachValidated(slot, it);
                                      case 'vault':
                                        await pickAndLinkFromVault(
                                          context: context,
                                          ref: ref,
                                          tripId: widget.tripId,
                                          doc: TripDocItem(
                                            key: slot.key,
                                            title: slot.title,
                                            subtitle: '',
                                          ),
                                        );
                                      case 'edit':
                                        await _editMeta(slot, it);
                                      case 'lock':
                                        if (locked &&
                                            !await _authenticate(slot.key)) {
                                          return;
                                        }
                                        await notifier.toggleDocKeyLock(
                                          slot.key,
                                        );
                                    }
                                  },
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpace.s12),
            TravelWhiteCard(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.s14,
                vertical: AppSpace.s6,
              ),
              child: TravelSwitchRow(
                title: 'Remind to carry physical ID',
                subtitle: 'Included with your day-before packing nudge.',
                value: it.carryPhysicalIdReminder,
                onChanged: (v) async {
                  await notifier.setCarryPhysicalIdReminder(v);
                  TravelChecklistAlerts.syncSoon(ref.read(databaseProvider));
                },
              ),
            ),
          ] else ...[
            if (allFiles.isEmpty)
              TravelWhiteCard(
                tinted: true,
                padding: const EdgeInsets.all(AppSpace.s16),
                child: Text(
                  'No offline PDFs or scans yet. Upload from Bookings or IDs & Vault.',
                  textAlign: TextAlign.center,
                  style: AscentTextStyles.body.copyWith(
                    color: t.labelSecondary,
                  ),
                ),
              )
            else
              TravelWhiteCard(
                padding: const EdgeInsets.symmetric(vertical: AppSpace.s4),
                child: Column(
                  children: [
                    for (final (i, entry) in allFiles.indexed) ...[
                      if (i > 0) Divider(height: 1, color: tr.line),
                      Builder(
                        builder: (_) {
                          final locked = it.attachmentLocks.contains(
                            entry.booking.id,
                          );
                          final revealed =
                              !locked ||
                              _unlockedKeys.contains('att:${entry.booking.id}');
                          return TravelCompactRow(
                            icon: locked && !revealed
                                ? AppIcons.lock
                                : AppIcons.attachFile,
                            title: entry.booking.row.title,
                            subtitle: locked && !revealed
                                ? 'Locked · tap to unlock'
                                : entry.file.name,
                            trailingText: locked ? 'Locked' : 'Open',
                            onTap: () async {
                              if (locked && !revealed) {
                                final ok = await _authenticate(
                                  'att:${entry.booking.id}',
                                );
                                if (!ok || !context.mounted) return;
                              }
                              if (!context.mounted) return;
                              await openOriginalTicket(
                                context,
                                ref,
                                entry.file,
                              );
                            },
                          );
                        },
                      ),
                    ],
                  ],
                ),
              ),
          ],
          const SizedBox(height: AppSpace.s16),
        ],
      ),
    );
  }
}

class _DocMetaPanel extends StatefulWidget {
  const _DocMetaPanel({
    required this.title,
    required this.existing,
    required this.isLocked,
  });

  final String title;
  final TripDocMeta existing;
  final bool isLocked;

  @override
  State<_DocMetaPanel> createState() => _DocMetaPanelState();
}

class _DocMetaPanelState extends State<_DocMetaPanel> {
  late final _refCtrl = TextEditingController(
    text: widget.existing.refNumber ?? '',
  );
  late final _noteCtrl = TextEditingController(
    text: widget.existing.note ?? '',
  );
  late DateTime? _expiry = widget.existing.expiry;

  @override
  void dispose() {
    _refCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final fmt = DateFormat('d MMM yyyy');
    return Padding(
      padding: const EdgeInsets.all(AppSpace.s16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.title,
            style: AscentTextStyles.cardTitle.copyWith(color: t.label),
          ),
          const SizedBox(height: AppSpace.s12),
          AppTextField(
            controller: _refCtrl,
            labelText: 'Reference / last digits',
            hintText: 'Masked when locked',
          ),
          const SizedBox(height: AppSpace.s10),
          TravelWhiteCard(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.s12,
              vertical: AppSpace.s10,
            ),
            onTap: () async {
              final now = DateTime.now();
              final picked = await showDatePicker(
                context: context,
                firstDate: DateTime(now.year - 2),
                lastDate: DateTime(now.year + 25),
                initialDate: _expiry ?? now.add(const Duration(days: 365)),
              );
              if (picked != null) setState(() => _expiry = picked);
            },
            child: Row(
              children: [
                Icon(AppIcons.calendarToday, size: 18, color: t.action),
                const SizedBox(width: AppSpace.s8),
                Expanded(
                  child: Text(
                    _expiry == null
                        ? 'Add expiry date (optional)'
                        : 'Expires ${fmt.format(_expiry!)}',
                    style: AscentTextStyles.label.copyWith(color: t.label),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.s10),
          AppTextField(
            controller: _noteCtrl,
            labelText: 'Private note',
            hintText: 'Kept offline only',
          ),
          const SizedBox(height: AppSpace.s16),
          AscentButton.primary(
            label: 'Save details',
            onPressed: () {
              final refText = _refCtrl.text.trim();
              if (refText.isNotEmpty) {
                final k = widget.title.toLowerCase();
                final onlyPan = k.contains('pan') && !k.contains('aadhaar');
                final onlyAadhaar = k.contains('aadhaar') && !k.contains('pan');
                if (onlyPan && !VaultPatternExtractor.isValidPan(refText)) {
                  AscentSnackBar.error(
                    context,
                    message: 'PAN looks like ABCDE1234F.',
                  );
                  return;
                }
                if (onlyAadhaar &&
                    !VaultPatternExtractor.isValidAadhaar(
                      refText.replaceAll(RegExp(r'\D'), ''),
                    )) {
                  AscentSnackBar.error(
                    context,
                    message:
                        'Aadhaar has 12 digits and cannot start with 0 or 1.',
                  );
                  return;
                }
              }
              Navigator.of(context).pop(
                widget.existing.copyWith(
                  refNumber: () => refText.isEmpty ? null : refText,
                  expiry: () => _expiry,
                  note: () => _noteCtrl.text.trim().isEmpty
                      ? null
                      : _noteCtrl.text.trim(),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
