package com.victortandil.wifidrop

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Shader
import android.graphics.Typeface
import android.net.Uri
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject

/**
 * Widget de inicio: accesos rápidos y, si se lo agranda, los contactos más recientes con su foto.
 * Los colores y los contactos los manda la app (se guardan y se dibujan desde ahí).
 */
class WiFiDropWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) render(context, manager, id)
    }

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, newOptions: Bundle) {
        render(context, manager, id)
    }

    companion object {
        private const val PREFS = "wifidrop_widget"
        private val FAV = intArrayOf(R.id.w_f0, R.id.w_f1, R.id.w_f2, R.id.w_f3)
        private val FAV_I = intArrayOf(R.id.w_f0_i, R.id.w_f1_i, R.id.w_f2_i, R.id.w_f3_i)
        private val FAV_T = intArrayOf(R.id.w_f0_t, R.id.w_f1_t, R.id.w_f2_t, R.id.w_f3_t)
        private val ACT = intArrayOf(R.id.w_a0, R.id.w_a1, R.id.w_a2, R.id.w_a3, R.id.w_a4, R.id.w_a5)
        private val ACT_I = intArrayOf(R.id.w_a0_i, R.id.w_a1_i, R.id.w_a2_i, R.id.w_a3_i, R.id.w_a4_i, R.id.w_a5_i)
        private val ACT_T = intArrayOf(R.id.w_a0_t, R.id.w_a1_t, R.id.w_a2_t, R.id.w_a3_t, R.id.w_a4_t, R.id.w_a5_t)

        // acción, nombre, ícono (en orden de importancia: si el widget es angosto, se ven las primeras)
        private val ACTIONS = listOf(
            Triple("clipboard", "Copiado", R.drawable.ic_widget_clip),
            Triple("file", "Archivo", R.drawable.ic_widget_file),
            Triple("photo", "Foto", R.drawable.ic_widget_photo),
            Triple("clean", "Limpiar", R.drawable.ic_widget_clean),
            Triple("notes", "Notas", R.drawable.ic_widget_notes),
            Triple("games", "Juegos", R.drawable.ic_widget_games),
        )

        /** La app mandó colores o contactos nuevos: guardar y redibujar. */
        fun save(context: Context, json: String) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putString("data", json).apply()
            refresh(context)
        }

        fun refresh(context: Context) {
            try {
                val manager = AppWidgetManager.getInstance(context)
                for (id in manager.getAppWidgetIds(ComponentName(context, WiFiDropWidget::class.java))) render(context, manager, id)
            } catch (_: Exception) {
            }
        }

        private fun intentFor(c: Context, action: String): PendingIntent {
            val i = Intent(c, MainActivity::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                data = Uri.parse("wifidrop-widget://" + Uri.encode(action)) // para que cada botón tenga su propio intent
                putExtra("wifidrop_quick", action)
            }
            return PendingIntent.getActivity(c, action.hashCode(), i, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        }

        private fun render(context: Context, manager: AppWidgetManager, id: Int) {
            try {
                val data = try {
                    JSONObject(context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString("data", "{}") ?: "{}")
                } catch (_: Exception) {
                    JSONObject()
                }
                val dark = data.optBoolean("dark", true)
                val colors = data.optJSONArray("colors")?.let { a -> IntArray(a.length()) { a.getInt(it) } }
                    ?.takeIf { it.size >= 2 } ?: intArrayOf(0xFF38BDF8.toInt(), 0xFF818CF8.toInt(), 0xFFF472B6.toInt())
                val text = Color.WHITE // con sombra, se lee sobre cualquier fondo
                val favs = data.optJSONArray("favs")

                val opts = manager.getAppWidgetOptions(id)
                val w = opts.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 250)
                val h = opts.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 70)
                val cols = (w / 58).coerceIn(1, 6)
                val nFav = favs?.length() ?: 0
                val tall = h >= 130 && nFav > 0
                val px = (64 * context.resources.displayMetrics.density).toInt().coerceIn(64, 256) // se dibujan grandes y la vista los achica a lo que entre

                val views = RemoteViews(context.packageName, R.layout.wifidrop_widget)
                views.setInt(R.id.w_bg, "setColorFilter", if (dark) 0xFF141B2D.toInt() else 0xFF475569.toInt())
                views.setInt(R.id.w_bg, "setImageAlpha", 150)
                views.setOnClickPendingIntent(R.id.w_root, intentFor(context, "open"))

                // contactos (solo si el widget es alto)
                views.setViewVisibility(R.id.w_favs, if (tall) View.VISIBLE else View.GONE)
                for (k in FAV.indices) {
                    val show = tall && k < nFav && k < maxOf(cols, 2).coerceAtMost(4)
                    views.setViewVisibility(FAV[k], if (show) View.VISIBLE else View.GONE)
                    if (!show) continue
                    val f = favs!!.getJSONObject(k)
                    val name = f.optString("name", "?")
                    views.setImageViewBitmap(FAV_I[k], face(f.optString("photo", ""), name, colors, px))
                    views.setTextViewText(FAV_T[k], name)
                    views.setTextColor(FAV_T[k], text)
                    views.setOnClickPendingIntent(FAV[k], intentFor(context, "peer:" + f.optString("id")))
                }

                // accesos
                val acts = if (cols <= 1) listOf(Triple("open", "WiFiDrop", R.drawable.ic_qs_wifidrop)) else ACTIONS
                for (k in ACT.indices) {
                    val show = k < cols && k < acts.size
                    views.setViewVisibility(ACT[k], if (show) View.VISIBLE else View.GONE)
                    if (!show) continue
                    val (action, label, icon) = acts[k]
                    views.setImageViewBitmap(ACT_I[k], button(context, icon, colors, px))
                    views.setTextViewText(ACT_T[k], label)
                    views.setTextColor(ACT_T[k], text)
                    views.setOnClickPendingIntent(ACT[k], intentFor(context, action))
                }
                manager.updateAppWidget(id, views)
            } catch (_: Exception) {
            }
        }

        private fun gradient(colors: IntArray, px: Int) = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = LinearGradient(0f, 0f, px.toFloat(), px.toFloat(), colors, null, Shader.TileMode.CLAMP)
        }

        /** Botón redondo con el degradado del tema y el ícono blanco. */
        private fun button(context: Context, icon: Int, colors: IntArray, px: Int): Bitmap {
            val b = Bitmap.createBitmap(px, px, Bitmap.Config.ARGB_8888)
            val c = Canvas(b)
            c.drawCircle(px / 2f, px / 2f, px / 2f - 1, gradient(colors, px))
            try {
                val d = context.getDrawable(icon)
                val m = (px * .24f).toInt()
                d?.setBounds(m, m, px - m, px - m)
                d?.draw(c)
            } catch (_: Exception) {
            }
            return b
        }

        /** La foto del contacto en redondo; si no tiene, su inicial sobre el degradado. */
        private fun face(path: String, name: String, colors: IntArray, px: Int): Bitmap {
            val b = Bitmap.createBitmap(px, px, Bitmap.Config.ARGB_8888)
            val c = Canvas(b)
            val r = px / 2f
            var done = false
            if (path.isNotEmpty()) {
                try {
                    val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                    BitmapFactory.decodeFile(path, o)
                    var s = 1
                    while (o.outWidth / (s * 2) >= px && o.outHeight / (s * 2) >= px) s *= 2
                    val src = BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = s })
                    if (src != null) {
                        val side = minOf(src.width, src.height)
                        val sq = Bitmap.createBitmap(src, (src.width - side) / 2, (src.height - side) / 2, side, side)
                        val sc = Bitmap.createScaledBitmap(sq, px, px, true)
                        c.drawCircle(r, r, r - 1, Paint(Paint.ANTI_ALIAS_FLAG).apply { shader = BitmapShader(sc, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP) })
                        done = true
                    }
                } catch (_: Exception) {
                }
            }
            if (!done) {
                c.drawCircle(r, r, r - 1, gradient(colors, px))
                val p = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.WHITE
                    textSize = px * .46f
                    typeface = Typeface.DEFAULT_BOLD
                    textAlign = Paint.Align.CENTER
                }
                c.drawText(name.trim().take(1).uppercase(), r, r - (p.descent() + p.ascent()) / 2, p)
            }
            // aro del color del tema
            c.drawCircle(r, r, r - px * .035f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = px * .06f
                color = colors[0]
            })
            return b
        }
    }
}
