import 'package:flutter_test/flutter_test.dart';
import 'package:nial_controller/api.dart';
import 'package:nial_controller/realtime.dart';

void main() {
  test('http:// accepté seulement pour une adresse locale', () {
    expect(normalizeServerUrl('http://192.168.1.129:8080/'), 'http://192.168.1.129:8080');
    expect(normalizeServerUrl('http://nial.local'), 'http://nial.local');
    expect(normalizeServerUrl('http://172.20.0.5'), 'http://172.20.0.5');
    for (final bad in ['http://8.8.8.8', 'http://172.32.0.1', 'http://exemple.fr', 'http://192.168.1.1.evil.com', 'http://192.168.1.300']) {
      expect(() => normalizeServerUrl(bad), throwsA(isA<ApiException>()), reason: bad);
    }
  });

  test('détection des Clients pas à jour', () {
    final l = {'android': '0.4.0', 'ios': '0.8.0'};
    final r = outdatedDevices([
      {'name': 'A', 'os': 'Android 14', 'status': 'approved', 'state': {'appVersion': '0.3.9'}},
      {'name': 'B', 'os': 'Android 14', 'status': 'approved', 'state': {'appVersion': '0.4.0'}},
      {'name': 'C', 'os': 'iOS 17.2', 'status': 'approved', 'state': {'appVersion': '0.7.0'}},
      {'name': 'D', 'os': 'iOS 17.2', 'status': 'approved', 'state': {}},
      {'name': 'E', 'os': 'Android 13', 'status': 'pending', 'state': {'appVersion': '0.1.0'}},
    ], l);
    expect(r.map((e) => e['name']).toList(), ['A', 'C']);
    expect(compareVersions('0.10.0', '0.9.0') > 0, true);
  });

  test("l'adresse du serveur doit être en HTTPS", () {
    expect(normalizeServerUrl(' https://nial.exemple.fr/ '), 'https://nial.exemple.fr');
    expect(() => normalizeServerUrl('http://nial.exemple.fr'), throwsA(isA<ApiException>()));
    expect(() => normalizeServerUrl('nial'), throwsA(isA<ApiException>()));
  });

  test("les événements temps réel mettent à jour l'état des appareils", () {
    final rt = Realtime(Api());
    rt.handle({
      'type': 'ready',
      'devices': [
        {'id': 'a', 'name': 'Salon', 'online': false, 'state': {}},
        {'id': 'b', 'name': 'Chambre', 'online': true, 'state': {}},
      ],
    });
    expect(rt.connected, true);
    expect(rt.list.length, 2);

    rt.handle({'type': 'device.online', 'deviceId': 'a'});
    expect(rt.devices['a']!['online'], true);

    rt.handle({'type': 'device.state', 'deviceId': 'a', 'state': {'playback': {'status': 'playing', 'title': 'X'}}});
    rt.handle({'type': 'device.state', 'deviceId': 'a', 'state': {'battery': {'level': 0.5, 'charging': false}}});
    final st = rt.devices['a']!['state'] as Map;
    expect((st['playback'] as Map)['title'], 'X');
    expect((st['battery'] as Map)['level'], 0.5);

    rt.handle({'type': 'device.offline', 'deviceId': 'a'});
    expect(rt.devices['a']!['online'], false);

    rt.handle({'type': 'device.revoked', 'deviceId': 'b'});
    expect(rt.devices.containsKey('b'), false);

    rt.handle({'type': 'download.progress', 'deviceId': 'a', 'done': 2, 'total': 5});
    expect(rt.downloads['a']!['done'], 2);
  });

  test('la position avance seulement pendant la lecture et ne dépasse pas la durée', () {
    final rt = Realtime(Api());
    rt.handle({'type': 'ready', 'devices': [{'id': 'a', 'name': 'Salon', 'online': true, 'state': {}}]});
    expect(rt.positionMs('inconnu'), 0);
    rt.handle({'type': 'device.state', 'deviceId': 'a', 'state': {'playback': {'status': 'playing', 'positionMs': 10000, 'durationMs': 60000}}});
    final later = DateTime.now().add(const Duration(seconds: 20));
    expect(rt.positionMs('a', now: later), closeTo(30000, 1000));
    // Une mise à jour de la batterie ne remet pas le compteur à zéro.
    rt.handle({'type': 'device.state', 'deviceId': 'a', 'state': {'battery': {'level': 0.5, 'charging': false}}});
    expect(rt.positionMs('a', now: later), closeTo(30000, 1000));
    expect(rt.positionMs('a', now: later.add(const Duration(hours: 1))), 60000);
    rt.handle({'type': 'device.state', 'deviceId': 'a', 'state': {'playback': {'status': 'paused', 'positionMs': 12000, 'durationMs': 60000}}});
    expect(rt.positionMs('a', now: later), 12000);
  });

  test('tri : à valider, en ligne, hors ligne, puis par nom', () {
    final l = sortedDevices([
      {'name': 'Zoé', 'status': 'active', 'online': false},
      {'name': 'salon', 'status': 'active', 'online': true},
      {'name': 'Bureau', 'status': 'active', 'online': true},
      {'name': 'Neuf', 'status': 'pending', 'online': false},
    ]);
    expect(l.map((d) => d['name']), ['Neuf', 'Bureau', 'salon', 'Zoé']);
  });

  test("texte d'avancement des téléchargements", () {
    expect(downloadText({'phase': 'preparing', 'done': 1, 'total': 5}), contains('1/5'));
    expect(downloadText({'phase': 'error', 'error': 'Navidrome injoignable'}), contains('Navidrome injoignable'));
    expect(downloadText({'done': 2, 'total': 5, 'failed': 1}), 'Téléchargement : 2/5, 1 en échec');
    expect(downloadText({'done': 5, 'total': 5}), contains('terminé'));
  });
}
