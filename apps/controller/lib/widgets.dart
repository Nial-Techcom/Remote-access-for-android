import 'package:flutter/material.dart';

import 'api.dart';
import 'theme.dart';

/// Pochette servie par le serveur NIAL (jamais Navidrome en direct), avec une image de remplacement.
class Cover extends StatelessWidget {
  final Api api;
  final String? id;

  /// Côté en pixels logiques. `null` : remplit la place disponible.
  final double? size;
  final double radius;
  final IconData icon;
  const Cover({super.key, required this.api, required this.id, this.size = 48, this.radius = 10, this.icon = Icons.music_note_rounded});

  @override
  Widget build(BuildContext context) {
    final px = ((size ?? 320) * MediaQuery.devicePixelRatioOf(context)).round().clamp(64, 800);
    final empty = ColoredBox(
      color: Nial.raised,
      child: Center(child: Icon(icon, color: Nial.muted, size: size == null ? 48 : size! * 0.45)),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: size,
        height: size,
        child: id == null || id!.isEmpty
            ? empty
            : Image.network(api.coverUrl(id!, size: px), headers: api.imageHeaders, fit: BoxFit.cover, excludeFromSemantics: true, gaplessPlayback: true, errorBuilder: (_, __, ___) => empty),
      ),
    );
  }
}

/// Bloc de surface standard.
class Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  const Panel({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.onTap});

  @override
  Widget build(BuildContext context) => Material(
        color: Nial.surface,
        borderRadius: BorderRadius.circular(Nial.radius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
      );
}

/// État d'un téléphone : couleur ET texte, pour rester lisible sans distinguer les couleurs.
class StatusLabel extends StatelessWidget {
  final bool online;
  final bool pending;
  const StatusLabel({super.key, required this.online, this.pending = false});

  @override
  Widget build(BuildContext context) {
    final color = pending ? Nial.accent : online ? Nial.online : Nial.muted;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(pending ? Icons.hourglass_top_rounded : online ? Icons.circle : Icons.circle_outlined, size: pending ? 14 : 10, color: color),
      const SizedBox(width: 6),
      Flexible(child: Text(pending ? 'À valider' : online ? 'En ligne' : 'Hors ligne', overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: color))),
    ]);
  }
}

/// Petite information avec icône (batterie, sortie audio…).
class Info extends StatelessWidget {
  final IconData icon;
  final String text;
  const Info(this.icon, this.text, {super.key});

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 16, color: Nial.muted),
        const SizedBox(width: 4),
        Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall)),
      ]);
}

/// Message centré : liste vide, erreur, connexion en cours.
class Message extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? text;
  final Widget? action;
  const Message({super.key, required this.icon, required this.title, this.text, this.action});

  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 48, color: Nial.muted),
              const SizedBox(height: 16),
              Text(title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge),
              if (text != null) ...[const SizedBox(height: 8), Text(text!, textAlign: TextAlign.center, style: const TextStyle(color: Nial.muted))],
              if (action != null) ...[const SizedBox(height: 20), action!],
            ]),
          ),
        ),
      );
}

/// Charge une donnée une seule fois (pas à chaque reconstruction), avec attente, erreur et « Réessayer ».
class Loader<T> extends StatefulWidget {
  final Future<T> Function() load;
  final Widget Function(BuildContext context, T data, Future<void> Function() reload) builder;
  const Loader({super.key, required this.load, required this.builder});

  @override
  State<Loader<T>> createState() => _LoaderState<T>();
}

class _LoaderState<T> extends State<Loader<T>> with AutomaticKeepAliveClientMixin {
  late Future<T> _future = widget.load();

  @override
  bool get wantKeepAlive => true;

  Future<void> _reload() async {
    final f = widget.load();
    setState(() => _future = f);
    try {
      await f;
    } catch (_) {/* affichée par le FutureBuilder */}
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return FutureBuilder<T>(
      future: _future,
      builder: (context, s) {
        if (s.hasError && s.connectionState == ConnectionState.done) {
          return Message(icon: Icons.cloud_off_rounded, title: 'Chargement impossible', text: '${s.error}', action: FilledButton(onPressed: _reload, child: const Text('Réessayer')));
        }
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        return widget.builder(context, s.data as T, _reload);
      },
    );
  }
}

/// Curseur qui n'envoie la valeur qu'au relâchement.
class ValueSlider extends StatefulWidget {
  final double value;
  final double max;
  final String label;
  final void Function(double)? onEnd;
  final void Function(double?)? onDrag;
  const ValueSlider({super.key, required this.value, required this.max, required this.label, required this.onEnd, this.onDrag});

  @override
  State<ValueSlider> createState() => _ValueSliderState();
}

class _ValueSliderState extends State<ValueSlider> {
  double? _drag;

  void _set(double? v) {
    setState(() => _drag = v);
    widget.onDrag?.call(v);
  }

  @override
  Widget build(BuildContext context) => Semantics(
        label: widget.label,
        child: Slider(
          value: (_drag ?? widget.value).clamp(0.0, widget.max),
          max: widget.max,
          onChanged: widget.onEnd == null ? null : _set,
          onChangeEnd: widget.onEnd == null
              ? null
              : (v) {
                  widget.onEnd!(v);
                  _set(null);
                },
        ),
      );
}

void snack(BuildContext c, String s) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(s)));

/// Exécute une action et affiche l'erreur éventuelle. Renvoie vrai si elle a réussi.
Future<bool> attempt(BuildContext c, Future<void> Function() action, {String? done}) async {
  try {
    await action();
    if (done != null && c.mounted) snack(c, done);
    return true;
  } catch (e) {
    if (c.mounted) snack(c, '$e');
    return false;
  }
}

Future<bool> confirm(BuildContext c, {required String title, required String text, required String action}) async =>
    await showDialog<bool>(
      context: c,
      builder: (x) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(onPressed: () => Navigator.pop(x, false), child: const Text('Annuler')),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: Nial.danger, foregroundColor: const Color(0xFF3B0A03)), onPressed: () => Navigator.pop(x, true), child: Text(action)),
        ],
      ),
    ) ??
    false;

/// Demande un nom (1 à 60 caractères). Renvoie null si annulé ou vide.
Future<String?> askName(BuildContext c, {required String title, required String action, String initial = ''}) async {
  var name = initial;
  final r = await showDialog<String>(
    context: c,
    builder: (x) => AlertDialog(
      title: Text(title),
      content: TextFormField(
        initialValue: initial,
        autofocus: true,
        maxLength: 60,
        decoration: const InputDecoration(labelText: 'Nom du téléphone', hintText: 'Salon'),
        onChanged: (v) => name = v,
        onFieldSubmitted: (v) => Navigator.pop(x, v),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(x), child: const Text('Annuler')),
        FilledButton(onPressed: () => Navigator.pop(x, name), child: Text(action)),
      ],
    ),
  );
  final n = r?.trim() ?? '';
  return n.isEmpty ? null : n;
}

String formatMs(num ms) {
  final s = ms ~/ 1000;
  final mm = (s % 3600) ~/ 60, ss = (s % 60).toString().padLeft(2, '0');
  return s >= 3600 ? '${s ~/ 3600}:${mm.toString().padLeft(2, '0')}:$ss' : '$mm:$ss';
}

String formatBytes(num? b) {
  if (b == null) return '—';
  final mb = b / 1048576;
  return mb >= 1024 ? '${(mb / 1024).toStringAsFixed(1).replaceAll('.', ',')} Go' : '${mb.round()} Mo';
}

String plural(num n, String word) => '$n $word${n > 1 ? 's' : ''}';

IconData batteryIcon(Map? b) {
  if (b?['charging'] == true) return Icons.battery_charging_full_rounded;
  final l = (b?['level'] as num?) ?? 1;
  return l < 0.2 ? Icons.battery_alert_rounded : l < 0.6 ? Icons.battery_4_bar_rounded : Icons.battery_full_rounded;
}

String batteryText(Map? b) => b == null ? '—' : '${((b['level'] as num) * 100).round()} %';

IconData outputIcon(Map? o) => switch (o?['type']) {
      'bluetooth' => Icons.bluetooth_audio_rounded,
      'wired' => Icons.headphones_rounded,
      _ => Icons.speaker_rounded,
    };
