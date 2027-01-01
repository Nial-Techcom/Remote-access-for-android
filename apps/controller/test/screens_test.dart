import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nial_controller/screens/device_page.dart';
import 'package:nial_controller/screens/home.dart';
import 'package:nial_controller/screens/library.dart';
import 'package:nial_controller/screens/login.dart';
import 'package:nial_controller/theme.dart';

import 'fake_server.dart';

Future<void> show(WidgetTester t, Widget w, Size size, {double text = 1}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearAllTestValues);
  await t.pumpWidget(MaterialApp(theme: nialTheme(), home: w));
  await t.pump(const Duration(milliseconds: 100));
  await t.pump(const Duration(seconds: 1));
}

void main() {
  // Un débordement de mise en page fait échouer le test.
  for (final (name, size, text) in [('petit téléphone', const Size(320, 640), 1.0), ('téléphone, texte agrandi', const Size(390, 844), 1.5), ('ordinateur', const Size(1280, 800), 1.0)]) {
    testWidgets('tous les écrans tiennent : $name', (t) async {
      final (api, rt) = await FakeServer().connect();
      await show(t, LoginScreen(api: api), size, text: text);
      expect(find.text('Se connecter'), findsOneWidget);
      await show(t, HomeScreen(api: api, rt: rt), size, text: text);
      expect(find.text('Salon'), findsOneWidget);
      await t.tap(find.text('Bibliothèque').last);
      await t.pump(const Duration(seconds: 1));
      expect(find.text('Playlist 0'), findsOneWidget);
      await show(t, DevicePage(api: api, rt: rt, deviceId: 'a'), size, text: text);
      expect(find.byTooltip('Pause'), findsOneWidget);
      await show(t, TracksPage.playlist(api: api, rt: rt, item: const {'id': 'p0', 'name': 'Playlist 0'}), size, text: text);
      expect(find.text('Lire sur un téléphone'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });
  }

  testWidgets('recherche de mise à jour du serveur depuis le menu', (t) async {
    final (api, rt) = await FakeServer().connect();
    await show(t, HomeScreen(api: api, rt: rt), const Size(320, 640));
    await t.tap(find.byTooltip('Menu'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('Mise à jour du serveur'));
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    expect(find.textContaining('Version 0.1.6'), findsOneWidget);
    expect(find.textContaining('prévenu par e-mail'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('message du serveur principal affiché une fois, bandeau de maintenance', (t) async {
    final srv = FakeServer()
      ..notice = {'maintenance': 'Service en maintenance', 'notice': {'id': 'n1', 'level': 'info', 'title': 'Bonjour', 'message': 'Maintenance terminée.'}};
    final (api, rt) = await srv.connect();
    await show(t, HomeScreen(api: api, rt: rt), const Size(320, 640), text: 1.5);
    expect(find.text('Bonjour'), findsOneWidget);
    await t.tap(find.text('Compris'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Service en maintenance'), findsOneWidget);
    srv.notice = {...srv.notice!, 'maintenance': null};
    await t.pump(const Duration(seconds: 61));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Bonjour'), findsNothing);
    expect(find.text('Service en maintenance'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('pause et validation depuis la liste', (t) async {
    final srv = FakeServer();
    final (api, rt) = await srv.connect();
    await show(t, HomeScreen(api: api, rt: rt), const Size(390, 844));
    await t.tap(find.byTooltip('Pause'));
    await t.pump();
    expect(srv.sent.any((r) => r.$2 == '/api/devices/a/commands' && r.$3['type'] == 'playback.pause'), true);
    await t.tap(find.text('Valider'));
    await t.pump();
    expect(srv.sent.any((r) => r.$2 == '/api/devices/c/approve'), true);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets("toucher un morceau d'album le lit sur le téléphone choisi, pas sur un téléphone hors ligne", (t) async {
    final srv = FakeServer();
    final (api, rt) = await srv.connect();
    await show(t, TracksPage.album(api: api, rt: rt, item: const {'id': 'al1', 'name': 'Un album'}), const Size(390, 844));
    await t.tap(find.text('Morceau numéro 2'));
    await t.pumpAndSettle();
    expect(find.text('Bureau'), findsNothing, reason: 'appareil pas encore validé');
    expect(find.text('Hybride'), findsNothing, reason: 'pas de téléchargement pour un album');
    await t.tap(find.text('Chambre'));
    await t.pumpAndSettle();
    expect(srv.sent.any((r) => r.$2.endsWith('/commands')), false);
    await t.tap(find.text('Salon'));
    await t.pumpAndSettle();
    final cmd = srv.sent.singleWhere((r) => r.$2 == '/api/devices/a/commands').$3;
    expect(cmd, {'type': 'playback.play', 'payload': {'trackIds': ['s1', 's2'], 'startIndex': 1, 'mode': 'stream'}});
  });

  testWidgets('une playlist peut être téléchargée', (t) async {
    final srv = FakeServer();
    final (api, rt) = await srv.connect();
    await show(t, TracksPage.playlist(api: api, rt: rt, item: const {'id': 'p0', 'name': 'Playlist 0'}), const Size(390, 844));
    await t.tap(find.text('Lire sur un téléphone'));
    await t.pumpAndSettle();
    await t.tap(find.text('Hors ligne').first);
    await t.pumpAndSettle();
    await t.tap(find.text('Salon'));
    await t.pumpAndSettle();
    expect(srv.sent.singleWhere((r) => r.$2 == '/api/devices/a/playlists/p0/send').$3, {'mode': 'download', 'play': true, 'startIndex': 0});
  });
}
