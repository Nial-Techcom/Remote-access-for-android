import 'dart:async';

import 'package:flutter/material.dart';

import '../api.dart';
import '../realtime.dart';
import '../theme.dart';
import '../widgets.dart';
import 'device_page.dart';
import 'library.dart';

class HomeScreen extends StatefulWidget {
  final Api api;
  final Realtime rt;
  const HomeScreen({super.key, required this.api, required this.rt});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int tab = 0;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    widget.rt.refresh();
    _checkNotice();
    _poll = Timer.periodic(const Duration(seconds: 15), (_) {
      widget.rt.refresh();
      if (++_ticks % 4 == 0) _checkNotice();
    });
  }

  int _ticks = 0;
  String? _maintenance;
  final _shown = <String>{};

  /// Bandeau de maintenance, et message du serveur principal affiché une fois par lancement.
  Future<void> _checkNotice() async {
    final Map<String, dynamic> r;
    try {
      r = await widget.api.notice();
    } catch (_) {
      return; // serveur plus ancien ou injoignable : déjà signalé ailleurs
    }
    if (!mounted) return;
    final was = _maintenance;
    setState(() => _maintenance = r['maintenance'] as String?);
    if (was != null && _maintenance == null) widget.rt.refresh();
    final n = r['notice'] as Map?;
    if (n == null || !_shown.add('${n['id']}')) return;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: Text('${n['title']}'),
        content: Text('${n['message']}'),
        actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Compris'))],
      ),
    );
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _pair() async {
    final n = await askName(context, title: 'Ajouter un téléphone', action: 'Créer le code');
    if (n == null || !mounted) return;
    await attempt(context, () async {
      final r = await widget.api.createPairingCode(n);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text('Code pour « $n »'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            SelectableText(r['code'] as String, style: Theme.of(c).textTheme.headlineMedium?.copyWith(color: Nial.accent, letterSpacing: 4)),
            const SizedBox(height: 16),
            const Text("Saisissez ce code dans l'application NIAL Client du téléphone. Il est valable 10 minutes. Validez ensuite le téléphone ici."),
          ]),
          actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Fermer'))],
        ),
      );
      await widget.rt.refresh();
    });
  }

  Future<void> _checkUpdate() => attempt(context, () async {
        final r = await widget.api.checkServerUpdate();
        if (!mounted) return;
        final available = r['updateAvailable'] == true;
        await showDialog<void>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(available ? 'Mise à jour disponible' : 'Serveur à jour'),
            content: Text(!available
                ? 'Votre serveur utilise la dernière version (${r['version']}).'
                : 'Version ${r['latest']} (votre serveur utilise la ${r['version']}).\n\n'
                    '${r['adminNotified'] == true ? "L'administrateur est prévenu par e-mail. " : ''}'
                    "Pour l'installer, l'administrateur ouvre la page web du serveur, puis Paramètres."),
            actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Fermer'))],
          ),
        );
      });

  Future<void> _logout() async {
    if (await confirm(context, title: 'Se déconnecter ?', text: 'Il faudra ressaisir votre mot de passe. La musique continue sur les téléphones.', action: 'Se déconnecter')) {
      await widget.api.logout();
    }
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= Nial.wide;
    final pages = IndexedStack(index: tab, children: [
      _Devices(api: widget.api, rt: widget.rt, onPair: _pair),
      LibraryScreen(api: widget.api, rt: widget.rt),
    ]);
    final body = Column(children: [
      if (_maintenance != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Panel(
            child: Row(children: [
              const Icon(Icons.build_circle_rounded, color: Nial.accent),
              const SizedBox(width: 12),
              Expanded(child: Text(_maintenance!)),
            ]),
          ),
        ),
      Expanded(child: pages),
    ]);
    return Scaffold(
      appBar: AppBar(
        title: Text(tab == 0 ? 'Téléphones' : 'Bibliothèque'),
        actions: [
          ListenableBuilder(
            listenable: widget.rt,
            builder: (_, __) => widget.rt.connected
                ? const SizedBox.shrink()
                : const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Info(Icons.cloud_off_rounded, 'Reconnexion…')),
          ),
          if (tab == 0) IconButton(icon: const Icon(Icons.add_rounded), tooltip: 'Ajouter un téléphone', onPressed: _pair),
          PopupMenuButton<VoidCallback>(
            tooltip: 'Menu',
            onSelected: (f) => f(),
            itemBuilder: (_) => [
              PopupMenuItem(value: _checkUpdate, child: const Text('Mise à jour du serveur')),
              PopupMenuItem(value: _logout, child: const Text('Se déconnecter')),
            ],
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: wide
          ? Row(children: [
              NavigationRail(
                selectedIndex: tab,
                onDestinationSelected: (i) => setState(() => tab = i),
                labelType: NavigationRailLabelType.all,
                destinations: const [
                  NavigationRailDestination(icon: Icon(Icons.phone_android_rounded), label: Text('Téléphones')),
                  NavigationRailDestination(icon: Icon(Icons.library_music_rounded), label: Text('Bibliothèque')),
                ],
              ),
              Expanded(child: body),
            ])
          : body,
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: tab,
              onDestinationSelected: (i) => setState(() => tab = i),
              destinations: const [
                NavigationDestination(icon: Icon(Icons.phone_android_rounded), label: 'Téléphones'),
                NavigationDestination(icon: Icon(Icons.library_music_rounded), label: 'Bibliothèque'),
              ],
            ),
    );
  }
}

class _Devices extends StatelessWidget {
  final Api api;
  final Realtime rt;
  final VoidCallback onPair;
  const _Devices({required this.api, required this.rt, required this.onPair});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: rt,
      builder: (context, _) {
        final list = sortedDevices(rt.list);
        if (list.isEmpty) {
          return rt.connected
              ? Message(
                  icon: Icons.phone_android_rounded,
                  title: 'Aucun téléphone',
                  text: 'Installez NIAL Client sur un téléphone, puis associez-le avec un code.',
                  action: FilledButton.icon(onPressed: onPair, icon: const Icon(Icons.add_rounded), label: const Text('Ajouter un téléphone')),
                )
              : Message(icon: Icons.cloud_sync_rounded, title: 'Connexion au serveur…', text: rt.lastError);
        }
        final old = outdatedDevices(list, rt.latest);
        return RefreshIndicator(
          onRefresh: rt.refresh,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              if (old.isNotEmpty)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  sliver: SliverToBoxAdapter(
                    child: Panel(
                      child: Row(children: [
                        const Icon(Icons.system_update_rounded, color: Nial.accent),
                        const SizedBox(width: 12),
                        Expanded(child: Text('NIAL Client à mettre à jour : ${old.map((o) => '${o['name']} (${o['have']} → ${o['latest']})').join(', ')}')),
                      ]),
                    ),
                  ),
                ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                sliver: SliverGrid.builder(
                  gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 480,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    // La hauteur suit la taille de texte choisie dans le système.
                    mainAxisExtent: 76 + MediaQuery.textScalerOf(context).scale(76),
                  ),
                  itemCount: list.length,
                  itemBuilder: (c, i) => DeviceCard(key: ValueKey(list[i]['id']), api: api, rt: rt, device: list[i]),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Un téléphone : ce qu'il joue, son état, et lecture/pause sans ouvrir sa page.
class DeviceCard extends StatelessWidget {
  final Api api;
  final Realtime rt;
  final Map<String, dynamic> device;
  const DeviceCard({super.key, required this.api, required this.rt, required this.device});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final id = device['id'] as String;
    final online = device['online'] == true;
    final pending = device['status'] == 'pending';
    final st = device['state'] as Map? ?? const {};
    final pb = st['playback'] as Map? ?? const {};
    final out = st['output'] as Map?;
    final bat = st['battery'] as Map?;
    final playing = online && pb['status'] == 'playing';
    final canControl = online && ((device['caps'] as List?)?.contains('music.control') ?? false) && pb['title'] != null;
    return Panel(
      padding: const EdgeInsets.all(14),
      onTap: pending ? null : () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => DevicePage(api: api, rt: rt, deviceId: id))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Row(children: [
            Cover(api: api, id: pb['coverId'] as String?, size: 68, icon: pending ? Icons.phonelink_setup_rounded : Icons.phone_android_rounded),
            const SizedBox(width: 14),
            Expanded(
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(device['name'] as String? ?? 'Téléphone', maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleMedium),
                const SizedBox(height: 2),
                Text(
                  pending ? 'Demande à rejoindre votre serveur' : pb['title'] as String? ?? 'Aucune lecture',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.bodyMedium?.copyWith(color: playing ? Nial.accent : Nial.muted),
                ),
                if (pb['artist'] != null) Text('${pb['artist']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall),
              ]),
            ),
            const SizedBox(width: 8),
            if (pending)
              FilledButton(
                onPressed: () => attempt(context, () async {
                  await api.approveDevice(id);
                  await rt.refresh();
                }, done: 'Téléphone validé'),
                child: const Text('Valider'),
              )
            else if (canControl)
              IconButton.filledTonal(
                iconSize: 28,
                tooltip: playing ? 'Pause' : 'Lecture',
                onPressed: () => attempt(context, () => api.sendCommand(id, playing ? 'playback.pause' : 'playback.resume')),
                icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
              ),
          ]),
        ),
        const SizedBox(height: 10),
        Row(children: [
          StatusLabel(online: online, pending: pending),
          if (bat != null) ...[const SizedBox(width: 14), Info(batteryIcon(bat), batteryText(bat))],
          if (out != null) ...[const SizedBox(width: 14), Expanded(child: Info(outputIcon(out), '${out['name']}'))],
        ]),
      ]),
    );
  }
}
