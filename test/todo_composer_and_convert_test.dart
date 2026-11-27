import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:takip/data/store.dart';
import 'package:takip/logic/l10n.dart';
import 'package:takip/ui/today_page.dart';

import 'support/real_db.dart';

Future<void> settleStore(WidgetTester tester) async {
  for (var i = 0; i < 15; i++) {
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

Finder get composerField => find.byType(TextField).last;
Finder get submitButton => find.byKey(const Key('composer-submit'));

bool isSegmentSelected(WidgetTester tester, Key key) {
  final container = tester.widget<Container>(find.descendant(
    of: find.byKey(key),
    matching: find.byType(Container),
  ));
  final box = container.decoration as BoxDecoration?;
  return box?.color != Colors.transparent && box?.color != null;
}

void main() {
  useRealDatabase();

  setUpAll(() async {
    await initializeDateFormatting('tr_TR');
    await initializeDateFormatting('en_US');
    Intl.defaultLocale = 'tr_TR';
  });

  group('Kutudan Yapılacak Ekleme ve Kayıt Çevirme Widget Testleri', () {
    testWidgets('yazarken seçici görünür, yapılacak modu seçilir, metin olduğu gibi başlık olur ve geri alınabilir', (tester) async {
      await pumpToday(tester);

      // Başlangıçta kutu boşken seçici görünmez
      expect(find.byKey(const Key('mode-selector-entry')), findsNothing);
      expect(find.byKey(const Key('mode-selector-todo')), findsNothing);

      // Metin yazınca seçici görünür, varsayılan Kayıt seçilidir
      await tester.enterText(composerField, 'yarın doktora git');
      await tester.pump();

      expect(find.byKey(const Key('mode-selector-entry')), findsOneWidget);
      expect(find.byKey(const Key('mode-selector-todo')), findsOneWidget);
      expect(isSegmentSelected(tester, const Key('mode-selector-entry')), isTrue);

      // Yapılacak seçeneğine dokun
      await tester.tap(find.byKey(const Key('mode-selector-todo')));
      await tester.pump();

      // Önizleme metni hiçbir kelime kesmeden olduğu gibi göstermeli
      expect(find.text('yarın doktora git'), findsWidgets);

      final btn = tester.widget<IconButton>(submitButton);
      expect(btn.tooltip, 'Yapılacak ekle');

      await tester.tap(submitButton);
      await settleStore(tester);

      // Kayıt oluşmamalı, yapılacak yazıldığı başlıkla oluşmalı
      expect(store.entries, isEmpty);
      expect(store.todos.length, 1);
      final createdTodo = store.todos.single;
      expect(createdTodo.title, 'yarın doktora git');

      expect(tester.widget<TextField>(composerField).controller?.text, '');
      expect(find.byKey(const Key('mode-selector-todo')), findsNothing);

      expect(find.text('1 yapılacak eklendi'), findsOneWidget);
      expect(find.text('Geri al'), findsOneWidget);

      await tester.tap(find.text('Geri al'));
      await settleStore(tester);

      expect(store.todos, isEmpty);
      await finish(tester);
    });

    testWidgets('zaman çizelgesindeki kayıtta "Yapılacağa çevir" kaydı siler, yapılacak oluşturur, geri al kaydı geri yükler', (tester) async {
      await tester.runAsync(() async {
        await store.load();
        final act = await store.addActivity('Koşu', emoji: '🏃');
        final m = store.measures.firstWhere((x) => x.unitId == 'km');
        await store.addEntry(act.id, measureId: m.id, qty: 5, note: 'Sabah parkuru');
      });

      await pumpToday(tester);

      expect(store.entries.length, 1);
      expect(store.todos, isEmpty);

      await tester.tap(find.text('Koşu').first);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('convert-to-todo-button')), findsOneWidget);
      expect(find.text('Yapılacağa çevir'), findsOneWidget);

      await tester.tap(find.byKey(const Key('convert-to-todo-button')));
      await settleStore(tester);

      expect(store.entries, isEmpty);
      expect(store.todos.length, 1);
      final todo = store.todos.single;
      expect(todo.title, '5 km Koşu');
      expect(todo.note, 'Sabah parkuru');

      expect(find.text('Yapılacağa çevrildi'), findsOneWidget);
      expect(find.text('Geri al'), findsOneWidget);

      await tester.tap(find.text('Geri al'));
      await settleStore(tester);

      expect(store.todos, isEmpty);
      expect(store.entries.length, 1);
      expect(store.entries.single.note, 'Sabah parkuru');

      await finish(tester);
    });

    testWidgets('kayıt sayfasında aktivite değiştirilip yapılacağa çevrilince eski birim taşınmaz', (tester) async {
      int actKitapId = 0;
      final now = DateTime.now();
      final todayNoon = DateTime(now.year, now.month, now.day, 12, 0);

      await tester.runAsync(() async {
        await store.load();
        final actKosu = await store.addActivity('Koşu', emoji: '🏃');
        final actKitap = await store.addActivity('Kitap okuma', emoji: '📖');
        actKitapId = actKitap.id;
        final m = store.measures.firstWhere((x) => x.unitId == 'km');
        await store.addEntry(actKosu.id, measureId: m.id, qty: 5, note: 'Sabah parkuru', at: todayNoon);
      });

      await pumpToday(tester);

      await tester.tap(find.text('Koşu').first);
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Aktiviteyi Değiştir'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Kitap okuma').last);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('convert-to-todo-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('convert-to-todo-button')));
      await settleStore(tester);

      expect(store.entries, isEmpty);
      expect(store.todos.length, 1);
      final todo = store.todos.single;
      expect(todo.title, 'Kitap okuma');
      expect(todo.targetAmount, isNull);
      expect(todo.targetUnit, isNull);
      expect(todo.linkedActivityIds, [actKitapId]);

      await finish(tester);
    });

    testWidgets('kayıt sayfasında ölçüsüz kronometre kaydı yapılacağa çevrilince dakika hedefi oluşur', (tester) async {
      int actId = 0;
      final now = DateTime.now();
      final todayStart = DateTime(now.year, now.month, now.day, 12, 0);
      final todayEnd = DateTime(now.year, now.month, now.day, 12, 25); // 25 dk

      await tester.runAsync(() async {
        await store.load();
        final act = await store.addActivity('Yürüyüş', emoji: '🚶');
        actId = act.id;
        await store.addEntry(act.id, at: todayStart, endAt: todayEnd, note: 'Öğle yürüyüşü');
      });

      await pumpToday(tester);

      await tester.tap(find.text('Yürüyüş').first);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('convert-to-todo-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('convert-to-todo-button')));
      await settleStore(tester);

      expect(store.entries, isEmpty);
      expect(store.todos.length, 1);
      final todo = store.todos.single;
      expect(todo.title, '25 dk Yürüyüş');
      expect(todo.targetAmount, 25.0);
      expect(todo.targetUnit, 'dk');
      expect(todo.linkedActivityIds, [actId]);

      await finish(tester);
    });

    testWidgets('yapılacak modunda tarih seçilip ardından Kayıt\'a basılınca normal kayıt eklenir', (tester) async {
      await tester.runAsync(() async {
        await store.load();
        await store.addActivity('Koşu', emoji: '🏃');
      });
      await pumpToday(tester);

      await tester.enterText(composerField, 'Koşu');
      await tester.pump();

      await tester.tap(find.byKey(const Key('mode-selector-todo')));
      await tester.pump();
      expect(isSegmentSelected(tester, const Key('mode-selector-todo')), isTrue);

      await tester.tap(find.byIcon(Icons.calendar_today).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(TextButton).last);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('mode-selector-entry')));
      await tester.pump();
      expect(isSegmentSelected(tester, const Key('mode-selector-entry')), isTrue);

      await tester.tap(submitButton);
      await settleStore(tester);

      expect(store.entries.length, 1);
      expect(store.todos, isEmpty);

      await finish(tester);
    });

    testWidgets('yapılacak modunda listeden aktivite seçildiğinde mod Kayıt\'a döner ve kayıt eklenir', (tester) async {
      await tester.runAsync(() async {
        await store.load();
        await store.addActivity('Yüzme', emoji: '🏊');
      });
      await pumpToday(tester);

      await tester.enterText(composerField, 'yüzme');
      await tester.pump();

      await tester.tap(find.byKey(const Key('mode-selector-todo')));
      await tester.pump();
      expect(isSegmentSelected(tester, const Key('mode-selector-todo')), isTrue);

      await tester.tap(find.widgetWithText(ActionChip, 'Yüzme'));
      await tester.pump();

      expect(isSegmentSelected(tester, const Key('mode-selector-entry')), isTrue);
      expect(isSegmentSelected(tester, const Key('mode-selector-todo')), isFalse);
      expect(tester.widget<IconButton>(submitButton).tooltip, isNot('Yapılacak ekle'));

      await tester.tap(submitButton);
      await settleStore(tester);

      expect(store.entries.length, 1);
      expect(store.entries.single.activityId, store.activities.values.firstWhere((a) => a.name == 'Yüzme').id);
      expect(store.todos, isEmpty);

      await finish(tester);
    });

    testWidgets('İngilizce arayüzde Yapılacak modunda metin olduğu gibi korunur', (tester) async {
      await tester.runAsync(() async {
        await store.load();
        await store.setLanguage(AppLanguage.en);
        await store.addActivity('Run', emoji: '🏃');
      });
      await pumpToday(tester);

      await tester.enterText(composerField, '30 min run');
      await tester.pump();

      await tester.tap(find.byKey(const Key('mode-selector-todo')));
      await tester.pump();

      expect(find.textContaining('30 min run'), findsWidgets);
      expect(find.textContaining('dk'), findsNothing);

      await tester.runAsync(() => store.setLanguage(AppLanguage.tr));
      await finish(tester);
    });

    testWidgets('seçici butonları Semantics ile seçili durumunu bildirir ve dokunma yüksekliği en az 36 dp olur', (tester) async {
      await pumpToday(tester);

      await tester.enterText(composerField, 'kitap oku');
      await tester.pump();

      final entryFinder = find.byKey(const Key('mode-selector-entry'));
      final todoFinder = find.byKey(const Key('mode-selector-todo'));

      expect(tester.getSize(entryFinder).height, greaterThanOrEqualTo(36.0));
      expect(tester.getSize(todoFinder).height, greaterThanOrEqualTo(36.0));

      final entrySemantics = tester.widget<Semantics>(find.ancestor(of: entryFinder, matching: find.byType(Semantics)).first);
      expect(entrySemantics.properties.button, isTrue);
      expect(entrySemantics.properties.selected, isTrue);

      final todoSemantics = tester.widget<Semantics>(find.ancestor(of: todoFinder, matching: find.byType(Semantics)).first);
      expect(todoSemantics.properties.button, isTrue);
      expect(todoSemantics.properties.selected, isFalse);

      await finish(tester);
    });
  });
}
