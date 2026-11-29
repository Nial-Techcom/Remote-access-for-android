import 'package:flutter/material.dart';

import '../api.dart';
import '../realtime.dart';

/// Contrôle d'un téléphone : lecteur indépendant (état propre à cet appareil), mode, téléchargements.
class DevicePage extends StatelessWidget {
  final Api api;
  final Realtime rt;
  final String deviceId;
  const DevicePage({super.key, required this.api, required this.rt, required this.deviceId});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: rt,
      builder: (context, _) {
        final d = rt.devices[deviceId];
        if (d == null) return Scaffold(appBar: AppBar(), body: const Center(child: Text('Appareil introuvable ou révoqué')));
        return _Body(api: api, rt: rt, d: d);
      },
    );
  }
}

class _Body extends StatelessWidget {
  final Api api;
  final Realtime rt;
  final Map<String, dynamic> d;
  const _Body({required this.api, required this.rt, required this.d});

  String get id => d['id'] as String;

  Future<void> _cmd(BuildContext c, String type, [Map<String, dynamic>? payload]) async {
    try {
      await api.sendCommand(id, type, payload);
    } catch (e) {
      if (c.mounted) ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<bool> _confirm(BuildContext c, String title, String text) async =>
      await showDialog<bool>(
        context: c,
        builder: (x) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(onPressed: () => Navigator.pop(x, false), child: const Text('Annuler')),
            FilledButton(onPressed: () => Navigator.pop(x, true), child: const Text('Confirmer')),
          ],
        ),
      ) ??
      false;

  static String _age(DateTime? t) {
    if (t == null) return '—';
    final s = DateTime.now().difference(t).inSeconds;
    return s < 60 ? 'il y a $s s' : 'il y a ${s ~/ 60} min';
  }

  static String _fmt(num ms) {
    final s = (ms / 1000).round();
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final online = d['online'] == true;
    final st = Map<String, dynamic>.from(d['state'] as Map? ?? {});
    final pb = Map<String, dynamic>.from(st['playback'] as Map? ?? {});
    final out = st['output'] as Map?;
    final bat = st['battery'] as Map?;
    final net = st['network'] as Map?;
    final storage = st['storage'] as Map?;
    final dl = rt.downloads[id];
    final caps = (d['caps'] as List?)?.cast<String>() ?? const <String>[];
    final canControl = online && caps.contains('music.control');
    final playing = pb['status'] == 'playing';
    final dur = (pb['durationMs'] as num?)?.toDouble() ?? 0;
    final pos = ((pb['positionMs'] as num?)?.toDouble() ?? 0).clamp(0, dur > 0 ? dur : 1).toDouble();
    final mode = (pb['mode'] as String?) ?? 'stream';
    return Scaffold(
      appBar: AppBar(title: Text(d['name'] as String? ?? 'Appareil')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Row(children: [
          Icon(online ? Icons.circle : Icons.circle_outlined, size: 12, color: online ? Colors.greenAccent : Colors.grey),
          const SizedBox(width: 8),
          Text(online ? 'En ligne' : 'Hors ligne'),
          const Spacer(),
          Text('Mise à jour ${_age(rt.updatedAt[id])}', style: Theme.of(context).textTheme.bodySmall),
        ]),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(pb['title'] as String? ?? 'Aucune lecture', style: Theme.of(context).textTheme.titleLarge),
              if (pb['artist'] != null) Text('${pb['artist']}${pb['album'] != null ? ' · ${pb['album']}' : ''}'),
              const SizedBox(height: 8),
              _ValueSlider(initial: pos, max: dur > 0 ? dur : 1, enabled: canControl && dur > 0, onEnd: (v) => _cmd(context, 'playback.seek', {'positionMs': v.round()})),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(_fmt(pos)), Text(_fmt(dur))]),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                IconButton(iconSize: 36, onPressed: canControl ? () => _cmd(context, 'playback.prev') : null, icon: const Icon(Icons.skip_previous)),
                IconButton(iconSize: 52, onPressed: canControl ? () => _cmd(context, playing ? 'playback.pause' : 'playback.resume') : null, icon: Icon(playing ? Icons.pause_circle : Icons.play_circle)),
                IconButton(iconSize: 36, onPressed: canControl ? () => _cmd(context, 'playback.next') : null, icon: const Icon(Icons.skip_next)),
              ]),
              Row(children: [
                const Icon(Icons.volume_up),
                Expanded(child: _ValueSlider(initial: (pb['volume'] as num?)?.toDouble() ?? 1, max: 1, enabled: canControl, onEnd: (v) => _cmd(context, 'playback.volume', {'level': v}))),
              ]),
              const SizedBox(height: 8),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'stream', label: Text('Flux')),
                  ButtonSegment(value: 'download', label: Text('Hors ligne')),
                  ButtonSegment(value: 'hybrid', label: Text('Hybride')),
                ],
                selected: {mode},
                onSelectionChanged: canControl ? (s) => _cmd(context, 'playback.mode', {'mode': s.first}) : null,
              ),
              if (pb['source'] != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Source : ${pb['source'] == 'local' ? 'fichier local' : 'flux réseau'}')),
            ]),
          ),
        ),
        const SizedBox(height: 8),
        Card(
          child: Column(children: [
            ListTile(leading: Icon(out?['type'] == 'bluetooth' ? Icons.bluetooth_audio : Icons.speaker), title: const Text('Sortie audio'), subtitle: Text(out == null ? '—' : '${out['name']}')),
            ListTile(leading: const Icon(Icons.battery_std), title: const Text('Batterie'), subtitle: Text(bat == null ? '—' : '${((bat['level'] as num) * 100).round()} %${bat['charging'] == true ? ' (en charge)' : ''}')),
            ListTile(leading: const Icon(Icons.network_check), title: const Text('Réseau'), subtitle: Text('${net?['type'] ?? '—'}')),
            ListTile(leading: const Icon(Icons.sd_storage), title: const Text('Stockage'), subtitle: Text(storage == null ? '—' : '${_mb(storage['freeBytes'])} libres · ${_mb(storage['usedByAppBytes'])} utilisés par NIAL')),
            if (dl != null) ListTile(leading: const Icon(Icons.download), title: const Text('Téléchargement'), subtitle: Text('${dl['done']}/${dl['total']} pistes${(dl['failed'] ?? 0) != 0 ? ' · ${dl['failed']} échec(s)' : ''}')),
          ]),
        ),
        const SizedBox(height: 8),
        if (caps.contains('files.manage'))
          OutlinedButton.icon(
            onPressed: online ? () async { if (await _confirm(context, 'Supprimer les téléchargements ?', 'Tous les morceaux hors ligne de cet appareil seront effacés.') && context.mounted) _cmd(context, 'download.purge'); } : null,
            icon: const Icon(Icons.delete_sweep),
            label: const Text('Supprimer les téléchargements'),
          ),
        OutlinedButton.icon(
          onPressed: () async {
            if (await _confirm(context, 'Révoquer cet appareil ?', "L'appareil sera déconnecté immédiatement et ses données locales effacées.") && context.mounted) {
              await api.revokeDevice(id);
              rt.removeDevice(id);
              if (context.mounted) Navigator.pop(context);
            }
          },
          icon: const Icon(Icons.block),
          label: const Text("Révoquer l'appareil"),
          style: OutlinedButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
        ),
      ]),
    );
  }

  static String _mb(dynamic b) => b == null ? '—' : '${((b as num) / 1048576).round()} Mo';
}

class _ValueSlider extends StatefulWidget {
  final double initial;
  final double max;
  final bool enabled;
  final void Function(double) onEnd;
  const _ValueSlider({required this.initial, required this.max, required this.enabled, required this.onEnd});

  @override
  State<_ValueSlider> createState() => _ValueSliderState();
}

class _ValueSliderState extends State<_ValueSlider> {
  double? dragging;

  @override
  Widget build(BuildContext context) {
    return Slider(
      value: (dragging ?? widget.initial).clamp(0.0, widget.max),
      max: widget.max,
      onChanged: widget.enabled ? (v) => setState(() => dragging = v) : null,
      onChangeEnd: widget.enabled
          ? (v) {
              widget.onEnd(v);
              setState(() => dragging = null);
            }
          : null,
    );
  }
}
