import 'package:flutter/material.dart';

import '../api.dart';
import '../realtime.dart';

Widget cover(Api api, String? id, {double size = 48}) {
  if (id == null || id.isEmpty) return SizedBox(width: size, height: size, child: const Icon(Icons.music_note));
  return Image.network(api.coverUrl(id), headers: api.imageHeaders, width: size, height: size, fit: BoxFit.cover, errorBuilder: (_, __, ___) => SizedBox(width: size, height: size, child: const Icon(Icons.music_note)));
}

/// Bibliothèque Navidrome (via le serveur NIAL) : playlists, artistes, recherche. Les playlists s'envoient à un appareil.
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
            _AsyncList(
              load: api.playlists,
              builder: (c, p) => ListTile(
                leading: cover(api, p['coverId'] as String?),
                title: Text(p['name'] as String),
                subtitle: Text('${p['songCount']} titres'),
                onTap: () => Navigator.push(c, MaterialPageRoute<void>(builder: (_) => PlaylistPage(api: api, rt: rt, id: p['id'] as String, name: p['name'] as String))),
              ),
            ),
            _AsyncList(
              load: api.artists,
              builder: (c, a) => ListTile(
                leading: cover(api, a['coverId'] as String?),
                title: Text(a['name'] as String),
                onTap: () => Navigator.push(c, MaterialPageRoute<void>(builder: (_) => ArtistPage(api: api, id: a['id'] as String, name: a['name'] as String))),
              ),
            ),
            _Search(api: api),
          ]),
        ),
      ]),
    );
  }
}

class _AsyncList extends StatefulWidget {
  final Future<List<Map<String, dynamic>>> Function() load;
  final Widget Function(BuildContext, Map<String, dynamic>) builder;
  const _AsyncList({required this.load, required this.builder});

  @override
  State<_AsyncList> createState() => _AsyncListState();
}

class _AsyncListState extends State<_AsyncList> with AutomaticKeepAliveClientMixin {
  late Future<List<Map<String, dynamic>>> f = widget.load();

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: f,
      builder: (c, s) {
        if (s.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
        if (s.hasError) {
          return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Text('${s.error}'), TextButton(onPressed: () => setState(() => f = widget.load()), child: const Text('Réessayer'))]));
        }
        final l = s.data!;
        if (l.isEmpty) return const Center(child: Text('Vide'));
        return RefreshIndicator(
          onRefresh: () async => setState(() => f = widget.load()),
          child: ListView.builder(itemCount: l.length, itemBuilder: (c, i) => widget.builder(c, l[i])),
        );
      },
    );
  }
}

class PlaylistPage extends StatelessWidget {
  final Api api;
  final Realtime rt;
  final String id;
  final String name;
  const PlaylistPage({super.key, required this.api, required this.rt, required this.id, required this.name});

  Future<void> _send(BuildContext context) async {
    final devices = rt.list.where((d) => d['status'] == 'active').toList();
    if (devices.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Aucun appareil actif')));
      return;
    }
    String? deviceId = devices.first['id'] as String;
    String mode = 'stream';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Envoyer vers un appareil'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButton<String>(
              isExpanded: true,
              value: deviceId,
              items: [for (final d in devices) DropdownMenuItem(value: d['id'] as String, child: Text('${d['name']}${d['online'] == true ? '' : ' (hors ligne)'}'))],
              onChanged: (v) => set(() => deviceId = v),
            ),
            DropdownButton<String>(
              isExpanded: true,
              value: mode,
              items: const [
                DropdownMenuItem(value: 'stream', child: Text('Flux (streaming)')),
                DropdownMenuItem(value: 'download', child: Text('Téléchargement (hors ligne)')),
                DropdownMenuItem(value: 'hybrid', child: Text('Hybride')),
              ],
              onChanged: (v) => set(() => mode = v ?? 'stream'),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Envoyer')),
          ],
        ),
      ),
    );
    if (ok != true || deviceId == null || !context.mounted) return;
    try {
      await api.sendPlaylist(deviceId!, id, mode);
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Envoyé')));
    } catch (e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(name)),
      floatingActionButton: FloatingActionButton.extended(onPressed: () => _send(context), icon: const Icon(Icons.send), label: const Text('Envoyer')),
      body: FutureBuilder<Map<String, dynamic>>(
        future: api.playlist(id),
        builder: (c, s) {
          if (s.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          if (s.hasError) return Center(child: Text('${s.error}'));
          final songs = (s.data!['songs'] as List? ?? []).cast<Map>();
          return ListView.builder(itemCount: songs.length, itemBuilder: (c, i) => _songTile(api, Map<String, dynamic>.from(songs[i])));
        },
      ),
    );
  }
}

Widget _songTile(Api api, Map<String, dynamic> s) => ListTile(
      leading: cover(api, s['coverId'] as String?, size: 40),
      title: Text(s['title'] as String? ?? ''),
      subtitle: Text('${s['artist'] ?? ''} · ${s['album'] ?? ''}'),
      dense: true,
    );

class ArtistPage extends StatelessWidget {
  final Api api;
  final String id;
  final String name;
  const ArtistPage({super.key, required this.api, required this.id, required this.name});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(name)),
      body: FutureBuilder<Map<String, dynamic>>(
        future: api.artist(id),
        builder: (c, s) {
          if (s.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          if (s.hasError) return Center(child: Text('${s.error}'));
          final albums = (s.data!['albums'] as List? ?? []).cast<Map>();
          return ListView.builder(
            itemCount: albums.length,
            itemBuilder: (c, i) {
              final a = Map<String, dynamic>.from(albums[i]);
              return ListTile(
                leading: cover(api, a['coverId'] as String?),
                title: Text(a['name'] as String),
                subtitle: Text('${a['year'] ?? ''}'),
                onTap: () => Navigator.push(c, MaterialPageRoute<void>(builder: (_) => AlbumPage(api: api, id: a['id'] as String, name: a['name'] as String))),
              );
            },
          );
        },
      ),
    );
  }
}

class AlbumPage extends StatelessWidget {
  final Api api;
  final String id;
  final String name;
  const AlbumPage({super.key, required this.api, required this.id, required this.name});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(name)),
      body: FutureBuilder<Map<String, dynamic>>(
        future: api.album(id),
        builder: (c, s) {
          if (s.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          if (s.hasError) return Center(child: Text('${s.error}'));
          final songs = (s.data!['songs'] as List? ?? []).cast<Map>();
          return ListView.builder(itemCount: songs.length, itemBuilder: (c, i) => _songTile(api, Map<String, dynamic>.from(songs[i])));
        },
      ),
    );
  }
}

class _Search extends StatefulWidget {
  final Api api;
  const _Search({required this.api});

  @override
  State<_Search> createState() => _SearchState();
}

class _SearchState extends State<_Search> {
  final q = TextEditingController();
  Future<Map<String, dynamic>>? f;

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: TextField(
          controller: q,
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Titre, album, artiste'),
          onSubmitted: (v) {
            if (v.trim().isNotEmpty) setState(() => f = widget.api.search(v.trim()));
          },
        ),
      ),
      Expanded(
        child: f == null
            ? const SizedBox()
            : FutureBuilder<Map<String, dynamic>>(
                future: f,
                builder: (c, s) {
                  if (s.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
                  if (s.hasError) return Center(child: Text('${s.error}'));
                  final songs = (s.data!['songs'] as List? ?? []).cast<Map>();
                  final albums = (s.data!['albums'] as List? ?? []).cast<Map>();
                  return ListView(children: [
                    for (final a in albums)
                      ListTile(
                        leading: cover(widget.api, a['coverId'] as String?),
                        title: Text(a['name'] as String),
                        subtitle: Text('Album · ${a['artist'] ?? ''}'),
                        onTap: () => Navigator.push(c, MaterialPageRoute<void>(builder: (_) => AlbumPage(api: widget.api, id: a['id'] as String, name: a['name'] as String))),
                      ),
                    for (final s in songs) _songTile(widget.api, Map<String, dynamic>.from(s)),
                  ]);
                },
              ),
      ),
    ]);
  }
}
