import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:takip/data/store.dart';
import 'package:takip/ui/components/todo_quick_add_sheet.dart';
import 'package:takip/ui/today_page.dart';

import 'support/real_db.dart';

Future<void> settleStore(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> pumpToday(WidgetTester tester) async {
  await tester.runAsync(() => store.load());
  await tester.pumpWidget(MaterialApp(home: TodayPage(focusRequest: ValueNotifier<int>(0))));
  await tester.pump();
}

Future<void> finish(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.runAsync(() async {
    for (final t in List.of(store.activeTimers)) {
      await store.cancelTimer(t.id);
    }
  });
  await tester.pump(const Duration(seconds: 6));
}

Finder get stopwatchOption => find.text('⏱️ Kronometre').last;
Finder get composerField => find.byType(TextField).last;
Finder get submitButton => find.byKey(const Key('composer-submit'));
String? previewOf(WidgetTester tester) => tester.widget<Text>(find.byKey(const Key('composer-preview'))).data;
Finder get timerButton => find.byTooltip('Kronometre Başlat').first;

void main() {
  useRealDatabase();

  setUpAll(() async {
    await initializeDateFormatting('tr_TR');
    Intl.defaultLocale = 'tr_TR';
  });

  testWidgets('önizleme varsayılan ölçüyü gösterir, seçenekler panelindeki değişimi yansıtır ve tek dokunuşta kaydeder', (tester) async {
    await tester.runAsync(() async {
      await store.load();
      await store.addActivity('Su', emoji: '💧');
    });
    await pumpToday(tester);

    await tester.enterText(composerField, 'su');
    await tester.pump();
    expect(previewOf(tester), '💧 Su: 1 Su bardağı · 200 ml eklenecek');
    expect(find.byKey(const Key('composer-time-chip')), findsOneWidget);

    await tester.tap(find.byTooltip('Ayrıntılar'));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.add).last);
    await tester.pump();
    expect(previewOf(tester), '💧 Su: 2 Su bardağı · 400 ml eklenecek');

    await tester.tap(submitButton);
    await settleStore(tester);

    final entry = store.entries.single;
    expect(store.measureById(entry.measureId)?.name, 'Su bardağı');
    expect(entry.qty, 2);

    // Eşleşmeyen metin ayrıştırılmaz; yazıldığı adla yeni aktivite olacağını söyler.
    await tester.enterText(composerField, 'yüzme');
    await tester.pump();
    expect(previewOf(tester), 'Yüzme (yeni aktivite) eklenecek');
    expect(store.activities, hasLength(1));
    await finish(tester);
  });

  testWidgets('yeni aktivite ile eklenen kayıt geri alındığında yeni açılan aktivite de silinir', (tester) async {
    await pumpToday(tester);

    await tester.enterText(composerField, 'tenis');
    await tester.pump();
    expect(previewOf(tester), 'Tenis (yeni aktivite) eklenecek');

    await tester.tap(submitButton);
    await settleStore(tester);

    expect(store.activities.values.map((a) => a.name), ['Tenis']);
    expect(store.entries, hasLength(1));

    await tester.tap(find.text('Geri al'));
    await settleStore(tester);

    expect(store.entries, isEmpty);
    expect(store.activities, isEmpty);
    await finish(tester);
  });

  testWidgets('kutuda varsayılan ölçüsü olan aktivite yazılıp seçenekler panelinde ölçü kaldırılarak kaydedilince kayıt ölçüsüz olur', (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.runAsync(() async {
      await store.load();
      await store.addActivity('Su', emoji: '💧');
    });
    await pumpToday(tester);

    await tester.enterText(composerField, 'su');
    await tester.pump();
    await tester.tap(find.byTooltip('Ayrıntılar'));
    await tester.pumpAndSettle();

    final selectedChip = find.byWidgetPredicate(
      (w) => w is ChoiceChip && w.selected,
    );
    expect(selectedChip, findsOneWidget);
    await tester.tap(selectedChip);
    await tester.pumpAndSettle();

    await tester.tap(submitButton);
    await settleStore(tester);

    expect(store.entries, hasLength(1));
    final entry = store.entries.single;
    expect(entry.measureId, isNull);
    expect(entry.value, isNull);
    await finish(tester);
  });

  testWidgets('komut benzeri kelimeler metin olarak ayrıştırılmaz, olduğu gibi aktivite adı sayılır', (tester) async {
    await tester.runAsync(() async {
      await store.load();
      await store.addActivity('Sayaç okuma', emoji: '🔌');
    });
    await pumpToday(tester);

    await tester.enterText(composerField, 'sayaç okuma');
    await tester.pump();
    expect(previewOf(tester), '🔌 Sayaç okuma eklenecek');

    await tester.tap(submitButton);
    await settleStore(tester);

    expect(store.activeTimers, isEmpty);
    expect(store.entries, hasLength(1));
    await finish(tester);
  });

  testWidgets('sayaç penceresi kapatılınca geride boş aktivite kalmaz', (tester) async {
    await pumpToday(tester);

    await tester.enterText(composerField, 'yüzme');
    await tester.pump();
    await tester.tap(timerButton);
    await settleStore(tester);
    expect(find.text('Yüzme'), findsOneWidget);

    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await settleStore(tester);

    expect(store.activities, isEmpty);
    expect(store.activeTimers, isEmpty);
    await finish(tester);
  });

  testWidgets('sayaç düğmesi seçili ya da yeni aktivite için sayaç başlatır', (tester) async {
    await tester.runAsync(() async {
      await store.load();
      await store.addActivity('Kitap okuma', emoji: '📚');
    });
    await pumpToday(tester);

    await tester.enterText(composerField, 'kitap');
    await tester.pump();
    // Öneri çipinden mevcut aktivite seçilir
    await tester.tap(find.widgetWithText(ActionChip, 'Kitap okuma'));
    await tester.pump();
    await tester.tap(timerButton);
    await settleStore(tester);
    await tester.tap(stopwatchOption);
    await settleStore(tester);

    expect(store.activities.values.map((a) => a.name), ['Kitap okuma']);
    expect(store.activity(store.activeTimers.single.activityId).name, 'Kitap okuma');

    // Eşleşmeyen ad sayaç türü seçilince oluşturulur
    await tester.enterText(composerField, 'yüzme');
    await tester.pump();
    await tester.tap(timerButton);
    await settleStore(tester);
    await tester.tap(stopwatchOption);
    await settleStore(tester);

    expect(store.activities.values.map((a) => a.name), ['Kitap okuma', 'Yüzme']);
    expect(store.activeTimers, hasLength(2));
    await finish(tester);
  });

  testWidgets('yeni kaydın onay bildirimi kutunun üstünde açılır, kutuyu örtmez', (tester) async {
    await pumpToday(tester);

    await tester.enterText(composerField, 'çay');
    await tester.pump();
    await tester.tap(submitButton);
    await settleStore(tester);

    expect(store.entries, hasLength(1));
    final snackBar = tester.getRect(find.byType(SnackBar));
    final composer = tester.getRect(composerField);
    expect(snackBar.bottom, lessThanOrEqualTo(composer.top));
    await finish(tester);
  });

  testWidgets('sesle yaz penceresi ayrıştırma yapmaz, onaylanan metni olduğu gibi giriş kutusuna aktarır', (tester) async {
    await pumpToday(tester);

    await tester.tap(find.byTooltip('Sesle Yaz'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final modalField = find.byType(TextField).last;
    await tester.enterText(modalField, 'Sabah yürüyüşü');
    await tester.pump();

    await tester.tap(find.text('Kutuya Yaz'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(store.entries, isEmpty, reason: 'ses penceresi doğrudan kaydetmez, kutuya dikte eder');
    expect(tester.widget<TextField>(composerField).controller?.text, 'Sabah yürüyüşü');
    await finish(tester);
  });

  testWidgets('hızlı yapılacak penceresi metinden tarih veya miktar ayıklamaz, metni olduğu gibi başlık yapar', (tester) async {
    await tester.runAsync(() async {
      await store.load();
      await store.addActivity('Koşu', emoji: '🏃');
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () => TodoQuickAddSheet.show(ctx),
              child: const Text('Aç'),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Aç'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, 'yarın 30 dk koşu');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Ekle'));
    await settleStore(tester);

    expect(store.todos, hasLength(1));
    final todo = store.todos.single;
    expect(todo.title, 'yarın 30 dk koşu');
    expect(todo.dueDate, isNull);
    expect(todo.linkedActivityIds, isEmpty);
    expect(todo.targetAmount, isNull);
    await finish(tester);
  });
}
