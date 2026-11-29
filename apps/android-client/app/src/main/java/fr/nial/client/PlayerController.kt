package fr.nial.client

import android.content.Context
import android.net.Uri
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.datasource.DataSpec
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.ResolvingDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import org.json.JSONObject
import java.io.IOException

/**
 * Lecteur Media3. Les pistes sont adressées par nial://track/<id> ; le lien réel (fichier local ou lien signé
 * fraîchement demandé) est choisi au moment de la lecture, ce qui renouvelle les liens avant expiration
 * et réalise le mode hybride (local d'abord, flux sinon). À utiliser depuis le thread principal.
 */
class PlayerController(
    ctx: Context,
    private val store: Store,
    private val downloads: Downloads,
    private val links: LinkClient,
    private val onChange: () -> Unit,
) {
    var playlistId: String? = null
        private set

    private val resolver = ResolvingDataSource.Resolver { spec: DataSpec -> resolve(spec) }

    val player: ExoPlayer = ExoPlayer.Builder(ctx)
        .setMediaSourceFactory(DefaultMediaSourceFactory(ResolvingDataSource.Factory(DefaultDataSource.Factory(ctx), resolver)))
        .setAudioAttributes(AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MUSIC).build(), true)
        .setHandleAudioBecomingNoisy(true)
        .setWakeMode(C.WAKE_MODE_NETWORK)
        .build()

    init {
        player.addListener(object : Player.Listener {
            override fun onIsPlayingChanged(isPlaying: Boolean) = onChange()
            override fun onPlaybackStateChanged(playbackState: Int) = onChange()
            override fun onMediaItemTransition(mediaItem: MediaItem?, reason: Int) = onChange()
            override fun onPlayerError(error: PlaybackException) {
                if (player.hasNextMediaItem()) { player.seekToNextMediaItem(); player.prepare(); player.play() }
                onChange()
            }
        })
    }

    /** Exécuté sur le thread de chargement : peut bloquer pour obtenir un lien. */
    private fun resolve(spec: DataSpec): DataSpec {
        val id = spec.uri.lastPathSegment ?: throw IOException("piste invalide")
        val mode = store.mode
        val local = if (mode != "stream") downloads.fileFor(id) else null
        if (local != null) return spec.withUri(Uri.fromFile(local))
        if (mode == "download") throw IOException("Piste non téléchargée")
        return spec.withUri(Uri.parse(links.stream(id).url))
    }

    fun play(trackIds: List<String>, startIndex: Int, mode: String, playlistId: String?) {
        store.mode = mode
        val ids = if (mode == "download") trackIds.filter { downloads.fileFor(it) != null } else trackIds
        require(ids.isNotEmpty()) { "Aucune piste téléchargée" }
        val startId = trackIds.getOrNull(startIndex)
        val idx = ids.indexOf(startId).coerceAtLeast(0)
        this.playlistId = playlistId
        player.setMediaItems(ids.map { item(it) }, idx, 0L)
        player.prepare()
        player.play()
    }

    private fun item(id: String): MediaItem = MediaItem.Builder().setMediaId(id).setUri("nial://track/$id").build()

    fun pause() = player.pause()
    fun resume() { if (player.playbackState == Player.STATE_IDLE) player.prepare(); player.play() }
    fun next() { if (player.hasNextMediaItem()) player.seekToNextMediaItem() }
    fun prev() = player.seekToPreviousMediaItem()
    fun seek(ms: Long) = player.seekTo(ms)
    fun volume(level: Float) { player.volume = level.coerceIn(0f, 1f) }
    fun setMode(mode: String) { store.mode = mode; onChange() }
    fun stop() { player.stop(); player.clearMediaItems(); playlistId = null }
    fun release() = player.release()

    fun snapshot(): JSONObject {
        val status = when {
            player.playerError != null -> "error"
            player.mediaItemCount == 0 -> "idle"
            player.playbackState == Player.STATE_BUFFERING -> "buffering"
            player.playbackState == Player.STATE_ENDED -> "idle"
            player.isPlaying -> "playing"
            else -> "paused"
        }
        val o = JSONObject().put("status", status).put("mode", store.mode).put("volume", player.volume.toDouble())
        playlistId?.let { o.put("playlistId", it) }
        val id = player.currentMediaItem?.mediaId
        if (id != null && status != "idle") {
            o.put("trackId", id)
            downloads.meta(id)?.let { m ->
                for (k in listOf("title", "artist", "album", "coverId")) { val v = m.optString(k); if (v.isNotEmpty()) o.put(k, v) }
            }
            o.put("positionMs", player.currentPosition.coerceAtLeast(0L))
            if (player.duration != C.TIME_UNSET) o.put("durationMs", player.duration.coerceAtLeast(0L))
            o.put("source", if (store.mode != "stream" && downloads.fileFor(id) != null) "local" else "stream")
        }
        return o
    }
}
