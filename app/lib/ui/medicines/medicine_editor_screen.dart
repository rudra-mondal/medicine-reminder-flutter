import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../core/ids/id_generator.dart';
import '../../core/security/input_validator.dart';
import '../../core/theme/app_colors.dart';
import '../../core/time/date_key.dart';
import '../../core/time/time_of_day_key.dart';
import '../../domain/engine/schedule_engine.dart';
import '../../domain/models/medicine.dart';
import '../../state/app_controller.dart';
import '../common/pill_badge.dart';

/// Full flexible medicine creator & editor with live 14-day preview & complete en/bn localization.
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
  late final TextEditingController _totalQtyCtrl;
  late final TextEditingController _perDoseCtrl;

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
  late CourseEndMode _endMode;
  late bool _showCustomAnchor;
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
    _totalQtyCtrl = TextEditingController(
      text: base?.totalQuantity != null
          ? formatUnitAmount(base!.totalQuantity!)
          : '10',
    );
    _perDoseCtrl = TextEditingController(
      text: formatUnitAmount(base?.unitsPerDose ?? 1.0),
    );
    _mealTiming = base?.mealTiming ?? MealTiming.afterBreakfast;
    _pillShape = base?.pillShape ?? PillShape.capsule;
    _colorHex = base?.colorHex ?? AppColors.medicinePalette.first;
    _photoRelPath = base?.photoRelPath;
    _recurrenceType = (base?.recurrenceType == RecurrenceType.everyNDays &&
            (base?.intervalDays ?? 2) <= 1)
        ? RecurrenceType.daily
        : (base?.recurrenceType ?? RecurrenceType.everyNDays);
    final initialInterval = base?.intervalDays ?? 2;
    _intervalDays = initialInterval < 2 ? 2 : initialInterval;
    _weekdaysMask = (base?.weekdaysMask ?? 0) == 0
        ? WeekdayMask.bitFor(today.weekday)
        : base!.weekdaysMask;
    _anchorDate = base?.anchorDate ?? today;
    _startDate = base?.startDate ?? today;
    _endDate = base?.endDate;
    _endMode = base?.effectiveEndMode ?? CourseEndMode.never;
    _showCustomAnchor = base != null && base.anchorDate != base.startDate;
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
    _totalQtyCtrl.dispose();
    _perDoseCtrl.dispose();
    super.dispose();
  }

  double? get _parsedTotalQty {
    final v = double.tryParse(_totalQtyCtrl.text.trim());
    if (v == null || !v.isFinite || v <= 0) return null;
    return v;
  }

  double? get _parsedPerDose {
    final v = double.tryParse(_perDoseCtrl.text.trim());
    if (v == null || !v.isFinite || v <= 0) return null;
    return v;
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
      anchorDate: _showCustomAnchor ? _anchorDate : _startDate,
      startDate: _startDate,
      endDate: _endMode == CourseEndMode.date ? _endDate : null,
      endMode: _endMode,
      totalQuantity: _endMode == CourseEndMode.quantity ? _parsedTotalQty : null,
      unitsPerDose: _parsedPerDose ?? 1.0,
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
    final p = AppColors.of(context);
    final l10n = widget.controller.l10n;
    final bn = l10n.isBangla;
    final previewMed = _buildPreviewMedicine();
    final today = widget.controller.today;
    final previewDays = List<DateKey>.generate(14, (i) => today.addDays(i));

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isNew ? l10n.addMedicine : l10n.editMedicine),
        actions: <Widget>[
          if (!widget.isNew)
            IconButton(
              onPressed: _archiveMedicine,
              icon: Icon(Icons.archive_outlined, color: p.red),
              tooltip: bn ? 'আর্কাইভ করুন' : 'Archive medicine',
            ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
          children: <Widget>[
            _SectionCard(
              title: bn ? 'ওষুধের তথ্য' : 'Medicine Info',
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
                              decoration: BoxDecoration(
                                color: p.teal,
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
                        decoration: InputDecoration(
                          labelText: bn ? 'ওষুধের নাম *' : 'Medicine name *',
                          hintText: bn ? 'যেমন: থাইরয়েড ট্যাবলেট' : 'e.g., Thyroid Tablet',
                        ),
                        validator: (raw) {
                          final err = InputValidator.validateMedicineName(raw);
                          if (err == null) return null;
                          if (bn) {
                            return (raw ?? '').trim().isEmpty
                                ? 'ওষুধের নাম লিখুন।'
                                : 'নাম ${InputValidator.maxNameLength} অক্ষরের মধ্যে রাখুন।';
                          }
                          return err;
                        },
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
                      label: Text(bn ? 'ছবি সরান' : 'Remove photo'),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                TextFormField(
                  controller: _dosageCtrl,
                  decoration: InputDecoration(
                    labelText: bn ? 'পরিমাণ (ঐচ্ছিক)' : 'Dosage (optional)',
                    hintText: bn ? 'যেমন: 1টা ট্যাবলেট, 5 ml' : 'e.g., 1 tablet, 5 ml',
                  ),
                  validator: (raw) {
                    final err = InputValidator.validateDosage(raw);
                    if (err == null) return null;
                    return bn
                        ? 'পরিমাণ ${InputValidator.maxDosageLength} অক্ষরের মধ্যে রাখুন।'
                        : err;
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<MealTiming>(
                  initialValue: _mealTiming,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: bn ? 'কখন খেতে হবে' : 'When to take',
                  ),
                  items: MealTiming.values
                      .map((m) => DropdownMenuItem<MealTiming>(
                            value: m,
                            child: Text(
                              l10n.mealLabel(m),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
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
                    decoration: InputDecoration(
                      labelText: bn ? 'নিজের মতো সময় লিখুন' : 'Custom timing label',
                      hintText: bn ? 'যেমন: হালকা গরম দুধের সাথে' : 'e.g., With warm milk',
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Text(
                  bn ? 'ধরন ও রঙ' : 'Shape & Color',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: PillShape.values.map((s) {
                    final selected = _pillShape == s;
                    return ChoiceChip(
                      label: Text(l10n.pillShapeLabel(s)),
                      selected: selected,
                      selectedColor: p.tealSoft,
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
                              ? Border.all(color: p.ink, width: 2.5)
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
                  decoration: InputDecoration(
                    labelText: bn ? 'ছোট নোট (ঐচ্ছিক)' : 'Short note (optional)',
                    hintText: bn
                        ? 'যেমন: নীল পাতা, বেশি পানি দিয়ে খেতে হবে'
                        : 'e.g., Blue strip, take with plenty of water',
                  ),
                  validator: (raw) {
                    final err = InputValidator.validateNotes(raw);
                    if (err == null) return null;
                    return bn
                        ? 'নোট ${InputValidator.maxNotesLength} অক্ষরের মধ্যে রাখুন।'
                        : err;
                  },
                ),
              ],
            ),
            const SizedBox(height: 16),
            _SectionCard(
              title: bn ? 'খাওয়ার নিয়ম' : 'Schedule Pattern',
              children: <Widget>[
                SegmentedButton<RecurrenceType>(
                  segments: <ButtonSegment<RecurrenceType>>[
                    ButtonSegment<RecurrenceType>(
                      value: RecurrenceType.everyNDays,
                      label: Text(bn ? 'দিন পর পর' : 'Every N days'),
                    ),
                    ButtonSegment<RecurrenceType>(
                      value: RecurrenceType.daily,
                      label: Text(bn ? 'প্রতিদিন' : 'Daily'),
                    ),
                    ButtonSegment<RecurrenceType>(
                      value: RecurrenceType.specificWeekdays,
                      label: Text(bn ? 'বার অনুযায়ী' : 'Weekdays'),
                    ),
                  ],
                  selected: <RecurrenceType>{_recurrenceType},
                  onSelectionChanged: (sel) => setState(() {
                    _recurrenceType = sel.first;
                    // Never allow "Every N days" / "দিন পর পর" to collide with Daily (intervalDays == 1).
                    if (_recurrenceType == RecurrenceType.everyNDays &&
                        _intervalDays < 2) {
                      _intervalDays = 2;
                    }
                  }),
                ),
                const SizedBox(height: 14),
                if (_recurrenceType == RecurrenceType.everyNDays) ...<Widget>[
                  Builder(
                    builder: (context) {
                      final gapDays = (_intervalDays - 1).clamp(1, 364);
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              Expanded(
                                child: Text(
                                  bn
                                      ? '$gapDays দিন পর পর'
                                      : (gapDays == 1
                                          ? 'Skip 1 day (every other day)'
                                          : 'Skip $gapDays days (every ${gapDays + 1} days)'),
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                              ),
                              IconButton.outlined(
                                onPressed: _intervalDays > 2
                                    ? () => setState(() => _intervalDays--)
                                    : null,
                                icon: const Icon(Icons.remove_rounded),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 10),
                                child: Text(
                                  '$gapDays',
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
                            children: <int>[1, 2, 3, 6].map((gap) {
                              final targetInterval = gap + 1;
                              return ChoiceChip(
                                label: Text(
                                  bn
                                      ? '$gap দিন পর পর'
                                      : (gap == 1
                                          ? '1 day gap'
                                          : '$gap days gap'),
                                ),
                                selected: _intervalDays == targetInterval,
                                selectedColor: p.tealSoft,
                                onSelected: (_) => setState(
                                  () => _intervalDays = targetInterval,
                                ),
                              );
                            }).toList(),
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 10),
                  if (!_showCustomAnchor)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => setState(() {
                          _showCustomAnchor = true;
                          _anchorDate = _startDate;
                        }),
                        icon: const Icon(Icons.tune_rounded, size: 17),
                        label: Text(
                          bn
                              ? 'আগেই শুরু হয়ে থাকলে পরের খাওয়ার দিন দিন'
                              : 'Already started earlier? Pick next TAKE day',
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                    )
                  else ...<Widget>[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: p.canvas,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: p.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Text(
                            bn
                                ? 'কোন দিন খাবেন আর কোন দিন বিরতি তা এই তারিখ ঠিক করে। শুরুর তারিখের আগের দিনগুলো মিস দেখাবে না।'
                                : 'Sets which days are TAKE vs REST. Earlier days before Start date are never marked Missed.',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed: () async {
                              final picked = await showDatePicker(
                                context: context,
                                initialDate: _anchorDate.toLocalDateTime(),
                                firstDate: today.addDays(-365).toLocalDateTime(),
                                lastDate: today.addDays(365).toLocalDateTime(),
                                helpText: bn
                                    ? 'পরের ওষুধ খাওয়ার দিন বেছে নিন'
                                    : 'Pick a TAKE day to lock the pattern',
                              );
                              if (picked != null) {
                                setState(
                                  () => _anchorDate = DateKey.fromDateTime(picked),
                                );
                              }
                            },
                            icon: const Icon(Icons.event_rounded),
                            label: Text(
                              bn
                                  ? 'পরের খাওয়ার দিন: ${l10n.shortDateWithDay(_anchorDate)}'
                                  : 'Rhythm TAKE day: ${l10n.shortDateWithDay(_anchorDate)}',
                            ),
                          ),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: () => setState(() {
                                _showCustomAnchor = false;
                                _anchorDate = _startDate;
                              }),
                              child: Text(
                                bn ? 'শুরুর তারিখের সাথে মিলিয়ে নিন' : 'Sync with Start date',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
                if (_recurrenceType == RecurrenceType.specificWeekdays) ...<Widget>[
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: const <int>[
                      DateTime.saturday,
                      DateTime.sunday,
                      DateTime.monday,
                      DateTime.tuesday,
                      DateTime.wednesday,
                      DateTime.thursday,
                      DateTime.friday,
                    ].map((wd) {
                      final selected = WeekdayMask.matches(_weekdaysMask, wd);
                      return FilterChip(
                        label: Text(l10n.weekdayShort(wd)),
                        selected: selected,
                        selectedColor: p.tealSoft,
                        onSelected: (_) {
                          final next = WeekdayMask.toggle(_weekdaysMask, wd);
                          if (next != 0) setState(() => _weekdaysMask = next);
                        },
                      );
                    }).toList(),
                  ),
                ],
                const SizedBox(height: 14),
                Builder(
                  builder: (context) {
                    final qtyProj = previewMed.isQuantityCourse
                        ? ScheduleEngine.projectQuantityCourse(
                            medicine: previewMed,
                            overrides: widget.isNew
                                ? const []
                                : widget.controller.overrides,
                            latestLogByKey: widget.isNew
                                ? const {}
                                : ScheduleEngine.indexLatestLogs(
                                    widget.controller.logs,
                                  ),
                          )
                        : null;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Text(
                          bn
                              ? 'আগামী 14 দিনের তালিকা (✓ = খাবেন, — = বিরতি)'
                              : 'Live 14-Day Preview (✓ = TAKE, — = REST)',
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
                              final take = qtyProj != null
                                  ? previewMed.doseTimes
                                      .any((t) => qtyProj.unitsFor(d, t) != null)
                                  : ScheduleEngine.matchesBaseRecurrence(previewMed, d);
                              return Container(
                                width: 44,
                                decoration: BoxDecoration(
                                  color: take ? p.tealSoft : p.slateSoft,
                                  borderRadius: BorderRadius.circular(12),
                                  border: d == today
                                      ? Border.all(color: p.teal, width: 1.5)
                                      : null,
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: <Widget>[
                                    Text(
                                      l10n.weekdayCompact2(d.weekday),
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                        color: p.inkMuted,
                                      ),
                                    ),
                                    Text(
                                      '${d.day}',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: p.ink,
                                      ),
                                    ),
                                    Text(
                                      take ? '✓' : '—',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: take ? p.emeraldDark : p.slate,
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 14),
                        OutlinedButton.icon(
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
                                if (!_showCustomAnchor) _anchorDate = _startDate;
                                if (_endDate != null &&
                                    _endDate!.isBefore(_startDate)) {
                                  _endDate = null;
                                }
                              });
                            }
                          },
                          icon: const Icon(Icons.play_arrow_rounded, size: 19),
                          label: Text(
                            bn
                                ? 'শুরুর তারিখ: ${l10n.shortDateWithDay(_startDate)}'
                                : 'Start date: ${l10n.shortDateWithDay(_startDate)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          bn ? 'কবে শেষ হবে' : 'Course Duration',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 8),
                        SegmentedButton<CourseEndMode>(
                          segments: <ButtonSegment<CourseEndMode>>[
                            ButtonSegment<CourseEndMode>(
                              value: CourseEndMode.never,
                              label: Text(l10n.endModeNever),
                            ),
                            ButtonSegment<CourseEndMode>(
                              value: CourseEndMode.date,
                              label: Text(l10n.endModeDate),
                            ),
                            ButtonSegment<CourseEndMode>(
                              value: CourseEndMode.quantity,
                              label: Text(l10n.endModeQuantity),
                            ),
                          ],
                          selected: <CourseEndMode>{_endMode},
                          onSelectionChanged: (sel) => setState(() {
                            _endMode = sel.first;
                            if (_endMode == CourseEndMode.date && _endDate == null) {
                              _endDate = _startDate.addDays(30);
                            }
                          }),
                        ),
                        if (_endMode == CourseEndMode.date) ...<Widget>[
                          const SizedBox(height: 10),
                          OutlinedButton.icon(
                            onPressed: () async {
                              final picked = await showDatePicker(
                                context: context,
                                initialDate: (_endDate ?? _startDate.addDays(30))
                                    .toLocalDateTime(),
                                firstDate: _startDate.toLocalDateTime(),
                                lastDate: today.addDays(1825).toLocalDateTime(),
                              );
                              if (picked != null) {
                                setState(
                                  () => _endDate = DateKey.fromDateTime(picked),
                                );
                              }
                            },
                            icon: const Icon(Icons.stop_circle_outlined, size: 18),
                            label: Text(
                              _endDate == null
                                  ? (bn ? 'শেষের তারিখ বেছে নিন' : 'Pick end date')
                                  : (bn
                                      ? 'শেষের তারিখ: ${l10n.shortDateWithDay(_endDate!)}'
                                      : 'End date: ${l10n.shortDateWithDay(_endDate!)}'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                        if (_endMode == CourseEndMode.quantity) ...<Widget>[
                          const SizedBox(height: 10),
                          Row(
                            children: <Widget>[
                              Expanded(
                                child: TextFormField(
                                  controller: _totalQtyCtrl,
                                  keyboardType: const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                                  decoration: InputDecoration(
                                    labelText: bn ? 'মোট কয়টি ওষুধ' : 'Total units',
                                    hintText: '10',
                                  ),
                                  onChanged: (_) => setState(() {}),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: TextFormField(
                                  controller: _perDoseCtrl,
                                  keyboardType: const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                                  decoration: InputDecoration(
                                    labelText: bn ? 'প্রতি বারে কয়টি' : 'Per dose',
                                    hintText: '1',
                                  ),
                                  onChanged: (_) => setState(() {}),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: p.tealSoft,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              qtyProj?.projectedEndDate != null
                                  ? (bn
                                      ? 'আনুমানিক শেষ: ${l10n.shortDateWithDay(qtyProj!.projectedEndDate!)} (${qtyProj.plannedDosesCount} বার)'
                                      : 'Ends around ${l10n.shortDateWithDay(qtyProj!.projectedEndDate!)} (${qtyProj.plannedDosesCount} doses)')
                                  : (bn
                                      ? 'সঠিক সংখ্যা লিখুন (যেমন: 10 বা 0.5)'
                                      : 'Enter a valid amount (e.g., 10 or 0.5)'),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: p.tealDark,
                              ),
                            ),
                          ),
                        ],
                      ],
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: 16),
            _SectionCard(
              title: bn ? 'ওষুধের সময়' : 'Dose Times',
              children: <Widget>[
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    for (final t in _doseTimes)
                      InputChip(
                        label: Text(t.format12h()),
                        selected: true,
                        selectedColor: p.tealSoft,
                        onDeleted: _doseTimes.length > 1
                            ? () => setState(() => _doseTimes.remove(t))
                            : null,
                        onPressed: () => _pickDoseTime(replace: t),
                      ),
                    if (_doseTimes.length < InputValidator.maxDoseTimesPerDay)
                      ActionChip(
                        avatar: const Icon(Icons.add_rounded, size: 18),
                        label: Text(bn ? 'সময় যোগ করুন' : 'Add time'),
                        onPressed: () => _pickDoseTime(),
                      ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 16),
            _SectionCard(
              title: bn ? 'রিমাইন্ডার অ্যালার্ট' : 'Reminder Alerts',
              children: <Widget>[
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(bn ? 'সাধারণ নোটিফিকেশন' : 'Standard notification'),
                  subtitle: Text(
                    bn
                        ? 'খেয়েছি ও পরে বাটনসহ; ফোনের সাউন্ড অনুযায়ী বাজবে'
                        : 'Big Taken & Snooze buttons; respects ring volume',
                  ),
                  value: _alertPolicy.notifyStandard,
                  onChanged: (v) => setState(
                    () => _alertPolicy = _alertPolicy.copyWith(notifyStandard: v),
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(bn ? 'ফুল-স্ক্রিন অ্যালার্ম' : 'Full-screen alarm'),
                  subtitle: Text(
                    bn
                        ? 'স্ক্রিন বন্ধ থাকলেও জ্বলে উঠবে ও সাইলেন্ট থাকলেও বাজবে'
                        : 'Wakes lock screen & rings even if phone is silent',
                  ),
                  value: _alertPolicy.notifyFullScreen,
                  onChanged: (v) => setState(
                    () => _alertPolicy = _alertPolicy.copyWith(notifyFullScreen: v),
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(bn ? 'স্থায়ী নোটিফিকেশন' : 'Sticky notification'),
                  subtitle: Text(
                    bn
                        ? '"খেয়েছি" চাপ না দেওয়া পর্যন্ত স্ক্রিনে থেকে যাবে'
                        : 'Stays pinned until marked Taken',
                  ),
                  value: _alertPolicy.notifyPersistent,
                  onChanged: (v) => setState(
                    () => _alertPolicy = _alertPolicy.copyWith(notifyPersistent: v),
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(bn ? 'বারবার মনে করানো' : 'Follow-up nag reminders'),
                  subtitle: Text(
                    bn
                        ? 'প্রতি ${_alertPolicy.nagIntervalMinutes} মিনিটে, সর্বোচ্চ ${_alertPolicy.nagMaxRepeats} বার'
                        : 'Repeat every ${_alertPolicy.nagIntervalMinutes}m, up to ${_alertPolicy.nagMaxRepeats}x',
                  ),
                  value: _alertPolicy.notifyAutoNag,
                  onChanged: (v) => setState(
                    () => _alertPolicy = _alertPolicy.copyWith(notifyAutoNag: v),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        bn ? 'কতক্ষণ পরে মনে করাবে' : 'Snooze duration',
                      ),
                    ),
                    DropdownButton<int>(
                      value: _alertPolicy.snoozeMinutes,
                      items: <int>[5, 10, 15, 20, 30, 45, 60]
                          .map((m) => DropdownMenuItem<int>(
                                value: m,
                                child: Text(bn ? '$m মি.' : '$m min'),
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
                      Expanded(
                        child: Text(bn ? 'কতক্ষণ পর পর' : 'Repeat interval'),
                      ),
                      DropdownButton<int>(
                        value: _alertPolicy.nagIntervalMinutes,
                        items: <int>[5, 10, 15, 20, 30, 60]
                            .map((m) => DropdownMenuItem<int>(
                                  value: m,
                                  child: Text(bn ? '$m মি.' : '$m min'),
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
                      Expanded(
                        child: Text(bn ? 'সর্বোচ্চ কতবার' : 'Max repeats'),
                      ),
                      DropdownButton<int>(
                        value: _alertPolicy.nagMaxRepeats,
                        items: <int>[1, 2, 3, 4, 6, 8, 12]
                            .map((m) => DropdownMenuItem<int>(
                                  value: m,
                                  child: Text(bn ? '$m বার' : '$m times'),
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
                  ? (bn ? 'সেভ হচ্ছে...' : 'Saving...')
                  : (widget.isNew ? l10n.saveMedicine : l10n.saveChanges),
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
    final bn = widget.controller.l10n.isBangla;
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              leading: const Icon(Icons.camera_alt_rounded),
              title: Text(bn ? 'ওষুধের পাতার ছবি তুলুন' : 'Take photo of medicine strip'),
              onTap: () => Navigator.of(ctx).pop(ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_rounded),
              title: Text(bn ? 'গ্যালারি থেকে নিন' : 'Choose from gallery'),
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
    final bn = widget.controller.l10n.isBangla;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final intervalErr = _recurrenceType == RecurrenceType.everyNDays && _intervalDays < 2
        ? (bn ? 'দিন পর পর নিয়ম হলে কমপক্ষে 1 দিন দিতে হবে।' : 'Gap must be at least 1 day.')
        : InputValidator.validateIntervalDays(_intervalDays);
    final timesErr = _doseTimes.isEmpty
        ? (bn ? 'কমপক্ষে একটি সময় যোগ করুন।' : InputValidator.validateDoseTimes(_doseTimes))
        : InputValidator.validateDoseTimes(_doseTimes);
    final effectiveEndDate = _endMode == CourseEndMode.date ? _endDate : null;
    final rangeErr = (effectiveEndDate != null && effectiveEndDate.isBefore(_startDate))
        ? (bn ? 'শেষের তারিখ শুরুর আগে হতে পারবে না।' : InputValidator.validateDateRange(_startDate, effectiveEndDate))
        : InputValidator.validateDateRange(_startDate, effectiveEndDate);
    final qtyErr = _endMode == CourseEndMode.quantity
        ? (_parsedTotalQty == null
            ? (bn ? 'মোট ওষুধের সঠিক সংখ্যা লিখুন।' : 'Please enter a valid total quantity (> 0).')
            : (_parsedPerDose == null
                ? (bn ? 'প্রতি বারে কয়টি খাবেন তা সঠিকভাবে লিখুন।' : 'Please enter a valid per-dose amount (> 0).')
                : null))
        : null;
    final err = intervalErr ?? timesErr ?? rangeErr ?? qtyErr;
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
      final migrated =
          await widget.controller.saveMedicine(_buildPreviewMedicine());
      if (!mounted) return;
      if (migrated) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              duration: const Duration(seconds: 2),
              content: Text(
                bn
                    ? 'আজকের খাওয়ার তথ্য নতুন সময়ে নেওয়া হয়েছে।'
                    : "Today's status kept on the updated time.",
              ),
            ),
          );
      }
      Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _archiveMedicine() async {
    final l10n = widget.controller.l10n;
    final bn = l10n.isBangla;
    final ok = await showConfirmDialog(
      context,
      title: bn ? 'ওষুধটি আর্কাইভ করবেন?' : 'Archive this medicine?',
      message: bn
          ? 'নতুন রিমাইন্ডার বন্ধ হবে, তবে পুরনো ক্যালেন্ডার হিসাব নিরাপদ থাকবে। পরে আবার ফিরিয়ে আনতে পারবেন।'
          : 'Future reminders will stop, and past calendar history stays safe. You can restore it anytime from Archived.',
      confirmLabel: bn ? 'আর্কাইভ করুন' : 'Archive',
      cancelLabel: l10n.cancel,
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
    final p = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: p.border),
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
