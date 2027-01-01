import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'api.dart';

/// État temps réel de tous les appareils, via /ws/controller (jeton dans le premier message, jamais dans l'URL).
class Realtime extends ChangeNotifier {
  final Api api;
  Realtime(this.api);

  final Map<String, Map<String, dynamic>> devices = {};
  final Map<String, Map<String, dynamic>> downloads = {};
  final Map<String, DateTime> _positionAt = {};
  bool connected = false;
  String? lastError;

  WebSocketChannel? _ch;
  StreamSubscription? _sub;
  Timer? _retry;
  int _attempt = 0;
  bool _stopped = true;
  final _rnd = Random();

  List<Map<String, dynamic>> get list => devices.values.toList();

  /// Position estimée : dernière position reçue, avancée du temps écoulé si l'appareil est en ligne et joue.
  int positionMs(String id, {DateTime? now}) {
    final d = devices[id];
    final pb = (d?['state'] as Map?)?['playback'] as Map?;
    var p = (pb?['positionMs'] as num?)?.toInt() ?? 0;
    final at = _positionAt[id];
    if (at != null && d?['online'] == true && pb?['status'] == 'playing') {
      p += (now ?? DateTime.now()).difference(at).inMilliseconds;
    }
    final dur = (pb?['durationMs'] as num?)?.toInt() ?? 0;
    return dur > 0 ? min(p, dur) : p;
  }

  void start() {
    if (!_stopped) return;
    _stopped = false;
    _connect();
  }

  void stop() {
    _stopped = true;
    _retry?.cancel();
    _sub?.cancel();
    _ch?.sink.close(1000);
    _ch = null;
    connected = false;
    devices.clear();
    downloads.clear();
    _positionAt.clear();
    notifyListeners();
  }

  void removeDevice(String id) {
    devices.remove(id);
    notifyListeners();
  }

  /// Recharge la liste par REST (appareils en attente de validation, nouvelles associations).
  Map<String, String> latest = {};

  Future<void> refresh() async {
    try {
      if (latest.isEmpty) {
        try { latest = await api.latestClientVersions(); } catch (_) { /* serveur plus ancien : pas de contrôle de version */ }
      }
      final l = await api.devices();
      final ids = l.map((d) => d['id'] as String).toSet();
      devices.removeWhere((k, _) => !ids.contains(k));
      for (final d in l) {
        devices[d['id'] as String] = d;
      }
      notifyListeners();
    } catch (e) {
      lastError = e.toString();
    }
  }

  Future<void> _connect() async {
    if (_stopped) return;
    try {
      final token = await api.freshToken();
      final base = api.baseUrl!.replaceFirst('https://', 'wss://').replaceFirst('http://', 'ws://');
      final ch = WebSocketChannel.connect(Uri.parse('$base/ws/controller'));
      await ch.ready;
      _ch = ch;
      ch.sink.add(jsonEncode({'type': 'auth', 'token': token}));
      _sub = ch.stream.listen(_onMessage, onDone: _onGone, onError: (_) => _onGone(), cancelOnError: true);
    } catch (e) {
      lastError = e.toString();
      _onGone();
    }
  }

  void _onGone() {
    _sub?.cancel();
    _ch = null;
    connected = false;
    notifyListeners();
    if (_stopped) return;
    final base = min(60000, 1000 * (1 << min(_attempt, 6)));
    _attempt++;
    _retry?.cancel();
    _retry = Timer(Duration(milliseconds: (base * (0.5 + _rnd.nextDouble() * 0.5)).toInt()), _connect);
  }

  void _onMessage(dynamic raw) {
    if (raw is! String) return;
    final Map<String, dynamic> m;
    try {
      m = Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return;
    }
    handle(m);
  }

  /// Séparé de la réception pour pouvoir être testé sans réseau.
  @visibleForTesting
  void handle(Map<String, dynamic> m) {
    final id = m['deviceId'] as String?;
    switch (m['type']) {
      case 'ready':
        connected = true;
        _attempt = 0;
        lastError = null;
        _positionAt.clear();
        devices
          ..clear()
          ..addEntries((m['devices'] as List).map((e) {
            final d = Map<String, dynamic>.from(e as Map);
            return MapEntry(d['id'] as String, d);
          }));
        break;
      case 'device.online':
        if (id != null) {
          if (devices.containsKey(id)) {
            devices[id]!['online'] = true;
          }
        }
        break;
      case 'device.offline':
        if (id != null) devices[id]?['online'] = false;
        break;
      case 'device.state':
        if (id != null && devices.containsKey(id)) {
          final cur = Map<String, dynamic>.from(devices[id]!['state'] as Map? ?? {});
          cur.addAll(Map<String, dynamic>.from(m['state'] as Map));
          devices[id]!['state'] = cur;
          if ((m['state'] as Map)['playback'] != null) _positionAt[id] = DateTime.now();
        }
        break;
      case 'device.revoked':
        if (id != null) devices.remove(id);
        break;
      case 'download.progress':
        if (id != null) downloads[id] = m;
        break;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}

/// Ordre d'affichage : à valider, puis en ligne, puis hors ligne ; par nom dans chaque groupe.
List<Map<String, dynamic>> sortedDevices(Iterable<Map<String, dynamic>> devices) {
  int rank(Map<String, dynamic> d) => d['status'] == 'pending' ? 0 : d['online'] == true ? 1 : 2;
  return devices.toList()
    ..sort((a, b) {
      final r = rank(a) - rank(b);
      return r != 0 ? r : '${a['name']}'.toLowerCase().compareTo('${b['name']}'.toLowerCase());
    });
}

/// Texte d'avancement : préparation côté serveur (`phase`), puis téléchargement sur le téléphone.
String downloadText(Map<String, dynamic> m) {
  final done = m['done'] ?? 0, total = m['total'] ?? 0;
  switch (m['phase']) {
    case 'preparing':
      return 'Préparation de la playlist : $done/$total';
    case 'sent':
      return 'Playlist envoyée, le téléchargement va commencer';
    case 'error':
      return 'Téléchargement impossible : ${m['error'] ?? 'erreur inconnue'}';
  }
  final failed = (m['failed'] as num?) ?? 0;
  final fail = failed > 0 ? ', $failed en échec' : '';
  return total is num && total > 0 && done == total ? 'Téléchargement terminé : $total morceaux' : 'Téléchargement : $done/$total$fail';
}

/// Compare deux versions « 1.2.3 » : négatif si a < b.
int compareVersions(String a, String b) {
  final x = a.split('.').map((e) => int.tryParse(e) ?? 0).toList();
  final y = b.split('.').map((e) => int.tryParse(e) ?? 0).toList();
  for (var i = 0; i < 3; i++) {
    final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
    if (d != 0) return d;
  }
  return 0;
}

/// Appareils validés dont la version d'app connue est plus ancienne que la dernière publiée pour leur système.
List<Map<String, String>> outdatedDevices(Iterable<Map<String, dynamic>> devices, Map<String, String> latest) {
  final out = <Map<String, String>>[];
  for (final d in devices) {
    if (d['status'] == 'pending' || d['status'] == 'revoked') continue;
    final os = (d['os'] as String? ?? '').toLowerCase();
    final key = os.startsWith('android') ? 'android' : os.startsWith('ios') ? 'ios' : null;
    final have = (d['state'] as Map?)?['appVersion'];
    if (key == null || have is! String || latest[key] == null) continue;
    if (compareVersions(have, latest[key]!) < 0) {
      out.add({'name': '${d['name']}', 'have': have, 'latest': latest[key]!});
    }
  }
  return out;
}
