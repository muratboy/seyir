import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:takip/data/store.dart';

import 'support/real_db.dart';

void main() {
  useRealDatabase();
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await initializeDateFormatting('tr_TR', null);
  });

  group('Aktivite Eşleşme ve Yedekleme Metni', () {
    test('Tam eşleşme (exactMatch) Türkçe karakter ve büyük/küçük harf farkını tolere eder, kısmi metni eşleştirmez', () async {
      await store.load();
      final actWalk = await store.addActivity('Yürüyüş', emoji: '🚶');
      await store.addActivity('Kitap okuma', emoji: '📚');

      expect(store.exactMatch('yuruyus')?.id, actWalk.id);
      expect(store.exactMatch('YÜRÜYÜŞ')?.id, actWalk.id);
      // Kısmi ad ("kitap") tam eşleşmez; önerilerde çıkar
      expect(store.exactMatch('kitap'), isNull);
      expect(store.suggest('kitap').map((a) => a.name), contains('Kitap okuma'));
    });

    test('Yedekleme menü yolu metni TR ve EN doğrulaması', () async {
      await store.load();

      final msgTr = store.formatUnmeasuredFixMessage(8, isTr: true);
      final msgEn = store.formatUnmeasuredFixMessage(8, isTr: false);

      expect(msgTr, contains('(Ayarlar › Yedekleme & Raporlama › Yerel Yedekler)'));
      expect(msgEn, contains('(Settings › Backup & Reports › Local Backups)'));
      expect(msgTr.contains('(Ayarlar › Yedekler)'), isFalse);
    });
  });
}
