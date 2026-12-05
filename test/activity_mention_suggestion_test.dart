import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:takip/data/store.dart';
import 'package:takip/logic/text_match.dart';
import 'package:takip/ui/today_page.dart';

import 'support/real_db.dart';

Future<void> _settleStore(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _pumpToday(WidgetTester tester) async {
  await tester.runAsync(() => store.load());
  await tester.pumpWidget(MaterialApp(home: TodayPage(focusRequest: ValueNotifier<int>(0))));
  await tester.pump();
}

Future<void> _finish(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.runAsync(() async {
    for (final t in List.of(store.activeTimers)) {
      await store.cancelTimer(t.id);
    }
  });
  await tester.pump(const Duration(seconds: 6));
}

Finder get _composerField => find.byType(TextField).last;
Finder get _submitButton => find.byKey(const Key('composer-submit'));
String? _previewOf(WidgetTester tester) => tester.widget<Text>(find.byKey(const Key('composer-preview'))).data;

void main() {
  useRealDatabase();

  setUpAll(() async {
    await initializeDateFormatting('tr_TR');
    Intl.defaultLocale = 'tr_TR';
  });

  group('nameMentionScore', () {
    test('tam kelime eşleşmesinde üst düzey puan verir ve tam/önek eşleşmelerinin altında kalır', () {
      for (final pair in [
        ('su ictim', 'su'),
        ('iki bardak su ictim', 'su'),
        ('30 dk kosu yaptim', 'kosu'),
        ('kahve ictim', 'kahve'),
      ]) {
        final score = nameMentionScore(pair.$1, pair.$2);
        expect(score, greaterThanOrEqualTo(50), reason: '${pair.$1} -> ${pair.$2}');
        expect(score, lessThan(65), reason: '${pair.$1} -> ${pair.$2}');
      }
    });

    test('boşluk, noktalama ve sayıları kelimelerden ayırır', () {
      expect(nameMentionScore('30dk kosu', 'kosu'), greaterThanOrEqualTo(50));
      expect(nameMentionScore('2bardak su', 'su'), greaterThanOrEqualTo(50));
      expect(nameMentionScore('su, kahve!', 'su'), greaterThanOrEqualTo(50));
      expect(nameMentionScore('su, kahve!', 'kahve'), greaterThanOrEqualTo(50));
      expect(nameMentionScore('su/cay', 'cay'), greaterThanOrEqualTo(50));
      expect(nameMentionScore("kahve'yi ictim", 'kahve'), greaterThanOrEqualTo(50));
      expect(nameMentionScore('omega-3 aldim', 'omega 3'), greaterThanOrEqualTo(50));
      expect(nameMentionScore('b12 aldim', 'b12'), greaterThanOrEqualTo(50));
      // Sayısal parça çok kelimeli adda alt düzey eşleşmeye yol açmaz.
      expect(nameMentionScore('500 ml su', 'vitamin 500'), 0);
    });

    test('en az 4 harfli adlarda 3 harfe kadar ek toleransı tanır, daha uzun eki ve kısa adları dışlar', () {
      // 4+ harfli adlar, +1..+3 harf ek
      expect(nameMentionScore('kosuya ciktim', 'kosu'), greaterThanOrEqualTo(50));
      expect(nameMentionScore('kosudan dondum', 'kosu'), greaterThanOrEqualTo(50));
      expect(nameMentionScore('kahveyi ictim', 'kahve'), greaterThanOrEqualTo(50));
      expect(nameMentionScore('yuruyuse ciktim', 'yuruyus'), greaterThanOrEqualTo(50));
      expect(nameMentionScore('yuruyusten geldim', 'yuruyus'), greaterThanOrEqualTo(50));

      // +4 harf ek sınırı aşar
      expect(nameMentionScore('kosudaki sure', 'kosu'), 0);
      expect(nameMentionScore('kahveciye gittim', 'kahve'), 0);

      // 4 harften kısa adlarda ek toleransı yok
      expect(nameMentionScore('sunum yaptim', 'su'), 0);
      expect(nameMentionScore('suyu ictim', 'su'), 0);
      expect(nameMentionScore('caydanlik aldim', 'cay'), 0);
      expect(nameMentionScore('cayi ictim', 'cay'), 0);

      // Sayısal kelimelerde ek toleransı yok
      expect(nameMentionScore('20245 adim', '2024'), 0);
    });

    test('çok kelimeli adlarda ardışık tam eşleşme üst düzey, kısmi kelime eşleşmesi alt düzey puan alır', () {
      final fullMulti = nameMentionScore('filtre kahve ictim', 'filtre kahve');
      final singleWord = nameMentionScore('filtre kahve ictim', 'kahve');
      expect(fullMulti, greaterThan(singleWord));
      expect(fullMulti, lessThan(65));

      final partial = nameMentionScore('kitap okudum', 'kitap okuma');
      expect(partial, greaterThan(0));
      expect(partial, lessThan(50));

      // Ters sıra veya araya kelime girmesi üst düzey değil alt düzey sayılır.
      expect(nameMentionScore('kahve filtre ictim', 'filtre kahve'), lessThan(50));
      expect(nameMentionScore('filtre sicak kahve', 'filtre kahve'), lessThan(50));

      // Alt düzey en az 3 harfli kelime ister; 2 harfli "su" çok kelimeli adı tetiklemez.
      expect(nameMentionScore('su ictim', 'soguk su'), 0);
    });

    test('eşleşme yoksa veya giriş boşsa 0 döner', () {
      expect(nameMentionScore('', 'su'), 0);
      expect(nameMentionScore('su ictim', ''), 0);
      expect(nameMentionScore('...', 'su'), 0);
      expect(nameMentionScore('aksam yemegi yedim', 'kosu'), 0);
    });
  });

  group('store.suggest cümleden öneri', () {
    final fixedNow = DateTime(2026, 6, 15, 14, 0);

    test('cümlede geçen mevcut aktiviteleri önerir, kısa adlarda yanlış eşleşme üretmez', () async {
      await store.load();
      await store.addActivity('Su', emoji: '💧');
      await store.addActivity('Kahve', emoji: '☕');
      await store.addActivity('Koşu', emoji: '🏃');
      await store.addActivity('Çay', emoji: '🍵');
      await store.addActivity('Kitap okuma', emoji: '📚');
      await store.addActivity('Water', emoji: '💧');
      final archived = await store.addActivity('Yüzme', emoji: '🏊');
      await store.archiveActivity(archived.id);

      expect(store.suggest('su içtim', now: fixedNow).first.name, 'Su');
      expect(store.suggest('iki bardak su içtim', now: fixedNow).first.name, 'Su');
      expect(store.suggest('30 dk koşu yaptım', now: fixedNow).first.name, 'Koşu');
      expect(store.suggest('koşuya çıktım', now: fixedNow).first.name, 'Koşu');

      final both = store.suggest('kahve ve su içtim', now: fixedNow).map((a) => a.name).toList();
      expect(both, containsAll(['Kahve', 'Su']));

      final presentation = store.suggest('sunum yaptım', now: fixedNow).map((a) => a.name).toList();
      expect(presentation, isNot(contains('Su')));

      expect(store.suggest('drank water', now: fixedNow).first.name, 'Water');
      expect(store.suggest('kitap okudum', now: fixedNow).map((a) => a.name), contains('Kitap okuma'));

      // Arşivlenmiş aktivite cümlede geçse de önerilmez.
      expect(store.suggest('yüzme yaptım', now: fixedNow).map((a) => a.name), isNot(contains('Yüzme')));

      // Mevcut önek ve yazım hatası davranışı korunur.
      expect(store.suggest('kah', now: fixedNow).first.name, 'Kahve');
      expect(store.suggest('cya', now: fixedNow).map((a) => a.name), contains('Çay'));
    });
  });

  group('Günlük kutusu cümleden öneri akışı', () {
    testWidgets('cümle yazılınca öneri çıkar, dokununca var olan aktivite seçilir ve kaydedilir', (tester) async {
      await tester.runAsync(() async {
        await store.load();
        await store.addActivity('Su', emoji: '💧');
      });
      await _pumpToday(tester);

      await tester.enterText(_composerField, 'su içtim');
      await tester.pump();

      final suChip = find.widgetWithText(ActionChip, 'Su');
      expect(suChip, findsOneWidget);
      // Öneriye dokunulmadan kendiliğinden seçilmez; önizleme yeni aktivite gösterir.
      expect(_previewOf(tester), 'Su içtim (yeni aktivite) eklenecek');

      await tester.tap(suChip);
      await tester.pump();

      expect(_previewOf(tester), '💧 Su: 1 Su bardağı · 200 ml eklenecek');

      await tester.tap(_submitButton);
      await _settleStore(tester);

      expect(store.activities, hasLength(1));
      expect(store.entries, hasLength(1));
      expect(store.activities[store.entries.single.activityId]?.name, 'Su');
      await _finish(tester);
    });

    testWidgets('öneriye dokunulmadan onaylanırsa mevcut yeni aktivite davranışı korunur', (tester) async {
      await tester.runAsync(() async {
        await store.load();
        await store.addActivity('Su', emoji: '💧');
      });
      await _pumpToday(tester);

      await tester.enterText(_composerField, 'su içtim');
      await tester.pump();

      expect(find.widgetWithText(ActionChip, 'Su'), findsOneWidget);
      expect(_previewOf(tester), 'Su içtim (yeni aktivite) eklenecek');

      await tester.tap(_submitButton);
      await _settleStore(tester);

      expect(store.activities, hasLength(2));
      expect(store.activities.values.map((a) => a.name), containsAll(['Su', 'Su içtim']));
      expect(store.entries, hasLength(1));
      expect(store.activities[store.entries.single.activityId]?.name, 'Su içtim');
      await _finish(tester);
    });
  });
}
