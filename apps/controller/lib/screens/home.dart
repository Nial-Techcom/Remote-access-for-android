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

  @override
  void initState() {
    super.initState();
    widget.rt.refresh();
    _poll = Timer.periodic(const Duration(seconds: 15), (_) => widget.rt.refresh());
  }

  @override
  void dispose() {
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
        return RefreshIndicator(
          onRefresh: rt.refresh,
          child: ListView.builder(
            itemCount: list.length,
            itemBuilder: (c, i) => DeviceTile(api: api, rt: rt, device: list[i]),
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
