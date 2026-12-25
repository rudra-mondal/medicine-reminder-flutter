import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../core/ids/id_generator.dart';
import '../../core/security/input_validator.dart';
import '../../core/theme/app_colors.dart';
import '../../core/time/date_formatters.dart';
import '../../core/time/date_key.dart';
import '../../core/time/time_of_day_key.dart';
import '../../domain/engine/schedule_engine.dart';
import '../../domain/models/medicine.dart';
import '../../state/app_controller.dart';
import '../common/pill_badge.dart';

/// Full flexible medicine creator & editor with live 14-day schedule preview.
class MedicineEditorScreen extends StatefulWidget {
  const MedicineEditorScreen({
    super.key,
    required this.controller,
    this.initialMedicine,
    required this.isNew,
  });

  final AppController controller;
  final Medicine? initialMedicine;
  final bool isNew;

  @override
  State<MedicineEditorScreen> createState() => _MedicineEditorScreenState();
}

class _MedicineEditorScreenState extends State<MedicineEditorScreen> {
  final _formKey = GlobalKey<FormState>();
  final _picker = ImagePicker();

  late final TextEditingController _nameCtrl;
  late final TextEditingController _dosageCtrl;
  late final TextEditingController _customMealCtrl;
  late final TextEditingController _notesCtrl;

  late String _id;
  late int _createdAtMs;
  late MealTiming _mealTiming;
  late PillShape _pillShape;
  late int _colorHex;
  String? _photoRelPath;
  late RecurrenceType _recurrenceType;
  late int _intervalDays;
  late int _weekdaysMask;
  late DateKey _anchorDate;
  late DateKey _startDate;
  DateKey? _endDate;
  late List<TimeOfDayKey> _doseTimes;
  late AlertPolicy _alertPolicy;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final base = widget.initialMedicine;
    final today = widget.controller.today;
    final defaults = widget.controller.settings;

    _id = base?.id ?? IdGenerator.uuidV4();
    _createdAtMs = base?.createdAtMs ?? widget.controller.clock.nowMs();
    _nameCtrl = TextEditingController(text: base?.name ?? '');
    _dosageCtrl = TextEditingController(text: base?.dosageLabel ?? '1 tablet');
    _customMealCtrl = TextEditingController(text: base?.mealTimingCustom ?? '');
    _notesCtrl = TextEditingController(text: base?.notes ?? '');
    _mealTiming = base?.mealTiming ?? MealTiming.afterBreakfast;
    _pillShape = base?.pillShape ?? PillShape.capsule;
    _colorHex = base?.colorHex ?? AppColors.medicinePalette.first;
    _photoRelPath = base?.photoRelPath;
    _recurrenceType = base?.recurrenceType ?? RecurrenceType.everyNDays;
    _intervalDays = base?.intervalDays ?? 2;
    _weekdaysMask = (base?.weekdaysMask ?? 0) == 0
        ? WeekdayMask.bitFor(today.weekday)
        : base!.weekdaysMask;
    _anchorDate = base?.anchorDate ?? today;
    _startDate = base?.startDate ?? today;
    _endDate = base?.endDate;
    _doseTimes = List<TimeOfDayKey>.of(
      base?.doseTimes ?? <TimeOfDayKey>[TimeOfDayKey(9, 0)],
    );
    _alertPolicy = base?.alertPolicy ??
        AlertPolicy(
          notifyStandard: true,
          notifyFullScreen: false,
          notifyPersistent: true,
          notifyAutoNag: true,
          snoozeMinutes: defaults.defaultSnoozeMinutes,
          nagIntervalMinutes: defaults.defaultNagIntervalMinutes,
          nagMaxRepeats: defaults.defaultNagMaxRepeats,
        );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _dosageCtrl.dispose();
    _customMealCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Medicine _buildPreviewMedicine() {
    return Medicine(
      id: _id,
      name: InputValidator.sanitizeText(
        _nameCtrl.text,
        maxLength: InputValidator.maxNameLength,
      ),
      dosageLabel: InputValidator.sanitizeText(
        _dosageCtrl.text,
        maxLength: InputValidator.maxDosageLength,
      ),
      mealTiming: _mealTiming,
      mealTimingCustom: InputValidator.sanitizeText(
        _customMealCtrl.text,
        maxLength: InputValidator.maxMealCustomLength,
      ),
      notes: InputValidator.sanitizeText(
        _notesCtrl.text,
        maxLength: InputValidator.maxNotesLength,
        allowNewlines: true,
      ),
      pillShape: _pillShape,
      colorHex: _colorHex,
      photoRelPath: _photoRelPath,
      recurrenceType: _recurrenceType,
      intervalDays: _intervalDays,
      weekdaysMask: _weekdaysMask,
      anchorDate: _anchorDate,
      startDate: _startDate,
      endDate: _endDate,
      isPaused: widget.initialMedicine?.isPaused ?? false,
      pausedFrom: widget.initialMedicine?.pausedFrom,
      doseTimes: InputValidator.normalizeDoseTimes(_doseTimes),
      alertPolicy: _alertPolicy,
      sortOrder: widget.initialMedicine?.sortOrder ??
          widget.controller.activeMedicines.length,
      createdAtMs: _createdAtMs,
      updatedAtMs: widget.controller.clock.nowMs(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final previewMed = _buildPreviewMedicine();
    final today = widget.controller.today;
    final previewDays = List<DateKey>.generate(14, (i) => today.addDays(i));

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.isNew
              ? widget.controller.l10n.addMedicine
              : widget.controller.l10n.editMedicine,
        ),
        actions: <Widget>[
          if (!widget.isNew)
            IconButton(
              onPressed: _archiveMedicine,
              icon: const Icon(Icons.archive_outlined, color: AppColors.red),
              tooltip: 'Archive medicine',
            ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
          children: <Widget>[
            _SectionCard(
              title: 'Medicine Info',
              children: <Widget>[
                Row(
                  children: <Widget>[
                    GestureDetector(
                      onTap: _pickPhoto,
                      child: Stack(
                        children: <Widget>[
                          PillBadge(
                            shape: _pillShape,
                            colorHex: _colorHex,
                            photoRelPath: _photoRelPath,
                            photoStore: widget.controller.photoStore,
                            size: 68,
                          ),
                          Positioned(
                            right: 0,
                            bottom: 0,
                            child: Container(
                              padding: const EdgeInsets.all(4),
                              decoration: const BoxDecoration(
                                color: AppColors.teal,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.camera_alt_rounded,
                                size: 14,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: TextFormField(
                        controller: _nameCtrl,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(
                          labelText: 'Medicine name *',
                          hintText: 'e.g., Thyroid Tablet',
                        ),
                        validator: InputValidator.validateMedicineName,
                      ),
                    ),
                  ],
                ),
                if (_photoRelPath != null) ...<Widget>[
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => setState(() => _photoRelPath = null),
                      icon: const Icon(Icons.close_rounded, size: 16),
                      label: const Text('Remove photo'),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                TextFormField(
                  controller: _dosageCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Dosage (optional)',
                    hintText: 'e.g., 1 tablet, 5 ml',
                  ),
                  validator: InputValidator.validateDosage,
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<MealTiming>(
                  initialValue: _mealTiming,
                  decoration: const InputDecoration(labelText: 'When to take'),
                  items: MealTiming.values
                      .map((m) => DropdownMenuItem<MealTiming>(
                            value: m,
                            child: Text(m.label),
                          ))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _mealTiming = v);
                  },
                ),
                if (_mealTiming == MealTiming.custom) ...<Widget>[
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _customMealCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Custom timing label',
                      hintText: 'e.g., With warm milk',
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Text(
                  'Shape & Color',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: PillShape.values.map((s) {
                    final selected = _pillShape == s;
                    return ChoiceChip(
                      label: Text(s.label),
                      selected: selected,
                      selectedColor: AppColors.tealSoft,
                      onSelected: (_) => setState(() => _pillShape = s),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  children: AppColors.medicinePalette.map((hex) {
                    final selected = _colorHex == hex;
                    return GestureDetector(
                      onTap: () => setState(() => _colorHex = hex),
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: Color(hex),
                          shape: BoxShape.circle,
                          border: selected
                              ? Border.all(color: AppColors.ink, width: 2.5)
                              : null,
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _notesCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Short note (optional)',
                    hintText: 'e.g., Blue strip, take with plenty of water',
                  ),
                  validator: InputValidator.validateNotes,
                ),
              ],
            ),
            const SizedBox(height: 16),
            _SectionCard(
              title: 'Schedule Pattern',
              children: <Widget>[
                SegmentedButton<RecurrenceType>(
                  segments: const <ButtonSegment<RecurrenceType>>[
                    ButtonSegment<RecurrenceType>(
                      value: RecurrenceType.everyNDays,
                      label: Text('Every N days'),
                    ),
                    ButtonSegment<RecurrenceType>(
                      value: RecurrenceType.daily,
                      label: Text('Daily'),
                    ),
                    ButtonSegment<RecurrenceType>(
                      value: RecurrenceType.specificWeekdays,
                      label: Text('Weekdays'),
                    ),
                  ],
                  selected: <RecurrenceType>{_recurrenceType},
                  onSelectionChanged: (sel) =>
                      setState(() => _recurrenceType = sel.first),
                ),
                const SizedBox(height: 14),
                if (_recurrenceType == RecurrenceType.everyNDays) ...<Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          _intervalDays == 2
                              ? 'Every other day (skip 1 day)'
                              : (_intervalDays == 1
                                  ? 'Every day'
                                  : 'Every $_intervalDays days'),
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ),
                      IconButton.outlined(
                        onPressed: _intervalDays > 1
                            ? () => setState(() => _intervalDays--)
                            : null,
                        icon: const Icon(Icons.remove_rounded),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Text(
                          '$_intervalDays',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      IconButton.outlined(
                        onPressed: _intervalDays < 365
                            ? () => setState(() => _intervalDays++)
                            : null,
                        icon: const Icon(Icons.add_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    children: <int>[2, 3, 4, 7].map((d) {
                      return ChoiceChip(
                        label: Text(d == 2 ? 'Alternate (2d)' : 'Every ${d}d'),
                        selected: _intervalDays == d,
                        selectedColor: AppColors.tealSoft,
                        onSelected: (_) => setState(() => _intervalDays = d),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _anchorDate.toLocalDateTime(),
                        firstDate: today.addDays(-365).toLocalDateTime(),
                        lastDate: today.addDays(365).toLocalDateTime(),
                        helpText: 'First TAKE day (sets the alternating pattern)',
                      );
                      if (picked != null) {
                        final dk = DateKey.fromDateTime(picked);
                        setState(() {
                          _anchorDate = dk;
                          if (_startDate.isAfter(dk)) _startDate = dk;
                        });
                      }
                    },
                    icon: const Icon(Icons.event_rounded),
                    label: Text(
                      'Next / First TAKE day: ${DateFormatters.shortDateWithDay(_anchorDate)}',
                    ),
                  ),
                ],
                if (_recurrenceType == RecurrenceType.specificWeekdays) ...<Widget>[
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: const <(int, String)>[
                      (DateTime.saturday, 'Sat'),
                      (DateTime.sunday, 'Sun'),
                      (DateTime.monday, 'Mon'),
                      (DateTime.tuesday, 'Tue'),
                      (DateTime.wednesday, 'Wed'),
                      (DateTime.thursday, 'Thu'),
                      (DateTime.friday, 'Fri'),
                    ].map((pair) {
                      final selected = WeekdayMask.matches(_weekdaysMask, pair.$1);
                      return FilterChip(
                        label: Text(pair.$2),
                        selected: selected,
                        selectedColor: AppColors.tealSoft,
                        onSelected: (_) {
                          final next = WeekdayMask.toggle(_weekdaysMask, pair.$1);
                          if (next != 0) setState(() => _weekdaysMask = next);
                        },
                      );
                    }).toList(),
                  ),
                ],
                const SizedBox(height: 14),
                Text(
                  'Live 14-Day Preview (✓ = TAKE, — = REST)',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 62,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: previewDays.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 6),
                    itemBuilder: (_, i) {
                      final d = previewDays[i];
                      final take =
                          ScheduleEngine.matchesBaseRecurrence(previewMed, d);
                      return Container(
                        width: 44,
                        decoration: BoxDecoration(
                          color: take ? AppColors.tealSoft : AppColors.slateSoft,
                          borderRadius: BorderRadius.circular(12),
                          border: d == today
                              ? Border.all(color: AppColors.teal, width: 1.5)
                              : null,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            Text(
                              DateFormatters.weekdayShort(d.weekday).substring(0, 2),
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: AppColors.inkMuted,
                              ),
                            ),
                            Text(
                              '${d.day}',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: AppColors.ink,
                              ),
                            ),
                            Text(
                              take ? '✓' : '—',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: take ? AppColors.emeraldDark : AppColors.slate,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: _startDate.toLocalDateTime(),
                            firstDate: today.addDays(-365).toLocalDateTime(),
                            lastDate: today.addDays(730).toLocalDateTime(),
                          );
                          if (picked != null) {
                            setState(() {
                              _startDate = DateKey.fromDateTime(picked);
                              if (_endDate != null && _endDate!.isBefore(_startDate)) {
                                _endDate = null;
                              }
                            });
                          }
                        },
                        child: Text('Start: ${_startDate.day} ${DateFormatters.monthShort(_startDate.month)}'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () async {
                          if (_endDate != null) {
                            setState(() => _endDate = null);
                            return;
                          }
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: _startDate.addDays(30).toLocalDateTime(),
                            firstDate: _startDate.toLocalDateTime(),
                            lastDate: today.addDays(1825).toLocalDateTime(),
                          );
                          if (picked != null) {
                            setState(() => _endDate = DateKey.fromDateTime(picked));
                          }
                        },
                        child: Text(
                          _endDate == null
                              ? 'End: Never'
                              : 'End: ${_endDate!.day} ${DateFormatters.monthShort(_endDate!.month)} ✕',
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 16),
            _SectionCard(
              title: 'Dose Times',
              children: <Widget>[
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    for (final t in _doseTimes)
                      InputChip(
                        label: Text(t.format12h()),
                        selected: true,
                        selectedColor: AppColors.tealSoft,
                        onDeleted: _doseTimes.length > 1
                            ? () => setState(() => _doseTimes.remove(t))
                            : null,
                        onPressed: () => _pickDoseTime(replace: t),
                      ),
                    if (_doseTimes.length < InputValidator.maxDoseTimesPerDay)
                      ActionChip(
                        avatar: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Add time'),
                        onPressed: () => _pickDoseTime(),
                      ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 16),
            _SectionCard(
              title: 'Reminder Alerts',
              children: <Widget>[
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Standard notification'),
                  subtitle: const Text('Big Taken & Snooze buttons; respects ring volume'),
                  value: _alertPolicy.notifyStandard,
                  onChanged: (v) => setState(
                    () => _alertPolicy = _alertPolicy.copyWith(notifyStandard: v),
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Full-screen alarm'),
                  subtitle: const Text('Wakes lock screen & rings even if phone is silent'),
                  value: _alertPolicy.notifyFullScreen,
                  onChanged: (v) => setState(
                    () => _alertPolicy = _alertPolicy.copyWith(notifyFullScreen: v),
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Sticky notification'),
                  subtitle: const Text('Stays pinned until marked Taken'),
                  value: _alertPolicy.notifyPersistent,
                  onChanged: (v) => setState(
                    () => _alertPolicy = _alertPolicy.copyWith(notifyPersistent: v),
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Follow-up nag reminders'),
                  subtitle: Text(
                    'Repeat every ${_alertPolicy.nagIntervalMinutes}m, up to ${_alertPolicy.nagMaxRepeats}x',
                  ),
                  value: _alertPolicy.notifyAutoNag,
                  onChanged: (v) => setState(
                    () => _alertPolicy = _alertPolicy.copyWith(notifyAutoNag: v),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: <Widget>[
                    const Expanded(child: Text('Snooze duration')),
                    DropdownButton<int>(
                      value: _alertPolicy.snoozeMinutes,
                      items: <int>[5, 10, 15, 20, 30, 45, 60]
                          .map((m) => DropdownMenuItem<int>(
                                value: m,
                                child: Text('$m min'),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          setState(
                            () => _alertPolicy = _alertPolicy.copyWith(snoozeMinutes: v),
                          );
                        }
                      },
                    ),
                  ],
                ),
                if (_alertPolicy.notifyAutoNag) ...<Widget>[
                  Row(
                    children: <Widget>[
                      const Expanded(child: Text('Repeat interval')),
                      DropdownButton<int>(
                        value: _alertPolicy.nagIntervalMinutes,
                        items: <int>[5, 10, 15, 20, 30, 60]
                            .map((m) => DropdownMenuItem<int>(
                                  value: m,
                                  child: Text('$m min'),
                                ))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) {
                            setState(
                              () => _alertPolicy = _alertPolicy.copyWith(
                                nagIntervalMinutes: v,
                              ),
                            );
                          }
                        },
                      ),
                    ],
                  ),
                  Row(
                    children: <Widget>[
                      const Expanded(child: Text('Max repeats')),
                      DropdownButton<int>(
                        value: _alertPolicy.nagMaxRepeats,
                        items: <int>[1, 2, 3, 4, 6, 8, 12]
                            .map((m) => DropdownMenuItem<int>(
                                  value: m,
                                  child: Text('$m times'),
                                ))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) {
                            setState(
                              () => _alertPolicy = _alertPolicy.copyWith(
                                nagMaxRepeats: v,
                              ),
                            );
                          }
                        },
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: const Icon(Icons.check_rounded),
            label: Text(
              _saving
                  ? (widget.controller.l10n.isBangla ? 'সেভ হচ্ছে...' : 'Saving...')
                  : (widget.isNew
                      ? widget.controller.l10n.saveMedicine
                      : widget.controller.l10n.saveChanges),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _pickDoseTime({TimeOfDayKey? replace}) async {
    final init = replace ?? TimeOfDayKey(9, 0);
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: init.hour, minute: init.minute),
    );
    if (picked == null) return;
    final key = TimeOfDayKey(picked.hour, picked.minute);
    setState(() {
      if (replace != null) _doseTimes.remove(replace);
      if (!_doseTimes.contains(key)) _doseTimes.add(key);
      _doseTimes.sort();
    });
  }

  Future<void> _pickPhoto() async {
    final store = widget.controller.photoStore;
    if (store == null) return;
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              leading: const Icon(Icons.camera_alt_rounded),
              title: const Text('Take photo of medicine strip'),
              onTap: () => Navigator.of(ctx).pop(ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_rounded),
              title: const Text('Choose from gallery'),
              onTap: () => Navigator.of(ctx).pop(ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null) return;
    final picked = await _picker.pickImage(
      source: source,
      maxWidth: 320,
      maxHeight: 320,
      imageQuality: 70,
    );
    if (picked == null) return;
    final Uint8List bytes = await picked.readAsBytes();
    final ext = picked.path.toLowerCase().endsWith('.png') ? 'png' : 'jpg';
    final rel = await store.savePhotoBytes(bytes, ext: ext);
    if (mounted) setState(() => _photoRelPath = rel);
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final intervalErr = InputValidator.validateIntervalDays(_intervalDays);
    final timesErr = InputValidator.validateDoseTimes(_doseTimes);
    final rangeErr = InputValidator.validateDateRange(_startDate, _endDate);
    final err = intervalErr ?? timesErr ?? rangeErr;
    if (err != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(duration: const Duration(seconds: 2), content: Text(err)),
        );
      return;
    }

    setState(() => _saving = true);
    try {
      await widget.controller.saveMedicine(_buildPreviewMedicine());
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _archiveMedicine() async {
    final ok = await showConfirmDialog(
      context,
      title: 'Archive this medicine?',
      message:
          'Future reminders will stop, and past calendar history stays safe. You can restore it anytime from Archived.',
      confirmLabel: 'Archive',
      destructive: true,
    );
    if (!ok) return;
    await widget.controller.softDeleteMedicine(_id);
    if (mounted) Navigator.of(context).pop();
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    );
  }
}
