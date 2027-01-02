import 'dart:async';
import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/ids/id_generator.dart';
import '../../core/security/input_validator.dart';
import '../../core/theme/app_colors.dart';
import '../../core/time/date_key.dart';
import '../../core/time/time_of_day_key.dart';
import '../../data/media/photo_store.dart';
import '../../domain/engine/schedule_engine.dart';
import '../../domain/models/medicine.dart';
import '../../state/app_controller.dart';
import '../common/brand_mark.dart';
import '../common/pill_badge.dart';

/// Calm 5-step guided journey for adding or editing a medicine (elder-friendly, zero presets).
///
/// Steps:
/// 1. Medicine Type & Name (primary filter shaping units & instructions)
/// 2. Days & Course Duration (Daily, Every N days, Weekdays, Cycle On/Off, Monthly, Taper)
/// 3. Bela Selection (Morning / Noon / Night ONLY — no Afternoon) & per-bela Amount
/// 4. How to Take (Single rule for all bela OR separate rule per bela, type-aware)
/// 5. Alarms (optional reminder times defaulting to 9 AM / 3 PM / 11 PM) + Review & More Options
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
  static const int _totalSteps = 5;

  final _picker = ImagePicker();
  int _step = 0;

  // Step 1 — Identity & Type
  late String _id;
  late int _createdAtMs;
  late PillShape _pillShape;
  late UnitType _unitType;
  bool _unitTypeCustomized = false;
  late int _colorHex;
  String? _photoRelPath;
  bool _dirty = false;
  Timer? _previewDebounce;
  final List<DoseSlotConfig> _extraLegacySlots = <DoseSlotConfig>[];
  final Map<int, Map<Bela, DoseSlotConfig>> _phaseSlotCache =
      <int, Map<Bela, DoseSlotConfig>>{};
  int _taperChipRev = 0;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _notesCtrl;

  // Step 2 — Days & Duration
  late RecurrenceType _recurrenceType;
  late int _intervalDays;
  late int _weekdaysMask;
  late int _cycleOnDays;
  late int _cycleOffDays;
  late List<int> _monthlyDays;
  late bool _clampMonthEnd;
  late DateKey _startDate;
  late DateKey _anchorDate;
  late bool _showCustomAnchor;
  late CourseEndMode _endMode;
  DateKey? _endDate;
  late final TextEditingController _durationDaysCtrl;
  late final TextEditingController _totalQtyCtrl;
  late bool _useTaperPhases;
  late List<SchedulePhase> _phases;

  // Step 3 — Bela (ONLY morning / noon / night) & per-bela amount
  final Map<Bela, bool> _selectedBela = <Bela, bool>{
    Bela.morning: true,
    Bela.noon: false,
    Bela.night: false,
  };
  final Map<Bela, double> _belaUnits = <Bela, double>{
    Bela.morning: 1.0,
    Bela.noon: 1.0,
    Bela.night: 1.0,
  };

  // Step 4 — How to take (same vs per-bela)
  bool _separateRulesPerBela = false;
  MealTiming _sharedMeal = MealTiming.afterMeal;
  late final TextEditingController _sharedCustomMealCtrl;
  String _sharedInstruction = '';
  late final TextEditingController _sharedInstructionCtrl;
  final Map<Bela, MealTiming> _belaMeal = <Bela, MealTiming>{
    Bela.morning: MealTiming.afterBreakfast,
    Bela.noon: MealTiming.afterLunch,
    Bela.night: MealTiming.afterDinner,
  };
  final Map<Bela, String> _belaMealCustom = <Bela, String>{
    Bela.morning: '',
    Bela.noon: '',
    Bela.night: '',
  };
  final Map<Bela, String> _belaInstruction = <Bela, String>{
    Bela.morning: '',
    Bela.noon: '',
    Bela.night: '',
  };
  late final Map<Bela, TextEditingController> _belaMealCustomCtrls =
      <Bela, TextEditingController>{
    Bela.morning: TextEditingController(),
    Bela.noon: TextEditingController(),
    Bela.night: TextEditingController(),
  };
  late final Map<Bela, TextEditingController> _belaInstructionCtrls =
      <Bela, TextEditingController>{
    Bela.morning: TextEditingController(),
    Bela.noon: TextEditingController(),
    Bela.night: TextEditingController(),
  };

  // Step 5 — Alarm times (optional!) & optional stock/doctor metadata
  final Map<Bela, bool> _belaReminderOn = <Bela, bool>{
    Bela.morning: true,
    Bela.noon: true,
    Bela.night: true,
  };
  final Map<Bela, TimeOfDayKey> _belaAlarmTime = <Bela, TimeOfDayKey>{
    Bela.morning: Bela.morning.defaultAlarmTime, // 9:00 AM
    Bela.noon: Bela.noon.defaultAlarmTime, // 3:00 PM
    Bela.night: Bela.night.defaultAlarmTime, // 11:00 PM
  };
  late AlertPolicy _alertPolicy;
  bool _showMoreOptions = false;
  bool _trackStock = false;
  late final TextEditingController _stockOnHandCtrl;
  late final TextEditingController _stockLowCtrl;
  late final TextEditingController _doctorCtrl;
  late final TextEditingController _conditionCtrl;

  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final base = widget.initialMedicine;
    final today = widget.controller.today;
    final defaults = widget.controller.settings;

    _id = base?.id ?? IdGenerator.uuidV4();
    _createdAtMs = base?.createdAtMs ?? widget.controller.clock.nowMs();
    _pillShape = base?.pillShape ?? PillShape.tablet;
    _unitType = base?.effectiveUnitType ?? UnitType.defaultForShape(_pillShape);
    _unitTypeCustomized = base != null &&
        base.effectiveUnitType != UnitType.defaultForShape(_pillShape);
    _colorHex = base?.colorHex ?? AppColors.medicinePalette.first;
    _photoRelPath = base?.photoRelPath;
    _nameCtrl = TextEditingController(text: base?.name ?? '');
    _notesCtrl = TextEditingController(text: base?.notes ?? '');

    _recurrenceType = (base?.recurrenceType == RecurrenceType.everyNDays &&
            (base?.intervalDays ?? 2) <= 1)
        ? RecurrenceType.daily
        : (base?.recurrenceType ?? RecurrenceType.daily);
    final initInt = base?.intervalDays ?? 2;
    _intervalDays = initInt < 2 ? 2 : initInt;
    _weekdaysMask = (base?.weekdaysMask ?? 0) == 0
        ? WeekdayMask.bitFor(today.weekday)
        : base!.weekdaysMask;
    _cycleOnDays = base?.cycleOnDays ?? 21;
    _cycleOffDays = base?.cycleOffDays ?? 7;
    _monthlyDays = List<int>.of(base?.monthlyDays ?? <int>[1]);
    _clampMonthEnd = base?.clampMonthEnd ?? true;
    _startDate = base?.startDate ?? today;
    _anchorDate = base?.anchorDate ?? today;
    _showCustomAnchor = base != null && base.anchorDate != base.startDate;
    _endMode = base?.effectiveEndMode ?? CourseEndMode.never;
    _endDate = base?.endDate;
    _durationDaysCtrl = TextEditingController(
      text: base?.durationDays != null ? '${base!.durationDays}' : '14',
    );
    _totalQtyCtrl = TextEditingController(
      text: base?.totalQuantity != null
          ? formatUnitAmount(base!.totalQuantity!)
          : '10',
    );
    _useTaperPhases = base?.hasPhases ?? false;
    _phases = base?.hasPhases == true
        ? List<SchedulePhase>.of(base!.phases!)
        : <SchedulePhase>[
            SchedulePhase(
              durationDays: 7,
              slots: <DoseSlotConfig>[
                DoseSlotConfig(bela: Bela.morning, time: Bela.morning.defaultAlarmTime),
                DoseSlotConfig(bela: Bela.night, time: Bela.night.defaultAlarmTime),
              ],
            ),
            SchedulePhase(
              durationDays: 7,
              slots: <DoseSlotConfig>[
                DoseSlotConfig(bela: Bela.night, time: Bela.night.defaultAlarmTime),
              ],
            ),
          ];

    _sharedMeal = base?.mealTiming.neutralize() ?? MealTiming.afterMeal;
    _sharedCustomMealCtrl =
        TextEditingController(text: base?.mealTimingCustom ?? '');
    _sharedInstructionCtrl = TextEditingController();

    if (base != null) {
      _selectedBela.updateAll((_, _) => false);
      final slots = base.effectiveSlots;
      final seenBelas = <Bela>{};
      for (final s in slots) {
        final b = s.bela == Bela.custom ? Bela.inferFromTime(s.time) : s.bela;
        if (!seenBelas.add(b)) {
          // Preserve legacy extra same-bela slots instead of silently dropping them.
          _extraLegacySlots.add(s);
          continue;
        }
        _selectedBela[b] = true;
        _belaUnits[b] = s.units;
        _belaMeal[b] = s.mealTiming.coerceForBela(b);
        _belaMealCustom[b] = s.mealTimingCustom;
        _belaMealCustomCtrls[b]!.text = s.mealTimingCustom;
        _belaInstruction[b] = s.instruction;
        _belaInstructionCtrls[b]!.text = s.instruction;
        _belaReminderOn[b] = s.reminderEnabled;
        _belaAlarmTime[b] = s.time;
      }
      if (!_selectedBela.values.any((v) => v)) {
        _selectedBela[Bela.morning] = true;
      }
      final active = slots.map((s) => s.mealTiming).toSet();
      final activeInstr = slots.map((s) => s.instruction).toSet();
      if (slots.length > 1 && (active.length > 1 || activeInstr.length > 1)) {
        _separateRulesPerBela = true;
      } else if (slots.isNotEmpty) {
        _sharedMeal = slots.first.mealTiming.neutralize();
        _sharedCustomMealCtrl.text = slots.first.mealTimingCustom;
        _sharedInstruction = slots.first.instruction;
        _sharedInstructionCtrl.text = slots.first.instruction;
      }
    }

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

    _trackStock = base?.hasStockTracker ?? false;
    _stockOnHandCtrl = TextEditingController(
      text: base?.stockOnHand != null ? formatUnitAmount(base!.stockOnHand!) : '30',
    );
    _stockLowCtrl = TextEditingController(
      text: base?.stockLowThreshold != null
          ? formatUnitAmount(base!.stockLowThreshold!)
          : '5',
    );
    _doctorCtrl = TextEditingController(text: base?.prescribedBy ?? '');
    _conditionCtrl = TextEditingController(text: base?.conditionTag ?? '');
    _showMoreOptions = _trackStock ||
        (base?.prescribedBy.isNotEmpty ?? false) ||
        (base?.conditionTag.isNotEmpty ?? false);
  }

  @override
  void dispose() {
    _previewDebounce?.cancel();
    _nameCtrl.dispose();
    _notesCtrl.dispose();
    _durationDaysCtrl.dispose();
    _totalQtyCtrl.dispose();
    _sharedCustomMealCtrl.dispose();
    _sharedInstructionCtrl.dispose();
    for (final c in _belaMealCustomCtrls.values) {
      c.dispose();
    }
    for (final c in _belaInstructionCtrls.values) {
      c.dispose();
    }
    _stockOnHandCtrl.dispose();
    _stockLowCtrl.dispose();
    _doctorCtrl.dispose();
    _conditionCtrl.dispose();
    super.dispose();
  }

  void _markDirty() {
    _dirty = true;
  }

  void _schedulePreviewRebuild() {
    _markDirty();
    _previewDebounce?.cancel();
    _previewDebounce = Timer(const Duration(milliseconds: 160), () {
      if (mounted) setState(() {});
    });
  }

  static String _normalizeDigits(String raw) => raw
      .trim()
      .replaceAll('০', '0')
      .replaceAll('১', '1')
      .replaceAll('২', '2')
      .replaceAll('৩', '3')
      .replaceAll('৪', '4')
      .replaceAll('৫', '5')
      .replaceAll('৬', '6')
      .replaceAll('৭', '7')
      .replaceAll('৮', '8')
      .replaceAll('৯', '9');

  List<Bela> get _activeBelas =>
      <Bela>[Bela.morning, Bela.noon, Bela.night]
          .where((b) => _selectedBela[b] == true)
          .toList();

  double? get _parsedTotalQty {
    final v = double.tryParse(_normalizeDigits(_totalQtyCtrl.text));
    return (v != null && v.isFinite && v > 0) ? v : null;
  }

  int? get _parsedDurationDays {
    final v = int.tryParse(_normalizeDigits(_durationDaysCtrl.text));
    return (v != null && v >= 1 && v <= 1825) ? v : null;
  }

  double? _parseNonNegDouble(String raw) {
    final v = double.tryParse(_normalizeDigits(raw));
    return (v != null && v.isFinite && v >= 0) ? v : null;
  }

  List<DoseSlotConfig> _buildSlots() {
    final belas = _activeBelas.isEmpty ? <Bela>[Bela.morning] : _activeBelas;
    final list = <DoseSlotConfig>[];
    final useSeparate = belas.length > 1 && _separateRulesPerBela;
    for (final b in belas) {
      final meal = belas.length == 1
          ? _sharedMeal.coerceForBela(b)
          : (useSeparate
              ? (_belaMeal[b] ?? MealTiming.anytime).coerceForBela(b)
              : _sharedMeal.neutralize());
      final mealCustom = useSeparate
          ? (_belaMealCustom[b] ?? '')
          : InputValidator.sanitizeText(
              _sharedCustomMealCtrl.text,
              maxLength: InputValidator.maxMealCustomLength,
            );
      final instr = useSeparate
          ? (_belaInstruction[b] ?? '')
          : InputValidator.sanitizeText(
              _sharedInstructionCtrl.text.isNotEmpty
                  ? _sharedInstructionCtrl.text
                  : _sharedInstruction,
              maxLength: InputValidator.maxDosageLength,
            );
      list.add(
        DoseSlotConfig(
          bela: b,
          time: _belaAlarmTime[b] ?? b.defaultAlarmTime,
          reminderEnabled: _belaReminderOn[b] ?? true,
          units: _belaUnits[b] ?? 1.0,
          mealTiming: meal,
          mealTimingCustom: mealCustom,
          instruction: instr,
        ),
      );
    }
    list.addAll(_extraLegacySlots);
    return DoseSlotConfig.normalize(list);
  }

  Medicine _buildPreviewMedicine() {
    final slots = _buildSlots();
    final primarySlot = slots.first;
    final effectiveMode = _useTaperPhases ? CourseEndMode.never : _endMode;
    final keepStock =
        _trackStock && effectiveMode != CourseEndMode.quantity && !_useTaperPhases;

    return Medicine(
      id: _id,
      name: InputValidator.sanitizeText(
        _nameCtrl.text,
        maxLength: InputValidator.maxNameLength,
      ),
      // Keep canonical dosageLabel empty so UI/widgets always format dynamically in active locale.
      dosageLabel: '',
      unitType: _unitType,
      mealTiming: primarySlot.mealTiming,
      mealTimingCustom: primarySlot.mealTimingCustom,
      notes: InputValidator.sanitizeText(
        _notesCtrl.text,
        maxLength: InputValidator.maxNotesLength,
        allowNewlines: true,
      ),
      pillShape: _pillShape,
      colorHex: _colorHex,
      photoRelPath: _photoRelPath,
      recurrenceType: _recurrenceType,
      intervalDays: _recurrenceType == RecurrenceType.everyNDays
          ? (_intervalDays < 2 ? 2 : _intervalDays)
          : _intervalDays,
      weekdaysMask: _weekdaysMask,
      cycleOnDays: _recurrenceType == RecurrenceType.cycleOnOff ? _cycleOnDays : null,
      cycleOffDays:
          _recurrenceType == RecurrenceType.cycleOnOff ? _cycleOffDays : null,
      monthlyDays: _recurrenceType == RecurrenceType.monthlyDays
          ? (List<int>.of(_monthlyDays)..sort())
          : null,
      clampMonthEnd: _clampMonthEnd,
      anchorDate: _showCustomAnchor ? _anchorDate : _startDate,
      startDate: _startDate,
      endDate: effectiveMode == CourseEndMode.date ? _endDate : null,
      endMode: effectiveMode,
      durationDays:
          effectiveMode == CourseEndMode.durationDays ? _parsedDurationDays : null,
      totalQuantity:
          effectiveMode == CourseEndMode.quantity ? _parsedTotalQty : null,
      unitsPerDose: primarySlot.units,
      isPaused: widget.initialMedicine?.isPaused ?? false,
      pausedFrom: widget.initialMedicine?.pausedFrom,
      doseTimes: slots.map((s) => s.time).toList(),
      doseSlots: slots,
      phases: _useTaperPhases
          ? _phases
              .map(
                (ph) => SchedulePhase(
                  durationDays: ph.durationDays,
                  recurrenceType: ph.recurrenceType,
                  intervalDays: ph.intervalDays,
                  weekdaysMask: ph.weekdaysMask,
                  slots: ph.slots
                      .map(
                        (s) => s.copyWith(
                          mealTiming: s.mealTiming.coerceForBela(s.bela),
                        ),
                      )
                      .toList(),
                ),
              )
              .toList()
          : null,
      stockOnHand:
          keepStock ? _parseNonNegDouble(_stockOnHandCtrl.text) : null,
      stockLowThreshold:
          keepStock ? _parseNonNegDouble(_stockLowCtrl.text) : null,
      prescribedBy: InputValidator.sanitizeText(_doctorCtrl.text, maxLength: 60),
      conditionTag:
          InputValidator.sanitizeText(_conditionCtrl.text, maxLength: 40),
      alertPolicy: _alertPolicy,
      sortOrder: widget.initialMedicine?.sortOrder ??
          widget.controller.activeMedicines.length,
      createdAtMs: _createdAtMs,
      updatedAtMs: widget.controller.clock.nowMs(),
    );
  }

  String? _validateCurrentStep(int step) {
    final bn = widget.controller.l10n.isBangla;
    switch (step) {
      case 0:
        final err = InputValidator.validateMedicineName(_nameCtrl.text);
        if (err != null) {
          return bn ? 'ওষুধের নাম লিখুন।' : err;
        }
        return null;
      case 1:
        if (!_useTaperPhases) {
          if (_recurrenceType == RecurrenceType.everyNDays && _intervalDays < 2) {
            return bn
                ? 'দিন পর পর নিয়ম হলে কমপক্ষে 1 দিন দিন।'
                : 'Gap must be at least 1 day.';
          }
          if (_recurrenceType == RecurrenceType.monthlyDays &&
              _monthlyDays.isEmpty) {
            return bn
                ? 'মাসের অন্তত একটি তারিখ বেছে নিন।'
                : 'Pick at least one date of the month.';
          }
          if (_endMode == CourseEndMode.durationDays &&
              _parsedDurationDays == null) {
            return bn ? 'সঠিক দিনের সংখ্যা লিখুন।' : 'Enter a valid number of days.';
          }
          if (_endMode == CourseEndMode.quantity && _parsedTotalQty == null) {
            return bn
                ? 'মোট ওষুধের সঠিক সংখ্যা লিখুন।'
                : 'Enter a valid total amount (> 0).';
          }
          if (_endMode == CourseEndMode.date &&
              _endDate != null &&
              _endDate!.isBefore(_startDate)) {
            return bn
                ? 'শেষের তারিখ শুরুর আগে হতে পারবে না।'
                : 'End date cannot be before start date.';
          }
        }
        return null;
      case 2:
        if (!_useTaperPhases && _activeBelas.isEmpty) {
          return bn
              ? 'অন্তত একটি বেলা (সকাল / দুপুর / রাত) বেছে নিন।'
              : 'Pick at least one time of day (Morning, Noon, or Night).';
        }
        return null;
      case 4:
        // C5: Block duplicate alarm times across active belas or taper phase slots.
        if (_useTaperPhases) {
          for (final ph in _phases) {
            final seen = <TimeOfDayKey>{};
            for (final s in ph.slots) {
              if (!seen.add(s.time)) {
                return widget.controller.l10n.duplicateAlarmTime;
              }
            }
          }
        } else {
          final seen = <TimeOfDayKey>{};
          for (final b in _activeBelas) {
            final t = _belaAlarmTime[b] ?? b.defaultAlarmTime;
            if (!seen.add(t)) {
              return widget.controller.l10n.duplicateAlarmTime;
            }
          }
          if (_trackStock && _endMode != CourseEndMode.quantity) {
            if (_parseNonNegDouble(_stockOnHandCtrl.text) == null ||
                _parseNonNegDouble(_stockLowCtrl.text) == null) {
              return bn
                  ? 'স্টকের সঠিক সংখ্যা লিখুন।'
                  : 'Enter valid stock numbers (0 or higher).';
            }
          }
        }
        return null;
      default:
        return null;
    }
  }

  void _showError(String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(duration: const Duration(seconds: 2), content: Text(msg)),
      );
  }

  void _goNext() {
    final err = _validateCurrentStep(_step);
    if (err != null) {
      _showError(err);
      return;
    }
    if (_step == 1 && _useTaperPhases) {
      // Skip Steps 3-4 when multi-step taper defines per-phase slots directly in Step 2.
      setState(() => _step = 4);
      return;
    }
    if (_step < _totalSteps - 1) {
      setState(() => _step++);
    }
  }

  Future<bool> _confirmDiscard() async {
    if (!_dirty) return true;
    final l10n = widget.controller.l10n;
    return showConfirmDialog(
      context,
      title: l10n.discardTitle,
      message: l10n.discardMessage,
      confirmLabel: l10n.discard,
      cancelLabel: l10n.keepEditing,
      destructive: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = AppColors.of(context);
    final l10n = widget.controller.l10n;
    final bn = l10n.isBangla;

    final stepTitles = bn
        ? const <String>['ধরন ও নাম', 'দিন ও মেয়াদ', 'কোন বেলা', 'নিয়ম', 'অ্যালার্ম']
        : const <String>['Type', 'Days', 'Time of Day', 'How to Take', 'Alarms'];

    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final ok = await _confirmDiscard();
        if (ok && context.mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
      appBar: AppBar(
        title: Text(widget.isNew ? l10n.addMedicine : l10n.editMedicine),
        actions: <Widget>[
          if (!widget.isNew)
            IconButton(
              onPressed: _archiveMedicine,
              icon: Icon(LucideIcons.archive, color: p.red),
              tooltip: l10n.archiveAction,
            ),
        ],
      ),
      body: Column(
        children: <Widget>[
          // Calm step indicator (tap any step when editing existing medicine!)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: List<Widget>.generate(_totalSteps, (i) {
                    final active = i == _step;
                    final done = i < _step;
                    final disabledInTaper = _useTaperPhases && (i == 2 || i == 3);
                    return Expanded(
                      child: InkWell(
                        onTap: () {
                          if (disabledInTaper) return;
                          if (!widget.isNew || i <= _step) {
                            setState(() => _step = i);
                          }
                        },
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          height: 48,
                          alignment: Alignment.center,
                          padding: const EdgeInsets.symmetric(horizontal: 2.5),
                          child: Container(
                            height: 6,
                            decoration: BoxDecoration(
                              color: disabledInTaper
                                  ? p.border
                                  : (active
                                      ? p.teal
                                      : (done ? p.emerald : p.surfaceMuted)),
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
                const SizedBox(height: 8),
                Text(
                  bn
                      ? 'ধাপ ${_step + 1}/$_totalSteps — ${stepTitles[_step]}'
                      : 'Step ${_step + 1} of $_totalSteps — ${stepTitles[_step]}',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: p.tealDark,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              key: ValueKey<int>(_step),
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 28),
              children: <Widget>[
                if (_step == 0) _buildStep1TypeAndName(p, bn),
                if (_step == 1) _buildStep2DaysAndDuration(p, bn),
                if (_step == 2) _buildStep3BelaAndAmount(p, bn),
                if (_step == 3) _buildStep4HowToTake(p, bn),
                if (_step == 4) _buildStep5AlarmsAndReview(p, bn),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
          child: Row(
            children: <Widget>[
              if (_step > 0) ...<Widget>[
                OutlinedButton.icon(
                  onPressed: () => setState(() {
                    if (_step == 4 && _useTaperPhases) {
                      _step = 1;
                    } else {
                      _step--;
                    }
                  }),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 52),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                  ),
                  icon: const Icon(LucideIcons.arrowLeft, size: 19),
                  label: Text(bn ? 'পিছনে' : 'Back'),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: FilledButton.icon(
                  onPressed: _saving
                      ? null
                      : (_step < _totalSteps - 1 ? _goNext : _save),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                  ),
                  icon: Icon(
                    _step < _totalSteps - 1
                        ? LucideIcons.arrowRight
                        : LucideIcons.check,
                  ),
                  label: Text(
                    _saving
                        ? (bn ? 'সেভ হচ্ছে...' : 'Saving...')
                        : (_step < _totalSteps - 1
                            ? (bn ? 'পরের ধাপ' : 'Next')
                            : (widget.isNew ? l10n.saveMedicine : l10n.saveChanges)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
    );
  }

  Widget _buildStep1TypeAndName(AppPalette p, bool bn) {
    final l10n = widget.controller.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _StepHeading(
          title: bn ? 'এটি কী ধরনের ওষুধ?' : 'What type of medicine is this?',
          subtitle: bn
              ? 'ধরন বেছে নিলে পরের ধাপগুলো সেই অনুযায়ী সহজভাবে সাজবে।'
              : 'Picking the type tailors units and instructions automatically.',
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: PillShape.values.map((s) {
            final selected = _pillShape == s;
            return InkWell(
              onTap: () => setState(() {
                _markDirty();
                _pillShape = s;
                if (!_unitTypeCustomized) {
                  _unitType = UnitType.defaultForShape(s);
                }
              }),
              borderRadius: BorderRadius.circular(18),
              child: Container(
                width: (MediaQuery.of(context).size.width - 50) / 2,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                decoration: BoxDecoration(
                  color: selected ? p.tealSoft : p.surface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: selected ? p.teal : p.border,
                    width: selected ? 1.8 : 1,
                  ),
                ),
                child: Row(
                  children: <Widget>[
                    Icon(
                      PillBadge.iconForShape(s),
                      color: selected ? p.tealDark : p.inkSecondary,
                      size: 24,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        l10n.pillShapeLabel(s),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                          color: selected ? p.tealDark : p.ink,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 18),
        _Card(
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
                        size: 64,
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
                          child: Icon(
                            LucideIcons.camera,
                            size: 13,
                            color: Theme.of(context).brightness == Brightness.dark
                                ? BrandColors.navy
                                : Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _nameCtrl,
                    textCapitalization: TextCapitalization.words,
                    onChanged: (_) => _markDirty(),
                    decoration: InputDecoration(
                      labelText: bn ? 'ওষুধের নাম *' : 'Medicine name *',
                      hintText: bn ? 'যেমন: ভিটামিন D' : 'e.g., Vitamin D',
                    ),
                  ),
                ),
              ],
            ),
            if (_photoRelPath != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => setState(() => _photoRelPath = null),
                  icon: const Icon(LucideIcons.x, size: 16),
                  label: Text(bn ? 'ছবি সরান' : 'Remove photo'),
                ),
              ),
            const SizedBox(height: 14),
            Text(
              bn ? 'ক্যালেন্ডারের রঙ' : 'Calendar dot color',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: AppColors.medicinePalette.map((hex) {
                final selected = _colorHex == hex;
                return Semantics(
                  button: true,
                  selected: selected,
                  label: 'Color ${hex.toRadixString(16)}',
                  child: InkWell(
                    onTap: () => setState(() {
                      _markDirty();
                      _colorHex = hex;
                    }),
                    customBorder: const CircleBorder(),
                    child: SizedBox(
                      width: 48,
                      height: 48,
                      child: Center(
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
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _notesCtrl,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: bn ? 'ছোট নোট (ঐচ্ছিক)' : 'Short note (optional)',
                hintText: bn
                    ? 'যেমন: নীল পাতা, বেশি পানি দিয়ে খাবেন'
                    : 'e.g., Blue strip, take with plenty of water',
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildStep2DaysAndDuration(AppPalette p, bool bn) {
    final l10n = widget.controller.l10n;
    final today = widget.controller.today;
    final previewMed = _buildPreviewMedicine();
    final qtyProj = previewMed.isQuantityCourse
        ? ScheduleEngine.projectQuantityCourse(
            medicine: previewMed,
            overrides: widget.isNew ? const [] : widget.controller.overrides,
            latestLogByKey: widget.isNew
                ? const {}
                : ScheduleEngine.indexLatestLogs(widget.controller.logs),
          )
        : null;
    final staticEnd = previewMed.effectiveStaticEndDate;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _StepHeading(
          title: bn ? 'কোন কোন দিন খেতে হবে?' : 'Which days should it be taken?',
          subtitle: bn
              ? 'সহজ নিয়ম বেছে নিন — নিচে শুরুর তারিখ ও মেয়াদ ঠিক করুন।'
              : 'Pick the repeating pattern, start date, and how long it runs.',
        ),
        const SizedBox(height: 14),
        if (!_useTaperPhases)
          _Card(
            children: <Widget>[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <RecurrenceType>[
                  RecurrenceType.daily,
                  RecurrenceType.everyNDays,
                  RecurrenceType.specificWeekdays,
                  RecurrenceType.cycleOnOff,
                  RecurrenceType.monthlyDays,
                ].map((rt) {
                  final label = switch (rt) {
                    RecurrenceType.daily => bn ? 'প্রতিদিন' : 'Every day',
                    RecurrenceType.everyNDays => bn ? 'দিন পর পর' : 'Every N days',
                    RecurrenceType.specificWeekdays =>
                      bn ? 'বার অনুযায়ী' : 'Weekdays',
                    RecurrenceType.cycleOnOff =>
                      bn ? 'কয়দিন পর বিরতি' : 'On/Off cycle',
                    RecurrenceType.monthlyDays =>
                      bn ? 'মাসের তারিখ' : 'Monthly',
                  };
                  return ChoiceChip(
                    label: Text(label),
                    selected: _recurrenceType == rt,
                    selectedColor: p.tealSoft,
                    onSelected: (_) => setState(() {
                      _recurrenceType = rt;
                      if (rt == RecurrenceType.everyNDays && _intervalDays < 2) {
                        _intervalDays = 2;
                      }
                    }),
                  );
                }).toList(),
              ),
              if (_recurrenceType == RecurrenceType.everyNDays) ...<Widget>[
                const SizedBox(height: 14),
                Builder(
                  builder: (_) {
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
                              icon: const Icon(LucideIcons.minus),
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
                              icon: const Icon(LucideIcons.plus),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: <int>[1, 2, 3, 6].map((gap) {
                            return ChoiceChip(
                              label: Text(
                                bn
                                    ? '$gap দিন পর পর'
                                    : (gap == 1 ? '1 day gap' : '$gap days gap'),
                              ),
                              selected: _intervalDays == gap + 1,
                              selectedColor: p.tealSoft,
                              onSelected: (_) =>
                                  setState(() => _intervalDays = gap + 1),
                            );
                          }).toList(),
                        ),
                      ],
                    );
                  },
                ),
              ],
              if (_recurrenceType == RecurrenceType.specificWeekdays) ...<Widget>[
                const SizedBox(height: 14),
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
                    return FilterChip(
                      label: Text(l10n.weekdayShort(wd)),
                      selected: WeekdayMask.matches(_weekdaysMask, wd),
                      selectedColor: p.tealSoft,
                      onSelected: (_) {
                        final next = WeekdayMask.toggle(_weekdaysMask, wd);
                        if (next != 0) setState(() => _weekdaysMask = next);
                      },
                    );
                  }).toList(),
                ),
              ],
              if (_recurrenceType == RecurrenceType.cycleOnOff) ...<Widget>[
                const SizedBox(height: 14),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: _MiniStepper(
                        label: bn ? 'টানা খাবেন (দিন)' : 'Days ON',
                        value: _cycleOnDays,
                        min: 1,
                        max: 365,
                        onChanged: (v) => setState(() => _cycleOnDays = v),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _MiniStepper(
                        label: bn ? 'বিরতি (দিন)' : 'Days OFF',
                        value: _cycleOffDays,
                        min: 1,
                        max: 365,
                        onChanged: (v) => setState(() => _cycleOffDays = v),
                      ),
                    ),
                  ],
                ),
              ],
              if (_recurrenceType == RecurrenceType.monthlyDays) ...<Widget>[
                const SizedBox(height: 12),
                Text(
                  bn ? 'মাসের যে যে তারিখে খাবেন:' : 'Pick dates of every month:',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: List<Widget>.generate(31, (i) {
                    final day = i + 1;
                    final selected = _monthlyDays.contains(day);
                    return FilterChip(
                      label: Text('$day'),
                      selected: selected,
                      selectedColor: p.tealSoft,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => setState(() {
                        if (selected && _monthlyDays.length > 1) {
                          _monthlyDays.remove(day);
                        } else if (!selected) {
                          _monthlyDays.add(day);
                        }
                      }),
                    );
                  }),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    bn
                        ? 'ছোট মাসে শেষ দিনে নিন (যেমন 31 → 28/30)'
                        : 'Use last day on short months (31 → Feb 28)',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  value: _clampMonthEnd,
                  onChanged: (v) => setState(() => _clampMonthEnd = v),
                ),
              ],
              if (_recurrenceType == RecurrenceType.everyNDays ||
                  _recurrenceType == RecurrenceType.cycleOnOff) ...<Widget>[
                const SizedBox(height: 10),
                if (!_showCustomAnchor)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => setState(() {
                        _showCustomAnchor = true;
                        _anchorDate = _startDate;
                      }),
                      icon: const Icon(LucideIcons.slidersHorizontal, size: 17),
                      label: Text(
                        bn
                            ? 'আগেই শুরু হয়ে থাকলে পরের খাওয়ার দিন দিন'
                            : 'Already started earlier? Pick next TAKE day',
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  )
                else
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
                              : 'Sets the ON/OFF rhythm without marking earlier days as Missed.',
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
                            );
                            if (picked != null) {
                              setState(() =>
                                  _anchorDate = DateKey.fromDateTime(picked));
                            }
                          },
                          icon: const Icon(LucideIcons.calendar),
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
                              bn
                                  ? 'শুরুর তারিখের সাথে মিলিয়ে নিন'
                                  : 'Sync with Start date',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ],
          ),
        const SizedBox(height: 14),
        _Card(
          children: <Widget>[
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
                    if (_endDate != null && _endDate!.isBefore(_startDate)) {
                      _endDate = null;
                    }
                  });
                }
              },
              icon: const Icon(LucideIcons.play, size: 19),
              label: Text(
                bn
                    ? 'শুরুর তারিখ: ${l10n.shortDateWithDay(_startDate)}'
                    : 'Start date: ${l10n.shortDateWithDay(_startDate)}',
              ),
            ),
            if (!_useTaperPhases) ...<Widget>[
              const SizedBox(height: 14),
              Text(
                bn ? 'কবে শেষ হবে?' : 'How long should this run?',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: CourseEndMode.values.map((m) {
                  final lbl = switch (m) {
                    CourseEndMode.never => l10n.endModeNever,
                    CourseEndMode.durationDays => l10n.endModeDurationDays,
                    CourseEndMode.date => l10n.endModeDate,
                    CourseEndMode.quantity => l10n.endModeQuantity,
                  };
                  return ChoiceChip(
                    label: Text(lbl),
                    selected: _endMode == m,
                    selectedColor: p.tealSoft,
                    onSelected: (_) => setState(() {
                      _endMode = m;
                      if (m == CourseEndMode.date && _endDate == null) {
                        _endDate = _startDate.addDays(30);
                      }
                    }),
                  );
                }).toList(),
              ),
              if (_endMode == CourseEndMode.durationDays) ...<Widget>[
                const SizedBox(height: 12),
                TextField(
                  controller: _durationDaysCtrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: bn ? 'মোট কত দিন?' : 'Number of days',
                    hintText: '14',
                  ),
                  onChanged: (_) => _schedulePreviewRebuild(),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: <int>[3, 5, 7, 14, 30].map((d) {
                    return ActionChip(
                      label: Text(bn ? '$d দিন' : '${d}d'),
                      onPressed: () => setState(() => _durationDaysCtrl.text = '$d'),
                    );
                  }).toList(),
                ),
                if (staticEnd != null) ...<Widget>[
                  const SizedBox(height: 8),
                  _PreviewHint(
                    text: bn
                        ? 'শেষ হবে: ${l10n.shortDateWithDay(staticEnd)}'
                        : 'Ends on ${l10n.shortDateWithDay(staticEnd)}',
                  ),
                ],
              ],
              if (_endMode == CourseEndMode.date) ...<Widget>[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate:
                          (_endDate ?? _startDate.addDays(30)).toLocalDateTime(),
                      firstDate: _startDate.toLocalDateTime(),
                      lastDate: today.addDays(1825).toLocalDateTime(),
                    );
                    if (picked != null) {
                      setState(() => _endDate = DateKey.fromDateTime(picked));
                    }
                  },
                  icon: const Icon(LucideIcons.circleStop, size: 18),
                  label: Text(
                    _endDate == null
                        ? (bn ? 'শেষের তারিখ বেছে নিন' : 'Pick end date')
                        : (bn
                            ? 'শেষের তারিখ: ${l10n.shortDateWithDay(_endDate!)}'
                            : 'End date: ${l10n.shortDateWithDay(_endDate!)}'),
                  ),
                ),
              ],
              if (_endMode == CourseEndMode.quantity) ...<Widget>[
                const SizedBox(height: 12),
                TextField(
                  controller: _totalQtyCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: bn
                        ? 'মোট কয়টি ${l10n.unitLabel(_unitType)}?'
                        : 'Total ${l10n.unitLabel(_unitType)} to finish',
                    hintText: '10',
                  ),
                  onChanged: (_) => _schedulePreviewRebuild(),
                ),
                const SizedBox(height: 8),
                _PreviewHint(
                  text: qtyProj?.projectedEndDate != null
                      ? (bn
                          ? 'আনুমানিক শেষ: ${l10n.shortDateWithDay(qtyProj!.projectedEndDate!)} (${qtyProj.plannedDosesCount} বার)'
                          : 'Ends around ${l10n.shortDateWithDay(qtyProj!.projectedEndDate!)} (${qtyProj.plannedDosesCount} doses)')
                      : (bn
                          ? 'সঠিক সংখ্যা লিখুন (যেমন: 10 বা 15)'
                          : 'Enter a valid amount (e.g., 10)'),
                ),
              ],
            ],
            const Divider(height: 24),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                bn
                    ? 'ধাপে ধাপে নিয়ম (ডোজ কমানো/বাড়ানো)'
                    : 'Multi-step taper schedule',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              subtitle: Text(
                bn
                    ? 'যেমন: প্রথম 7 দিন 3 বেলা, পরে 7 দিন 1 বেলা'
                    : 'e.g., 3×/day for 7 days, then 1×/day for 7 days',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              value: _useTaperPhases,
              onChanged: (v) => setState(() => _useTaperPhases = v),
            ),
            if (_useTaperPhases) ..._buildTaperPhaseCards(p, bn),
          ],
        ),
        const SizedBox(height: 12),
        // Live 14-day schedule preview directly alongside recurrence & duration controls.
        _build14DayPreviewCard(p, bn, l10n, today, previewMed, qtyProj),
      ],
    );
  }

  Widget _build14DayPreviewCard(
    AppPalette p,
    bool bn,
    dynamic l10n,
    DateKey today,
    Medicine previewMed,
    QuantityCourseProjection? qtyProj,
  ) {
    final previewDays = List<DateKey>.generate(14, (i) => today.addDays(i));
    return _Card(
      children: <Widget>[
        Text(
          bn
              ? 'আগামী 14 দিনের তালিকা (✓ = খাবেন, — = বিরতি)'
              : '14-Day Preview (✓ = TAKE, — = REST)',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 66 *
              MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.45),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: previewDays.length,
            separatorBuilder: (_, _) => const SizedBox(width: 6),
            itemBuilder: (_, i) {
              final d = previewDays[i];
              final take = qtyProj != null
                  ? previewMed.effectiveSlots
                      .any((s) => qtyProj.unitsFor(d, s.time) != null)
                  : ScheduleEngine.matchesBaseRecurrence(previewMed, d);
              return Container(
                width: 48,
                decoration: BoxDecoration(
                  color: take ? p.tealSoft : p.slateSoft,
                  borderRadius: BorderRadius.circular(12),
                  border:
                      d == today ? Border.all(color: p.teal, width: 1.5) : null,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Text(
                      l10n.weekdayCompact2(d.weekday) as String,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: p.inkMuted,
                      ),
                    ),
                    Text(
                      '${d.day}',
                      style: TextStyle(
                        fontSize: 13.5,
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
      ],
    );
  }

  List<Widget> _buildTaperPhaseCards(AppPalette p, bool bn) {
    final l10n = widget.controller.l10n;
    final isOral = _pillShape.isOral;
    final suggestions = l10n.instructionsForShape(_pillShape);

    void updateSlot(
      int phaseIdx,
      Bela bela,
      DoseSlotConfig Function(DoseSlotConfig s) transform,
    ) {
      setState(() {
        _markDirty();
        final ph = _phases[phaseIdx];
        final updated = ph.slots
            .map((s) => s.bela == bela ? transform(s) : s)
            .toList();
        _phases[phaseIdx] = SchedulePhase(
          durationDays: ph.durationDays,
          recurrenceType: ph.recurrenceType,
          intervalDays: ph.intervalDays,
          weekdaysMask: ph.weekdaysMask,
          slots: updated,
        );
      });
    }

    void mutateSlotSilent(
      int phaseIdx,
      Bela bela,
      DoseSlotConfig Function(DoseSlotConfig s) transform,
    ) {
      _markDirty();
      final ph = _phases[phaseIdx];
      final updated = ph.slots
          .map((s) => s.bela == bela ? transform(s) : s)
          .toList();
      _phases[phaseIdx] = SchedulePhase(
        durationDays: ph.durationDays,
        recurrenceType: ph.recurrenceType,
        intervalDays: ph.intervalDays,
        weekdaysMask: ph.weekdaysMask,
        slots: updated,
      );
    }

    return <Widget>[
      for (var i = 0; i < _phases.length; i++) ...<Widget>[
        const SizedBox(height: 10),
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
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      bn ? 'ধাপ ${i + 1}' : 'Step ${i + 1}',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  if (_phases.length > 1)
                    IconButton(
                      onPressed: () => setState(() {
                        _markDirty();
                        _phases.removeAt(i);
                        final rebuilt = <int, Map<Bela, DoseSlotConfig>>{};
                        _phaseSlotCache.forEach((k, v) {
                          if (k < i) {
                            rebuilt[k] = v;
                          } else if (k > i) {
                            rebuilt[k - 1] = v;
                          }
                        });
                        _phaseSlotCache
                          ..clear()
                          ..addAll(rebuilt);
                      }),
                      icon: Icon(LucideIcons.trash2, color: p.red, size: 20),
                    ),
                ],
              ),
              _MiniStepper(
                label: bn ? 'কত দিন চলবে' : 'Days in this step',
                value: _phases[i].durationDays,
                min: 1,
                max: 180,
                onChanged: (v) => setState(() {
                  _markDirty();
                  _phases[i] = SchedulePhase(
                    durationDays: v,
                    recurrenceType: _phases[i].recurrenceType,
                    intervalDays: _phases[i].intervalDays,
                    weekdaysMask: _phases[i].weekdaysMask,
                    slots: _phases[i].slots,
                  );
                }),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: <Bela>[Bela.morning, Bela.noon, Bela.night].map((b) {
                  final existing = _phases[i]
                      .slots
                      .where((s) => s.bela == b)
                      .firstOrNull;
                  final has = existing != null;
                  return FilterChip(
                    label: Text(l10n.belaLabel(b)),
                    selected: has,
                    selectedColor: p.tealSoft,
                    onSelected: (_) => setState(() {
                      _markDirty();
                      final cache = _phaseSlotCache.putIfAbsent(
                        i,
                        () => <Bela, DoseSlotConfig>{},
                      );
                      final nextSlots = List<DoseSlotConfig>.of(_phases[i].slots);
                      if (has && nextSlots.length > 1) {
                        // Cache full slot config (time, reminderEnabled, units, mealTiming, instruction)
                        // so re-enabling restores user edits cleanly.
                        cache[b] = existing;
                        nextSlots.removeWhere((s) => s.bela == b);
                      } else if (!has) {
                        nextSlots.add(
                          cache[b] ??
                              DoseSlotConfig(
                                bela: b,
                                time: _belaAlarmTime[b] ?? b.defaultAlarmTime,
                                reminderEnabled: _belaReminderOn[b] ?? true,
                                units: _belaUnits[b] ?? 1.0,
                                mealTiming: _belaMeal[b] ?? _sharedMeal.coerceForBela(b),
                                instruction: _belaInstruction[b] ?? '',
                              ),
                        );
                      }
                      _phases[i] = SchedulePhase(
                        durationDays: _phases[i].durationDays,
                        recurrenceType: _phases[i].recurrenceType,
                        intervalDays: _phases[i].intervalDays,
                        weekdaysMask: _phases[i].weekdaysMask,
                        slots: DoseSlotConfig.normalize(nextSlots),
                      );
                    }),
                  );
                }).toList(),
              ),
              const SizedBox(height: 6),
              for (final slot in _phases[i].slots)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              '${l10n.belaLabel(slot.bela)} • ${formatUnitAmount(slot.units)} ${l10n.unitLabel(_unitType)}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                          IconButton.outlined(
                            onPressed: slot.units > 0.5
                                ? () => updateSlot(i, slot.bela, (s) {
                                      final nextU = ((s.units - 0.5) * 1000).round() / 1000.0;
                                      return s.copyWith(units: nextU < 0.5 ? 0.5 : nextU);
                                    })
                                : null,
                            style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
                            icon: const Icon(LucideIcons.minus, size: 14),
                          ),
                          const SizedBox(width: 4),
                          IconButton.outlined(
                            onPressed: slot.units < 100
                                ? () => updateSlot(i, slot.bela, (s) {
                                      return s.copyWith(
                                        units: ((s.units + 0.5) * 1000).round() / 1000.0,
                                      );
                                    })
                                : null,
                            style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
                            icon: const Icon(LucideIcons.plus, size: 14),
                          ),
                          TextButton(
                            onPressed: () async {
                              final picked = await showTimePicker(
                                context: context,
                                initialTime: TimeOfDay(
                                  hour: slot.time.hour,
                                  minute: slot.time.minute,
                                ),
                              );
                              if (picked != null && mounted) {
                                updateSlot(
                                  i,
                                  slot.bela,
                                  (s) => s.copyWith(
                                    time: TimeOfDayKey(picked.hour, picked.minute),
                                  ),
                                );
                              }
                            },
                            child: Text(slot.time.format12h()),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      if (isOral) ...<Widget>[
                        _MealSelector(
                          value: slot.mealTiming.coerceForBela(slot.bela),
                          options: MealTiming.optionsForBela(slot.bela),
                          l10n: l10n,
                          onChanged: (m) => updateSlot(
                            i,
                            slot.bela,
                            (s) => s.copyWith(
                              mealTiming: m,
                              mealTimingCustom:
                                  m == MealTiming.custom ? s.mealTimingCustom : '',
                            ),
                          ),
                        ),
                        if (slot.mealTiming.coerceForBela(slot.bela) ==
                            MealTiming.custom) ...<Widget>[
                          const SizedBox(height: 8),
                          TextFormField(
                            key: ValueKey<String>('taper_meal_${i}_${slot.bela.name}'),
                            initialValue: slot.mealTimingCustom,
                            decoration: InputDecoration(
                              isDense: true,
                              labelText: bn ? 'নিজের মতো লিখুন' : 'Custom instruction',
                            ),
                            onChanged: (v) => mutateSlotSilent(
                              i,
                              slot.bela,
                              (s) => s.copyWith(
                                mealTimingCustom: InputValidator.sanitizeText(
                                  v,
                                  maxLength: InputValidator.maxMealCustomLength,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ] else ...<Widget>[
                        if (suggestions.isNotEmpty) ...<Widget>[
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: suggestions.map((txt) {
                              return ChoiceChip(
                                label: Text(txt),
                                selected: slot.instruction == txt,
                                selectedColor: p.tealSoft,
                                onSelected: (_) {
                                  _taperChipRev++;
                                  updateSlot(
                                    i,
                                    slot.bela,
                                    (s) => s.copyWith(instruction: txt),
                                  );
                                },
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 8),
                        ],
                        TextFormField(
                          key: ValueKey<String>(
                            'taper_instr_${i}_${slot.bela.name}_$_taperChipRev',
                          ),
                          initialValue: slot.instruction,
                          decoration: InputDecoration(
                            isDense: true,
                            labelText:
                                bn ? 'নির্দেশনা (ঐচ্ছিক)' : 'Instruction (optional)',
                          ),
                          onChanged: (v) => mutateSlotSilent(
                            i,
                            slot.bela,
                            (s) => s.copyWith(
                              instruction: InputValidator.sanitizeText(
                                v,
                                maxLength: InputValidator.maxDosageLength,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: () => setState(() {
          _markDirty();
          _phases.add(
            SchedulePhase(
              durationDays: 7,
              slots: <DoseSlotConfig>[
                DoseSlotConfig(bela: Bela.night, time: Bela.night.defaultAlarmTime),
              ],
            ),
          );
        }),
        icon: const Icon(LucideIcons.plus),
        label: Text(bn ? 'পরের ধাপ যোগ করুন' : 'Add next step'),
      ),
    ];
  }

  Widget _buildStep3BelaAndAmount(AppPalette p, bool bn) {
    final l10n = widget.controller.l10n;
    final unitText = l10n.unitLabel(_unitType);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _StepHeading(
          title: bn ? 'দিনে কোন বেলা খেতে হবে?' : 'Which part of the day?',
          subtitle: bn
              ? 'সকাল, দুপুর বা রাত বেছে নিন। অ্যালার্মের সময় পরের ধাপে ঠিক করবেন।'
              : 'Pick Morning, Noon, or Night. Optional alarm times come next.',
        ),
        const SizedBox(height: 14),
        for (final b in <Bela>[Bela.morning, Bela.noon, Bela.night]) ...<Widget>[
          _BelaCard(
            bela: b,
            label: l10n.belaLabel(b),
            icon: switch (b) {
              Bela.morning => LucideIcons.sunrise,
              Bela.noon => LucideIcons.sun,
              Bela.night => LucideIcons.moon,
              Bela.custom => LucideIcons.alarmClock,
            },
            selected: _selectedBela[b] == true,
            units: _belaUnits[b] ?? 1.0,
            unitLabel: unitText,
            onToggle: () => setState(() {
              _selectedBela[b] = !(_selectedBela[b] ?? false);
              final remaining = _activeBelas;
              if (remaining.length == 1 && _separateRulesPerBela) {
                final only = remaining.single;
                _sharedMeal = (_belaMeal[only] ?? _sharedMeal).neutralize();
                _sharedCustomMealCtrl.text =
                    _belaMealCustom[only] ?? _sharedCustomMealCtrl.text;
                _sharedInstruction =
                    _belaInstruction[only] ?? _sharedInstruction;
                _sharedInstructionCtrl.text = _sharedInstruction;
                _separateRulesPerBela = false;
              }
            }),
            onChangeUnits: (v) => setState(() => _belaUnits[b] = v),
            amountCaption: bn ? 'পরিমাণ' : 'Amount',
          ),
          const SizedBox(height: 10),
        ],
        const SizedBox(height: 6),
        _Card(
          children: <Widget>[
            DropdownButtonFormField<UnitType>(
              initialValue: _unitType,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: bn ? 'একক (বদলাতে চাইলে)' : 'Unit (optional override)',
              ),
              items: UnitType.values
                  .map(
                    (u) => DropdownMenuItem<UnitType>(
                      value: u,
                      child: Text(
                        l10n.unitLabel(u),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) {
                  setState(() {
                    _markDirty();
                    _unitType = v;
                    _unitTypeCustomized = true;
                  });
                }
              },
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildStep4HowToTake(AppPalette p, bool bn) {
    final l10n = widget.controller.l10n;
    final belas = _activeBelas.isEmpty ? <Bela>[Bela.morning] : _activeBelas;
    final isOral = _pillShape.isOral;
    final suggestions = l10n.instructionsForShape(_pillShape);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _StepHeading(
          title: isOral
              ? (bn ? 'খাবারের আগে না পরে?' : 'When with food?')
              : (bn ? 'ব্যবহারের নিয়ম' : 'How to use'),
          subtitle: bn
              ? 'সব বেলার জন্য একবারেই ঠিক করুন, অথবা চাইলে প্রতি বেলায় আলাদা নিয়ম দিন।'
              : 'Set one rule for all selected times, or customize each separately.',
        ),
        const SizedBox(height: 14),
        if (belas.length > 1) ...<Widget>[
          SegmentedButton<bool>(
            segments: <ButtonSegment<bool>>[
              ButtonSegment<bool>(
                value: false,
                label: Text(bn ? 'সব বেলায় একই' : 'Same for all'),
              ),
              ButtonSegment<bool>(
                value: true,
                label: Text(bn ? 'আলাদা নিয়ম' : 'Per bela'),
              ),
            ],
            selected: <bool>{_separateRulesPerBela},
            onSelectionChanged: (sel) => setState(() {
              final nextSeparate = sel.first;
              if (nextSeparate == _separateRulesPerBela) return;
              if (nextSeparate) {
                for (final b in belas) {
                  _belaMeal[b] = _sharedMeal.coerceForBela(b);
                }
              } else {
                _sharedMeal =
                    (_belaMeal[belas.first] ?? _sharedMeal).neutralize();
              }
              _separateRulesPerBela = nextSeparate;
            }),
          ),
          const SizedBox(height: 14),
        ],
        if (belas.length == 1 || !_separateRulesPerBela)
          _Card(
            children: <Widget>[
              if (isOral) ...<Widget>[
                _MealSelector(
                  value: belas.length == 1
                      ? _sharedMeal.coerceForBela(belas.single)
                      : _sharedMeal.neutralize(),
                  options: belas.length == 1
                      ? MealTiming.optionsForBela(belas.single)
                      : MealTiming.sharedOptions,
                  l10n: l10n,
                  onChanged: (m) => setState(() => _sharedMeal = m),
                ),
                if (_sharedMeal == MealTiming.custom) ...<Widget>[
                  const SizedBox(height: 10),
                  TextField(
                    controller: _sharedCustomMealCtrl,
                    decoration: InputDecoration(
                      labelText: bn ? 'নিজের মতো লিখুন' : 'Custom instruction',
                      hintText: bn
                          ? 'যেমন: হালকা গরম দুধের সাথে'
                          : 'e.g., With warm milk',
                    ),
                  ),
                ],
              ] else ...<Widget>[
                if (suggestions.isNotEmpty) ...<Widget>[
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: suggestions.map((txt) {
                      return ChoiceChip(
                        label: Text(txt),
                        selected: _sharedInstruction == txt,
                        selectedColor: p.tealSoft,
                        onSelected: (_) => setState(() {
                          _sharedInstruction = txt;
                          _sharedInstructionCtrl.text = txt;
                        }),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                ],
                TextField(
                  controller: _sharedInstructionCtrl,
                  decoration: InputDecoration(
                    labelText: bn ? 'নির্দেশনা (ঐচ্ছিক)' : 'Instruction (optional)',
                    hintText: bn
                        ? 'যেমন: বাম চোখে 2 ফোঁটা'
                        : 'e.g., 2 drops in left eye',
                  ),
                  onChanged: (v) => _sharedInstruction = v,
                ),
              ],
            ],
          )
        else
          for (final b in belas) ...<Widget>[
            _Card(
              children: <Widget>[
                Text(
                  '${l10n.belaLabel(b)} • ${formatUnitAmount(_belaUnits[b] ?? 1)} ${l10n.unitLabel(_unitType)}',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 10),
                if (isOral) ...<Widget>[
                  _MealSelector(
                    value: (_belaMeal[b] ?? MealTiming.anytime).coerceForBela(b),
                    options: MealTiming.optionsForBela(b),
                    l10n: l10n,
                    onChanged: (m) => setState(() => _belaMeal[b] = m),
                  ),
                  if (_belaMeal[b] == MealTiming.custom) ...<Widget>[
                    const SizedBox(height: 8),
                    TextField(
                      key: ValueKey<String>('meal_custom_${b.name}'),
                      controller: _belaMealCustomCtrls[b],
                      decoration: InputDecoration(
                        labelText: bn ? 'নিজের মতো লিখুন' : 'Custom instruction',
                      ),
                      onChanged: (v) {
                        _markDirty();
                        _belaMealCustom[b] = v;
                      },
                    ),
                  ],
                ] else ...<Widget>[
                  if (suggestions.isNotEmpty) ...<Widget>[
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: suggestions.map((txt) {
                        return ChoiceChip(
                          label: Text(txt),
                          selected: _belaInstruction[b] == txt,
                          selectedColor: p.tealSoft,
                          onSelected: (_) => setState(() {
                            _markDirty();
                            _belaInstruction[b] = txt;
                            _belaInstructionCtrls[b]!.text = txt;
                          }),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 8),
                  ],
                  TextField(
                    key: ValueKey<String>('instr_${b.name}'),
                    controller: _belaInstructionCtrls[b],
                    decoration: InputDecoration(
                      labelText: bn ? 'নির্দেশনা (ঐচ্ছিক)' : 'Instruction (optional)',
                    ),
                    onChanged: (v) {
                      _markDirty();
                      _belaInstruction[b] = v;
                    },
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
          ],
      ],
    );
  }

  Widget _buildStep5AlarmsAndReview(AppPalette p, bool bn) {
    final l10n = widget.controller.l10n;
    final belas = _activeBelas.isEmpty ? <Bela>[Bela.morning] : _activeBelas;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _StepHeading(
          title: bn ? 'অ্যালার্ম ও নোটিফিকেশন (ঐচ্ছিক)' : 'Alarms & Reminders (Optional)',
          subtitle: bn
              ? 'এই সময়গুলো শুধু অ্যালার্মের জন্য — ওষুধ খাওয়ার বাধ্যতামূলক সময় নয়। বন্ধ রাখলেও তালিকায় দেখাবে।'
              : 'Clock times are only for reminders & alarms — not a strict eating time.',
        ),
        const SizedBox(height: 14),
        if (!_useTaperPhases) ...<Widget>[
          _Card(
            children: <Widget>[
              for (final b in belas) ...<Widget>[
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 6,
                  children: <Widget>[
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          l10n.belaLabel(b),
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        Text(
                          (_belaReminderOn[b] ?? true)
                              ? (bn
                                  ? 'রিমাইন্ডার: ${(_belaAlarmTime[b] ?? b.defaultAlarmTime).format12h()}'
                                  : 'Alarm: ${(_belaAlarmTime[b] ?? b.defaultAlarmTime).format12h()}')
                              : (bn ? 'অ্যালার্ম বন্ধ (তালিকায় থাকবে)' : 'No alarm (still tracked)'),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        if (_belaReminderOn[b] ?? true)
                          TextButton.icon(
                            onPressed: () async {
                              final init = _belaAlarmTime[b] ?? b.defaultAlarmTime;
                              final picked = await showTimePicker(
                                context: context,
                                initialTime:
                                    TimeOfDay(hour: init.hour, minute: init.minute),
                              );
                              if (picked != null && mounted) {
                                setState(() {
                                  _markDirty();
                                  _belaAlarmTime[b] =
                                      TimeOfDayKey(picked.hour, picked.minute);
                                });
                              }
                            },
                            icon: const Icon(LucideIcons.alarmClock, size: 17),
                            label: Text(
                              (_belaAlarmTime[b] ?? b.defaultAlarmTime).format12h(),
                            ),
                          ),
                        Switch(
                          value: _belaReminderOn[b] ?? true,
                          onChanged: (v) => setState(() {
                            _markDirty();
                            _belaReminderOn[b] = v;
                          }),
                        ),
                      ],
                    ),
                  ],
                ),
                if (b != belas.last) const Divider(height: 12),
              ],
            ],
          ),
          const SizedBox(height: 12),
        ],
        if ((_useTaperPhases &&
                _phases.any((ph) => ph.slots.any((s) => s.reminderEnabled))) ||
            (!_useTaperPhases && belas.any((b) => _belaReminderOn[b] ?? true)))
          _Card(
            children: <Widget>[
              if (!_alertPolicy.hasAnyAlert) ...<Widget>[
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: p.amberSoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    l10n.noAlertWarning,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: p.amber,
                    ),
                  ),
                ),
              ],
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(bn ? 'সাধারণ নোটিফিকেশন' : 'Standard notification'),
                value: _alertPolicy.notifyStandard,
                onChanged: (v) => setState(() {
                  _markDirty();
                  _alertPolicy = _alertPolicy.copyWith(notifyStandard: v);
                }),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(bn ? 'ফুল-স্ক্রিন অ্যালার্ম' : 'Full-screen alarm'),
                value: _alertPolicy.notifyFullScreen,
                onChanged: (v) => setState(() {
                  _markDirty();
                  _alertPolicy = _alertPolicy.copyWith(notifyFullScreen: v);
                }),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(bn ? 'স্থায়ী নোটিফিকেশন' : 'Sticky notification'),
                value: _alertPolicy.notifyPersistent,
                onChanged: (v) => setState(() {
                  _markDirty();
                  _alertPolicy = _alertPolicy.copyWith(notifyPersistent: v);
                }),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(bn ? 'বারবার মনে করানো' : 'Follow-up reminders'),
                value: _alertPolicy.notifyAutoNag,
                onChanged: (v) => setState(() {
                  _markDirty();
                  _alertPolicy = _alertPolicy.copyWith(notifyAutoNag: v);
                }),
              ),
              if (_alertPolicy.notifyAutoNag) ...<Widget>[
                Row(
                  children: <Widget>[
                    Expanded(child: Text(l10n.defaultNagIntervalLabel)),
                    DropdownButton<int>(
                      value: <int>[5, 10, 15, 20, 30, 45, 60]
                              .contains(_alertPolicy.nagIntervalMinutes)
                          ? _alertPolicy.nagIntervalMinutes
                          : 15,
                      items: <int>[5, 10, 15, 20, 30, 45, 60]
                          .map((m) => DropdownMenuItem<int>(
                                value: m,
                                child: Text(bn ? '$m মি.' : '$m min'),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          setState(() {
                            _markDirty();
                            _alertPolicy =
                                _alertPolicy.copyWith(nagIntervalMinutes: v);
                          });
                        }
                      },
                    ),
                  ],
                ),
                Row(
                  children: <Widget>[
                    Expanded(child: Text(l10n.defaultNagRepeatsLabel)),
                    DropdownButton<int>(
                      value: _alertPolicy.nagMaxRepeats.clamp(0, 12),
                      items: <int>[0, 1, 2, 3, 4, 6, 8, 12]
                          .map((r) => DropdownMenuItem<int>(
                                value: r,
                                child: Text('${r}x'),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          setState(() {
                            _markDirty();
                            _alertPolicy =
                                _alertPolicy.copyWith(nagMaxRepeats: v);
                          });
                        }
                      },
                    ),
                  ],
                ),
              ],
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(bn ? 'কতক্ষণ পরে মনে করাবে' : 'Snooze duration'),
                  ),
                  DropdownButton<int>(
                    value: <int>[5, 10, 15, 20, 30, 45, 60]
                            .contains(_alertPolicy.snoozeMinutes)
                        ? _alertPolicy.snoozeMinutes
                        : 15,
                    items: <int>[5, 10, 15, 20, 30, 45, 60]
                        .map((m) => DropdownMenuItem<int>(
                              value: m,
                              child: Text(bn ? '$m মি.' : '$m min'),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        setState(() {
                          _markDirty();
                          _alertPolicy =
                              _alertPolicy.copyWith(snoozeMinutes: v);
                        });
                      }
                    },
                  ),
                ],
              ),
            ],
          ),
        const SizedBox(height: 12),
        // Compact review summary before final Save.
        _Card(
          children: <Widget>[
            Text(
              l10n.step5ReviewTitle,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 6),
            Text(
              '${_nameCtrl.text.trim().isEmpty ? l10n.defaultMedName : _nameCtrl.text.trim()} • '
              '${l10n.cadenceLabel(_buildPreviewMedicine())}\n'
              '${_useTaperPhases ? '${_phases.length} ${bn ? 'টি ধাপ' : 'phases'}' : belas.map((b) => '${l10n.belaLabel(b)} (${formatUnitAmount(_belaUnits[b] ?? 1)} ${l10n.unitLabel(_unitType)})').join(', ')}',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ],
        ),
        const SizedBox(height: 12),
        // Collapsible optional stock & doctor tags
        _Card(
          children: <Widget>[
            InkWell(
              onTap: () => setState(() => _showMoreOptions = !_showMoreOptions),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      bn ? 'আরও অপশন (স্টক, ডাক্তার)' : 'More options (stock & doctor)',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  Icon(
                    _showMoreOptions
                        ? LucideIcons.chevronUp
                        : LucideIcons.chevronDown,
                  ),
                ],
              ),
            ),
            if (_showMoreOptions) ...<Widget>[
              const SizedBox(height: 8),
              if (_endMode != CourseEndMode.quantity) ...<Widget>[
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    bn ? 'স্টক কমে গেলে সতর্ক করুন' : 'Refill / low-stock reminder',
                  ),
                  subtitle: Text(
                    bn
                        ? 'ওষুধ শেষ হয়ে এলেও রিমাইন্ডার বন্ধ হবে না'
                        : 'Never stops reminders — just alerts when low',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  value: _trackStock,
                  onChanged: (v) => setState(() => _trackStock = v),
                ),
                if (_trackStock) ...<Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: TextField(
                          controller: _stockOnHandCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: InputDecoration(
                            labelText: bn ? 'হাতে আছে' : 'Stock on hand',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _stockLowCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: InputDecoration(
                            labelText: bn ? 'কত হলে জানাবে' : 'Warn at ≤',
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 12),
              ],
              TextField(
                controller: _doctorCtrl,
                decoration: InputDecoration(
                  labelText: bn ? 'ডাক্তার (ঐচ্ছিক)' : 'Doctor (optional)',
                  hintText: bn ? 'যেমন: হৃদরোগ বিশেষজ্ঞ' : 'e.g., Cardiologist',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _conditionCtrl,
                decoration: InputDecoration(
                  labelText: bn ? 'কিসের ওষুধ (ঐচ্ছিক)' : 'Condition (optional)',
                  hintText: bn ? 'যেমন: প্রেশার, ডায়াবেটিস' : 'e.g., BP, Sugar',
                ),
              ),
            ],
          ],
        ),
      ],
    );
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
              leading: const Icon(LucideIcons.camera),
              title: Text(bn ? 'ওষুধের পাতার ছবি তুলুন' : 'Take photo of strip'),
              onTap: () => Navigator.of(ctx).pop(ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(LucideIcons.image),
              title: Text(bn ? 'গ্যালারি থেকে নিন' : 'Choose from gallery'),
              onTap: () => Navigator.of(ctx).pop(ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null) return;
    try {
      final picked = await _picker.pickImage(
        source: source,
        maxWidth: 320,
        maxHeight: 320,
        imageQuality: 70,
      );
      if (picked == null) return;
      final Uint8List bytes = await picked.readAsBytes();
      if (!PhotoStore.isValidImageBytes(bytes)) {
        if (mounted) {
          _showError(
            bn
                ? 'এই ছবিটি সমর্থিত নয় (JPG বা PNG দিন)।'
                : 'Unsupported image format. Please choose JPG or PNG.',
          );
        }
        return;
      }
      final ext = picked.path.toLowerCase().endsWith('.png') ? 'png' : 'jpg';
      final rel = await store.savePhotoBytes(bytes, ext: ext);
      if (mounted) {
        setState(() {
          _markDirty();
          _photoRelPath = rel;
        });
      }
    } on Object {
      if (mounted) {
        _showError(
          bn ? 'ছবি নেওয়া যায়নি। আবার চেষ্টা করুন।' : 'Could not load image.',
        );
      }
    }
  }

  Future<void> _save() async {
    for (var s = 0; s < _totalSteps; s++) {
      final err = _validateCurrentStep(s);
      if (err != null) {
        setState(() => _step = s);
        _showError(err);
        return;
      }
    }

    final bn = widget.controller.l10n.isBangla;
    setState(() => _saving = true);
    try {
      final migrated =
          await widget.controller.saveMedicine(_buildPreviewMedicine());
      if (!mounted) return;
      _dirty = false;
      if (migrated) {
        _showError(
          bn
              ? 'আজকের খাওয়ার তথ্য নতুন সময়ে নেওয়া হয়েছে।'
              : "Today's status kept on the updated time.",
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
          ? 'নতুন রিমাইন্ডার বন্ধ হবে, তবে পুরনো ক্যালেন্ডার হিসাব নিরাপদ থাকবে।'
          : 'Future reminders will stop, and past history stays safe in Archived.',
      confirmLabel: l10n.archiveAction,
      cancelLabel: l10n.cancel,
      destructive: true,
    );
    if (!ok) return;
    await widget.controller.softDeleteMedicine(_id);
    if (mounted) {
      _dirty = false;
      Navigator.of(context).pop();
    }
  }
}

class _StepHeading extends StatelessWidget {
  const _StepHeading({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(title, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 4),
        Text(subtitle, style: Theme.of(context).textTheme.bodyMedium),
      ],
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final p = AppColors.of(context);
    return Material(
      color: p.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: p.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }
}

class _PreviewHint extends StatelessWidget {
  const _PreviewHint({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final p = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: p.tealSoft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: p.tealDark,
        ),
      ),
    );
  }
}

class _BelaCard extends StatelessWidget {
  const _BelaCard({
    required this.bela,
    required this.label,
    required this.icon,
    required this.selected,
    required this.units,
    required this.unitLabel,
    required this.amountCaption,
    required this.onToggle,
    required this.onChangeUnits,
  });

  final Bela bela;
  final String label;
  final IconData icon;
  final bool selected;
  final double units;
  final String unitLabel;
  final String amountCaption;
  final VoidCallback onToggle;
  final ValueChanged<double> onChangeUnits;

  @override
  Widget build(BuildContext context) {
    final p = AppColors.of(context);
    return Material(
      color: selected ? p.tealSoft : p.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: selected ? p.teal : p.border,
          width: selected ? 1.8 : 1,
        ),
      ),
      child: Column(
        children: <Widget>[
          InkWell(
            onTap: onToggle,
            borderRadius: BorderRadius.circular(20),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
              child: Row(
                children: <Widget>[
                  Icon(
                    icon,
                    color: selected ? p.tealDark : p.inkMuted,
                    size: 28,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      label,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            color: selected ? p.tealDark : p.ink,
                          ),
                    ),
                  ),
                  Icon(
                    selected
                        ? LucideIcons.circleCheck
                        : LucideIcons.circle,
                    color: selected ? p.teal : p.borderStrong,
                    size: 26,
                  ),
                ],
              ),
            ),
          ),
          if (selected)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      '$amountCaption: ${formatUnitAmount(units)} $unitLabel',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: p.ink,
                      ),
                    ),
                  ),
                  IconButton.outlined(
                    onPressed: units > 0.5
                        ? () {
                            final next = ((units - 0.5) * 1000).round() / 1000.0;
                            onChangeUnits(next < 0.5 ? 0.5 : next);
                          }
                        : null,
                    icon: const Icon(LucideIcons.minus),
                  ),
                  IconButton.outlined(
                    onPressed: units < 100
                        ? () => onChangeUnits(((units + 0.5) * 1000).round() / 1000.0)
                        : null,
                    icon: const Icon(LucideIcons.plus),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _MealSelector extends StatelessWidget {
  const _MealSelector({
    required this.value,
    required this.options,
    required this.l10n,
    required this.onChanged,
  });

  final MealTiming value;
  final List<MealTiming> options;
  final dynamic l10n;
  final ValueChanged<MealTiming> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = AppColors.of(context);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: options.map((m) {
        return ChoiceChip(
          label: Text(l10n.mealLabel(m) as String),
          selected: value == m,
          selectedColor: p.tealSoft,
          onSelected: (_) => onChanged(m),
        );
      }).toList(),
    );
  }
}

class _MiniStepper extends StatelessWidget {
  const _MiniStepper({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final String label;
  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 6),
        Row(
          children: <Widget>[
            IconButton.outlined(
              onPressed: value > min ? () => onChanged(value - 1) : null,
              style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
              icon: const Icon(LucideIcons.minus, size: 18),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Text('$value', style: Theme.of(context).textTheme.titleMedium),
            ),
            IconButton.outlined(
              onPressed: value < max ? () => onChanged(value + 1) : null,
              style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
              icon: const Icon(LucideIcons.plus, size: 18),
            ),
          ],
        ),
      ],
    );
  }
}
