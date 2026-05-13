package io.capacitor.mapbox

import android.view.View
import com.getcapacitor.JSObject
import com.getcapacitor.Plugin
import com.getcapacitor.PluginCall
import com.getcapacitor.PluginMethod
import com.getcapacitor.annotation.CapacitorPlugin
import com.mapbox.geojson.Point
import org.json.JSONObject

@CapacitorPlugin(name = "Mapbox")
class CapacitorMapboxPlugin : Plugin() {

    private val maps = HashMap<String, MapboxMapView>()

    // ── Lifecycle ──────────────────────────────────────────────────────────────

    @PluginMethod
    fun createMap(call: PluginCall) {
        val mapId       = call.getString("mapId") ?: return call.reject("mapId required")
        val accessToken = call.getString("accessToken") ?: return call.reject("accessToken required")
        val boundsObj   = call.getObject("bounds") ?: return call.reject("bounds required")
        val style       = call.getString("style") ?: "mapbox://styles/mapbox/streets-v12"

        val bounds      = MapboxMapView.Bounds.from(boundsObj)
        val centerObj   = call.getObject("center")
        val center: Point? = if (centerObj != null)
            Point.fromLngLat(centerObj.getDouble("lng"), centerObj.getDouble("lat")) else null
        val zoom        = call.getDouble("zoom") ?: 10.0
        val bearing     = call.getDouble("bearing") ?: 0.0
        val pitch       = call.getDouble("pitch") ?: 0.0

        activity.runOnUiThread {
            val mapView = MapboxMapView(
                context = context,
                activity = activity,
                mapId = mapId,
                accessToken = accessToken,
                style = style,
                center = center,
                zoom = zoom,
                bearing = bearing,
                pitch = pitch,
                bounds = bounds,
                plugin = this
            )
            synchronized(maps) { maps[mapId] = mapView }
            call.resolve()
        }
    }

    @PluginMethod
    fun destroyMap(call: PluginCall) {
        val mapId = call.getString("mapId") ?: return call.reject("mapId required")
        activity.runOnUiThread {
            synchronized(maps) { maps.remove(mapId) }?.destroy()
            call.resolve()
        }
    }

    @PluginMethod
    fun updateBounds(call: PluginCall) {
        val mapId     = call.getString("mapId") ?: return call.reject("mapId required")
        val boundsObj = call.getObject("bounds") ?: return call.reject("bounds required")
        withMap(mapId, call) { it.updateBounds(MapboxMapView.Bounds.from(boundsObj)); call.resolve() }
    }

    // ── Camera ─────────────────────────────────────────────────────────────────

    @PluginMethod
    fun setCamera(call: PluginCall) {
        val mapId   = call.getString("mapId") ?: return call.reject("mapId required")
        withMap(mapId, call) { map ->
            val centerObj = call.getObject("center")
            val center    = if (centerObj != null) Point.fromLngLat(centerObj.getDouble("lng"), centerObj.getDouble("lat")) else null
            map.setCamera(
                center   = center,
                zoom     = call.getDouble("zoom"),
                bearing  = call.getDouble("bearing"),
                pitch    = call.getDouble("pitch"),
                animate  = call.getBoolean("animate") ?: true,
                duration = (call.getDouble("duration") ?: 500.0).toLong()
            )
            call.resolve()
        }
    }

    @PluginMethod
    fun fitBounds(call: PluginCall) {
        val mapId = call.getString("mapId") ?: return call.reject("mapId required")
        val swObj = call.getObject("southwest") ?: return call.reject("southwest required")
        val neObj = call.getObject("northeast") ?: return call.reject("northeast required")
        withMap(mapId, call) { map ->
            val sw = Point.fromLngLat(swObj.getDouble("lng"), swObj.getDouble("lat"))
            val ne = Point.fromLngLat(neObj.getDouble("lng"), neObj.getDouble("lat"))
            map.fitBounds(
                southwest = sw,
                northeast = ne,
                padding   = (call.getDouble("padding") ?: 0.0).toInt(),
                animate   = call.getBoolean("animate") ?: true,
                duration  = (call.getDouble("duration") ?: 500.0).toLong()
            )
            call.resolve()
        }
    }

    // ── Markers ────────────────────────────────────────────────────────────────

    @PluginMethod
    fun addMarker(call: PluginCall) {
        val mapId   = call.getString("mapId") ?: return call.reject("mapId required")
        val coordJs = call.getObject("coordinate") ?: return call.reject("coordinate required")
        val coord   = Point.fromLngLat(coordJs.getDouble("lng"), coordJs.getDouble("lat"))
        withMap(mapId, call) { map ->
            val markerId = map.addMarker(
                coordinate = coord,
                title      = call.getString("title"),
                snippet    = call.getString("snippet"),
                iconUrl    = call.getString("iconUrl"),
                draggable  = call.getBoolean("draggable") ?: false
            )
            call.resolve(JSObject().put("markerId", markerId))
        }
    }

    @PluginMethod
    fun removeMarker(call: PluginCall) {
        val mapId    = call.getString("mapId") ?: return call.reject("mapId required")
        val markerId = call.getString("markerId") ?: return call.reject("markerId required")
        withMap(mapId, call) { it.removeMarker(markerId); call.resolve() }
    }

    // ── Sources & Layers ───────────────────────────────────────────────────────

    @PluginMethod
    fun addSource(call: PluginCall) {
        val mapId    = call.getString("mapId") ?: return call.reject("mapId required")
        val sourceId = call.getString("sourceId") ?: return call.reject("sourceId required")
        val source   = call.getObject("source") ?: return call.reject("source required")
        withMap(mapId, call) { map ->
            try { map.addSource(sourceId, source); call.resolve() }
            catch (e: Exception) { call.reject(e.message) }
        }
    }

    @PluginMethod
    fun removeSource(call: PluginCall) {
        val mapId    = call.getString("mapId") ?: return call.reject("mapId required")
        val sourceId = call.getString("sourceId") ?: return call.reject("sourceId required")
        withMap(mapId, call) { map ->
            try { map.removeSource(sourceId); call.resolve() }
            catch (e: Exception) { call.reject(e.message) }
        }
    }

    @PluginMethod
    fun addLayer(call: PluginCall) {
        val mapId = call.getString("mapId") ?: return call.reject("mapId required")
        val layer = call.getObject("layer") ?: return call.reject("layer required")
        withMap(mapId, call) { map ->
            try { map.addLayer(layer); call.resolve() }
            catch (e: Exception) { call.reject(e.message) }
        }
    }

    @PluginMethod
    fun removeLayer(call: PluginCall) {
        val mapId   = call.getString("mapId") ?: return call.reject("mapId required")
        val layerId = call.getString("layerId") ?: return call.reject("layerId required")
        withMap(mapId, call) { map ->
            try { map.removeLayer(layerId); call.resolve() }
            catch (e: Exception) { call.reject(e.message) }
        }
    }

    // ── Location ───────────────────────────────────────────────────────────────

    @PluginMethod
    fun enableLocation(call: PluginCall) {
        val mapId = call.getString("mapId") ?: return call.reject("mapId required")
        withMap(mapId, call) { map ->
            map.enableLocation(
                showPuck   = call.getBoolean("showUserLocation") ?: true,
                followUser = call.getBoolean("followUser") ?: false
            )
            call.resolve()
        }
    }

    @PluginMethod
    fun disableLocation(call: PluginCall) {
        val mapId = call.getString("mapId") ?: return call.reject("mapId required")
        withMap(mapId, call) { it.disableLocation(); call.resolve() }
    }

    // ── Helpers ────────────────────────────────────────────────────────────────

    private fun withMap(mapId: String, call: PluginCall, work: (MapboxMapView) -> Unit) {
        val map = synchronized(maps) { maps[mapId] }
            ?: return call.reject("No map found with id \"$mapId\"")
        activity.runOnUiThread { work(map) }
    }

    internal fun notifyMap(mapId: String, event: String, data: JSObject) {
        data.put("mapId", mapId)
        notifyListeners(event, data)
    }

    // Forward lifecycle events to all map views
    override fun handleOnStart() { maps.values.forEach { it.onStart() } }
    override fun handleOnStop()  { maps.values.forEach { it.onStop()  } }
    override fun handleOnDestroy() { maps.values.forEach { it.destroy() }; maps.clear() }
}
