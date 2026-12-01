import 'dart:async';

import 'package:flutter/material.dart';

import '../api.dart';
import '../realtime.dart';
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
  bool _warned = false;

  @override
  void initState() {
    super.initState();
    widget.rt.refresh();
    widget.rt.addListener(_checkVersions);
    _poll = Timer.periodic(const Duration(seconds: 15), (_) => widget.rt.refresh());
  }

  /// Au lancement : prévient une fois si des Clients ne sont pas à jour (leur version n'est connue que s'ils se sont connectés).
  void _checkVersions() {
    if (_warned || !mounted) return;
    final old = outdatedDevices(widget.rt.list, widget.rt.latest);
    if (old.isEmpty) return;
    _warned = true;
    showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Clients pas à jour'),
        content: Text(old.map((o) => '• ${o['name']} : ${o['have']} → ${o['latest']}').join('\n') +
            '\n\nInstallez la dernière version de NIAL Client sur ces appareils.'),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
      ),
    );
  }

  @override
  void dispose() {
    widget.rt.removeListener(_checkVersions);
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _pair() async {
    final name = TextEditingController();
    final n = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Ajouter un téléphone'),
        content: TextField(controller: name, decoration: const InputDecoration(labelText: "Nom de l'appareil")),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(c, name.text.trim()), child: const Text('Créer le code')),
        ],
      ),
    );
    if (n == null || n.isEmpty || !mounted) return;
    try {
      final r = await widget.api.createPairingCode(n);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text("Code d'association"),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            SelectableText(r['code'] as String, style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 12),
            const Text("Saisissez ce code dans l'application Client du téléphone (valable 10 minutes), puis validez l'appareil ici."),
          ]),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Fermer'))],
        ),
      );
      widget.rt.refresh();
    } catch (e) {
      _snack(e.toString());
    }
  }

  void _snack(String s) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tab == 0 ? 'Appareils' : 'Bibliothèque'),
        actions: [
          ListenableBuilder(
            listenable: widget.rt,
            builder: (_, __) => Icon(widget.rt.connected ? Icons.cloud_done : Icons.cloud_off, color: widget.rt.connected ? Colors.greenAccent : Colors.orangeAccent),
          ),
          IconButton(icon: const Icon(Icons.logout), tooltip: 'Déconnexion', onPressed: widget.api.logout),
        ],
      ),
      body: tab == 0 ? _Devices(api: widget.api, rt: widget.rt) : LibraryScreen(api: widget.api, rt: widget.rt),
      floatingActionButton: tab == 0 ? FloatingActionButton(onPressed: _pair, tooltip: 'Ajouter un téléphone', child: const Icon(Icons.add)) : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.phone_android), label: 'Appareils'),
          NavigationDestination(icon: Icon(Icons.library_music), label: 'Bibliothèque'),
        ],
      ),
    );
  }
}

class _Devices extends StatelessWidget {
  final Api api;
  final Realtime rt;
  const _Devices({required this.api, required this.rt});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: rt,
      builder: (context, _) {
        final list = rt.list;
        if (list.isEmpty) return Center(child: Text(rt.connected ? "Aucun appareil. Utilisez + pour en ajouter un." : 'Connexion au serveur…'));
        final old = outdatedDevices(list, rt.latest);
        return RefreshIndicator(
          onRefresh: rt.refresh,
          child: ListView.builder(
            itemCount: list.length + (old.isEmpty ? 0 : 1),
            itemBuilder: (c, i) {
              if (old.isNotEmpty && i == 0) {
                return MaterialBanner(
                  content: Text('${old.length} client(s) pas à jour : ${old.map((o) => o['name']).join(', ')}'),
                  leading: const Icon(Icons.system_update),
                  actions: const [SizedBox.shrink()],
                );
              }
              return DeviceTile(api: api, rt: rt, device: list[old.isEmpty ? i : i - 1]);
            },
          ),
        );
      },
    );
  }
}

class DeviceTile extends StatelessWidget {
  final Api api;
  final Realtime rt;
  final Map<String, dynamic> device;
  const DeviceTile({super.key, required this.api, required this.rt, required this.device});

  @override
  Widget build(BuildContext context) {
    final online = device['online'] == true;
    final pending = device['status'] == 'pending';
    final st = Map<String, dynamic>.from(device['state'] as Map? ?? {});
    final pb = Map<String, dynamic>.from(st['playback'] as Map? ?? {});
    final out = st['output'] as Map?;
    final bat = st['battery'] as Map?;
    final parts = <String>[
      if (pending) 'En attente de validation' else online ? 'En ligne' : 'Hors ligne',
      if (bat != null) 'Batterie ${(((bat['level'] as num) * 100).round())} %${bat['charging'] == true ? ' ⚡' : ''}',
      if (out != null) '${out['type'] == 'bluetooth' ? 'Bluetooth' : 'Sortie'} : ${out['name']}',
    ];
    final playing = pb['status'] == 'playing';
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: ListTile(
        leading: Icon(pending ? Icons.hourglass_top : Icons.phone_android, color: online ? Colors.greenAccent : Colors.grey),
        title: Text(device['name'] as String? ?? 'Appareil'),
        subtitle: Text([
          parts.join(' · '),
          if (pb['title'] != null) '${playing ? '▶' : '⏸'} ${pb['title']}${pb['artist'] != null ? ' — ${pb['artist']}' : ''}',
        ].join('\n')),
        isThreeLine: pb['title'] != null,
        trailing: pending
            ? FilledButton(onPressed: () async { await api.approveDevice(device['id'] as String); rt.refresh(); }, child: const Text('Valider'))
            : const Icon(Icons.chevron_right),
        onTap: pending ? null : () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => DevicePage(api: api, rt: rt, deviceId: device['id'] as String))),
      ),
    );
  }
}
