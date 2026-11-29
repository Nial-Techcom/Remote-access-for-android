import 'package:flutter_test/flutter_test.dart';
import 'package:nial_controller/api.dart';
import 'package:nial_controller/realtime.dart';

void main() {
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
}
