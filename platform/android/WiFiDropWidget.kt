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

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == ACTION_PAGE) {
            // flechitas del carrusel de contactos
            val id = intent.getIntExtra("wid", 0)
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            prefs.edit().putInt("page_$id", prefs.getInt("page_$id", 0) + intent.getIntExtra("d", 1)).apply()
            try {
                render(context, AppWidgetManager.getInstance(context), id)
            } catch (_: Exception) {
            }
            return
        }
        super.onReceive(context, intent)
    }

    companion object {
        private const val ACTION_PAGE = "com.victortandil.wifidrop.WIDGET_PAGE"

        private fun pageIntent(c: Context, id: Int, d: Int): PendingIntent {
            val i = Intent(c, WiFiDropWidget::class.java).apply {
                action = ACTION_PAGE
                data = Uri.parse("wifidrop-widget://page/$id/$d")
                putExtra("wid", id)
                putExtra("d", d)
            }
            return PendingIntent.getBroadcast(c, id * 2 + (if (d > 0) 1 else 0), i, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        }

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

                // hace cuánto la app mandó estos datos (se cuenta solo)
                val at = data.optLong("at", 0L)
                if (tall && at > 0) {
                    val ago = (System.currentTimeMillis() - at).coerceAtLeast(0L)
                    views.setChronometer(R.id.w_time, android.os.SystemClock.elapsedRealtime() - ago, "hace %s", true)
                    views.setViewVisibility(R.id.w_time, View.VISIBLE)
                } else {
                    views.setViewVisibility(R.id.w_time, View.GONE)
                }
                // contactos (solo si el widget es alto)
                views.setViewVisibility(R.id.w_favs, if (tall) View.VISIBLE else View.GONE)
                // si hay más contactos de los que entran, se pasan de a tandas con las flechitas
                val per = maxOf(cols - 1, 2).coerceAtMost(4)
                val pages = if (nFav == 0) 1 else (nFav + per - 1) / per
                val rawPage = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getInt("page_$id", 0)
                val page = ((rawPage % pages) + pages) % pages
                val arrows = if (tall && pages > 1) View.VISIBLE else View.GONE
                views.setViewVisibility(R.id.w_prev, arrows)
                views.setViewVisibility(R.id.w_next, arrows)
                views.setOnClickPendingIntent(R.id.w_prev, pageIntent(context, id, -1))
                views.setOnClickPendingIntent(R.id.w_next, pageIntent(context, id, 1))
                for (k in FAV.indices) {
                    val idx = page * per + k
                    val show = tall && k < per && idx < nFav
                    views.setViewVisibility(FAV[k], if (show) View.VISIBLE else View.GONE)
                    if (!show) continue
                    val f = favs!!.getJSONObject(idx)
                    val name = f.optString("name", "?")
                    // estado: en esta red (verde), lejos (celeste) o sin conexión (gris y apagado)
                    val st = f.optString("st", "off")
                    val stColor = when (st) {
                        "lan" -> 0xFF4ADE80.toInt()
                        "far" -> 0xFF38BDF8.toInt()
                        else -> 0xFFCBD5E1.toInt()
                    }
                    views.setImageViewBitmap(FAV_I[k], face(f.optString("photo", ""), name, colors, px, st, stColor))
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
                    views.setImageViewBitmap(ACT_I[k], button(context, icon, colors, px, data.optJSONObject("btn")))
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

        /** Botón con la forma del tema (redondo, suave, recto, con borde…), su color y el ícono blanco. */
        private fun button(context: Context, icon: Int, colors: IntArray, px: Int, look: JSONObject?): Bitmap {
            val b = Bitmap.createBitmap(px, px, Bitmap.Config.ARGB_8888)
            val c = Canvas(b)
            val radius = look?.optDouble("r", 99.0) ?: 99.0
            val grad = look?.optBoolean("g", true) ?: true
            val border = (look?.optDouble("b", 0.0) ?: 0.0).toFloat()
            // el radio viene pensado para un botón de unos 48 puntos de alto
            val rr = if (radius >= 99) px / 2f else (radius / 48.0 * px).toFloat()
            val bw = border / 48f * px
            val box = android.graphics.RectF(1f + bw / 2, 1f + bw / 2, px - 1f - bw / 2, px - 1f - bw / 2)
            val fill = if (grad) gradient(colors, px) else Paint(Paint.ANTI_ALIAS_FLAG).apply { color = colors[0] }
            c.drawRoundRect(box, rr, rr, fill)
            if (bw > 0) c.drawRoundRect(box, rr, rr, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = bw
                color = 0xFF0F172A.toInt()
            })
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
        private fun face(path: String, name: String, colors: IntArray, px: Int, st: String, stColor: Int): Bitmap {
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
            // sin conexión: la foto queda apagada
            if (st == "off") c.drawCircle(r, r, r - 1, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0x99141B2D.toInt() })
            // aro del color del estado
            c.drawCircle(r, r, r - px * .04f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = px * .07f
                color = stColor
            })
            if (st != "off") {
                // globito abajo a la derecha: una casita (esta red) o un mundo (lejos)
                val br = px * .17f
                val bx = px - br - 1
                val by = px - br - 1
                c.drawCircle(bx, by, br, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xFF0F172A.toInt() })
                c.drawCircle(bx, by, br * .84f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = stColor })
                val ink = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = 0xFF0F172A.toInt()
                    style = Paint.Style.STROKE
                    strokeWidth = br * .17f
                    strokeCap = Paint.Cap.ROUND
                    strokeJoin = Paint.Join.ROUND
                }
                if (st == "lan") {
                    val h = android.graphics.Path()
                    h.moveTo(bx - br * .5f, by - br * .02f)
                    h.lineTo(bx, by - br * .5f)
                    h.lineTo(bx + br * .5f, by - br * .02f)
                    h.moveTo(bx - br * .34f, by - br * .1f)
                    h.lineTo(bx - br * .34f, by + br * .42f)
                    h.lineTo(bx + br * .34f, by + br * .42f)
                    h.lineTo(bx + br * .34f, by - br * .1f)
                    c.drawPath(h, ink)
                } else {
                    c.drawCircle(bx, by, br * .48f, ink)
                    c.drawLine(bx - br * .48f, by, bx + br * .48f, by, ink)
                    c.drawOval(android.graphics.RectF(bx - br * .2f, by - br * .48f, bx + br * .2f, by + br * .48f), ink)
                }
            }
            return b
        }
    }
}
