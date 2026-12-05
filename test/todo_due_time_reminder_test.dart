import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:takip/data/db.dart';
import 'package:takip/data/models.dart';
import 'package:takip/data/store.dart';
import 'package:takip/logic/format.dart';
import 'package:takip/logic/l10n.dart';
import 'package:takip/services/notification_service.dart';
import 'package:takip/ui/components/today_todos_card.dart';
import 'package:takip/ui/components/todo_quick_add_sheet.dart';
import 'package:takip/ui/components/todo_tile.dart';
import 'package:takip/ui/settings_pages.dart';
import 'package:takip/ui/tabs/todos_tab.dart';
import 'package:takip/ui/today_page.dart';
import 'package:takip/ui/todo_edit_page.dart';
import 'package:takip/widget_sync.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

import 'support/fonts.dart';
import 'support/real_db.dart';

class _ScheduledRecord {
  final int id;
  final String title;
  final String body;
  final DateTime scheduledAt;
  final bool exact;

  const _ScheduledRecord({
    required this.id,
    required this.title,
    required this.body,
    required this.scheduledAt,
    required this.exact,
  });
}

class _FakeTodoReminderBackend implements TodoReminderBackend {
  final Map<int, _ScheduledRecord> scheduled = {};
  final List<int> cancelled = [];
  bool failExact = false;

  /// Yapılacak dışındaki bildirimlerin (ör. sayaç/su) iptal edilmediğini doğrulamak için.
  final List<int> foreignPendingIds = [];

  @override
  Future<List<int>> pendingIds() async => [
    ...foreignPendingIds,
    ...scheduled.keys,
  ];

  @override
  Future<void> cancel(int id) async {
    cancelled.add(id);
    scheduled.remove(id);
  }

  @override
  Future<void> schedule({
    required int id,
    required String title,
    required String body,
    required DateTime scheduledAt,
    required bool exact,
  }) async {
    if (exact && failExact) {
      throw StateError('exact alarm permission denied');
    }
    scheduled[id] = _ScheduledRecord(
      id: id,
      title: title,
      body: body,
      scheduledAt: scheduledAt,
      exact: exact,
    );
  }
}

Future<void> _settleStore(WidgetTester tester) async {
  for (var i = 0; i < 15; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _pumpToday(
  WidgetTester tester, {
  AppLanguage lang = AppLanguage.tr,
  double textScale = 1.0,
  Size? surfaceSize,
}) async {
  if (surfaceSize != null) {
    tester.view.physicalSize = Size(
      surfaceSize.width * 2.0,
      surfaceSize.height * 2.0,
    );
    tester.view.devicePixelRatio = 2.0;
  }
  await tester.runAsync(() async {
    await store.load();
    await store.setLanguage(lang);
  });
  await tester.pumpWidget(
    MaterialApp(
      locale: Locale(lang.name),
      theme: ThemeData(fontFamily: 'Roboto'),
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: TodayPage(focusRequest: ValueNotifier<int>(0)),
      ),
    ),
  );
  await tester.pump();
}

Future<void> _finish(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.runAsync(() async {
    await store.setLanguage(AppLanguage.tr);
    for (final t in List.of(store.activeTimers)) {
      await store.cancelTimer(t.id);
    }
  });
  await tester.pump(const Duration(seconds: 6));
}

Finder get _composerField => find.byType(TextField).last;
Finder get _submitButton => find.byKey(const Key('composer-submit'));

void _setComposerTime(WidgetTester tester, DateTime? dt) {
  final state = tester.state(
    find.byWidgetPredicate((w) => w.runtimeType.toString() == '_TodayView'),
  );
  (state as dynamic).setCustomEntryTimeForTesting(dt);
}

void main() {
  useRealDatabase();

  setUpAll(() async {
    await loadRealFont();
    await initializeDateFormatting('tr_TR');
    await initializeDateFormatting('en_US');
    Intl.defaultLocale = 'tr_TR';
  });

  group('Veri ve veritabanı geçişi', () {
    test('due_time sütunu olmayan eski veritabanı açılınca sütun eklenir ve veriler korunur', () async {
      final dbPath = p.join(await getDatabasesPath(), 'takip.db');
      final legacyDb = await openDatabase(
        dbPath,
        version: AppDb.currentVersion,
        onCreate: (db, _) async {
          await AppDb.createSchema(db);
          // Eski todos tablosu: due_time sütunu yok
          await db.execute('''CREATE TABLE todos(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            title TEXT NOT NULL,
            note TEXT,
            created_at INTEGER NOT NULL,
            due_date TEXT,
            target_amount REAL,
            target_unit TEXT,
            done_at INTEGER,
            manual_state TEXT,
            sort_order INTEGER NOT NULL DEFAULT 0)''');
          await db.execute('''CREATE TABLE todo_links(
            todo_id INTEGER NOT NULL,
            activity_id INTEGER NOT NULL,
            PRIMARY KEY(todo_id, activity_id))''');
          await db.insert('todos', {
            'title': 'Eski yapılacak',
            'note': 'Korunmalı',
            'created_at': 1000,
            'due_date': '2026-12-10',
          });
        },
      );
      expect(await AppDb.hasColumn(legacyDb, 'todos', 'due_time'), isFalse);
      await legacyDb.close();

      // Uygulama açılışı: AppDb.open() ensureUpToDate ile sütunu ekler, sürüm değişmez
      final s = await openStore();
      final d = await s.db;
      expect(await AppDb.hasColumn(d, 'todos', 'due_time'), isTrue);
      expect(await d.getVersion(), AppDb.currentVersion);
      expect(s.todos, hasLength(1));
      expect(s.todos.single.title, 'Eski yapılacak');
      expect(s.todos.single.note, 'Korunmalı');
      expect(s.todos.single.dueDate, '2026-12-10');
      expect(s.todos.single.dueTime, isNull);

      // Yeni saat eklenip tekrar okunabilmeli
      await s.updateTodo(s.todos.single.copyWith(dueTime: '09:30'));
      final s2 = await openStore();
      expect(s2.todos.single.dueTime, '09:30');
    });

    test('JSON yedek gidiş-dönüş saati korur; due_time içermeyen eski yedek sorunsuz içe aktarılır', () async {
      final s = await openStore();
      await s.createTodo(
        Todo(
          id: 0,
          title: 'Dişçi randevusu',
          createdAt: 1000,
          dueDate: '2026-12-15',
          dueTime: '14:45',
        ),
      );
      await s.setTodoRemindersEnabled(false);

      final exported = await s.exportJson();
      expect(exported, contains('"due_time": "14:45"'));

      // Yeni temiz bir kurulum gibi içeriği değiştirip geri yükle
      await s.deleteTodo(s.todos.single.id);
      await s.setTodoRemindersEnabled(true);
      expect(s.todos, isEmpty);

      await s.importJson(exported);
      expect(s.todos, hasLength(1));
      expect(s.todos.single.title, 'Dişçi randevusu');
      expect(s.todos.single.dueDate, '2026-12-15');
      expect(s.todos.single.dueTime, '14:45');
      expect(s.todoRemindersEnabled, isFalse);

      // due_time anahtarı hiç olmayan eski yedek
      final legacyBackup = {
        'app': 'seyir',
        'version': AppDb.currentVersion,
        'exportedAt': '2026-11-20T10:00:00.000',
        'units': [],
        'measures': [],
        'activities': [],
        'entries': [],
        'goals': [],
        'goal_links': [],
        'quick_items': [],
        'settings': [],
        'active_timers': [],
        'roadmaps': [],
        'roadmap_steps': [],
        'activity_properties': [],
        'activity_reminders': [],
        'routines': [],
        'routine_items': [],
        'goal_checkins': [],
        'todos': [
          {
            'id': 5,
            'title': 'Eski yedekten iş',
            'note': null,
            'created_at': 2000,
            'due_date': '2026-12-20',
            'target_amount': null,
            'target_unit': null,
            'done_at': null,
            'manual_state': null,
            'sort_order': 0,
          },
        ],
        'todo_links': [],
      };
      await s.importJson(jsonEncode(legacyBackup));
      expect(s.todos, hasLength(1));
      expect(s.todos.single.title, 'Eski yedekten iş');
      expect(s.todos.single.dueDate, '2026-12-20');
      expect(s.todos.single.dueTime, isNull);
      // Ayar kaydı yoksa varsayılan AÇIK
      expect(s.todoRemindersEnabled, isTrue);
    });

    test(
      'saat tarihsiz kaydedilemez ve postponeTodo tarihi kaydırıp saati korur',
      () async {
        final s = await openStore();
        final dateless = await s.createTodo(
          Todo(id: 0, title: 'Tarihsiz', createdAt: 1000, dueTime: '09:00'),
        );
        expect(dateless.dueDate, isNull);
        expect(dateless.dueTime, isNull);

        final timed = await s.createTodo(
          Todo(
            id: 0,
            title: 'Toplantı',
            createdAt: 1000,
            dueDate: '2026-12-04',
            dueTime: '09:15',
          ),
        );
        await s.postponeTodo(timed.id, now: DateTime(2026, 12, 4, 8, 0));
        expect(timed.dueDate, '2026-12-05');
        expect(timed.dueTime, '09:15');

        // Tarih kaldırılınca saat de kalkar
        await s.updateTodo(timed.copyWith(clearDueDate: true));
        final reloaded = await openStore();
        final updated = reloaded.todos.firstWhere((t) => t.id == timed.id);
        expect(updated.dueDate, isNull);
        expect(updated.dueTime, isNull);
      },
    );

    test('todoWidgetPayload dueTime alanını içerir', () async {
      final s = await openStore();
      await s.createTodo(
        Todo(
          id: 0,
          title: 'İlaç al',
          createdAt: 1000,
          dueDate: '2026-12-04',
          dueTime: '21:00',
        ),
      );
      final payload = s.todoWidgetPayload(at: DateTime(2026, 12, 4, 10, 0));
      final items = payload['items'] as List<Map<String, Object?>>;
      expect(items.single['due'], '2026-12-04');
      expect(items.single['dueTime'], '21:00');
    });

    test('aynı günde saatli yapılacaklar saate göre (saatliler önce) sıralanır', () async {
      final s = await openStore();
      await s.createTodo(
        Todo(id: 0, title: 'Saatsiz erken', createdAt: 100, dueDate: '2026-12-04'),
      );
      await s.createTodo(
        Todo(id: 0, title: 'Akşam işi', createdAt: 200, dueDate: '2026-12-04', dueTime: '18:00'),
      );
      await s.createTodo(
        Todo(id: 0, title: 'Sabah işi 2', createdAt: 400, dueDate: '2026-12-04', dueTime: '09:00'),
      );
      await s.createTodo(
        Todo(id: 0, title: 'Sabah işi 1', createdAt: 300, dueDate: '2026-12-04', dueTime: '09:00'),
      );
      await s.createTodo(
        Todo(id: 0, title: 'Saatsiz geç', createdAt: 500, dueDate: '2026-12-04'),
      );

      final sorted = List<Todo>.from(s.todos)..sort(compareTodosBySchedule);
      expect(sorted.map((t) => t.title).toList(), [
        'Sabah işi 1',
        'Sabah işi 2',
        'Akşam işi',
        'Saatsiz erken',
        'Saatsiz geç',
      ]);

      final payload = s.todoWidgetPayload(at: DateTime(2026, 12, 4, 8, 0));
      final items = payload['items'] as List<Map<String, Object?>>;
      expect(items.map((m) => m['t']).toList(), [
        'Sabah işi 1',
        'Sabah işi 2',
        'Akşam işi',
        'Saatsiz erken',
        'Saatsiz geç',
      ]);
    });
  });

  group('Saf zamanlama fonksiyonu ve bildirim eşitlemesi', () {
    test('todoReminderSchedule: gelecek/geçmiş/saatsiz/tamamlanmış/silinmiş/ertelenmiş durumlar (00:03 ve 23:50 dahil)', () async {
      final s = await openStore();
      final act = await s.addActivity('Koşu', emoji: '🏃');

      // Gece 00:03 ve 23:50 sınır saatlerinde sabit now ile saat diliminden bağımsız doğrula
      final nowEarly = DateTime(2026, 12, 4, 0, 3);
      final nowLate = DateTime(2026, 12, 4, 23, 50);

      final futureToday = await s.createTodo(
        Todo(
          id: 0,
          title: 'Sabah sporu',
          createdAt: 1000,
          dueDate: '2026-12-04',
          dueTime: '09:00',
        ),
      );
      final exactNow = await s.createTodo(
        Todo(
          id: 0,
          title: 'Tam şimdi',
          createdAt: 1000,
          dueDate: '2026-12-04',
          dueTime: '00:03',
        ),
      );
      final pastTodo = await s.createTodo(
        Todo(
          id: 0,
          title: 'Geçmiş',
          createdAt: 1000,
          dueDate: '2026-12-03',
          dueTime: '23:59',
        ),
      );
      final noTime = await s.createTodo(
        Todo(id: 0, title: 'Saatsiz', createdAt: 1000, dueDate: '2026-12-05'),
      );
      final manuallyDone = await s.createTodo(
        Todo(
          id: 0,
          title: 'Elle bitti',
          createdAt: 1000,
          dueDate: '2026-12-05',
          dueTime: '10:00',
          doneAt: 1500,
        ),
      );
      final linkedTodo = await s.createTodo(
        Todo(
          id: 0,
          title: '5 km koş',
          createdAt: DateTime(2026, 12, 3, 12, 0).millisecondsSinceEpoch,
          dueDate: '2026-12-05',
          dueTime: '07:30',
          targetAmount: 5,
          targetUnit: 'km',
        ),
        activityIds: [act.id],
      );

      var sched = todoReminderSchedule(
        s.todos,
        now: nowEarly,
        isCompleted: (t) => s.todoProgress(t).isCompleted,
      );
      expect(sched.keys, unorderedEquals([futureToday.id, linkedTodo.id]));
      expect(sched[futureToday.id], DateTime(2026, 12, 4, 9, 0));
      expect(sched[linkedTodo.id], DateTime(2026, 12, 5, 7, 30));
      expect(sched.containsKey(exactNow.id), isFalse);
      expect(sched.containsKey(pastTodo.id), isFalse);
      expect(sched.containsKey(noTime.id), isFalse);
      expect(sched.containsKey(manuallyDone.id), isFalse);

      // 23:50'de bugün 09:00 artık geçmiştedir, yarın 07:30 kalır
      sched = todoReminderSchedule(
        s.todos,
        now: nowLate,
        isCompleted: (t) => s.todoProgress(t).isCompleted,
      );
      expect(sched.keys, [linkedTodo.id]);
      expect(sched[linkedTodo.id], DateTime(2026, 12, 5, 7, 30));

      // Bağlı aktivite kaydı hedefi tamamlayınca hatırlatma düşer
      final added = await s.addEntry(
        act.id,
        value: 5,
        unitId: 'km',
        at: DateTime(2026, 12, 4, 8, 0),
      );
      sched = todoReminderSchedule(
        s.todos,
        now: nowEarly,
        isCompleted: (t) => s.todoProgress(t).isCompleted,
      );
      expect(sched.containsKey(linkedTodo.id), isFalse);

      // Kayıt silinince bağlı yapılacak tekrar açılır ve hatırlatma geri gelir
      await s.deleteEntry(added.entry);
      sched = todoReminderSchedule(
        s.todos,
        now: nowEarly,
        isCompleted: (t) => s.todoProgress(t).isCompleted,
      );
      expect(sched[linkedTodo.id], DateTime(2026, 12, 5, 7, 30));

      // Elle tamamlamayı geri alınca yeniden zamanlanır
      await s.toggleTodo(manuallyDone.id, completed: false);
      sched = todoReminderSchedule(
        s.todos,
        now: nowEarly,
        isCompleted: (t) => s.todoProgress(t).isCompleted,
      );
      expect(sched[manuallyDone.id], DateTime(2026, 12, 5, 10, 0));

      // Erteleme: ertesi gün aynı saat
      await s.postponeTodo(futureToday.id, now: nowEarly);
      sched = todoReminderSchedule(
        s.todos,
        now: nowEarly,
        isCompleted: (t) => s.todoProgress(t).isCompleted,
      );
      expect(sched[futureToday.id], DateTime(2026, 12, 5, 9, 0));

      // Silinen yapılacak artık listede yok
      await s.deleteTodo(futureToday.id);
      sched = todoReminderSchedule(
        s.todos,
        now: nowEarly,
        isCompleted: (t) => s.todoProgress(t).isCompleted,
      );
      expect(sched.containsKey(futureToday.id), isFalse);
    });

    test(
      'todoReminderTzTarget tz.local UTC kalsa da gerçek bölgede olsa da mutlak anı korur',
      () {
        tz.initializeTimeZones();
        final previousLocal = tz.local;
        addTearDown(() => tz.setLocalLocation(previousLocal));

        final samples = [
          DateTime(2026, 12, 4, 0, 3),
          DateTime(2026, 12, 4, 9, 0),
          DateTime(2026, 12, 4, 23, 50),
        ];

        // FlutterTimezone ayarının başarısız olup tz.local'ın UTC kaldığı durum
        tz.setLocalLocation(tz.UTC);
        for (final triggerAt in samples) {
          final target = todoReminderTzTarget(triggerAt);
          expect(target.location, tz.UTC);
          expect(
            target.millisecondsSinceEpoch,
            triggerAt.millisecondsSinceEpoch,
          );
        }

        // tz.local gerçek bir bölgeye ayarlıyken (ör. Europe/Istanbul)
        final istanbul = tz.getLocation('Europe/Istanbul');
        tz.setLocalLocation(istanbul);
        for (final triggerAt in samples) {
          final target = todoReminderTzTarget(triggerAt);
          expect(target.location, istanbul);
          expect(
            target.millisecondsSinceEpoch,
            triggerAt.millisecondsSinceEpoch,
          );
        }
      },
    );

    test('ayar anahtarı saklanır; kapalıyken syncTodoReminders hiçbir şey kurmaz ve mevcutları iptal eder', () async {
      final backend = _FakeTodoReminderBackend()
        ..foreignPendingIds.addAll([3101, 3200, 10005]);
      NotificationService.todoReminderBackendForTest = backend;
      addTearDown(() => NotificationService.todoReminderBackendForTest = null);

      final s = await openStore();
      expect(s.todoRemindersEnabled, isTrue);

      final now = DateTime(2026, 12, 4, 8, 0);
      final todo = await s.createTodo(
        Todo(
          id: 0,
          title: 'Su iç',
          createdAt: 1000,
          dueDate: '2026-12-04',
          dueTime: '10:30',
        ),
      );

      await NotificationService.syncTodoReminders(s, now: now);
      final expectedId = NotificationService.todoReminderNotificationId(
        todo.id,
      );
      expect(backend.scheduled.keys, [expectedId]);
      expect(backend.scheduled[expectedId]!.title, 'Su iç');
      expect(backend.scheduled[expectedId]!.body, 'Yapılacak · 10:30');
      expect(
        backend.scheduled[expectedId]!.scheduledAt,
        DateTime(2026, 12, 4, 10, 30),
      );
      expect(backend.scheduled[expectedId]!.exact, isTrue);

      // İngilizce dilde bildirim metni güncellenir
      await s.setLanguage(AppLanguage.en);
      await NotificationService.syncTodoReminders(s, now: now);
      expect(backend.scheduled[expectedId]!.body, 'To-do · 10:30');
      await s.setLanguage(AppLanguage.tr);

      // Global strings farklı dildeyken bile syncTodoReminders verilen appStore.language değerini kullanır
      strings.value = const AppStrings(AppLanguage.en);
      await NotificationService.syncTodoReminders(s, now: now);
      expect(backend.scheduled[expectedId]!.body, 'Yapılacak · 10:30');
      strings.value = const AppStrings(AppLanguage.tr);

      // Kesin alarm izni yoksa / hata verirse inexactAllowWhileIdle'a düşer
      backend.failExact = true;
      await NotificationService.syncTodoReminders(s, now: now);
      expect(backend.scheduled[expectedId]!.exact, isFalse);
      backend.failExact = false;

      // Ayar kapatılınca kalıcı olur, yapılacak hatırlatmaları iptal edilir, diğer bildirimlere dokunulmaz
      await s.setTodoRemindersEnabled(false);
      expect(s.todoRemindersEnabled, isFalse);
      expect(backend.scheduled, isEmpty);
      expect(backend.cancelled, contains(expectedId));
      expect(backend.cancelled, isNot(contains(3101)));
      expect(backend.cancelled, isNot(contains(3200)));
      expect(backend.cancelled, isNot(contains(10005)));

      // Kapalıyken syncTodoReminders tekrar çağrılsa bile hiçbir şey kurmaz
      await NotificationService.syncTodoReminders(s, now: now);
      expect(backend.scheduled, isEmpty);

      // Yeni açılan store ayarı kapalı okur
      final reloaded = await openStore();
      expect(reloaded.todoRemindersEnabled, isFalse);

      // Ayar tekrar açılınca hatırlatma yeniden kurulur
      await s.setTodoRemindersEnabled(true);
      await NotificationService.syncTodoReminders(s, now: now);
      expect(backend.scheduled.keys, [expectedId]);
    });

    test('store değişiklikleri ve widget arka plan yolu hatırlatmaları otomatik eşitler', () async {
      final backend = _FakeTodoReminderBackend();
      NotificationService.todoReminderBackendForTest = backend;
      addTearDown(() => NotificationService.todoReminderBackendForTest = null);

      await store.load();
      final tomorrow = addDays(DateTime.now(), 1);
      final tomorrowStr = DateFormat('yyyy-MM-dd').format(tomorrow);

      final todo = await store.createTodo(
        Todo(
          id: 0,
          title: 'Widget işi',
          createdAt: 1000,
          dueDate: tomorrowStr,
          dueTime: '09:00',
        ),
      );
      final notifId = NotificationService.todoReminderNotificationId(todo.id);

      // Debounced eşitleme (200ms) tamamlanınca kurulmuş olmalı
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(backend.scheduled.containsKey(notifId), isTrue);

      // Widget dokunuşuyla (arka plan yolu) tamamlanınca hemen iptal edilmeli
      await widgetBackgroundCallback(
        Uri.parse('takip://todo_toggle?id=${todo.id}'),
      );
      expect(backend.scheduled.containsKey(notifId), isFalse);
      expect(backend.cancelled, contains(notifId));

      // Tekrar widget dokunuşuyla geri açılınca yeniden kurulmalı
      await widgetBackgroundCallback(
        Uri.parse('takip://todo_toggle?id=${todo.id}'),
      );
      expect(backend.scheduled.containsKey(notifId), isTrue);
    });

    test('TodoTile.formatDueLabel saatli ve saatsiz Türkçe/İngilizce biçimleri doğru üretir', () {
      final now = DateTime(2026, 12, 4, 10, 0);
      expect(
        TodoTile.formatDueLabel('2026-12-04', true, dueTime: '14:30', now: now),
        'bugün 14:30',
      );
      expect(
        TodoTile.formatDueLabel('2026-12-05', true, dueTime: '09:00', now: now),
        'yarın 09:00',
      );
      expect(
        TodoTile.formatDueLabel(
          '2026-12-04',
          false,
          dueTime: '14:30',
          now: now,
        ),
        'today 14:30',
      );
      expect(
        TodoTile.formatDueLabel(
          '2026-12-05',
          false,
          dueTime: '09:00',
          now: now,
        ),
        'tomorrow 09:00',
      );
      expect(TodoTile.formatDueLabel('2026-12-05', true, now: now), 'yarın');
    });
  });

  group('Günlük kutusu, Hızlı Ekleme, Düzenleme ve Kart arayüz testleri', () {
    testWidgets(
      'ileri zaman kuralı yarın 09:00 seçilince dueDate yarın, dueTime 09:00 ve önizleme Yarın 09:00',
      (tester) async {
        await tester.runAsync(() async {
          await store.load();
          await store.addActivity('Koşu', emoji: '🏃');
        });
        await _pumpToday(tester);

        await tester.enterText(_composerField, 'koşu');
        await tester.pump();

        final tomorrow = addDays(DateTime.now(), 1);
        final tomorrowAt9 = DateTime(
          tomorrow.year,
          tomorrow.month,
          tomorrow.day,
          9,
          0,
        );
        _setComposerTime(tester, tomorrowAt9);
        await tester.pump();

        expect(find.text('Yarın 09:00'), findsOneWidget);

        await tester.tap(_submitButton);
        await _settleStore(tester);

        expect(store.todos, hasLength(1));
        final todo = store.todos.single;
        expect(todo.dueDate, DateFormat('yyyy-MM-dd').format(tomorrow));
        expect(todo.dueTime, '09:00');

        // İngilizce önizleme kontrolü
        await tester.runAsync(() => store.setLanguage(AppLanguage.en));
        await tester.pump();
        await tester.enterText(_composerField, 'run');
        await tester.pump();
        _setComposerTime(tester, tomorrowAt9);
        await tester.pump();
        expect(find.text('Tomorrow 09:00'), findsOneWidget);

        await _finish(tester);
      },
    );

    testWidgets(
      'yapılacak modunda saat çipi ekle/kaldır ve tarih kaldırılınca saat kalkar',
      (tester) async {
        await _pumpToday(tester);

        await tester.enterText(_composerField, 'Fatura öde');
        await tester.pump();

        await tester.tap(find.byKey(const Key('mode-selector-todo')));
        await tester.pump();

        // Tarih yokken saat çipi görünmez
        expect(find.byKey(const Key('composer-todo-time-chip')), findsNothing);

        // Tarih seç
        await tester.tap(find.byKey(const Key('composer-time-chip')));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(TextButton).last);
        await tester.pumpAndSettle();

        // Tarih varken "Saat ekle" çipi görünür
        expect(
          find.byKey(const Key('composer-todo-time-chip')),
          findsOneWidget,
        );
        expect(find.text('Saat ekle'), findsOneWidget);

        // Saat seç (varsayılan 09:00'ı onayla)
        await tester.tap(find.byKey(const Key('composer-todo-time-chip')));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(TextButton).last);
        await tester.pumpAndSettle();

        expect(find.text('09:00'), findsOneWidget);
        expect(
          find.byKey(const Key('composer-todo-time-clear')),
          findsOneWidget,
        );

        // Saati × ile kaldır
        await tester.tap(find.byKey(const Key('composer-todo-time-clear')));
        await tester.pump();
        expect(find.text('Saat ekle'), findsOneWidget);

        // Tekrar saat ekle, sonra tarihi kaldır -> saat de kalkar
        await tester.tap(find.byKey(const Key('composer-todo-time-chip')));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(TextButton).last);
        await tester.pumpAndSettle();
        expect(find.text('09:00'), findsOneWidget);

        await tester.tap(find.byKey(const Key('composer-todo-date-clear')));
        await tester.pump();
        expect(find.text('Tarihsiz'), findsOneWidget);
        expect(find.byKey(const Key('composer-todo-time-chip')), findsNothing);

        // Tarih + saat seçip kaydet
        await tester.tap(find.byKey(const Key('composer-time-chip')));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(TextButton).last);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('composer-todo-time-chip')));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(TextButton).last);
        await tester.pumpAndSettle();

        await tester.tap(_submitButton);
        await _settleStore(tester);

        expect(store.todos, hasLength(1));
        expect(store.todos.single.title, 'Fatura öde');
        expect(store.todos.single.dueTime, '09:00');

        await _finish(tester);
      },
    );

    testWidgets(
      'yapılacak modunda saat seçilip Kayıt moduna geçilerek metin temizlenince eski saat taşınmaz',
      (tester) async {
        await _pumpToday(tester);

        await tester.enterText(_composerField, 'İlk iş');
        await tester.pump();
        await tester.tap(find.byKey(const Key('mode-selector-todo')));
        await tester.pump();

        // Tarih ve saat (09:00) seç
        await tester.tap(find.byKey(const Key('composer-time-chip')));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(TextButton).last);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('composer-todo-time-chip')));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(TextButton).last);
        await tester.pumpAndSettle();
        expect(find.text('09:00'), findsOneWidget);

        // Kayıt moduna geç, ardından metni tamamen sil
        await tester.tap(find.byKey(const Key('mode-selector-entry')));
        await tester.pump();
        await tester.enterText(_composerField, '');
        await tester.pump();

        // Yeni bir yapılacak yazıp tekrar tarih seç: eski 09:00 geri gelmemeli
        await tester.enterText(_composerField, 'İkinci iş');
        await tester.pump();
        await tester.tap(find.byKey(const Key('mode-selector-todo')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('composer-time-chip')));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(TextButton).last);
        await tester.pumpAndSettle();

        expect(find.text('Saat ekle'), findsOneWidget);
        expect(find.text('09:00'), findsNothing);

        await _finish(tester);
      },
    );

    testWidgets(
      'TodayTodosCard ve TodosView aynı gündeki yapılacakları saate göre sıralar',
      (tester) async {
        await tester.runAsync(() async {
          await store.load();
          final todayStr = DateFormat('yyyy-MM-dd').format(DateTime.now());
          await store.createTodo(
            Todo(id: 0, title: 'Saatsiz görev', createdAt: 1000, dueDate: todayStr),
          );
          await store.createTodo(
            Todo(id: 0, title: 'Akşam görevi', createdAt: 2000, dueDate: todayStr, dueTime: '18:00'),
          );
          await store.createTodo(
            Todo(id: 0, title: 'Sabah görevi', createdAt: 3000, dueDate: todayStr, dueTime: '09:00'),
          );
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(fontFamily: 'Roboto'),
            home: const Scaffold(body: TodayTodosCard()),
          ),
        );
        await tester.pump();

        expect(
          tester.getTopLeft(find.text('Sabah görevi')).dy,
          lessThan(tester.getTopLeft(find.text('Akşam görevi')).dy),
        );
        expect(
          tester.getTopLeft(find.text('Akşam görevi')).dy,
          lessThan(tester.getTopLeft(find.text('Saatsiz görev')).dy),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(fontFamily: 'Roboto'),
            home: const Scaffold(body: TodosView(showFab: false)),
          ),
        );
        await tester.pump();

        expect(
          tester.getTopLeft(find.text('Sabah görevi')).dy,
          lessThan(tester.getTopLeft(find.text('Akşam görevi')).dy),
        );
        expect(
          tester.getTopLeft(find.text('Akşam görevi')).dy,
          lessThan(tester.getTopLeft(find.text('Saatsiz görev')).dy),
        );

        await _finish(tester);
      },
    );

    testWidgets(
      'hızlı yapılacak penceresi ve düzenleme sayfasında saat ekle/kaldır; kartta saat görünür',
      (tester) async {
        await tester.runAsync(() => store.load());

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(fontFamily: 'Roboto'),
            home: const Scaffold(body: TodoQuickAddSheet()),
          ),
        );
        await tester.pumpAndSettle();

        // Tarih yokken saat çipi yok
        expect(find.byKey(const Key('quick-add-time-chip')), findsNothing);

        // Yarın çipini seç -> "Saat ekle" görünür
        await tester.tap(find.widgetWithText(FilterChip, 'Yarın'));
        await tester.pump();
        expect(find.text('Saat ekle'), findsOneWidget);

        // Saat seç (varsayılan 09:00), sonra kaldır, tekrar seç
        await tester.tap(find.byKey(const Key('quick-add-time-chip')));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(TextButton).last);
        await tester.pumpAndSettle();
        expect(find.text('09:00'), findsOneWidget);

        // Saati kaldır (InputChip delete)
        await tester.tap(
          find.descendant(
            of: find.byKey(const Key('quick-add-time-chip')),
            matching: find.byIcon(Icons.clear),
          ),
        );
        await tester.pump();
        expect(find.text('Saat ekle'), findsOneWidget);

        // Tekrar saat seç, sonra tarihi kaldır -> saat çipi de kalkar
        await tester.tap(find.byKey(const Key('quick-add-time-chip')));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(TextButton).last);
        await tester.pumpAndSettle();
        expect(find.text('09:00'), findsOneWidget);

        await tester.tap(find.widgetWithText(FilterChip, 'Yarın'));
        await tester.pump();
        expect(find.byKey(const Key('quick-add-time-chip')), findsNothing);

        // Tarih ve saati tekrar seçip kaydet
        await tester.tap(find.widgetWithText(FilterChip, 'Yarın'));
        await tester.pump();
        await tester.tap(find.byKey(const Key('quick-add-time-chip')));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(TextButton).last);
        await tester.pumpAndSettle();
        expect(find.text('09:00'), findsOneWidget);

        // Başlık yazıp ekle
        await tester.enterText(find.byType(TextField).first, 'Randevu');
        await tester.tap(find.text('Ekle'));
        await _settleStore(tester);

        expect(store.todos, hasLength(1));
        final todo = store.todos.single;
        expect(todo.dueTime, '09:00');

        // TodoTile üzerinde saat görünür ("yarın 09:00")
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(fontFamily: 'Roboto'),
            home: Scaffold(body: TodoTile(todo: todo)),
          ),
        );
        await tester.pump();
        expect(find.text('yarın 09:00'), findsOneWidget);

        // TodayTodosCard'da bugünkü saatli yapılacakta saat görünür
        final todayStr = DateFormat('yyyy-MM-dd').format(DateTime.now());
        await tester.runAsync(
          () => store.createTodo(
            Todo(
              id: 0,
              title: 'İlaç',
              createdAt: 2000,
              dueDate: todayStr,
              dueTime: '14:30',
            ),
          ),
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(fontFamily: 'Roboto'),
            home: const Scaffold(body: TodayTodosCard()),
          ),
        );
        await tester.pump();
        expect(find.text('14:30'), findsOneWidget);

        // TodoEditPage: mevcut saati göster, kaldır ve kaydet
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(fontFamily: 'Roboto'),
            home: TodoEditPage(todo: todo),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('09:00'), findsOneWidget);

        await tester.tap(find.byKey(const Key('todo-edit-time-clear')));
        await tester.pump();
        expect(find.text('Saat ekle'), findsOneWidget);

        await tester.tap(find.byTooltip('Kaydet'));
        await _settleStore(tester);

        final updated = store.todos.firstWhere((t) => t.id == todo.id);
        expect(updated.dueTime, isNull);
        expect(updated.dueDate, isNotNull);

        await _finish(tester);
      },
    );

    testWidgets(
      'Ayarlar › Bildirimler anahtarı Türkçe ve İngilizce görünür ve kalıcı değişir',
      (tester) async {
        await tester.runAsync(() => store.load());

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(fontFamily: 'Roboto'),
            home: const NotificationSettingsPage(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Yapılacak hatırlatmaları'), findsOneWidget);
        expect(store.todoRemindersEnabled, isTrue);

        await tester.tap(
          find.byKey(const Key('settings-todo-reminders-switch')),
        );
        await _settleStore(tester);
        expect(store.todoRemindersEnabled, isFalse);

        // İngilizce metin kontrolü
        await tester.runAsync(() => store.setLanguage(AppLanguage.en));
        await tester.pumpAndSettle();
        expect(find.text('To-do reminders'), findsOneWidget);

        await _finish(tester);
      },
    );

    testWidgets(
      '360 dp × 1,3 yazı boyutunda saat çipli ekranlar (TR ve EN) taşma yapmaz',
      (tester) async {
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        for (final lang in AppLanguage.values) {
          await tester.runAsync(() async {
            await store.load();
            await store.setLanguage(lang);
          });

          // 1. Günlük kutusu: ileri zaman önizlemesi ve Yapılacak modu saat çipi
          await _pumpToday(
            tester,
            lang: lang,
            surfaceSize: const Size(360, 640),
            textScale: 1.3,
          );
          await tester.enterText(
            _composerField,
            lang == AppLanguage.tr
                ? 'Yarın sabah önemli kontrol'
                : 'Important checkup tomorrow morning',
          );
          await tester.pump();
          final tomorrow = addDays(DateTime.now(), 1);
          _setComposerTime(
            tester,
            DateTime(tomorrow.year, tomorrow.month, tomorrow.day, 9, 0),
          );
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: 'future preview (${lang.name})',
          );

          await tester.tap(find.byKey(const Key('mode-selector-todo')));
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: 'todo mode (${lang.name})',
          );

          // 2. Hızlı yapılacak penceresi (tarih + saat çipi ile)
          await tester.pumpWidget(
            MaterialApp(
              locale: Locale(lang.name),
              theme: ThemeData(fontFamily: 'Roboto'),
              home: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
                child: const Scaffold(body: TodoQuickAddSheet()),
              ),
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(
            find.widgetWithText(
              FilterChip,
              lang == AppLanguage.tr ? 'Yarın' : 'Tomorrow',
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.text(lang == AppLanguage.tr ? 'Saat ekle' : 'Add time'),
            findsOneWidget,
          );
          expect(
            tester.takeException(),
            isNull,
            reason: 'quick add sheet (${lang.name})',
          );

          // 3. Yapılacak düzenleme sayfası (tarih + saat ile)
          final todo = await tester.runAsync(
            () => store.createTodo(
              Todo(
                id: 0,
                title: lang == AppLanguage.tr
                    ? 'Düzenlenecek yapılacak'
                    : 'To-do to edit',
                createdAt: 1000,
                dueDate: DateFormat('yyyy-MM-dd').format(tomorrow),
                dueTime: '09:45',
              ),
            ),
          );
          await tester.pumpWidget(
            MaterialApp(
              locale: Locale(lang.name),
              theme: ThemeData(fontFamily: 'Roboto'),
              home: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
                child: TodoEditPage(todo: todo!),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('09:45'), findsOneWidget);
          expect(
            tester.takeException(),
            isNull,
            reason: 'todo edit page (${lang.name})',
          );
        }

        await _finish(tester);
      },
    );
  });
}
