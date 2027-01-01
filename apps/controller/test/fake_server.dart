import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nial_controller/api.dart';
import 'package:nial_controller/realtime.dart';

/// Faux serveur NIAL en mémoire : enregistre les requêtes envoyées par l'application.
class FakeServer {
  final List<(String, String, dynamic)> sent = [];
  Map<String, dynamic>? notice;

  static Map<String, dynamic> song(int i) => {'id': 's$i', 'title': 'Morceau numéro $i', 'artist': 'Artiste', 'album': 'Un album', 'durationSec': 180 + i};
  static final devices = [
    {
      'id': 'a', 'name': 'Salon', 'os': 'Android 14', 'status': 'active', 'online': true, 'caps': ['music.control', 'music.send', 'device.status'],
      'state': {
        'battery': {'level': 0.82, 'charging': true}, 'network': {'type': 'wifi'}, 'output': {'name': 'JBL Charge 5', 'type': 'bluetooth'},
        'storage': {'freeBytes': 42000000000, 'usedByAppBytes': 1800000000}, 'appVersion': '0.4.0',
        'playback': {'status': 'playing', 'mode': 'stream', 'title': 'Un titre assez long pour devoir être coupé à l\'écran', 'artist': 'Artiste', 'album': 'Un album', 'positionMs': 73000, 'durationMs': 214000, 'volume': 0.6, 'source': 'stream'},
      },
    },
    {'id': 'b', 'name': 'Chambre', 'os': 'iOS 17', 'status': 'active', 'online': false, 'caps': ['music.control', 'music.send', 'device.status'], 'state': {}},
    {'id': 'c', 'name': 'Bureau', 'os': 'Android 13', 'status': 'pending', 'online': false, 'caps': ['music.control'], 'state': {}},
  ];

  Object? _answer(String method, String path) => switch ((method, path)) {
        ('POST', '/api/auth/login') => {'accessToken': 'x', 'refreshToken': 'y', 'user': {'id': 'u', 'username': 'nino', 'role': 'admin'}},
        ('GET', '/api/devices') => {'devices': devices},
        ('GET', '/api/notice') => notice,
        ('GET', '/api/client-versions') => {'latest': {'android': '0.4.0', 'ios': '0.8.0'}},
        ('GET', '/api/library/playlists') => {'playlists': [for (var i = 0; i < 7; i++) {'id': 'p$i', 'name': 'Playlist $i', 'songCount': 12 + i}]},
        ('GET', '/api/library/playlists/p0') => {'id': 'p0', 'name': 'Playlist 0', 'songs': [for (var i = 0; i < 12; i++) song(i)]},
        ('GET', '/api/library/albums/al1') => {'id': 'al1', 'name': 'Un album', 'artist': 'Artiste', 'songs': [song(1), song(2)]},
        ('GET', '/api/library/artists') => {'artists': []},
        ('POST', '/api/updates/check') => {'version': '0.1.5', 'latest': '0.1.6', 'updateAvailable': true, 'adminNotified': true},
        ('POST', _) || ('PATCH', _) => {},
        _ => null,
      };

  Future<(Api, Realtime)> connect() async {
    FlutterSecureStorage.setMockInitialValues({});
    final api = Api(
      client: MockClient((r) async {
        sent.add((r.method, r.url.path, r.body.isEmpty ? null : jsonDecode(r.body)));
        final a = _answer(r.method, r.url.path);
        return http.Response.bytes(utf8.encode(jsonEncode(a ?? {'error': 'Introuvable'})), a == null ? 404 : 200);
      }),
    );
    await api.login('https://nial.test', 'nino', 'secret');
    final rt = Realtime(api)..handle({'type': 'ready', 'devices': jsonDecode(jsonEncode(devices))});
    return (api, rt);
  }
}
