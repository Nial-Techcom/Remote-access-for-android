import 'package:flutter/material.dart';

import '../api.dart';
import '../realtime.dart';
import '../theme.dart';
import '../widgets.dart';

typedef Json = Map<String, dynamic>;

List<Json> _maps(dynamic l) => (l as List? ?? []).map((e) => Json.from(e as Map)).toList();

void _open(BuildContext c, Widget page) => Navigator.push(c, MaterialPageRoute<void>(builder: (_) => page));

/// Bibliothèque Navidrome (via le serveur NIAL) : playlists, artistes, recherche.
class LibraryScreen extends StatelessWidget {
  final Api api;
  final Realtime rt;
  const LibraryScreen({super.key, required this.api, required this.rt});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Column(children: [
        const TabBar(tabs: [Tab(text: 'Playlists'), Tab(text: 'Artistes'), Tab(text: 'Recherche')]),
        Expanded(
          child: TabBarView(children: [
            Loader<List<Json>>(
              load: api.playlists,
              builder: (c, l, reload) => l.isEmpty
                  ? Message(icon: Icons.queue_music_rounded, title: 'Aucune playlist', text: 'Créez des playlists dans Navidrome : elles apparaîtront ici.', action: OutlinedButton(onPressed: reload, child: const Text('Actualiser')))
                  : RefreshIndicator(onRefresh: reload, child: _CoverGrid(api: api, items: l, subtitle: (p) => plural(p['songCount'] as num? ?? 0, 'titre'), icon: Icons.queue_music_rounded, onTap: (p) => _open(c, TracksPage.playlist(api: api, rt: rt, item: p)))),
            ),
            Loader<List<Json>>(
              load: api.artists,
              builder: (c, l, reload) => l.isEmpty
                  ? const Message(icon: Icons.person_rounded, title: 'Aucun artiste', text: 'La bibliothèque Navidrome est vide.')
                  : RefreshIndicator(
                      onRefresh: reload,
                      child: ListView.builder(padding: const EdgeInsets.symmetric(vertical: 8), itemCount: l.length, itemBuilder: (c, i) => _artistTile(c, api, rt, l[i])),
                    ),
            ),
            _Search(api: api, rt: rt),
          ]),
        ),
      ]),
    );
  }
}

Widget _artistTile(BuildContext c, Api api, Realtime rt, Json a) => ListTile(
      leading: Cover(api: api, id: a['coverId'] as String?, radius: 24, icon: Icons.person_rounded),
      title: Text('${a['name']}', maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: a['albumCount'] is num ? Text(plural(a['albumCount'] as num, 'album')) : null,
      onTap: () => _open(c, ArtistPage(api: api, rt: rt, id: a['id'] as String, name: '${a['name']}')),
    );

class _CoverGrid extends StatelessWidget {
  final Api api;
  final List<Json> items;
  final String Function(Json) subtitle;
  final IconData icon;
  final void Function(Json) onTap;
  const _CoverGrid({required this.api, required this.items, required this.subtitle, required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return LayoutBuilder(builder: (context, box) {
      const gap = 16.0, pad = 16.0;
      final cols = ((box.maxWidth - 2 * pad + gap) / (180 + gap)).ceil().clamp(2, 12);
      final w = (box.maxWidth - 2 * pad - gap * (cols - 1)) / cols;
      return GridView.builder(
        padding: const EdgeInsets.fromLTRB(pad, 16, pad, 24),
        physics: const AlwaysScrollableScrollPhysics(),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, mainAxisSpacing: 18, crossAxisSpacing: gap, mainAxisExtent: w + 8 + MediaQuery.textScalerOf(context).scale(46)),
        itemCount: items.length,
        itemBuilder: (c, i) {
          final it = items[i];
          return InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => onTap(it),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: w, height: w, child: Cover(api: api, id: it['coverId'] as String?, size: null, radius: 14, icon: icon)),
              const SizedBox(height: 8),
              Text('${it['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleSmall),
              Text(subtitle(it), maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall),
            ]),
          );
        },
      );
    });
  }
}

class ArtistPage extends StatelessWidget {
  final Api api;
  final Realtime rt;
  final String id;
  final String name;
  const ArtistPage({super.key, required this.api, required this.rt, required this.id, required this.name});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(name)),
        body: Loader<Json>(
          load: () => api.artist(id),
          builder: (c, a, _) {
            final albums = _maps(a['albums']);
            if (albums.isEmpty) return const Message(icon: Icons.album_rounded, title: 'Aucun album');
            return _CoverGrid(api: api, items: albums, subtitle: (x) => '${x['year'] ?? 'Album'}', icon: Icons.album_rounded, onTap: (x) => _open(c, TracksPage.album(api: api, rt: rt, item: x)));
          },
        ),
      );
}

/// Morceaux d'une playlist ou d'un album. Toucher un morceau lance la lecture à partir de celui-ci.
class TracksPage extends StatelessWidget {
  final Api api;
  final Realtime rt;
  final Json item;
  final bool isPlaylist;
  const TracksPage.playlist({super.key, required this.api, required this.rt, required this.item}) : isPlaylist = true;
  const TracksPage.album({super.key, required this.api, required this.rt, required this.item}) : isPlaylist = false;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final id = item['id'] as String;
    final name = '${item['name']}';
    return Scaffold(
      appBar: AppBar(),
      body: Loader<Json>(
        load: () => isPlaylist ? api.playlist(id) : api.album(id),
        builder: (context, data, _) {
          final songs = _maps(data['songs']);
          final secs = songs.fold<num>(0, (s, x) => s + ((x['durationSec'] as num?) ?? 0));
          void play(int i) => playOnDevice(context, api, rt, title: i == 0 ? name : '${songs[i]['title']}', songs: songs, startIndex: i, playlistId: isPlaylist ? id : null);
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 900),
              child: ListView.builder(
                padding: const EdgeInsets.only(bottom: 24),
                itemCount: songs.length + 1,
                itemBuilder: (context, i) {
                  if (i > 0) return SongTile(api: api, song: songs[i - 1], onTap: () => play(i - 1));
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Row(children: [
                        Cover(api: api, id: (data['coverId'] ?? item['coverId']) as String?, size: 128, radius: 16, icon: isPlaylist ? Icons.queue_music_rounded : Icons.album_rounded),
                        const SizedBox(width: 18),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(name, maxLines: 3, overflow: TextOverflow.ellipsis, style: t.headlineSmall),
                            const SizedBox(height: 6),
                            if (!isPlaylist && '${data['artist'] ?? ''}'.isNotEmpty) Text('${data['artist']}', style: t.bodyMedium),
                            Text('${plural(songs.length, 'titre')}, ${(secs / 60).ceil()} min', style: t.bodySmall),
                          ]),
                        ),
                      ]),
                      const SizedBox(height: 18),
                      FilledButton.icon(onPressed: songs.isEmpty ? null : () => play(0), icon: const Icon(Icons.play_arrow_rounded), label: const Text('Lire sur un téléphone')),
                    ]),
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }
}

class SongTile extends StatelessWidget {
  final Api api;
  final Json song;
  final VoidCallback onTap;
  const SongTile({super.key, required this.api, required this.song, required this.onTap});

  @override
  Widget build(BuildContext context) => ListTile(
        leading: Cover(api: api, id: song['coverId'] as String?, size: 44, radius: 8),
        title: Text('${song['title'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text([song['artist'], song['album']].where((x) => x != null && '$x'.isNotEmpty).join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
        trailing: Text(formatMs(((song['durationSec'] as num?) ?? 0) * 1000), style: Theme.of(context).textTheme.bodySmall),
        onTap: onTap,
      );
}

/// Choix du téléphone et, pour une playlist, du mode. Le téléchargement n'existe que pour les playlists
/// (le serveur prépare un manifeste par playlist) : un album ou un titre est lu en flux.
Future<void> playOnDevice(BuildContext context, Api api, Realtime rt, {required String title, required List<Json> songs, int startIndex = 0, String? playlistId}) async {
  final choice = await showModalBottomSheet<(String, String)>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _DeviceSheet(api: api, rt: rt, title: title, canDownload: playlistId != null),
  );
  if (choice == null || !context.mounted) return;
  final (deviceId, mode) = choice;
  final name = rt.devices[deviceId]?['name'] ?? 'le téléphone';
  await attempt(
    context,
    () => playlistId != null
        ? api.sendPlaylist(deviceId, playlistId, mode, startIndex: startIndex)
        : api.playTracks(deviceId, songs.map((s) => s['id'] as String).toList(), startIndex: startIndex),
    done: mode == 'stream' ? 'Lecture envoyée à $name' : 'Téléchargement en préparation pour $name',
  );
}

class _DeviceSheet extends StatefulWidget {
  final Api api;
  final Realtime rt;
  final String title;
  final bool canDownload;
  const _DeviceSheet({required this.api, required this.rt, required this.title, required this.canDownload});

  @override
  State<_DeviceSheet> createState() => _DeviceSheetState();
}

class _DeviceSheetState extends State<_DeviceSheet> {
  String mode = 'stream';
  static const _help = {
    'stream': 'Lu depuis le serveur, sans rien stocker.',
    'hybrid': 'Lecture immédiate, et téléchargement en parallèle.',
    'download': 'Téléchargé, puis lu sans réseau.',
  };

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return SafeArea(
      child: ListenableBuilder(
        listenable: widget.rt,
        builder: (context, _) {
          final devices = sortedDevices(widget.rt.list.where((d) => d['status'] == 'active'));
          return SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: Text('Lire « ${widget.title} » sur…', maxLines: 2, overflow: TextOverflow.ellipsis, style: t.titleLarge),
              ),
              if (widget.canDownload)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    SegmentedButton<String>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: 'stream', label: Text('Flux')),
                        ButtonSegment(value: 'hybrid', label: Text('Hybride')),
                        ButtonSegment(value: 'download', label: Text('Hors ligne')),
                      ],
                      selected: {mode},
                      onSelectionChanged: (s) => setState(() => mode = s.first),
                    ),
                    const SizedBox(height: 8),
                    Text(_help[mode]!, style: t.bodySmall),
                  ]),
                ),
              if (devices.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Text('Aucun téléphone validé. Ajoutez-en un depuis l\'onglet Téléphones.')),
              for (final d in devices)
                Builder(builder: (context) {
                  final online = d['online'] == true;
                  final allowed = (d['caps'] as List?)?.contains('music.send') ?? false;
                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                    enabled: online && allowed,
                    leading: const Icon(Icons.phone_android_rounded),
                    title: Text('${d['name']}', maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: online && !allowed ? const Text("L'envoi de musique n'est pas autorisé") : StatusLabel(online: online),
                    trailing: online && allowed ? const Icon(Icons.play_arrow_rounded, color: Nial.accent) : null,
                    onTap: () => Navigator.pop(context, (d['id'] as String, mode)),
                  );
                }),
            ]),
          );
        },
      ),
    );
  }
}

class _Search extends StatefulWidget {
  final Api api;
  final Realtime rt;
  const _Search({required this.api, required this.rt});

  @override
  State<_Search> createState() => _SearchState();
}

class _SearchState extends State<_Search> with AutomaticKeepAliveClientMixin {
  String q = '';

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final api = widget.api, rt = widget.rt;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.all(16),
        child: TextField(
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Titre, album ou artiste'),
          onSubmitted: (v) => setState(() => q = v.trim()),
        ),
      ),
      Expanded(
        child: q.isEmpty
            ? const Message(icon: Icons.search_rounded, title: 'Que voulez-vous écouter ?')
            : Loader<Json>(
                key: ValueKey(q),
                load: () => api.search(q),
                builder: (c, r, _) {
                  final artists = _maps(r['artists']), albums = _maps(r['albums']), songs = _maps(r['songs']);
                  if (artists.isEmpty && albums.isEmpty && songs.isEmpty) return Message(icon: Icons.search_off_rounded, title: 'Aucun résultat pour « $q »', text: 'Essayez un autre mot ou une orthographe plus courte.');
                  Widget head(String s) => Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 4), child: Text(s, style: Theme.of(c).textTheme.titleMedium));
                  return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
                    if (artists.isNotEmpty) head('Artistes'),
                    for (final a in artists) _artistTile(c, api, rt, a),
                    if (albums.isNotEmpty) head('Albums'),
                    for (final a in albums)
                      ListTile(
                        leading: Cover(api: api, id: a['coverId'] as String?, icon: Icons.album_rounded),
                        title: Text('${a['name']}', maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text('${a['artist'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis),
                        onTap: () => _open(c, TracksPage.album(api: api, rt: rt, item: a)),
                      ),
                    if (songs.isNotEmpty) head('Titres'),
                    for (final s in songs) SongTile(api: api, song: s, onTap: () => playOnDevice(c, api, rt, title: '${s['title']}', songs: [s])),
                  ]);
                },
              ),
      ),
    ]);
  }
}
