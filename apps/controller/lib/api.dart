import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

class ApiException implements Exception {
  final int status;
  final String message;
  ApiException(this.status, this.message);
  @override
  String toString() => message;
}

/// Normalise l'adresse du serveur : HTTPS obligatoire, sans « / » final.
String normalizeServerUrl(String raw) {
  final s = raw.trim().replaceAll(RegExp(r'/+$'), '');
  final ok = s.startsWith('https://') || (s.startsWith('http://') && isLocalHost(s.substring(7)));
  if (!ok || s.length < 9) {
    throw ApiException(0, "L'adresse doit commencer par https:// (http:// n'est accepté que pour une adresse locale : 192.168.x.x, 10.x, 172.16-31.x, .local)");
  }
  return s;
}

/// Vrai pour localhost, *.local, *.lan, 10/8, 127/8, 172.16/12, 192.168/16 (port et chemin ignorés).
bool isLocalHost(String rest) {
  final h = rest.split('/').first.split(':').first.toLowerCase();
  if (h == 'localhost' || h.endsWith('.local') || h.endsWith('.lan')) return true;
  final parts = h.split('.');
  if (parts.length != 4) return false;
  final n = parts.map(int.tryParse).toList();
  if (n.any((x) => x == null || x < 0 || x > 255)) return false;
  final a = n[0]!, b = n[1]!;
  return a == 10 || a == 127 || (a == 172 && b >= 16 && b <= 31) || (a == 192 && b == 168);
}

/// Client REST : jeton d'accès court en mémoire, jeton de rafraîchissement dans le stockage sécurisé
/// (Keystore / Keychain). Le jeton de rafraîchissement change à chaque usage ; les rafraîchissements
/// simultanés sont fusionnés pour ne jamais en rejouer un ancien (ce qui révoquerait la session).
class Api extends ChangeNotifier {
  final http.Client _http;
  final FlutterSecureStorage _storage;
  Api({http.Client? client, FlutterSecureStorage? storage})
      : _http = client ?? http.Client(),
        _storage = storage ?? const FlutterSecureStorage();

  String? baseUrl;
  String? _access;
  String? _refresh;
  Map<String, dynamic>? user;
  Future<void>? _refreshing;

  bool get loggedIn => _refresh != null && baseUrl != null;
  String? get accessToken => _access;
  bool get isAdmin => user?['role'] == 'admin';

  Future<void> restore() async {
    baseUrl = await _storage.read(key: 'baseUrl');
    _refresh = await _storage.read(key: 'refresh');
    if (loggedIn) {
      try {
        await _ensureRefreshed();
        user = Map<String, dynamic>.from(await get('/api/auth/me') as Map);
      } catch (_) {
        await _clear();
      }
    }
    notifyListeners();
  }

  Future<void> login(String url, String identifier, String password) async {
    final base = normalizeServerUrl(url);
    final r = await _send('POST', base, '/api/auth/login', body: {'identifier': identifier, 'password': password}, auth: false);
    final m = Map<String, dynamic>.from(r as Map);
    baseUrl = base;
    _access = m['accessToken'] as String;
    _refresh = m['refreshToken'] as String;
    user = Map<String, dynamic>.from(m['user'] as Map);
    await _storage.write(key: 'baseUrl', value: base);
    await _storage.write(key: 'refresh', value: _refresh);
    notifyListeners();
  }

  Future<void> logout() async {
    try {
      await post('/api/auth/logout');
    } catch (_) {/* déjà expirée */}
    await _clear();
    notifyListeners();
  }

  Future<void> _clear() async {
    _access = null;
    _refresh = null;
    user = null;
    await _storage.delete(key: 'refresh');
  }

  Future<void> _ensureRefreshed() => _refreshing ??= _doRefresh().whenComplete(() => _refreshing = null);

  Future<void> _doRefresh() async {
    final rt = _refresh;
    if (rt == null || baseUrl == null) throw ApiException(401, 'Session expirée');
    try {
      final r = await _send('POST', baseUrl!, '/api/auth/refresh', body: {'refreshToken': rt}, auth: false);
      final m = Map<String, dynamic>.from(r as Map);
      _access = m['accessToken'] as String;
      _refresh = m['refreshToken'] as String;
      await _storage.write(key: 'refresh', value: _refresh);
    } on ApiException catch (e) {
      if (e.status == 401) {
        await _clear();
        notifyListeners();
      }
      rethrow;
    }
  }

  /// Garantit un jeton d'accès valide (utilisé avant d'ouvrir la WebSocket).
  Future<String> freshToken() async {
    await get('/api/auth/me');
    return _access!;
  }

  Future<dynamic> get(String path) => _call('GET', path);
  Future<dynamic> post(String path, [Object? body]) => _call('POST', path, body: body);
  Future<dynamic> patch(String path, Object body) => _call('PATCH', path, body: body);
  Future<dynamic> delete(String path) => _call('DELETE', path);

  Future<dynamic> _call(String method, String path, {Object? body}) async {
    if (baseUrl == null) throw ApiException(0, 'Non connecté');
    if (_access == null) await _ensureRefreshed();
    try {
      return await _send(method, baseUrl!, path, body: body, auth: true);
    } on ApiException catch (e) {
      if (e.status != 401) rethrow;
      await _ensureRefreshed();
      return _send(method, baseUrl!, path, body: body, auth: true);
    }
  }

  Future<dynamic> _send(String method, String base, String path, {Object? body, required bool auth}) async {
    final req = http.Request(method, Uri.parse('$base$path'));
    req.headers['accept'] = 'application/json';
    if (auth && _access != null) req.headers['authorization'] = 'Bearer $_access';
    if (body != null) {
      req.headers['content-type'] = 'application/json';
      req.body = jsonEncode(body);
    }
    final res = await http.Response.fromStream(await _http.send(req).timeout(const Duration(seconds: 20)));
    if (res.statusCode == 204 || res.body.isEmpty) {
      if (res.statusCode >= 400) throw ApiException(res.statusCode, 'Erreur ${res.statusCode}');
      return null;
    }
    dynamic data;
    try {
      data = jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      throw ApiException(res.statusCode, 'Réponse illisible (${res.statusCode})');
    }
    if (res.statusCode >= 400) {
      final msg = data is Map && data['error'] is String ? data['error'] as String : 'Erreur ${res.statusCode}';
      throw ApiException(res.statusCode, msg);
    }
    return data;
  }

  // ---- appareils ----
  /// Dernières versions des Clients publiées (ex. {android: 0.4.0, ios: 0.8.0}).
  Future<Map<String, String>> latestClientVersions() async {
    final r = await get('/api/client-versions') as Map;
    return Map<String, String>.from((r['latest'] as Map).map((k, v) => MapEntry(k as String, v as String)));
  }

  /// Demande au serveur s'il existe une mise à jour ; si oui, il prévient l'administrateur par e-mail.
  Future<Map<String, dynamic>> checkServerUpdate() async => Map<String, dynamic>.from(await post('/api/updates/check') as Map);

  /// Message du serveur principal, état de sa liaison, maintenance.
  Future<Map<String, dynamic>> notice() async => Map<String, dynamic>.from(await get('/api/notice') as Map);

  Future<List<Map<String, dynamic>>> devices() async {
    final r = await get('/api/devices') as Map;
    return (r['devices'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<Map<String, dynamic>> createPairingCode(String name) async =>
      Map<String, dynamic>.from(await post('/api/pairing/codes', {'name': name}) as Map);

  Future<void> approveDevice(String id) => post('/api/devices/$id/approve', {});
  Future<void> revokeDevice(String id) => post('/api/devices/$id/revoke');

  Future<void> sendCommand(String deviceId, String type, [Map<String, dynamic>? payload]) =>
      post('/api/devices/$deviceId/commands', {'type': type, 'payload': payload ?? {}});

  Future<void> sendPlaylist(String deviceId, String playlistId, String mode, {int startIndex = 0}) =>
      post('/api/devices/$deviceId/playlists/$playlistId/send', {'mode': mode, 'play': true, 'startIndex': startIndex});

  /// Lit en flux une liste de morceaux (album, résultat de recherche). Le protocole accepte 2000 morceaux au plus.
  Future<void> playTracks(String deviceId, List<String> trackIds, {int startIndex = 0}) =>
      sendCommand(deviceId, 'playback.play', {'trackIds': trackIds, 'startIndex': startIndex, 'mode': 'stream'});

  /// Renomme un appareil ou modifie ses autorisations (administrateur seulement pour ces dernières).
  Future<void> updateDevice(String id, {String? name, List<String>? caps}) =>
      patch('/api/devices/$id', {if (name != null) 'name': name, if (caps != null) 'caps': caps});

  // ---- bibliothèque (Navidrome via le serveur, jamais en direct) ----
  Future<List<Map<String, dynamic>>> _list(String path, String key) async {
    final r = await get(path) as Map;
    return (r[key] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<List<Map<String, dynamic>>> playlists() => _list('/api/library/playlists', 'playlists');
  Future<List<Map<String, dynamic>>> artists() => _list('/api/library/artists', 'artists');
  Future<Map<String, dynamic>> playlist(String id) async => Map<String, dynamic>.from(await get('/api/library/playlists/$id') as Map);
  Future<Map<String, dynamic>> artist(String id) async => Map<String, dynamic>.from(await get('/api/library/artists/$id') as Map);
  Future<Map<String, dynamic>> album(String id) async => Map<String, dynamic>.from(await get('/api/library/albums/$id') as Map);
  Future<Map<String, dynamic>> search(String q) async => Map<String, dynamic>.from(await get('/api/library/search?q=${Uri.encodeQueryComponent(q)}') as Map);

  Map<String, String> get imageHeaders => {'authorization': 'Bearer ${_access ?? ''}'};
  String coverUrl(String id, {int size = 128}) => '$baseUrl/api/library/cover/$id?size=$size';
}
