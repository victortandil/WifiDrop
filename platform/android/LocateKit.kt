package com.victortandil.wifidrop

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper

/// Ubicación del teléfono, una sola vez: prueba GPS y red, y devuelve la más precisa que llegue.
object LocateKit {
    fun hasPermission(ctx: Context): Boolean =
        Build.VERSION.SDK_INT < 23 ||
            ctx.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED ||
            ctx.checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED

    @Suppress("MissingPermission", "DEPRECATION")
    fun locate(ctx: Context, done: (Map<String, Any>?) -> Unit) {
        val lm = ctx.getSystemService(Context.LOCATION_SERVICE) as LocationManager
        val h = Handler(Looper.getMainLooper())
        var best: Location? = null
        var finished = false
        val listeners = ArrayList<LocationListener>()

        fun finish() {
            if (finished) return
            finished = true
            for (l in listeners) try { lm.removeUpdates(l) } catch (e: Exception) { }
            val b = best
            if (b == null) { done(null); return }
            done(mapOf(
                "lat" to b.latitude, "lon" to b.longitude,
                "acc" to (if (b.hasAccuracy()) b.accuracy.toDouble() else -1.0),
                "src" to (if (b.provider == LocationManager.GPS_PROVIDER) "gps" else "red"),
                "at" to b.time
            ))
        }

        fun take(l: Location?) {
            if (l == null || finished) return
            val cur = best
            if (cur == null || !cur.hasAccuracy() || (l.hasAccuracy() && l.accuracy < cur.accuracy)) best = l
            // con una buena precisión alcanza; si no, se espera un poco por algo mejor
            if (l.hasAccuracy() && l.accuracy <= 30f) finish() else h.postDelayed({ finish() }, 6000)
        }

        try {
            val providers = listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER).filter {
                try { lm.isProviderEnabled(it) } catch (e: Exception) { false }
            }
            if (providers.isEmpty()) { done(null); return }
            for (p in providers) {
                val l = object : LocationListener {
                    override fun onLocationChanged(location: Location) { take(location) }
                    @Deprecated("Deprecated in Java")
                    override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) { }
                    override fun onProviderEnabled(provider: String) { }
                    override fun onProviderDisabled(provider: String) { }
                }
                listeners.add(l)
                try { lm.requestLocationUpdates(p, 1000L, 0f, l, Looper.getMainLooper()) } catch (e: Exception) { }
            }
            // si en 20 segundos no llegó nada nuevo, la última conocida (si no es muy vieja)
            h.postDelayed({
                if (!finished && best == null) {
                    for (p in providers) {
                        val last = try { lm.getLastKnownLocation(p) } catch (e: Exception) { null }
                        if (last != null && System.currentTimeMillis() - last.time < 15 * 60 * 1000L) {
                            val cur = best
                            if (cur == null || (last.hasAccuracy() && cur.hasAccuracy() && last.accuracy < cur.accuracy)) best = last
                        }
                    }
                }
                finish()
            }, 20000)
        } catch (e: Exception) {
            finish()
        }
    }
}
