package com.victortandil.wifidrop

import android.content.Context
import android.media.MediaMetadataRetriever
import android.net.Uri
import androidx.annotation.OptIn
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.Presentation
import androidx.media3.transformer.Composition
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.Transformer
import java.io.File
import kotlin.math.min
import kotlin.math.roundToInt

/** Comprime un video a 720p (lado corto) con el codificador por hardware del teléfono. */
object VideoCompressor {
    /** Debe llamarse desde el hilo principal. [done] recibe la ruta de salida, o null si no se comprimió. */
    @OptIn(UnstableApi::class)
    fun compress(context: Context, input: String, output: String, done: (String?) -> Unit) {
        try {
            val r = MediaMetadataRetriever()
            r.setDataSource(input)
            val w = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: 0
            val h = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: 0
            val rot = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0
            r.release()
            val vw = if (rot == 90 || rot == 270) h else w
            val vh = if (rot == 90 || rot == 270) w else h
            val short = min(vw, vh)
            if (short == 0 || short <= 720) {
                done(null) // ya es chico: se manda el original
                return
            }
            val scale = 720.0 / short
            val tw = ((vw * scale) / 2).roundToInt() * 2
            val th = ((vh * scale) / 2).roundToInt() * 2

            val transformer = Transformer.Builder(context)
                .setVideoMimeType(MimeTypes.VIDEO_H264)
                .setAudioMimeType(MimeTypes.AUDIO_AAC)
                .addListener(object : Transformer.Listener {
                    override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                        done(output)
                    }

                    override fun onError(
                        composition: Composition,
                        exportResult: ExportResult,
                        exportException: ExportException
                    ) {
                        File(output).delete()
                        done(null)
                    }
                })
                .build()
            val item = EditedMediaItem.Builder(MediaItem.fromUri(Uri.fromFile(File(input))))
                .setEffects(
                    Effects(
                        listOf(),
                        listOf(Presentation.createForWidthAndHeight(tw, th, Presentation.LAYOUT_SCALE_TO_FIT))
                    )
                )
                .build()
            transformer.start(item, output)
        } catch (e: Exception) {
            done(null)
        }
    }
}
