import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:takip/data/store.dart';
import 'package:takip/logic/format.dart';
import 'package:takip/logic/l10n.dart';
import 'package:takip/ui/today_page.dart';

import 'support/fonts.dart';
import 'support/real_db.dart';

Future<void> settleStore(WidgetTester tester) async {
  for (var i = 0; i < 15; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> pumpToday(
  WidgetTester tester, {
  AppLanguage lang = AppLanguage.tr,
  double textScale = 1.0,
  Size? surfaceSize,
}) async {
  if (surfaceSize != null) {
    tester.view.physicalSize = Size(surfaceSize.width * 2.0, surfaceSize.height * 2.0);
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

Future<void> finish(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.runAsync(() async {
    await store.setLanguage(AppLanguage.tr);
    for (final t in List.of(store.activeTimers)) {
      await store.cancelTimer(t.id);
    }
  });
  await tester.pump(const Duration(seconds: 6));
}

Finder get composerField => find.byType(TextField).last;
Finder get submitButton => find.byKey(const Key('composer-submit'));

void setComposerTime(WidgetTester tester, DateTime? dt) {
  final state = tester.state(find.byWidgetPredicate((w) => w.runtimeType.toString() == '_TodayView'));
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

  group('Kayıt Modunda İleri Zaman → Yapılacak Dönüşümü', () {
    testWidgets('1. Var olan aktivite + saat çipinden yarın seçimi (gerçek diyalog) yapılacak ekler ve geri alınabilir', (tester) async {
      await tester.runAsync(() async {
        await store.load();
        await store.addActivity('Koşu', emoji: '🏃');
      });
      await pumpToday(tester);

      await tester.enterText(composerField, 'koşu');
      await tester.pump();

      // Saat çipine dokun (showDatePicker açılır)
      await tester.tap(find.byKey(const Key('composer-time-chip')));
      await tester.pumpAndSettle();

      final now = DateTime.now();
      final tomorrow = addDays(now, 1);

      // Yarının gününü seç
      if (tomorrow.month != now.month) {
        await tester.tap(find.descendant(
          of: find.byType(DatePickerDialog),
          matching: find.byIcon(Icons.chevron_right),
        ));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text(tomorrow.day.toString()).first);
      await tester.pumpAndSettle();

      // Tarih seçiciyi onayla
      await tester.tap(find.byType(TextButton).last);
      await tester.pumpAndSettle();

      // Saat seçiciyi onayla
      await tester.tap(find.byType(TextButton).last);
      await tester.pumpAndSettle();

      // Önizlemede yapılacak açıklaması ve simgesi görünmeli
      expect(find.text('Gelecek zamanlı olduğu için yapılacak olarak eklenecek'), findsOneWidget);
      expect(tester.widget<IconButton>(submitButton).tooltip, 'Yapılacak ekle');

      // Gönder
      await tester.tap(submitButton);
      await settleStore(tester);

      expect(store.entries, isEmpty);
      expect(store.todos, hasLength(1));
      final todo = store.todos.single;
      expect(todo.title, 'koşu');
      expect(todo.dueDate, DateFormat('yyyy-MM-dd').format(tomorrow));
      expect(todo.linkedActivityIds, [store.exactMatch('Koşu')!.id]);

      // Geri al işlemi yapılacağı siler
      await tester.tap(find.text('Geri al'));
      await settleStore(tester);

      expect(store.todos, isEmpty);
      expect(store.entries, isEmpty);

      await finish(tester);
    });

    testWidgets('2. Bugünün ileri bir saati seçildiğinde takvim gününe yapılacak eklenir', (tester) async {
      await tester.runAsync(() async {
        await store.load();
        await store.addActivity('Kitap', emoji: '📚');
      });
      await pumpToday(tester);

      await tester.enterText(composerField, 'kitap');
      await tester.pump();

      final futureTime = DateTime.now().add(const Duration(hours: 2));
      final expectedDateStr = DateFormat('yyyy-MM-dd').format(futureTime);

      setComposerTime(tester, futureTime);
      await tester.pump();

      expect(find.text('Gelecek zamanlı olduğu için yapılacak olarak eklenecek'), findsOneWidget);
      expect(tester.widget<IconButton>(submitButton).tooltip, 'Yapılacak ekle');

      await tester.tap(submitButton);
      await settleStore(tester);

      expect(store.entries, isEmpty);
      expect(store.todos, hasLength(1));
      final todo = store.todos.single;
      expect(todo.title, 'kitap');
      expect(todo.dueDate, expectedDateStr);
      expect(todo.linkedActivityIds, [store.exactMatch('Kitap')!.id]);

      await finish(tester);
    });

    testWidgets('3. Yeni aktivite adı + ileri zaman yapılacak ekler, yeni aktivite oluşturulmaz', (tester) async {
      await tester.runAsync(() => store.load());
      final initialActCount = store.activities.length;
      await pumpToday(tester);

      await tester.enterText(composerField, 'yelken');
      await tester.pump();

      final futureTime = addDays(DateTime.now(), 2);
      setComposerTime(tester, futureTime);
      await tester.pump();

      expect(find.text('Gelecek zamanlı olduğu için yapılacak olarak eklenecek'), findsOneWidget);

      await tester.tap(submitButton);
      await settleStore(tester);

      expect(store.entries, isEmpty);
      expect(store.todos, hasLength(1));
      final todo = store.todos.single;
      expect(todo.title, 'yelken');
      expect(todo.linkedActivityIds, isEmpty);
      expect(store.activities.length, initialActCount);

      await finish(tester);
    });

    testWidgets('4. İleri seçilip sonra geçmişe geri alınan zaman kayıt olur ve açıklama kalkar', (tester) async {
      await tester.runAsync(() async {
        await store.load();
        await store.addActivity('Yürüyüş', emoji: '🚶');
      });
      await pumpToday(tester);

      await tester.enterText(composerField, 'yürüyüş');
      await tester.pump();

      // Önce ileri zamana ayarla
      setComposerTime(tester, addDays(DateTime.now(), 1));
      await tester.pump();
      expect(find.text('Gelecek zamanlı olduğu için yapılacak olarak eklenecek'), findsOneWidget);

      // Sonra geçmiş zamana çek
      setComposerTime(tester, DateTime.now().subtract(const Duration(hours: 1)));
      await tester.pump();

      // Açıklama satırı kalkmış olmalı
      expect(find.text('Gelecek zamanlı olduğu için yapılacak olarak eklenecek'), findsNothing);
      expect(tester.widget<IconButton>(submitButton).tooltip, 'Kaydet');

      await tester.tap(submitButton);
      await settleStore(tester);

      expect(store.entries, hasLength(1));
      expect(store.todos, isEmpty);

      await finish(tester);
    });

    testWidgets('5. Yapılacak modunda açıklama satırı görünmez', (tester) async {
      await tester.runAsync(() async {
        await store.load();
        await store.addActivity('Koşu', emoji: '🏃');
      });
      await pumpToday(tester);

      await tester.enterText(composerField, 'koşu');
      await tester.pump();

      // Yapılacak modunu seç
      await tester.tap(find.byKey(const Key('mode-selector-todo')));
      await tester.pump();

      // İleri zaman ayarla
      setComposerTime(tester, addDays(DateTime.now(), 2));
      await tester.pump();

      expect(find.text('Gelecek zamanlı olduğu için yapılacak olarak eklenecek'), findsNothing);
      expect(tester.widget<IconButton>(submitButton).tooltip, 'Yapılacak ekle');

      await finish(tester);
    });

    testWidgets('6. Ölçü/miktar elle değiştirildiyse hedef yapılacağa geçer, değiştirilmediyse hedef atanmaz', (tester) async {
      await tester.runAsync(() async {
        await store.load();
        await store.addActivity('Su', emoji: '💧');
      });
      await pumpToday(tester);

      final tomorrow = addDays(DateTime.now(), 1);

      // 6a: Elle değiştirilmediğinde hedef olmamalı
      await tester.enterText(composerField, 'su');
      await tester.pump();
      setComposerTime(tester, tomorrow);
      await tester.pump();

      await tester.tap(submitButton);
      await settleStore(tester);

      expect(store.todos, hasLength(1));
      expect(store.todos.first.targetAmount, isNull);
      expect(store.todos.first.targetUnit, isNull);

      // 6b: Seçenekler panelinde miktar artırıldığında hedef oluşmalı
      await tester.enterText(composerField, 'su');
      await tester.pump();
      setComposerTime(tester, tomorrow);
      await tester.pump();

      await tester.tap(find.byTooltip('Ayrıntılar'));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.add).last);
      await tester.pumpAndSettle();

      await tester.tap(submitButton);
      await settleStore(tester);

      expect(store.todos, hasLength(2));
      final todoWithTarget = store.todos.last;
      expect(todoWithTarget.targetAmount, isNotNull);
      expect(todoWithTarget.targetAmount!, 0.4);
      expect(todoWithTarget.targetUnit, 'l');

      await finish(tester);
    });

    testWidgets('7. İngilizce arayüzde gelecek zaman açıklama metni ve düğme ipucu doğru görünür', (tester) async {
      await tester.runAsync(() async {
        await store.load();
        await store.addActivity('Run', emoji: '🏃');
      });
      await pumpToday(tester, lang: AppLanguage.en);

      await tester.enterText(composerField, 'run');
      await tester.pump();

      setComposerTime(tester, addDays(DateTime.now(), 1));
      await tester.pump();

      expect(find.text('Future time: will be added as a to-do'), findsOneWidget);
      expect(tester.widget<IconButton>(submitButton).tooltip, 'Add to-do');

      await finish(tester);
    });

    testWidgets('8. 360 dp × 1,3 yazı boyutunda açıklama satırlı önizleme taşma yapmaz', (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.runAsync(() async {
        await store.load();
        await store.addActivity('Açık Havada Yüksek Tempolu Koşu', emoji: '🏃');
      });
      await pumpToday(tester, surfaceSize: const Size(360, 640), textScale: 1.3);

      await tester.enterText(composerField, 'açık havada yüksek tempolu koşu');
      await tester.pump();

      setComposerTime(tester, addDays(DateTime.now(), 1));
      await tester.pumpAndSettle();

      expect(find.text('Gelecek zamanlı olduğu için yapılacak olarak eklenecek'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await finish(tester);
    });
  });
}
