import 'package:azo_clinic/config/api_config.dart';
import 'package:azo_clinic/services/apk_update_feed.dart';
import 'package:azo_clinic/services/app_edition.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AppEdition.decide', () {
    Future<bool> yes() async => true;
    Future<bool> no() async => false;

    test('a clinic-only device stays clinic-only', () async {
      expect(await AppEdition.decide(current: 'clinic', serverUsedHere: true, serverAnswersHere: yes), 'clinic');
    });
    test('the server device keeps the server', () async {
      expect(await AppEdition.decide(current: 'server', serverUsedHere: true, serverAnswersHere: no), 'server');
      expect(await AppEdition.decide(current: 'server', serverUsedHere: false, serverAnswersHere: yes), 'server');
    });
    test('a device that never ran the server moves to clinic-only', () async {
      expect(await AppEdition.decide(current: 'server', serverUsedHere: false, serverAnswersHere: no), 'clinic');
    });
  });

  test('clinic feed sits next to latest.json', () {
    expect(ApkUpdateFeed.feedFor('https://x.org/d/latest.json', 'clinic'), 'https://x.org/d/latest-clinic.json');
    expect(ApkUpdateFeed.feedFor('https://x.org/d/latest.json', 'server'), 'https://x.org/d/latest.json');
  });

  test('loopback addresses', () async {
    expect(ApiConfig.isLoopback('127.0.0.1'), isTrue);
    expect(ApiConfig.isLoopback('localhost'), isTrue);
    expect(ApiConfig.isLoopback('192.168.1.5'), isFalse);
    expect(ApiConfig.loopbackUrl(8080), 'http://127.0.0.1:8080');
    // Not one of this machine's addresses: unchanged.
    expect(await ApiConfig.sameDevice('http://203.0.113.9:8080'), 'http://203.0.113.9:8080');
    final own = await ApiConfig.ownAddresses();
    if (own.isNotEmpty) {
      final ip = own.firstWhere((a) => !a.contains(':'), orElse: () => '');
      if (ip.isNotEmpty) expect(await ApiConfig.sameDevice('http://$ip:9090'), 'http://127.0.0.1:9090');
    }
  });
}
