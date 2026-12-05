import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../data/models.dart';
import '../data/store.dart';
import '../logic/format.dart';
import '../logic/l10n.dart';
import '../logic/text_match.dart';
import '../services/notification_service.dart';
import 'common.dart';
import 'components/active_timer_card.dart';
import 'components/today_summary_card.dart';
import 'components/today_todos_card.dart';
import 'components/today_health_panel.dart';
import 'components/today_quick_shortcuts.dart';
import 'components/today_routines_panel.dart';
import 'components/today_roadmap_panel.dart';
import 'components/today_timeline.dart';
import 'search_page.dart';
import 'voice_dialog.dart';
import 'app_font.dart';

class TodayPage extends StatelessWidget {
  final ValueNotifier<int> focusRequest;
  final ValueNotifier<int>? voiceRequest;

  const TodayPage({super.key, required this.focusRequest, this.voiceRequest});

  @override
  Widget build(BuildContext context) {
    // Sayfanın kendi bildirim alanı vardır: snackbar'lar alta sabitlenmiş giriş kutusunun üstünde belirir,
    // onu örtmez.
    return ScaffoldMessenger(child: _TodayView(focusRequest: focusRequest, voiceRequest: voiceRequest));
  }
}

/// Giriş kutusunda seçilen veya yazılan aktivitenin kayda dönüşme özeti.
class _ComposerPlan {
  final Activity? existing;
  final String newName;
  final int? measureId;
  final double qty;
  final DateTime startAt;
  final DateTime? endAt;

  const _ComposerPlan({
    required this.existing,
    required this.newName,
    required this.measureId,
    required this.qty,
    required this.startAt,
    required this.endAt,
  });
}

class _ComposerModeSelector extends StatelessWidget {
  final bool isEntrySelected;
  final bool isTodoSelected;
  final ValueChanged<bool> onChanged;

  const _ComposerModeSelector({
    required this.isEntrySelected,
    required this.isTodoSelected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final s = strings.value;
    final scheme = Theme.of(context).colorScheme;
    final isTr = s.isTr;

    Widget buildSegment({
      required String label,
      required bool selected,
      required bool forTodo,
      required Key key,
    }) {
      return Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: key,
            borderRadius: BorderRadius.circular(10),
            canRequestFocus: false,
            onTap: () => onChanged(forTodo),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 36),
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(
                    color: selected ? scheme.primary : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: AppFont.micro,
                      fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                      color: selected ? scheme.onPrimary : scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Stack(
      alignment: Alignment.center,
      children: [
        Positioned(
          top: 6,
          bottom: 6,
          left: 0,
          right: 0,
          child: IgnorePointer(
            child: Container(
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.4), width: 0.8),
              ),
            ),
          ),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(width: 2),
            buildSegment(
              label: isTr ? 'Kayıt' : 'Entry',
              selected: isEntrySelected,
              forTodo: false,
              key: const Key('mode-selector-entry'),
            ),
            const SizedBox(width: 2),
            buildSegment(
              label: isTr ? 'Yapılacak' : 'To-do',
              selected: isTodoSelected,
              forTodo: true,
              key: const Key('mode-selector-todo'),
            ),
            const SizedBox(width: 2),
          ],
        ),
      ],
    );
  }
}

/// Gönder düğmesine basılınca hangi aktiviteye ne kadar ekleneceğini söyleyen satır.
class _ComposerPreview extends StatelessWidget {
  final String text;
  final VoidCallback? onToggleOptions;
  final bool optionsOpen;
  final Widget? timeChip;

  const _ComposerPreview({
    required this.text,
    this.onToggleOptions,
    this.optionsOpen = false,
    this.timeChip,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isTr = strings.value.isTr;
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Row(
        children: [
          Icon(
            Icons.add_task_rounded,
            size: 16,
            color: scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: InkWell(
              onTap: onToggleOptions,
              borderRadius: BorderRadius.circular(6),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
                child: Text(
                  text,
                  key: const Key('composer-preview'),
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: AppFont.small, color: scheme.onSurfaceVariant),
                ),
              ),
            ),
          ),
          if (timeChip != null) ...[
            const SizedBox(width: 4),
            timeChip!,
          ],
          if (onToggleOptions != null)
            IconButton(
              icon: Icon(
                optionsOpen ? Icons.expand_less : Icons.tune_rounded,
                size: 18,
                color: optionsOpen ? scheme.primary : scheme.onSurfaceVariant,
              ),
              tooltip: isTr ? 'Ayrıntılar' : 'Details',
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              onPressed: onToggleOptions,
            ),
        ],
      ),
    );
  }
}

class _TodayView extends StatefulWidget {
  final ValueNotifier<int> focusRequest;
  final ValueNotifier<int>? voiceRequest;
  const _TodayView({required this.focusRequest, this.voiceRequest});

  @override
  State<_TodayView> createState() => _TodayViewState();
}

class _TodayViewState extends State<_TodayView> {
  DateTime _currentDay = dayStart(DateTime.now());
  final _inputFocus = FocusNode();
  final _textController = TextEditingController();

  // Composer state
  Activity? _selectedActivity;
  String? _draftEmoji;
  int? _selectedMeasureId;
  double _qty = 1.0;
  DateTime? _customEntryTime;
  final _noteController = TextEditingController();
  bool _showOptions = false;

  /// Giriş kutusunda yapılacak modunun seçili olup olmadığı (Kayıt | Yapılacak).
  bool _isTodoMode = false;
  DateTime? _todoDueDate;
  TimeOfDay? _todoDueTime;
  Activity? _todoLinkedActivity;

  // Kullanıcı seçiciye dokunduysa oradaki değer geçerli olur (bilerek ölçüsüz bırakma dahil).
  bool _measureTouched = false;
  bool _qtyTouched = false;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    widget.focusRequest.addListener(_onFocusRequested);
    widget.voiceRequest?.addListener(_onVoiceRequested);
    store.todoCompletedNotifier.addListener(_onTodoCompleted);
    store.unmeasuredFixMessageNotifier.addListener(_onUnmeasuredFixMessage);
    if (store.unmeasuredFixMessageNotifier.value != null) {
      _onUnmeasuredFixMessage();
    }
    // Öneriler giriş kutusu odaklanınca da gösterilir.
    _inputFocus.addListener(_onFocusChanged);
    _textController.addListener(_onTextChanged);
  }

  void _onTextChanged() {
    if (_textController.text.trim().isEmpty && _isTodoMode) {
      setState(() {
        _isTodoMode = false;
        _todoDueDate = null;
        _todoDueTime = null;
        _todoLinkedActivity = null;
      });
    }
  }

  @override
  void dispose() {
    widget.focusRequest.removeListener(_onFocusRequested);
    widget.voiceRequest?.removeListener(_onVoiceRequested);
    store.todoCompletedNotifier.removeListener(_onTodoCompleted);
    store.unmeasuredFixMessageNotifier.removeListener(_onUnmeasuredFixMessage);
    _inputFocus.removeListener(_onFocusChanged);
    _textController.removeListener(_onTextChanged);
    _inputFocus.dispose();
    _textController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  void _onTodoCompleted() {
    final title = store.todoCompletedNotifier.value;
    if (title != null && mounted) {
      final isTr = strings.value.isTr;
      final sm = ScaffoldMessenger.of(context);
      sm.hideCurrentSnackBar();
      sm.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 4),
          content: Text(isTr ? '✓ Tamamlandı: $title' : '✓ Completed: $title'),
        ),
      );
    }
  }

  void _onUnmeasuredFixMessage() {
    final msg = store.unmeasuredFixMessageNotifier.value;
    if (msg != null && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          final sm = ScaffoldMessenger.of(context);
          sm.hideCurrentSnackBar();
          sm.showSnackBar(
            SnackBar(
              duration: const Duration(seconds: 5),
              content: Text(msg),
            ),
          );
          store.unmeasuredFixMessageNotifier.value = null;
        }
      });
    }
  }

  void _onVoiceRequested() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _openVoiceInput();
    });
  }

  void _onFocusChanged() {
    if (mounted) setState(() {});
  }

  void _onFocusRequested() {
    if (mounted) {
      setState(() => _currentDay = dayStart(DateTime.now()));
      _inputFocus.requestFocus();
    }
  }

  @visibleForTesting
  void setCustomEntryTimeForTesting(DateTime? dt) {
    setState(() => _customEntryTime = dt);
  }

  void _resetComposer() {
    _textController.clear();
    _noteController.clear();
    setState(() {
      _selectedActivity = null;
      _draftEmoji = null;
      _selectedMeasureId = null;
      _qty = 1.0;
      _customEntryTime = null;
      _showOptions = false;
      _isTodoMode = false;
      _todoDueDate = null;
      _todoDueTime = null;
      _todoLinkedActivity = null;
      _measureTouched = false;
      _qtyTouched = false;
    });
    _inputFocus.unfocus();
  }

  void _selectActivity(Activity a) {
    final st = store.stats[a.id];
    setState(() {
      _selectedActivity = a;
      _isTodoMode = false;
      _draftEmoji = a.emoji;
      _textController.text = a.name;
      _selectedMeasureId = st?.lastMeasureId ?? store.defaultPhysicalMeasureFor(a.id)?.id;
      _qty = 1.0;
      _showOptions = true;
      _measureTouched = false;
      _qtyTouched = false;
    });
  }

  /// Kayıt modunda seçilen zaman şimdiden ilerideyse yapılacak olarak işlenir.
  bool _isFuturePlan(_ComposerPlan? plan) {
    if (_isTodoMode || plan == null) return false;
    return plan.startAt.isAfter(DateTime.now());
  }

  /// Kayıt modunda kutudaki seçimin veya yazının ne kaydedeceğini hesaplar.
  _ComposerPlan? _plan() {
    if (_isTodoMode) return null;
    final q = _textController.text.trim();
    if (_selectedActivity == null && q.isEmpty) return null;

    final existingAct = _selectedActivity ?? store.exactMatch(q);
    final newName = existingAct?.name ?? trCapitalize(q);
    final defMeasureId = existingAct != null
        ? (store.stats[existingAct.id]?.lastMeasureId ?? store.defaultPhysicalMeasureFor(existingAct.id)?.id)
        : null;
    final effMeasureId = _measureTouched ? _selectedMeasureId : (_selectedMeasureId ?? defMeasureId);
    final effQty = _qtyTouched ? _qty : (_qty > 0 ? _qty : 1.0);

    final baseTime = _customEntryTime ??
        (sameDay(_currentDay, DateTime.now())
            ? DateTime.now()
            : DateTime(_currentDay.year, _currentDay.month, _currentDay.day, 12, 0));

    final m = store.measureById(effMeasureId);
    final unitId = m?.unitId;
    final val = m != null ? m.amount * effQty : effQty;
    DateTime startAt = baseTime;
    DateTime? endAt;
    if ((unitId == 'dk' || unitId == 'sa' || unitId == 'sn') && m != null && val > 0) {
      final durSecs = (val * (unitId == 'sa' ? 3600 : (unitId == 'dk' ? 60 : 1))).round();
      if (_customEntryTime != null) {
        startAt = _customEntryTime!;
        endAt = startAt.add(Duration(seconds: durSecs));
      } else {
        endAt = baseTime;
        startAt = baseTime.subtract(Duration(seconds: durSecs));
      }
    }

    return _ComposerPlan(
      existing: existingAct,
      newName: newName,
      measureId: effMeasureId,
      qty: effQty,
      startAt: startAt,
      endAt: endAt,
    );
  }

  Future<void> _pickEntryDateTime(DateTime current) async {
    final now = DateTime.now();
    final firstDate = DateTime(2020);
    final lastDate = addDays(now, 365);
    final initial = current.isBefore(firstDate)
        ? firstDate
        : (current.isAfter(lastDate) ? lastDate : current);
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: firstDate,
      lastDate: lastDate,
    );
    if (pickedDate == null || !mounted) return;

    final pickedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current.hour, minute: current.minute),
    );
    if (!mounted) return;

    final h = pickedTime?.hour ?? current.hour;
    final m = pickedTime?.minute ?? current.minute;
    setState(() {
      _customEntryTime = DateTime(pickedDate.year, pickedDate.month, pickedDate.day, h, m);
    });
  }

  Future<void> _pickTodoDate() async {
    final now = DateTime.now();
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: _todoDueDate ?? now,
      firstDate: DateTime(2020),
      lastDate: now.add(const Duration(days: 365 * 3)),
    );
    if (pickedDate == null || !mounted) return;
    setState(() => _todoDueDate = pickedDate);
  }

  Future<void> _pickTodoTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _todoDueTime ?? const TimeOfDay(hour: 9, minute: 0),
    );
    if (picked == null || !mounted) return;
    setState(() => _todoDueTime = picked);
    unawaited(NotificationService.ensureTodoReminderPermission());
  }

  Future<void> _pickTodoActivity() async {
    final s = strings.value;
    final act = await showActivityPicker(
      context,
      title: s.isTr ? 'Aktivite Bağla' : 'Link Activity',
    );
    if (!mounted || act == null) return;
    setState(() => _todoLinkedActivity = act);
  }

  String _formatTimeChip(DateTime dt, {DateTime? endDt, required bool isTr}) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final targetDay = DateTime(dt.year, dt.month, dt.day);
    final diffDays = calendarDaysBetween(today, targetDay);
    final timeStr = endDt != null
        ? '${DateFormat('HH:mm').format(dt)}–${DateFormat('HH:mm').format(endDt)}'
        : DateFormat('HH:mm').format(dt);

    if (diffDays == 0) {
      return timeStr;
    } else if (diffDays == -1) {
      return isTr ? 'Dün $timeStr' : 'Yesterday $timeStr';
    } else if (diffDays == -2) {
      return isTr ? 'Önceki gün $timeStr' : '2 days ago $timeStr';
    } else if (diffDays == 1) {
      return isTr ? 'Yarın $timeStr' : 'Tomorrow $timeStr';
    } else {
      final d = DateFormat('d MMM', isTr ? 'tr' : 'en').format(dt);
      return '$d $timeStr';
    }
  }

  String _formatDateChip(DateTime dt, {String? dueTime, required bool isTr}) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final targetDay = DateTime(dt.year, dt.month, dt.day);
    final diffDays = calendarDaysBetween(today, targetDay);

    final String datePart;
    if (diffDays == 0) {
      datePart = isTr ? 'Bugün' : 'Today';
    } else if (diffDays == 1) {
      datePart = isTr ? 'Yarın' : 'Tomorrow';
    } else if (diffDays == -1) {
      datePart = isTr ? 'Dün' : 'Yesterday';
    } else {
      datePart = DateFormat('d MMM', isTr ? 'tr' : 'en').format(dt);
    }
    if (dueTime != null && dueTime.isNotEmpty) {
      return '$datePart $dueTime';
    }
    return datePart;
  }

  /// Önizleme satırının metni: "💧 Su: 1 Su bardağı · 200 ml eklenecek", "Yüzme (yeni aktivite) eklenecek".
  String _planText(_ComposerPlan plan) {
    final s = strings.value;
    final act = plan.existing;
    final emoji = act?.emoji ?? _draftEmoji;
    final name = act?.name ?? '${plan.newName} (${s.newActivityMark})';
    final who = emoji != null && emoji.isNotEmpty ? '$emoji $name' : name;
    final amount = plan.measureId != null
        ? store.amountDetail(plan.measureId, plan.qty, activityId: act?.id)
        : (_qtyTouched && plan.qty != 1.0 ? fmtNum(plan.qty) : '');
    final verb = s.isTr ? 'eklenecek' : 'will be added';
    return amount.isEmpty ? '$who $verb' : '$who: $amount $verb';
  }

  /// Giriş kutusunda seçilen emojiyi aktiviteye işler.
  Future<void> _applyDraftEmoji(Activity act) async {
    final untouched = _selectedActivity == null && _draftEmoji == null;
    if (untouched || act.emoji == _draftEmoji) return;
    act.emoji = _draftEmoji;
    await store.updateActivity(act);
  }

  void _onSubmitPressed() {
    if (_isSubmitting) return;
    _submitEntry();
  }

  Future<void> _submitEntry() async {
    if (_isSubmitting) return;
    _isSubmitting = true;
    try {
      final s = strings.value;
      final q = _textController.text.trim();

      if (_isTodoMode) {
        if (q.isEmpty) return;
        final dueTimeStr = (_todoDueDate != null && _todoDueTime != null)
            ? formatDueTime(_todoDueTime!.hour, _todoDueTime!.minute)
            : null;
        final batchRes = await store.saveBatch(
          todos: [
            BatchTodoInput(
              title: q,
              dueDate: _todoDueDate,
              dueTime: dueTimeStr,
              linkedActivityId: _todoLinkedActivity?.id,
            ),
          ],
        );
        if (batchRes.todos.isNotEmpty && mounted) {
          showSnack(
            context,
            s.isTr ? '1 yapılacak eklendi' : '1 to-do added',
            undo: batchRes.undo,
          );
        }
        _resetComposer();
        return;
      }

      final plan = _plan();
      if (plan == null) return;

      if (_isFuturePlan(plan)) {
        double? targetAmount;
        String? targetUnit;
        if ((_measureTouched || _qtyTouched) && plan.existing != null) {
          final m = store.measureById(plan.measureId);
          if (m != null && m.unitId.isNotEmpty) {
            targetAmount = m.amount * plan.qty;
            targetUnit = m.unitId;
          }
        }
        final batchRes = await store.saveBatch(
          todos: [
            BatchTodoInput(
              title: q,
              dueDate: DateTime(plan.startAt.year, plan.startAt.month, plan.startAt.day),
              dueTime: formatDueTime(plan.startAt.hour, plan.startAt.minute),
              linkedActivityId: plan.existing?.id,
              targetAmount: targetAmount,
              targetUnit: targetUnit,
            ),
          ],
        );
        unawaited(NotificationService.ensureTodoReminderPermission());
        if (batchRes.todos.isNotEmpty && mounted) {
          showSnack(
            context,
            s.isTr ? '1 yapılacak eklendi' : '1 to-do added',
            undo: batchRes.undo,
          );
        }
        _resetComposer();
        return;
      }

      final createdIds = <int>[];
      Activity act;
      if (plan.existing != null) {
        act = plan.existing!;
        await _applyDraftEmoji(act);
      } else {
        act = await store.addActivity(plan.newName, emoji: _draftEmoji);
        createdIds.add(act.id);
      }

      // Yeni açılan aktivitede kullanıcı bilerek ölçüsüz bırakmadıysa varsayılan fiziksel ölçü atanır.
      final effectiveMeasureId = _measureTouched
          ? plan.measureId
          : (plan.measureId ?? store.defaultPhysicalMeasureFor(act.id)?.id);

      final batchRes = await store.saveBatch(
        entries: [
          BatchEntryInput(
            activityId: act.id,
            measureId: effectiveMeasureId,
            qty: plan.qty,
            at: plan.startAt,
            endAt: plan.endAt,
            note: _noteController.text,
          ),
        ],
        createdActivityIds: createdIds,
      );

      if (batchRes.entries.isNotEmpty && mounted) {
        final actName = act.emoji != null && act.emoji!.isNotEmpty ? '${act.emoji} ${act.name}' : act.name;
        final msg = '$actName ${s.isTr ? "eklendi" : "logged"}';
        showSnack(
          context,
          msg,
          achieved: batchRes.achievedGoals,
          exceeded: batchRes.exceededGoals,
          undo: batchRes.undo,
        );
      }

      _resetComposer();
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      } else {
        _isSubmitting = false;
      }
    }
  }

  Future<void> _openVoiceInput() async {
    await showVoiceInputDialog(
      context,
      onConfirmed: (spokenText) {
        if (!mounted) return;
        setState(() {
          _selectedActivity = null;
          _textController.text = spokenText;
          _textController.selection = TextSelection.collapsed(offset: spokenText.length);
        });
        _inputFocus.requestFocus();
      },
    );
  }

  Widget _buildTodoComposerPreview(
    String title,
    ColorScheme scheme,
    AppStrings s, {
    DateTime? dueDate,
    String? dateChipTime,
    String? dueTime,
    Activity? linkedActivity,
    double? targetAmount,
    String? targetUnit,
    VoidCallback? onDateTap,
    VoidCallback? onClearDate,
    VoidCallback? onTimeTap,
    VoidCallback? onClearTime,
    VoidCallback? onActivityTap,
    VoidCallback? onClearActivity,
    VoidCallback? onToggleOptions,
    bool optionsOpen = false,
    bool showExplanation = false,
  }) {
    final isTr = s.isTr;
    final effDueDate = dueDate ?? _todoDueDate;
    final dateText = effDueDate != null
        ? _formatDateChip(effDueDate, dueTime: dateChipTime, isTr: isTr)
        : (isTr ? 'Tarihsiz' : 'No date');
    final effActivity = linkedActivity ?? _todoLinkedActivity;

    final unitSymbol = targetUnit != null ? store.unit(targetUnit).symbol : '';
    final targetText = (targetAmount != null && targetAmount > 0)
        ? ' · ${fmtNum(targetAmount)}${unitSymbol.isNotEmpty ? " $unitSymbol" : ""}'
        : '';
    final activityText = effActivity != null
        ? '${effActivity.emoji ?? ""} ${effActivity.name}$targetText'.trim()
        : (isTr ? 'Aktivite bağla' : 'Link activity');

    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            runSpacing: 4,
            children: [
              Icon(Icons.check_circle_outline, size: 16, color: scheme.primary),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 180),
                child: Text(
                  title,
                  key: const Key('composer-preview'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: AppFont.small, fontWeight: FontWeight.w600),
                ),
              ),
              InkWell(
                key: const Key('composer-time-chip'),
                onTap: onDateTap ?? _pickTodoDate,
                borderRadius: BorderRadius.circular(6),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.calendar_today, size: 12, color: scheme.primary),
                      const SizedBox(width: 3),
                      Text(
                        dateText,
                        style: TextStyle(fontSize: AppFont.micro, color: scheme.primary, fontWeight: FontWeight.w600),
                      ),
                      if (onClearDate != null && effDueDate != null) ...[
                        const SizedBox(width: 3),
                        GestureDetector(
                          key: const Key('composer-todo-date-clear'),
                          onTap: onClearDate,
                          child: Icon(Icons.close, size: 12, color: scheme.primary),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (onTimeTap != null && effDueDate != null)
                InkWell(
                  key: const Key('composer-todo-time-chip'),
                  onTap: onTimeTap,
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                    decoration: BoxDecoration(
                      color: dueTime != null
                          ? scheme.primary.withValues(alpha: 0.12)
                          : scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.access_time,
                          size: 12,
                          color: dueTime != null ? scheme.primary : scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          dueTime ?? (isTr ? 'Saat ekle' : 'Add time'),
                          style: TextStyle(
                            fontSize: AppFont.micro,
                            color: dueTime != null ? scheme.primary : scheme.onSurfaceVariant,
                            fontWeight: dueTime != null ? FontWeight.w600 : FontWeight.normal,
                          ),
                        ),
                        if (onClearTime != null && dueTime != null) ...[
                          const SizedBox(width: 3),
                          GestureDetector(
                            key: const Key('composer-todo-time-clear'),
                            onTap: onClearTime,
                            child: Icon(Icons.close, size: 12, color: scheme.primary),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              if (effActivity != null || onActivityTap != null)
                InkWell(
                  onTap: onActivityTap,
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.link_rounded, size: 12, color: scheme.onSurfaceVariant),
                        const SizedBox(width: 3),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 160),
                          child: Text(
                            activityText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: AppFont.micro, color: scheme.onSurfaceVariant),
                          ),
                        ),
                        if (onClearActivity != null && effActivity != null) ...[
                          const SizedBox(width: 3),
                          GestureDetector(
                            onTap: onClearActivity,
                            child: Icon(Icons.close, size: 12, color: scheme.onSurfaceVariant),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              if (onToggleOptions != null)
                IconButton(
                  icon: Icon(
                    optionsOpen ? Icons.expand_less : Icons.tune_rounded,
                    size: 18,
                    color: optionsOpen ? scheme.primary : scheme.onSurfaceVariant,
                  ),
                  tooltip: isTr ? 'Ayrıntılar' : 'Details',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                  onPressed: onToggleOptions,
                ),
            ],
          ),
          if (showExplanation)
            Padding(
              padding: const EdgeInsets.only(left: 4, top: 4),
              child: Row(
                children: [
                  Icon(Icons.info_outline, size: 12, color: scheme.primary),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      isTr
                          ? 'Gelecek zamanlı olduğu için yapılacak olarak eklenecek'
                          : 'Future time: will be added as a to-do',
                      style: TextStyle(
                        fontSize: AppFont.micro,
                        color: scheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// [act] için zaten bir sayaç çalışıyorsa bunu bildirir ve true döner.
  bool _warnIfTiming(Activity act) {
    if (store.getTimerForActivity(act.id) == null) return false;
    final s = strings.value;
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(s.isTr
              ? '"${act.name}" için zaten bir sayaç çalışıyor!'
              : 'A timer is already active for "${act.name}"!'),
          duration: const Duration(seconds: 2),
        ),
      );
    }
    return true;
  }

  /// [act] için sayaç başlatır ve sonucu bildirir; aktivitenin zaten bir sayacı varsa yenisini açmaz.
  Future<void> _startTimer(Activity act, {required String mode, required int targetMs, String? note}) async {
    if (_warnIfTiming(act)) return;
    await store.startTimer(act.id, note: note, mode: mode, targetMs: targetMs);
    if (!mounted) return;

    final s = strings.value;
    final actName = act.emoji != null ? '${act.emoji} ${act.name}' : act.name;
    final modeStr = mode == 'pomodoro'
        ? 'Pomodoro'
        : (mode == 'countdown' ? (s.isTr ? 'Geri Sayım' : 'Countdown') : (s.isTr ? 'Kronometre' : 'Stopwatch'));
    final minutes = targetMs ~/ 60000;
    final what = minutes > 0 ? '$minutes ${s.isTr ? "dk" : "min"} $modeStr' : modeStr;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$actName · $what ${s.isTr ? "başlatıldı" : "started"}'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _startStopwatchFromComposer() async {
    final s = strings.value;
    final text = _textController.text.trim();
    Activity? act = _selectedActivity;
    String? newName;
    if (act == null && text.isNotEmpty) {
      act = store.exactMatch(text);
      if (act == null) newName = trCapitalize(text);
    } else if (act == null) {
      act = await showActivityPicker(
        context,
        title: s.isTr ? 'Sayaç Başlatmak İçin Seç' : 'Choose Activity for Timer',
      );
      if (act == null || !mounted) return;
    }

    if (act != null && _warnIfTiming(act)) {
      _resetComposer();
      return;
    }

    // Yeni aktivite ancak sayaç türü seçilince oluşturulur; pencere kapatılırsa geride boş aktivite kalmaz.
    final shown = act ?? Activity(id: 0, name: trCapitalize(newName!), emoji: _draftEmoji, createdAt: 0);
    final config = await showTimerModeDialog(context, shown);
    if (config == null || !mounted) return;

    act ??= await store.addActivity(newName!, emoji: _draftEmoji);
    await _applyDraftEmoji(act);
    await _startTimer(act, mode: config.mode, targetMs: config.targetMs, note: _noteController.text);
    _resetComposer();
  }

  Future<void> _startTimerForActivity(Activity act) async {
    if (_warnIfTiming(act)) return;
    final config = await showTimerModeDialog(context, act);
    if (config == null || !mounted) return;
    await _startTimer(act, mode: config.mode, targetMs: config.targetMs);
  }

  /// Giriş kutusu sayfanın altına sabitlenir. Seçenekler ve öneriler yukarı doğru açılır, yazı satırı
  /// en altta (klavyenin hemen üstünde) kalır. [maxHeight] aşılırsa içerik kendi içinde kayar.
  Widget _buildComposer(double maxHeight) {
    final s = strings.value;
    final scheme = Theme.of(context).colorScheme;
    final q = _textController.text.trim();
    final suggestions = store.suggest(q, limit: 5);
    final showOptions = !_isTodoMode && (_showOptions || _selectedActivity != null);
    final showSuggestions = _selectedActivity == null && (q.isNotEmpty || _inputFocus.hasFocus);
    // Hiç aktivite yokken ne yazılabileceğini örnekler gösterir.
    final examples = showSuggestions && q.isEmpty && store.activities.isEmpty ? s.composerExamples : const <String>[];
    final plan = _plan();
    final hasText = q.isNotEmpty || _selectedActivity != null;
    final modeSelector = hasText
        ? _ComposerModeSelector(
            isEntrySelected: !_isTodoMode,
            isTodoSelected: _isTodoMode,
            onChanged: (todo) {
              setState(() {
                if (_selectedActivity != null && todo) {
                  _todoLinkedActivity ??= _selectedActivity;
                  _textController.text = _selectedActivity!.name;
                  _selectedActivity = null;
                  _showOptions = false;
                }
                _isTodoMode = todo;
                _textController.selection = TextSelection.collapsed(offset: _textController.text.length);
              });
            },
          )
        : null;
    final shownMeasureId = plan?.measureId ?? _selectedMeasureId;
    final shownQty = plan?.qty ?? _qty;

    final willCompleteTodos = (plan?.existing != null)
        ? store.predictCompletedTodos([
            BatchEntryInput(
              activityId: plan!.existing!.id,
              measureId: plan.measureId,
              qty: plan.qty,
              at: plan.startAt,
              endAt: plan.endAt,
            ),
          ])
        : const <Todo>[];

    return Card(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      elevation: 3,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: SingleChildScrollView(
          reverse: true,
          padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Options expanded (Measure & Quantity)
              if (showOptions) ...[
                Row(
                  children: [
                    // Emoji button
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () async {
                        final chosen = await showEmojiPicker(context, currentEmoji: _draftEmoji);
                        if (!mounted) return;
                        if (chosen != null) setState(() => _draftEmoji = chosen);
                      },
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          _draftEmoji?.isNotEmpty == true ? _draftEmoji! : '✨',
                          style: const TextStyle(fontSize: AppFont.title),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        s.selectMeasure,
                        style: TextStyle(
                          fontSize: AppFont.small,
                          fontWeight: FontWeight.bold,
                          color: scheme.primary,
                        ),
                      ),
                    ),
                    if (_selectedActivity != null)
                      IconButton(
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        tooltip: s.isTr ? 'Aktiviteyi düzenle' : 'Edit activity',
                        onPressed: () => showActivityEditDialog(context, _selectedActivity!),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                MeasureQtyPicker(
                  activityId: _selectedActivity?.id ?? plan?.existing?.id,
                  measureId: shownMeasureId,
                  qty: shownQty,
                  onChanged: (mId, qVal) {
                    setState(() {
                      if (mId != shownMeasureId) _measureTouched = true;
                      if (qVal != shownQty) _qtyTouched = true;
                      _selectedMeasureId = mId;
                      _qty = qVal;
                    });
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _noteController,
                  decoration: InputDecoration(
                    hintText: s.noteHint,
                    isDense: true,
                    prefixIcon: const Icon(Icons.notes, size: 20),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  ),
                ),
                const Divider(height: 20),
              ],

              // Suggestions while typing
              if (showSuggestions && (suggestions.isNotEmpty || examples.isNotEmpty)) ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final example in examples)
                      ActionChip(
                        avatar: const Icon(Icons.lightbulb_outline, size: 16),
                        label: Text(example),
                        onPressed: () {
                          _textController.text = example;
                          _textController.selection = TextSelection.collapsed(offset: example.length);
                          setState(() {});
                        },
                      ),
                    for (final a in suggestions)
                      GestureDetector(
                        onLongPress: () async {
                          HapticFeedback.mediumImpact();
                          final msg = await store.repeatLastEntry(a.id);
                          if (msg != null && mounted) {
                            showSnack(context, msg);
                          }
                        },
                        child: ActionChip(
                          tooltip: s.isTr
                              ? 'Dokun: seç · Basılı tut: son kaydı tekrarla'
                              : 'Tap: select · Long press: repeat last entry',
                          avatar: a.emoji != null ? Text(a.emoji!, style: const TextStyle(fontSize: AppFont.subtitle)) : null,
                          label: Text(a.name),
                          onPressed: () => _selectActivity(a),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
              ],

              if (modeSelector != null) ...[
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 4),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: modeSelector,
                  ),
                ),
              ],

              if (_isTodoMode && q.isNotEmpty) ...[
                _buildTodoComposerPreview(
                  q,
                  scheme,
                  s,
                  dueTime: _todoDueTime != null
                      ? formatDueTime(_todoDueTime!.hour, _todoDueTime!.minute)
                      : null,
                  onDateTap: _pickTodoDate,
                  onClearDate: () => setState(() {
                    _todoDueDate = null;
                    _todoDueTime = null;
                  }),
                  onTimeTap: _pickTodoTime,
                  onClearTime: () => setState(() => _todoDueTime = null),
                  onActivityTap: _pickTodoActivity,
                  onClearActivity: () => setState(() => _todoLinkedActivity = null),
                  showExplanation: false,
                ),
              ] else if (plan != null) ...[
                if (_isFuturePlan(plan)) ...[
                  () {
                    final hasTarget = (_measureTouched || _qtyTouched) && plan.existing != null;
                    final m = hasTarget ? store.measureById(plan.measureId) : null;
                    final validUnit = m != null && m.unitId.isNotEmpty;
                    final targetAmt = (hasTarget && validUnit) ? (m.amount * plan.qty) : null;
                    final targetU = (hasTarget && validUnit) ? m.unitId : null;
                    return _buildTodoComposerPreview(
                      q,
                      scheme,
                      s,
                      dueDate: plan.startAt,
                      dateChipTime: formatDueTime(plan.startAt.hour, plan.startAt.minute),
                      linkedActivity: plan.existing,
                      targetAmount: targetAmt,
                      targetUnit: targetU,
                      onDateTap: () => _pickEntryDateTime(plan.startAt),
                      onToggleOptions: _selectedActivity == null
                          ? () => setState(() => _showOptions = !_showOptions)
                          : null,
                      optionsOpen: showOptions,
                      showExplanation: true,
                    );
                  }(),
                ] else ...[
                  _ComposerPreview(
                    text: _planText(plan),
                    onToggleOptions: _selectedActivity == null
                        ? () => setState(() => _showOptions = !_showOptions)
                        : null,
                    optionsOpen: showOptions,
                    timeChip: InkWell(
                      key: const Key('composer-time-chip'),
                      onTap: () => _pickEntryDateTime(plan.startAt),
                      borderRadius: BorderRadius.circular(6),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                        decoration: BoxDecoration(
                          color: scheme.primary.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.access_time, size: 12, color: scheme.primary),
                            const SizedBox(width: 3),
                            Text(
                              _formatTimeChip(plan.startAt, endDt: plan.endAt, isTr: s.isTr),
                              style: TextStyle(
                                fontSize: AppFont.micro,
                                color: scheme.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (willCompleteTodos.isNotEmpty)
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final willComplete in willCompleteTodos)
                          Padding(
                            padding: const EdgeInsets.only(left: 6, bottom: 4),
                            child: Row(
                              children: [
                                Icon(Icons.check_circle_outline, size: 14, color: scheme.primary),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    s.isTr
                                        ? 'Bu kayıt "${willComplete.title}" yapılacağını tamamlar'
                                        : 'This entry completes "${willComplete.title}"',
                                    style: TextStyle(
                                      fontSize: AppFont.micro,
                                      color: scheme.primary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                ],
              ],

              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _textController,
                      focusNode: _inputFocus,
                      textCapitalization: TextCapitalization.sentences,
                      textInputAction: TextInputAction.done,
                      decoration: InputDecoration(
                        hintText: _isTodoMode ? (s.isTr ? 'Ne yapılacak?' : 'What needs to be done?') : s.composerHint,
                        border: InputBorder.none,
                        filled: false,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                        suffixIcon: _textController.text.isNotEmpty || _selectedActivity != null
                            ? IconButton(
                                icon: const Icon(Icons.clear, size: 18),
                                tooltip: s.isTr ? 'Temizle' : 'Clear',
                                onPressed: _resetComposer,
                              )
                            : null,
                      ),
                      onChanged: (text) {
                        setState(() {
                          if (text.trim().isEmpty) {
                            _isTodoMode = false;
                            _todoDueDate = null;
                            _todoDueTime = null;
                            _todoLinkedActivity = null;
                          }
                          if (_selectedActivity != null && _selectedActivity!.name != text) {
                            _selectedActivity = null;
                          }
                        });
                      },
                      onSubmitted: (_) {
                        if (!_isSubmitting) _onSubmitPressed();
                      },
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton.filledTonal(
                    tooltip: s.isTr ? 'Sesle Yaz' : 'Voice Input',
                    style: IconButton.styleFrom(
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.mic, size: 20),
                    onPressed: _openVoiceInput,
                  ),
                  if (!_isTodoMode)
                    IconButton.filledTonal(
                      tooltip: s.startStopwatch,
                      style: IconButton.styleFrom(
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: const Icon(Icons.timer_outlined, size: 20),
                      onPressed: _startStopwatchFromComposer,
                    ),
                  IconButton.filled(
                    key: const Key('composer-submit'),
                    tooltip: (_isTodoMode || _isFuturePlan(plan)) ? (s.isTr ? 'Yapılacak ekle' : 'Add to-do') : s.logButton,
                    style: IconButton.styleFrom(
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: Icon(
                      (_isTodoMode || _isFuturePlan(plan)) ? Icons.checklist_rounded : Icons.check_rounded,
                      size: 22,
                    ),
                    onPressed: ((q.isNotEmpty || _selectedActivity != null) && !_isSubmitting) ? _onSubmitPressed : null,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: store,
      builder: (context, _) {
        final s = strings.value;
        final isToday = sameDay(_currentDay, DateTime.now());
        final daySummary = store.getDaySummary(_currentDay);
        final subtitleParts = <String>[
          fmtDateShort(_currentDay, isTr: s.isTr),
          if (daySummary.count > 0) '${daySummary.count} ${s.entriesCountSuffix}',
          if (daySummary.totalTimeMinutes > 0) fmtAmount(daySummary.totalTimeMinutes, 'time'),
        ];
        return LayoutBuilder(
          builder: (context, constraints) {
            return Scaffold(
              appBar: AppBar(
                  automaticallyImplyLeading: false,
                  titleSpacing: 0,
                  title: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.chevron_left, size: 22),
                        tooltip: s.isTr ? 'Önceki gün' : 'Previous day',
                        padding: EdgeInsets.zero,
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(minWidth: 28, minHeight: 32),
                        onPressed: () => setState(() => _currentDay = subDays(_currentDay, 1)),
                      ),
                      Expanded(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () async {
                            final picked = await showDatePicker(
                              context: context,
                              initialDate: _currentDay,
                              firstDate: DateTime(2020),
                              lastDate: DateTime.now(),
                            );
                            if (!mounted) return;
                            if (picked != null) setState(() => _currentDay = dayStart(picked));
                          },
                          child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    fmtDayTitle(_currentDay, isTr: s.isTr),
                                    style: const TextStyle(fontSize: AppFont.subtitle, fontWeight: FontWeight.bold),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 2),
                                const Icon(Icons.arrow_drop_down, size: 18),
                              ],
                            ),
                            Text(
                              subtitleParts.join(' · '),
                              style: TextStyle(
                                fontSize: AppFont.micro,
                                color: Theme.of(context).colorScheme.onSurfaceVariant,
                                fontWeight: FontWeight.w500,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.chevron_right, size: 22),
                    tooltip: s.isTr ? 'Sonraki gün' : 'Next day',
                    padding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(minWidth: 28, minHeight: 32),
                    onPressed: isToday ? null : () => setState(() => _currentDay = addDays(_currentDay, 1)),
                  ),
                ],
              ),
              actions: [
                if (!isToday)
                  IconButton(
                    icon: const Icon(Icons.today_rounded),
                    tooltip: s.isTr ? 'Bugüne dön' : 'Go to today',
                    padding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                    onPressed: () => setState(() => _currentDay = dayStart(DateTime.now())),
                  ),
                IconButton(
                  icon: const Icon(Icons.search),
                  tooltip: s.isTr ? 'Kayıt & Not Ara' : 'Search Entries & Notes',
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                  onPressed: () async {
                    final res = await showSearch(
                      context: context,
                      delegate: TakipSearchDelegate(store: store),
                    );
                    if (!context.mounted) return;
                    if (res is DateTime) {
                      setState(() => _currentDay = dayStart(res));
                    } else if (res is Activity) {
                      _selectActivity(res);
                    }
                  },
                ),
                const SizedBox(width: 4),
              ],
            ),
            body: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (store.activeTimers.isNotEmpty)
                    ActiveTimersSection(timers: store.activeTimers),
                  TodaySummaryCard(
                    currentDay: _currentDay,
                    onStartTimer: _startTimerForActivity,
                  ),
                  const TodayTodosCard(),
                  TodayHealthPanel(
                    currentDay: _currentDay,
                    onRefresh: () => setState(() {}),
                  ),
                  TodayRoutinesPanel(currentDay: _currentDay),
                  TodayQuickShortcuts(
                    currentDay: _currentDay,
                    onStartTimer: _startTimerForActivity,
                  ),
                  if (store.activeRoadmaps.isNotEmpty)
                    TodayRoadmapPanel(
                      currentDay: _currentDay,
                      onStartTimer: _startTimerForActivity,
                    ),
                  TodayTimeline(
                    currentDay: _currentDay,
                    onStartTimer: _startTimerForActivity,
                  ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
            // Giriş kutusu kaydırılan içeriğin dışında, altta sabit durur; sayaçlar ve paneller ne kadar
            // uzarsa uzasın yeni kayıt tek dokunuş uzaktadır.
            bottomNavigationBar: _buildComposer(max(140.0, (constraints.maxHeight - kToolbarHeight) * 0.72)),
          );
          },
        );
      },
    );
  }
}
