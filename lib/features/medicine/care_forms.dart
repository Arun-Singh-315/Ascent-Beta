import 'dart:io';

import 'package:ascent/shared/icons/app_icons.dart';
import 'package:ascent/shared/widgets/ascent_date_sheet.dart';
import 'package:drift/drift.dart' show Value;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/medicine/care_repository.dart';
import '../../core/notifications/reminder_alert_sync.dart';
import '../../core/providers/database_provider.dart';
import '../../core/services/haptics.dart';
import '../../shared/widgets/app_chip.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_dialog.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/ascent_switch_row.dart';
import 'care_design.dart';

final careRepositoryProvider = Provider(
  (ref) => CareRepository(ref.watch(databaseProvider)),
);
final carePlansProvider = StreamProvider(
  (ref) => ref.watch(careRepositoryProvider).watchPlans(),
);
final careRecordsProvider = StreamProvider.autoDispose
    .family<List<CareRecord>, int>(
      (ref, id) => ref.watch(careRepositoryProvider).watchRecords(id),
    );
final allCareRecordsProvider = StreamProvider.autoDispose<List<CareRecord>>(
  (ref) => ref.watch(careRepositoryProvider).watchAllRecords(),
);

/// Opens the centered Care Plan / Care Record form.
/// Pass [recordPlanId] to add/edit a record inside one plan, or
/// [addGlobalRecord] = true from the Records vault to pick a plan (or auto-create
/// "Health records" if none exists).
Future<void> showCareForm(
  BuildContext context, {
  CarePlan? plan,
  String? initialTitle,
  int? recordPlanId,
  CareRecord? record,
  bool addGlobalRecord = false,
}) => showAscentCenteredForm<void>(
  context: context,
  maxWidth: 480,
  barrierDismissible: false,
  builder: (_) => CareForm(
    plan: plan,
    initialTitle: initialTitle,
    recordPlanId: recordPlanId,
    record: record,
    addGlobalRecord: addGlobalRecord,
  ),
);

/// Creates (or updates) one deduplicated Ascent reminder for a care plan visit
/// at 9:00 am on [visitDate]. Returns `true` if a new reminder was created,
/// `false` if an existing one for this visit was already active.
Future<bool> scheduleCareVisitReminder(
  WidgetRef ref, {
  required String planTitle,
  required DateTime visitDate,
}) async {
  final db = ref.read(databaseProvider);
  final reminderTitle = 'Visit · $planTitle';
  final scheduled = DateTime(
    visitDate.year,
    visitDate.month,
    visitDate.day,
    9,
    0,
  );
  final when = scheduled.isAfter(DateTime.now())
      ? scheduled
      : DateTime.now().add(const Duration(minutes: 10));

  final all = await db.reminderDao.watchAllReminders().first;
  final existing = all
      .where((r) => r.isActive && r.title.trim() == reminderTitle.trim())
      .firstOrNull;
  if (existing != null) {
    final sameDay =
        existing.scheduledAt.year == when.year &&
        existing.scheduledAt.month == when.month &&
        existing.scheduledAt.day == when.day;
    if (sameDay) return false;
    await (db.update(
      db.reminderTable,
    )..where((r) => r.id.equals(existing.id))).write(
      ReminderTableCompanion(
        scheduledAt: Value(when),
        alertSyncPending: const Value(true),
      ),
    );
    final updated = await db.reminderDao.getReminderById(existing.id);
    if (updated != null) {
      try {
        await scheduleReminderOnDevice(db, updated);
      } catch (_) {}
    }
    return false;
  }

  final id = await db.reminderDao.insertReminder(
    ReminderTableCompanion.insert(
      title: reminderTitle,
      scheduledAt: when,
      alertSyncPending: const Value(true),
    ),
  );
  final r = await db.reminderDao.getReminderById(id);
  if (r != null) {
    try {
      await scheduleReminderOnDevice(db, r);
    } catch (_) {
      // Saved; scheduled on the next sync.
    }
  }
  return true;
}

class CareForm extends ConsumerStatefulWidget {
  const CareForm({
    super.key,
    this.plan,
    this.initialTitle,
    this.recordPlanId,
    this.record,
    this.addGlobalRecord = false,
  });
  final CarePlan? plan;
  final String? initialTitle;
  final CareRecord? record;
  final int? recordPlanId;
  final bool addGlobalRecord;

  @override
  ConsumerState<CareForm> createState() => _CareFormState();
}

class _CareFormState extends ConsumerState<CareForm> {
  late final _title = TextEditingController(
    text: widget.record?.title ?? widget.plan?.title ?? widget.initialTitle,
  );
  late final _person = TextEditingController(text: widget.plan?.person);
  late final _clinician = TextEditingController(text: widget.plan?.clinician);
  late final _notes = TextEditingController(
    text: widget.record?.notes ?? widget.plan?.notes,
  );
  late DateTime? _date = _isRecord
      ? (widget.record?.recordedAt ?? DateTime.now())
      : widget.plan?.nextVisit;
  late int? _targetPlanId = widget.recordPlanId ?? widget.record?.carePlanId;
  bool _remindVisit = false;
  PlatformFile? _file;
  bool _saving = false;
  String? _error;

  bool get _isRecord => widget.recordPlanId != null || widget.addGlobalRecord;

  @override
  void dispose() {
    for (final c in [_title, _person, _clinician, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDate() async {
    AscentHaptics.selectionClick();
    final today = DateTime.now();
    final picked = await showAscentDatePicker(
      context: context,
      initialDate: _date ?? today,
      firstDate: DateTime(1900),
      lastDate: DateTime(today.year + 20, 12, 31),
    );
    if (mounted && picked != null) {
      setState(() {
        _date = picked;
        if (!_isRecord && widget.plan?.nextVisit == null) {
          _remindVisit = true;
        }
      });
    }
  }

  Future<void> _attach() async {
    AscentHaptics.selectionClick();
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png'],
      );
      if (!mounted || result.isEmpty) return;
      final file = result.single;
      if (file.path == null || await file.length() > 20 * 1024 * 1024) {
        setState(() => _error = 'Choose a PDF or image up to 20 MB.');
        return;
      }
      if (!mounted) return;
      setState(() {
        _file = file;
        _error = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not open files. Please try again.');
      }
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_title.text.trim().isEmpty) {
      setState(
        () =>
            _error = 'Give this ${_isRecord ? 'record' : 'care plan'} a name.',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final repo = ref.read(careRepositoryProvider);
      if (_isRecord) {
        var planId = _targetPlanId;
        if (planId == null) {
          final plans = await repo.watchPlans().first;
          final existing = plans.where((p) => !p.isArchived).firstOrNull;
          if (existing != null) {
            planId = existing.id;
          } else {
            planId = await repo.savePlan(
              title: 'Health records',
              person: 'My care',
              clinician: '',
              notes: '',
            );
          }
        }
        await repo.addRecord(
          id: widget.record?.id,
          planId: planId,
          title: _title.text,
          notes: _notes.text,
          recordedAt: _date ?? DateTime.now(),
          attachment: _file == null ? null : File(_file!.path!),
          fileName: _file?.name,
          documents: _file == null
              ? null
              : await getApplicationDocumentsDirectory(),
        );
      } else {
        await repo.savePlan(
          id: widget.plan?.id,
          title: _title.text,
          person: _person.text,
          clinician: _clinician.text,
          notes: _notes.text,
          nextVisit: _date,
        );
        if (_remindVisit && _date != null) {
          await scheduleCareVisitReminder(
            ref,
            planTitle: _title.text.trim(),
            visitDate: _date!,
          );
          if (mounted) {
            AscentSnackBar.show(
              context,
              message:
                  'Visit reminder set for ${DateFormat('d MMM').format(_date!)} at 9:00 am',
              icon: AppIcons.notificationsActive,
            );
          }
        }
      }
      AscentHaptics.lightImpact();
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Could not save. Your details are still here.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final plans = widget.addGlobalRecord
        ? (ref.watch(carePlansProvider).value ?? const <CarePlan>[])
              .where((p) => !p.isArchived)
              .toList()
        : const <CarePlan>[];
    final selectedPlanId =
        _targetPlanId ?? (plans.isNotEmpty ? plans.first.id : null);

    return PopScope(
      canPop: !_saving,
      child: Material(
        color: t.surface,
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const CareMark(size: 38),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _isRecord
                              ? (widget.record == null
                                    ? 'Add record'
                                    : 'Edit record')
                              : widget.plan == null
                              ? 'New care plan'
                              : 'Edit care plan',
                          style: AscentTextStyles.cardTitle.copyWith(
                            color: t.label,
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          _isRecord
                              ? 'Lab report, prescription or doctor note'
                              : 'Keep medicines, visits & reports together',
                          style: AscentTextStyles.caption.copyWith(
                            color: t.labelSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: _saving ? null : () => Navigator.pop(context),
                    icon: const Icon(AppIcons.close),
                  ),
                ],
              ),
              const SizedBox(height: AppSpace.s16),
              if (widget.addGlobalRecord && plans.isNotEmpty) ...[
                Text(
                  'Care plan',
                  style: AscentTextStyles.meta.copyWith(
                    color: t.labelSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final p in plans)
                      AppChip(
                        label: p.title,
                        isSelected: selectedPlanId == p.id,
                        onTap: () => setState(() => _targetPlanId = p.id),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpace.s12),
              ],
              FieldLabel(
                label: _isRecord ? 'Title' : 'Plan name',
                child: AppTextField(
                  key: const ValueKey('care_form_title'),
                  controller: _title,
                  hintText: _isRecord
                      ? 'e.g. Blood test report'
                      : 'e.g. Heart, Blood Pressure, Cholesterol',
                  enabled: !_saving,
                  onChanged: (_) => setState(() {}),
                ),
              ),
              // Live typeahead condition suggestions appear ONLY while typing.
              if (!_isRecord && widget.plan == null)
                Builder(
                  builder: (_) {
                    final q = _title.text.trim().toLowerCase();
                    if (q.isEmpty) return const SizedBox.shrink();
                    final matches =
                        const [
                              'Heart',
                              'Blood Pressure',
                              'Cholesterol',
                              'Diabetes',
                              'Thyroid',
                              'Vitamins',
                            ]
                            .where(
                              (n) =>
                                  n.toLowerCase().contains(q) &&
                                  n.toLowerCase() != q,
                            )
                            .take(3)
                            .toList();
                    if (matches.isEmpty) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: t.recessed.withValues(alpha: 0.75),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (var i = 0; i < matches.length; i++) ...[
                              if (i > 0)
                                Divider(
                                  height: 1,
                                  color: t.separator.withValues(alpha: 0.6),
                                ),
                              InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () {
                                  AscentHaptics.selectionClick();
                                  _title.text = matches[i];
                                  _title.selection = TextSelection.fromPosition(
                                    TextPosition(offset: matches[i].length),
                                  );
                                  setState(() {});
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 9,
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        AppIcons.medication,
                                        size: 15,
                                        color: t.care,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          matches[i],
                                          style: AscentTextStyles.row.copyWith(
                                            color: t.label,
                                            fontSize: 14,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                ),
              if (!_isRecord) ...[
                const SizedBox(height: AppSpace.s12),
                FieldLabel(
                  label: 'Who is this for?',
                  child: AppTextField(
                    key: const ValueKey('care_form_person'),
                    controller: _person,
                    hintText: 'My care, Mum, Dad, or a name',
                    enabled: !_saving,
                  ),
                ),
                const SizedBox(height: AppSpace.s12),
                FieldLabel(
                  label: 'Doctor or clinic (optional)',
                  child: AppTextField(
                    key: const ValueKey('care_form_clinician'),
                    controller: _clinician,
                    hintText: 'e.g. Dr. Sharma · City Clinic',
                    enabled: !_saving,
                  ),
                ),
              ],
              const SizedBox(height: AppSpace.s12),
              FieldLabel(
                label: _isRecord
                    ? 'Notes (optional)'
                    : 'Visit prep & notes (optional)',
                child: AppTextField(
                  key: const ValueKey('care_form_notes'),
                  controller: _notes,
                  hintText: _isRecord
                      ? 'Key readings or what the doctor said'
                      : 'Symptoms to track or questions for next visit',
                  maxLines: 3,
                  enabled: !_saving,
                ),
              ),
              const SizedBox(height: AppSpace.s14),
              // Clean date row.
              Container(
                decoration: BoxDecoration(
                  color: t.recessed.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: t.separator),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: _saving ? null : _pickDate,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Icon(AppIcons.event, size: 19, color: t.care),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _isRecord ? 'Date' : 'Next visit (optional)',
                                style: AscentTextStyles.caption.copyWith(
                                  color: t.labelSecondary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 1),
                              Text(
                                _date == null
                                    ? 'Choose a date'
                                    : DateFormat('EEE, d MMM y').format(_date!),
                                style: AscentTextStyles.row.copyWith(
                                  color: _date == null
                                      ? t.labelTertiary
                                      : t.label,
                                  fontSize: 14.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (!_isRecord && _date != null)
                          IconButton(
                            tooltip: 'Clear next visit',
                            visualDensity: VisualDensity.compact,
                            onPressed: _saving
                                ? null
                                : () => setState(() {
                                    _date = null;
                                    _remindVisit = false;
                                  }),
                            icon: Icon(
                              AppIcons.close,
                              size: 18,
                              color: t.labelSecondary,
                            ),
                          )
                        else
                          Icon(
                            AppIcons.chevronRight,
                            size: 18,
                            color: t.labelTertiary,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              if (!_isRecord && _date != null) ...[
                const SizedBox(height: 8),
                AscentSwitchRow(
                  key: const ValueKey('care_form_visit_remind'),
                  title: 'Remind me on visit morning',
                  helper: 'Adds a 9:00 am reminder for this visit',
                  value: _remindVisit,
                  onChanged: (v) => setState(() => _remindVisit = v),
                ),
              ],
              if (_isRecord) ...[
                const SizedBox(height: AppSpace.s12),
                if (widget.record?.fileName != null && _file == null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: CarePill(
                      'Saved: ${widget.record!.fileName}',
                      icon: AppIcons.description,
                      color: t.action,
                    ),
                  ),
                AscentButton.secondary(
                  key: const ValueKey('care_form_attach'),
                  label: _file?.name ?? 'Attach PDF or photo',
                  icon: AppIcons.attachFile,
                  expanded: true,
                  onPressed: _saving ? null : _attach,
                ),
                if (_file != null)
                  Align(
                    alignment: Alignment.centerRight,
                    child: AscentButton.ghost(
                      compact: true,
                      label: 'Remove file',
                      onPressed: _saving
                          ? null
                          : () => setState(() => _file = null),
                    ),
                  ),
                const SizedBox(height: 4),
                Text(
                  'Stored privately on your phone. PDF, JPG or PNG · up to 20 MB.',
                  style: AscentTextStyles.caption.copyWith(
                    color: t.labelTertiary,
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: AppSpace.s12),
                Text(
                  _error!,
                  style: AscentTextStyles.meta.copyWith(color: t.danger),
                ),
              ],
              const SizedBox(height: AppSpace.s16),
              AscentButton.primary(
                key: const ValueKey('care_form_save'),
                label: _isRecord ? 'Save record' : 'Save care plan',
                loading: _saving,
                expanded: true,
                onPressed: _saving ? null : _save,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
