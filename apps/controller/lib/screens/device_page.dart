import 'dart:async';

import 'package:flutter/material.dart';

import '../api.dart';
import '../realtime.dart';
import '../theme.dart';
import '../widgets.dart';

/// Contrôle d'un téléphone : lecteur indépendant, mode de lecture, état, autorisations.
class DevicePage extends StatelessWidget {
  final Api api;
  final Realtime rt;
  final String deviceId;
  const DevicePage({super.key, required this.api, required this.rt, required this.deviceId});

  Future<void> _rename(BuildContext context, String current) async {
    final n = await askName(context, title: 'Renommer le téléphone', action: 'Renommer', initial: current);
    if (n == null || n == current || !context.mounted) return;
    await attempt(context, () async {
      await api.updateDevice(deviceId, name: n);
      await rt.refresh();
    }, done: 'Téléphone renommé');
  }

  Future<void> _purge(BuildContext context) async {
    if (await confirm(context, title: 'Supprimer les téléchargements ?', text: 'Tous les morceaux hors ligne de ce téléphone seront effacés.', action: 'Supprimer') && context.mounted) {
      await attempt(context, () => api.sendCommand(deviceId, 'download.purge'), done: 'Suppression demandée');
    }
  }

  Future<void> _revoke(BuildContext context) async {
    if (!await confirm(context, title: 'Révoquer ce téléphone ?', text: 'Il sera déconnecté immédiatement et ses données NIAL effacées. Il faudra un nouveau code pour le réassocier.', action: 'Révoquer') || !context.mounted) return;
    final ok = await attempt(context, () => api.revokeDevice(deviceId), done: 'Téléphone révoqué');
    if (!ok) return;
    if (context.mounted) Navigator.pop(context);
    rt.removeDevice(deviceId);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: rt,
      builder: (context, _) {
        final d = rt.devices[deviceId];
        if (d == null) return Scaffold(appBar: AppBar(), body: const Message(icon: Icons.phonelink_erase_rounded, title: 'Téléphone introuvable', text: 'Il a été révoqué, ou le serveur est injoignable.'));
        final online = d['online'] == true;
        final caps = (d['caps'] as List?)?.cast<String>() ?? const <String>[];
        final player = _Player(api: api, rt: rt, d: d, enabled: online && caps.contains('music.control'));
        final details = _Details(api: api, rt: rt, d: d, caps: caps);
        return Scaffold(
          appBar: AppBar(
            title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(d['name'] as String? ?? 'Téléphone', overflow: TextOverflow.ellipsis),
              StatusLabel(online: online),
            ]),
            actions: [
              PopupMenuButton<VoidCallback>(
                tooltip: 'Gérer le téléphone',
                onSelected: (f) => f(),
                itemBuilder: (_) => [
                  PopupMenuItem(value: () => _rename(context, '${d['name']}'), child: const Text('Renommer')),
                  if (caps.contains('files.manage')) PopupMenuItem(enabled: online, value: () => _purge(context), child: const Text('Supprimer les téléchargements')),
                  PopupMenuItem(value: () => _revoke(context), child: const Text('Révoquer', style: TextStyle(color: Nial.danger))),
                ],
              ),
            ],
          ),
          body: SafeArea(
            child: LayoutBuilder(builder: (context, box) {
              if (box.maxWidth >= Nial.wide) {
                return SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1040),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Expanded(flex: 5, child: player),
                        const SizedBox(width: 40),
                        Expanded(flex: 4, child: details),
                      ]),
                    ),
                  ),
                );
              }
              return ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 28), children: [player, const SizedBox(height: 28), details]);
            }),
          ),
        );
      },
    );
  }
}

class _Player extends StatefulWidget {
  final Api api;
  final Realtime rt;
  final Map<String, dynamic> d;
  final bool enabled;
  const _Player({required this.api, required this.rt, required this.d, required this.enabled});

  @override
  State<_Player> createState() => _PlayerState();
}

class _PlayerState extends State<_Player> {
  Timer? _tick;
  double? _drag;

  @override
  void initState() {
    super.initState();
    // Le téléphone n'envoie sa position que de temps en temps : on la fait avancer à l'écran entre deux.
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  void _cmd(String type, [Map<String, dynamic>? payload]) => attempt(context, () => widget.api.sendCommand(widget.d['id'] as String, type, payload));

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final id = widget.d['id'] as String;
    final pb = (widget.d['state'] as Map?)?['playback'] as Map? ?? const {};
    final on = widget.enabled;
    final loaded = pb['title'] != null || pb['trackId'] != null;
    final playing = pb['status'] == 'playing';
    final dur = (pb['durationMs'] as num?)?.toDouble() ?? 0;
    final pos = widget.rt.positionMs(id).toDouble();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 340),
          child: AspectRatio(aspectRatio: 1, child: Cover(api: widget.api, id: pb['coverId'] as String?, size: null, radius: 20)),
        ),
      ),
      const SizedBox(height: 24),
      Text(pb['title'] as String? ?? 'Aucune lecture', maxLines: 2, overflow: TextOverflow.ellipsis, style: t.headlineSmall),
      const SizedBox(height: 4),
      Text(
        loaded ? [pb['artist'], pb['album']].where((x) => x != null && '$x'.isNotEmpty).join(' · ') : 'Choisissez de la musique dans la Bibliothèque.',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: t.bodyLarge?.copyWith(color: Nial.muted),
      ),
      const SizedBox(height: 12),
      ValueSlider(
        label: 'Position dans le morceau',
        value: pos,
        max: dur > 0 ? dur : 1,
        onEnd: on && dur > 0 ? (v) => _cmd('playback.seek', {'positionMs': v.round()}) : null,
        onDrag: (v) => setState(() => _drag = v),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text(formatMs(_drag ?? pos), style: t.bodySmall),
          Text(dur > 0 ? formatMs(dur) : '–:––', style: t.bodySmall),
        ]),
      ),
      const SizedBox(height: 8),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        IconButton(iconSize: 38, tooltip: 'Morceau précédent', onPressed: on && loaded ? () => _cmd('playback.prev') : null, icon: const Icon(Icons.skip_previous_rounded)),
        const SizedBox(width: 20),
        IconButton.filled(
          iconSize: 42,
          padding: const EdgeInsets.all(14),
          tooltip: playing ? 'Pause' : 'Lecture',
          onPressed: on && loaded ? () => _cmd(playing ? 'playback.pause' : 'playback.resume') : null,
          icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
        ),
        const SizedBox(width: 20),
        IconButton(iconSize: 38, tooltip: 'Morceau suivant', onPressed: on && loaded ? () => _cmd('playback.next') : null, icon: const Icon(Icons.skip_next_rounded)),
      ]),
      const SizedBox(height: 16),
      Row(children: [
        const Icon(Icons.volume_down_rounded, color: Nial.muted),
        Expanded(child: ValueSlider(label: 'Volume', value: (pb['volume'] as num?)?.toDouble() ?? 1, max: 1, onEnd: on ? (v) => _cmd('playback.volume', {'level': v}) : null)),
        const Icon(Icons.volume_up_rounded, color: Nial.muted),
      ]),
      const SizedBox(height: 16),
      SegmentedButton<String>(
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(value: 'stream', label: Text('Flux')),
          ButtonSegment(value: 'hybrid', label: Text('Hybride')),
          ButtonSegment(value: 'download', label: Text('Hors ligne')),
        ],
        selected: {(pb['mode'] as String?) ?? 'stream'},
        onSelectionChanged: on ? (s) => _cmd('playback.mode', {'mode': s.first}) : null,
      ),
    ]);
  }
}

class _Details extends StatelessWidget {
  final Api api;
  final Realtime rt;
  final Map<String, dynamic> d;
  final List<String> caps;
  const _Details({required this.api, required this.rt, required this.d, required this.caps});

  static const _network = {'wifi': 'Wi-Fi', 'cellular': 'Données mobiles', 'ethernet': 'Ethernet', 'none': 'Aucun', 'other': 'Autre'};
  static const _labels = {
    'music.control': ('Piloter la lecture', 'Pause, volume, position'),
    'music.send': ('Envoyer de la musique', 'Depuis la Bibliothèque'),
    'files.manage': ('Gérer les téléchargements', 'Supprimer les morceaux hors ligne'),
  };

  @override
  Widget build(BuildContext context) {
    final id = d['id'] as String;
    final st = d['state'] as Map? ?? const {};
    final out = st['output'] as Map?;
    final bat = st['battery'] as Map?;
    final net = st['network'] as Map?;
    final sto = st['storage'] as Map?;
    final pb = st['playback'] as Map? ?? const {};
    final dl = rt.downloads[id];
    final dlText = dl == null ? null : downloadText(dl);
    final total = (dl?['total'] as num?) ?? 0;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (dlText != null) ...[
        Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [const Icon(Icons.download_rounded, color: Nial.accent), const SizedBox(width: 12), Expanded(child: Text(dlText))]),
            if (total > 0 && dl!['done'] != null) ...[
              const SizedBox(height: 12),
              LinearProgressIndicator(value: ((dl['done'] as num) / total).clamp(0.0, 1.0).toDouble(), minHeight: 6, borderRadius: BorderRadius.circular(3), backgroundColor: Nial.line),
            ],
          ]),
        ),
        const SizedBox(height: 12),
      ],
      Panel(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(children: [
          _row(context, outputIcon(out), 'Sortie audio', out == null ? '—' : '${out['name']}'),
          _row(context, batteryIcon(bat), 'Batterie', '${batteryText(bat)}${bat?['charging'] == true ? ', en charge' : ''}'),
          _row(context, Icons.wifi_rounded, 'Réseau', _network[net?['type']] ?? '—'),
          _row(context, Icons.sd_storage_rounded, 'Musique hors ligne', sto == null ? '—' : '${formatBytes(sto['usedByAppBytes'] as num?)} (${formatBytes(sto['freeBytes'] as num?)} libres)'),
          if (pb['source'] != null) _row(context, Icons.graphic_eq_rounded, 'Source', pb['source'] == 'local' ? 'Fichier local' : 'Flux réseau'),
          _row(context, Icons.info_outline_rounded, 'NIAL Client', '${st['appVersion'] ?? '—'}'),
        ]),
      ),
      if (api.isAdmin) ...[
        const SizedBox(height: 12),
        Panel(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(children: [
            for (final MapEntry(key: cap, value: (title, sub)) in _labels.entries)
              SwitchListTile(
                title: Text(title),
                subtitle: Text(sub, style: Theme.of(context).textTheme.bodySmall),
                value: caps.contains(cap),
                onChanged: (v) => attempt(context, () async {
                  await api.updateDevice(id, caps: v ? [...caps, cap] : caps.where((c) => c != cap).toList());
                  await rt.refresh();
                }),
              ),
          ]),
        ),
      ],
    ]);
  }

  Widget _row(BuildContext context, IconData icon, String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        child: Row(children: [
          Icon(icon, size: 20, color: Nial.muted),
          const SizedBox(width: 12),
          Text(label, style: const TextStyle(color: Nial.muted)),
          const SizedBox(width: 16),
          Expanded(child: Text(value, textAlign: TextAlign.end)),
        ]),
      );
}
