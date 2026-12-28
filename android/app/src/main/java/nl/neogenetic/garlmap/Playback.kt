package nl.neogenetic.garlmap

import android.app.Application
import android.app.PendingIntent
import android.content.ContentUris
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.MediaStore
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService

class GarlmapApp : Application() {
    val model by lazy { Model(this) }
}

/** Plays the files, songs go over in each other without a gap. */
class FileMusic(context: Context, private val songOf: (Long) -> Song?) : MusicControl {
    val player: Player
    var onChange: () -> Unit = {}
    var onError: (String) -> Unit = {}
    private var failures = 0

    init {
        val attributes = AudioAttributes.Builder()
            .setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MUSIC).build()
        player = ExoPlayer.Builder(context)
            .setAudioAttributes(attributes, true)
            .setHandleAudioBecomingNoisy(true)
            .setWakeMode(C.WAKE_MODE_LOCAL)
            .build()
        player.addListener(object : Player.Listener {
            override fun onMediaItemTransition(item: MediaItem?, reason: Int) = onChange()
            override fun onIsPlayingChanged(isPlaying: Boolean) {
                if (isPlaying) failures = 0
                onChange()
            }
            override fun onPlaybackStateChanged(state: Int) = onChange()
            override fun onPlayerError(error: PlaybackException) {
                failures++
                val title = nowPlaying?.let(songOf)?.title ?: "Een nummer"
                if (failures < 5 && player.hasNextMediaItem()) {
                    player.seekToNextMediaItem()
                    player.prepare()
                    player.play()
                } else {
                    onError("$title kan niet worden afgespeeld (${error.errorCodeName}).")
                }
            }
        })
    }

    private fun item(id: Long): MediaItem {
        val song = songOf(id)
        return MediaItem.Builder().setMediaId(id.toString()).setUri(songUri(id)).setMediaMetadata(
            MediaMetadata.Builder().setTitle(song?.title).setArtist(song?.artist)
                .setAlbumTitle(song?.album).setArtworkUri(song?.let { artUri(it.albumId) }).build()
        ).build()
    }

    override val nowPlaying get() = player.currentMediaItem?.mediaId?.toLongOrNull()
    override val index get() = player.currentMediaItemIndex
    override val isPlaying get() = player.playWhenReady && !isStopped
    override val isStopped get() =
        player.playbackState == Player.STATE_ENDED || player.playbackState == Player.STATE_IDLE
    override val time get() = player.currentPosition / 1000.0

    override fun setQueue(songs: List<Long>, time: Double, play: Boolean) {
        failures = 0
        player.setMediaItems(songs.map(::item), 0, (time * 1000).toLong())
        player.prepare()
        player.playWhenReady = play
    }

    override fun replaceUpcoming(songs: List<Long>) {
        player.replaceMediaItems(index + 1, player.mediaItemCount, songs.map(::item))
    }

    override fun append(songs: List<Long>) = player.addMediaItems(songs.map(::item))
    override fun play() {
        if (player.playbackState == Player.STATE_IDLE) player.prepare()
        player.play()
    }
    override fun pause() = player.pause()
    override fun next() = player.seekToNextMediaItem()
    override fun previous() = player.seekToPreviousMediaItem()
    override fun seek(time: Double) = player.seekTo((time * 1000).toLong())

    companion object {
        fun songUri(id: Long): Uri =
            ContentUris.withAppendedId(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, id)
        fun artUri(album: Long): Uri =
            ContentUris.withAppendedId(MediaStore.Audio.Albums.EXTERNAL_CONTENT_URI, album)
    }
}

/** Keeps playing when the app is closed, with the controls in a notification. */
@UnstableApi
class PlaybackService : MediaSessionService() {
    private var session: MediaSession? = null

    override fun onCreate() {
        super.onCreate()
        val open = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        session = MediaSession.Builder(this, (application as GarlmapApp).model.music.player)
            .setSessionActivity(open).build()
    }

    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo) = session

    override fun onTaskRemoved(rootIntent: Intent?) {
        if (session?.player?.isPlaying != true) stopSelf()
    }

    override fun onDestroy() {
        session?.release()
        session = null
        super.onDestroy()
    }
}
