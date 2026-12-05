import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../data/models.dart';
import '../../data/store.dart';
import '../../logic/format.dart';
import '../../logic/l10n.dart';
import '../../logic/text_match.dart';
import '../../services/notification_service.dart';
import '../app_font.dart';
import '../common.dart';

/// Hızlı Todo ekleme bottom sheet'i. Yazılan metin olduğu gibi başlık olur; tarih ve bağlı aktivite
/// çiplerle seçilir.
class TodoQuickAddSheet extends StatefulWidget {
  const TodoQuickAddSheet({super.key});

  static DateTime tomorrowDate({DateTime? now}) {
    final today = now != null ? DateTime(now.year, now.month, now.day) : dayStart(DateTime.now());
    return addDays(today, 1);
  }

  static DateTime weekendDate({DateTime? now}) {
    final today = now != null ? DateTime(now.year, now.month, now.day) : dayStart(DateTime.now());
    final wd = today.weekday;
    final offset = (wd == 6 || wd == 7) ? 0 : (6 - wd);
    return addDays(today, offset);
  }

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const TodoQuickAddSheet(),
    );
  }

  @override
  State<TodoQuickAddSheet> createState() => _TodoQuickAddSheetState();
}

class _TodoQuickAddSheetState extends State<TodoQuickAddSheet> {
  final TextEditingController _controller = TextEditingController();
  final TextEditingController _amountController = TextEditingController();
  final FocusNode _focusNode = FocusNode();

  DateTime? _selectedDate;
  TimeOfDay? _selectedTime;
  Activity? _linkedActivity;
  String? _targetUnit;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _amountController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _pickCustomDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate ?? now,
      firstDate: now.subtract(const Duration(days: 365)),
      lastDate: now.add(const Duration(days: 365 * 3)),
    );
    if (!mounted) return;
    if (picked != null) {
      setState(() => _selectedDate = picked);
    }
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _selectedTime ?? const TimeOfDay(hour: 9, minute: 0),
    );
    if (!mounted || picked == null) return;
    setState(() => _selectedTime = picked);
    unawaited(NotificationService.ensureTodoReminderPermission());
  }

  Future<void> _pickActivity() async {
    final s = strings.value;
    final act = await showActivityPicker(
      context,
      title: s.isTr ? 'Aktivite Bağla' : 'Link Activity',
    );
    if (!mounted) return;
    if (act != null) {
      setState(() {
        _linkedActivity = act;
        _targetUnit ??= store.activityBaseUnit(act.id);
      });
    }
  }

  Future<void> _save() async {
    if (_isSaving) return;
    final title = _controller.text.trim();
    if (title.isEmpty) return;
    _isSaving = true;
    try {
      final dueDateStr = _selectedDate != null ? DateFormat('yyyy-MM-dd').format(_selectedDate!) : null;
      final dueTimeStr = (dueDateStr != null && _selectedTime != null)
          ? formatDueTime(_selectedTime!.hour, _selectedTime!.minute)
          : null;
      final amountText = _amountController.text.trim();
      final parsedAmount = (_linkedActivity != null && amountText.isNotEmpty) ? parseNum(amountText) : null;
      final targetAmount = (parsedAmount != null && parsedAmount > 0) ? parsedAmount : null;
      final targetUnit = targetAmount != null
          ? (_targetUnit ?? store.activityBaseUnit(_linkedActivity!.id))
          : null;

      final todo = Todo(
        id: 0,
        title: title,
        createdAt: DateTime.now().millisecondsSinceEpoch,
        dueDate: dueDateStr,
        dueTime: dueTimeStr,
        targetAmount: targetAmount,
        targetUnit: targetUnit,
      );

      await store.createTodo(
        todo,
        activityIds: _linkedActivity != null ? [_linkedActivity!.id] : null,
      );

      if (!mounted) return;

      // Alanı temizle ve açık bırak (art arda ekleme)
      _controller.clear();
      _amountController.clear();
      setState(() {
        _selectedDate = null;
        _selectedTime = null;
        _linkedActivity = null;
        _targetUnit = null;
      });

      if (mounted) {
        _focusNode.requestFocus();
        final s = strings.value;
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 2),
            content: Text(
              s.isTr ? '✓ Eklendi: $title' : '✓ Added: $title',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      } else {
        _isSaving = false;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = strings.value;
    final scheme = Theme.of(context).colorScheme;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final tomorrow = TodoQuickAddSheet.tomorrowDate(now: now);
    final weekend = TodoQuickAddSheet.weekendDate(now: now);

    return Container(
      padding: EdgeInsets.fromLTRB(
        16,
        14,
        16,
        16 + MediaQuery.of(context).viewInsets.bottom,
      ),
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SingleChildScrollView(
        child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: scheme.outlineVariant,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 12),

          Row(
            children: [
              Text(
                s.isTr ? 'Yeni Yapılacak' : 'New To-do',
                style: const TextStyle(
                  fontSize: AppFont.subtitle,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),

          TextField(
            controller: _controller,
            focusNode: _focusNode,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              hintText: s.isTr ? 'Ne yapılacak?' : 'What needs to be done?',
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
              filled: true,
              fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.3),
              suffixIcon: IconButton(
                icon: const Icon(Icons.arrow_upward_rounded),
                onPressed: _isSaving ? null : _save,
              ),
            ),
            onSubmitted: (_) {
              if (!_isSaving) _save();
            },
          ),

          const SizedBox(height: 10),

          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilterChip(
                avatar: const Icon(Icons.today_rounded, size: 16),
                label: Text(s.isTr ? 'Bugün' : 'Today'),
                selected: _selectedDate != null && sameDay(_selectedDate!, today),
                onSelected: (sel) {
                  setState(() {
                    _selectedDate = sel ? today : null;
                    if (_selectedDate == null) _selectedTime = null;
                  });
                },
              ),
              FilterChip(
                avatar: const Icon(Icons.wb_sunny_outlined, size: 16),
                label: Text(s.isTr ? 'Yarın' : 'Tomorrow'),
                selected: _selectedDate != null && sameDay(_selectedDate!, tomorrow),
                onSelected: (sel) {
                  setState(() {
                    _selectedDate = sel ? tomorrow : null;
                    if (_selectedDate == null) _selectedTime = null;
                  });
                },
              ),
              FilterChip(
                avatar: const Icon(Icons.weekend_outlined, size: 16),
                label: Text(s.isTr ? 'Hafta sonu' : 'Weekend'),
                selected: _selectedDate != null && sameDay(_selectedDate!, weekend),
                onSelected: (sel) {
                  setState(() {
                    _selectedDate = sel ? weekend : null;
                    if (_selectedDate == null) _selectedTime = null;
                  });
                },
              ),
              Builder(builder: (c) {
                final isToday = _selectedDate != null && sameDay(_selectedDate!, today);
                final isTomorrow = _selectedDate != null && sameDay(_selectedDate!, tomorrow);
                final isWeekend = _selectedDate != null && sameDay(_selectedDate!, weekend);
                final isCustomDate = _selectedDate != null && !isToday && !isTomorrow && !isWeekend;

                if (isCustomDate) {
                  return InputChip(
                    avatar: const Icon(Icons.calendar_month_outlined, size: 16),
                    label: Text(DateFormat.MMMd(s.isTr ? 'tr_TR' : 'en_US').format(_selectedDate!)),
                    selected: true,
                    onPressed: _pickCustomDate,
                    onDeleted: () => setState(() {
                      _selectedDate = null;
                      _selectedTime = null;
                    }),
                  );
                }

                return ActionChip(
                  avatar: const Icon(Icons.calendar_month_outlined, size: 16),
                  label: Text(s.isTr ? 'Tarih…' : 'Date…'),
                  onPressed: _pickCustomDate,
                );
              }),
              if (_selectedDate != null)
                if (_selectedTime != null)
                  InputChip(
                    key: const Key('quick-add-time-chip'),
                    avatar: const Icon(Icons.access_time, size: 16),
                    label: Text(formatDueTime(_selectedTime!.hour, _selectedTime!.minute)),
                    selected: true,
                    onPressed: _pickTime,
                    onDeleted: () => setState(() => _selectedTime = null),
                  )
                else
                  ActionChip(
                    key: const Key('quick-add-time-chip'),
                    avatar: const Icon(Icons.access_time, size: 16),
                    label: Text(s.isTr ? 'Saat ekle' : 'Add time'),
                    onPressed: _pickTime,
                  ),
              if (_linkedActivity != null)
                InputChip(
                  avatar: Text(_linkedActivity!.emoji ?? '🔹'),
                  label: Text(_linkedActivity!.name),
                  selected: true,
                  onPressed: _pickActivity,
                  onDeleted: () {
                    setState(() {
                      _linkedActivity = null;
                      _targetUnit = null;
                      _amountController.clear();
                    });
                  },
                )
              else
                ActionChip(
                  avatar: const Icon(Icons.link_rounded, size: 16),
                  label: Text(s.isTr ? 'Aktivite bağla' : 'Link activity'),
                  onPressed: _pickActivity,
                ),
            ],
          ),

          if (_linkedActivity != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: _amountController,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      isDense: true,
                      labelText: s.isTr ? 'Hedef miktar (isteğe bağlı)' : 'Target amount (optional)',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: DropdownButtonFormField<String>(
                    key: ValueKey(_targetUnit ?? store.activityBaseUnit(_linkedActivity!.id)),
                    initialValue: _targetUnit ?? store.activityBaseUnit(_linkedActivity!.id),
                    isDense: true,
                    decoration: InputDecoration(
                      isDense: true,
                      labelText: s.isTr ? 'Birim' : 'Unit',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    items: [
                      for (final u in store.allUnits)
                        DropdownMenuItem(
                          value: u.id,
                          child: Text(u.symbol.isNotEmpty ? u.symbol : u.name),
                        ),
                    ],
                    onChanged: (val) {
                      if (val != null) setState(() => _targetUnit = val);
                    },
                  ),
                ),
              ],
            ),
          ],

          const SizedBox(height: 12),

          FilledButton.icon(
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 13),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            icon: const Icon(Icons.add),
            label: Text(s.isTr ? 'Ekle' : 'Add'),
            onPressed: _isSaving ? null : _save,
          ),
        ],
      ),
      ),
    );
  }
}
