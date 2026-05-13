package io.capacitor.mapbox

import android.app.Activity
import android.content.Context
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.Rect
import android.location.Location
import android.os.Handler
import android.os.Looper
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import com.getcapacitor.JSObject
import com.mapbox.geojson.BoundingBox
import com.mapbox.geojson.Point
import com.mapbox.maps.CameraOptions
import com.mapbox.maps.CoordinateBounds
import com.mapbox.maps.EdgeInsets
import com.mapbox.maps.MapView
import com.mapbox.maps.Style
import com.mapbox.maps.dsl.cameraOptions
import com.mapbox.maps.plugin.animation.MapAnimationOptions
import com.mapbox.maps.plugin.animation.camera
import com.mapbox.maps.plugin.annotation.annotations
import com.mapbox.maps.plugin.annotation.generated.PointAnnotationManager
import com.mapbox.maps.plugin.annotation.generated.PointAnnotationOptions
import com.mapbox.maps.plugin.annotation.generated.createPointAnnotationManager
import com.mapbox.maps.plugin.gestures.addOnMapClickListener
import com.mapbox.maps.plugin.locationcomponent.location
import com.mapbox.maps.plugin.viewport.viewport
import com.mapbox.maps.plugin.viewport.data.FollowPuckViewportStateOptions

class MapboxMapView(
    private val context: Context,
    private val activity: Activity,
    private val mapId: String,
    accessToken: String,
    private val style: String,
    center: Point?,
    zoom: Double,
    bearing: Double,
    pitch: Double,
    bounds: Bounds,
    private val plugin: CapacitorMapboxPlugin,
) {
    // ── Inner types ────────────────────────────────────────────────────────────

    data class Bounds(val x: Int, val y: Int, val width: Int, val height: Int, val dpr: Float) {
        companion object {
            fun from(js: JSObject): Bounds {
                val dpr = js.optDouble("devicePixelRatio", 1.0).toFloat()
                return Bounds(
                    x      = (js.optDouble("x", 0.0) * dpr).toInt(),
                    y      = (js.optDouble("y", 0.0) * dpr).toInt(),
                    width  = (js.optDouble("width",  0.0) * dpr).toInt(),
                    height = (js.optDouble("height", 0.0) * dpr).toInt(),
                    dpr    = dpr
                )
            }
        }

        fun toLayoutParams() = FrameLayout.LayoutParams(width, height).apply {
            leftMargin = x; topMargin = y
        }
    }

    // ── Properties ─────────────────────────────────────────────────────────────

    private val mapView: MapView
    private var annotationManager: PointAnnotationManager? = null
    private val markers = HashMap<String, Long>() // markerId → annotation id
    private var markerCounter = 0
    private val mainHandler = Handler(Looper.getMainLooper())
    private var mapRect = Rect()

    // ── Init ───────────────────────────────────────────────────────────────────

    init {
        com.mapbox.maps.MapboxOptions.accessToken = accessToken

        mapView = MapView(context)
        mapView.layoutParams = bounds.toLayoutParams()
        mapRect = bounds.toRect()

        // Insert MapView at index 0 of the root FrameLayout (behind WebView)
        val rootView = activity.window.decorView.rootView as? FrameLayout
            ?: activity.findViewById<FrameLayout>(android.R.id.content)
        rootView.addView(mapView, 0)

        // Make WebView transparent so the map shows through
        val webView: View? = rootView.getChildAt(1)
        webView?.setBackgroundColor(Color.TRANSPARENT)
        // Software layer needed for transparent WebView on some API levels
        webView?.setLayerType(View.LAYER_TYPE_SOFTWARE, null)

        // Install touch interceptor on the root to forward map-area touches
        rootView.setOnTouchListener { _, event -> handleTouch(rootView, event) }

        // Load style and set camera
        mapView.mapboxMap.loadStyle(style) { loadedStyle ->
            annotationManager = mapView.annotations.createPointAnnotationManager()
            setupEventListeners(loadedStyle)
        }

        val initialCamera = cameraOptions {
            if (center != null) center(center)
            zoom(zoom)
            bearing(bearing)
            pitch(pitch)
        }
        mapView.mapboxMap.setCamera(initialCamera)
    }

    // ── Lifecycle ──────────────────────────────────────────────────────────────

    fun onStart() = mapView.onStart()
    fun onStop()  = mapView.onStop()

    fun destroy() {
        val parent = mapView.parent as? ViewGroup
        parent?.removeView(mapView)
        mapView.onDestroy()
    }

    // ── Bounds ─────────────────────────────────────────────────────────────────

    fun updateBounds(bounds: Bounds) {
        mapView.layoutParams = bounds.toLayoutParams()
        mapRect = bounds.toRect()
    }

    private fun Bounds.toRect() = Rect(x, y, x + width, y + height)

    // ── Touch forwarding ───────────────────────────────────────────────────────

    private fun handleTouch(rootView: ViewGroup, event: MotionEvent): Boolean {
        val x = event.rawX.toInt()
        val y = event.rawY.toInt()
        return if (mapRect.contains(x, y)) {
            // Translate to MapView-local coords and dispatch
            val local = MotionEvent.obtain(event).apply {
                offsetLocation(-(mapRect.left.toFloat()), -(mapRect.top.toFloat()))
            }
            mapView.dispatchTouchEvent(local)
            local.recycle()
            true
        } else false
    }

    // ── Events ─────────────────────────────────────────────────────────────────

    private fun setupEventListeners(style: Style) {
        mapView.mapboxMap.addOnMapClickListener { point ->
            plugin.notifyMap(mapId, "mapClick", JSObject().apply {
                put("coordinate", JSObject().apply {
                    put("lat", point.latitude())
                    put("lng", point.longitude())
                })
            })
            false
        }

        mapView.mapboxMap.subscribeCameraChanged {
            val cam = mapView.mapboxMap.cameraState
            plugin.notifyMap(mapId, "cameraMove", JSObject().apply {
                put("center", JSObject().apply {
                    put("lat", cam.center.latitude())
                    put("lng", cam.center.longitude())
                })
                put("zoom", cam.zoom)
                put("bearing", cam.bearing)
                put("pitch", cam.pitch)
            })
        }
    }

    // ── Camera ─────────────────────────────────────────────────────────────────

    fun setCamera(center: Point?, zoom: Double?, bearing: Double?, pitch: Double?, animate: Boolean, duration: Long) {
        val current = mapView.mapboxMap.cameraState
        val opts = cameraOptions {
            if (center != null) center(center) else center(current.center)
            zoom(zoom ?: current.zoom)
            bearing(bearing ?: current.bearing)
            pitch(pitch ?: current.pitch)
        }
        if (animate) {
            mapView.camera.flyTo(opts, MapAnimationOptions.mapAnimationOptions { duration(duration) })
        } else {
            mapView.mapboxMap.setCamera(opts)
        }
    }

    fun fitBounds(southwest: Point, northeast: Point, padding: Int, animate: Boolean, duration: Long) {
        val coordBounds = CoordinateBounds(southwest, northeast)
        val cam = mapView.mapboxMap.cameraForCoordinateBounds(
            coordBounds,
            EdgeInsets(padding.toDouble(), padding.toDouble(), padding.toDouble(), padding.toDouble()),
            null, null
        )
        if (animate) {
            mapView.camera.flyTo(cam, MapAnimationOptions.mapAnimationOptions { duration(duration) })
        } else {
            mapView.mapboxMap.setCamera(cam)
        }
    }

    // ── Markers ────────────────────────────────────────────────────────────────

    fun addMarker(coordinate: Point, title: String?, snippet: String?, iconUrl: String?, draggable: Boolean): String {
        val markerId = "marker-$mapId-${markerCounter++}"
        val mgr = annotationManager ?: return markerId

        val opts = PointAnnotationOptions()
            .withPoint(coordinate)
            .withDraggable(draggable)
        if (title != null) opts.withTextField(title)

        val annotation = mgr.create(opts)
        markers[markerId] = annotation.id

        mgr.addClickListener { ann ->
            if (ann.id == annotation.id) {
                plugin.notifyMap(mapId, "markerClick", JSObject().apply {
                    put("markerId", markerId)
                    put("coordinate", JSObject().apply {
                        put("lat", ann.point.latitude())
                        put("lng", ann.point.longitude())
                    })
                })
                true
            } else false
        }

        return markerId
    }

    fun removeMarker(markerId: String) {
        val id  = markers[markerId] ?: return
        val mgr = annotationManager ?: return
        val ann = mgr.annotations.firstOrNull { it.id == id } ?: return
        mgr.delete(ann)
        markers.remove(markerId)
    }

    // ── Sources & Layers ───────────────────────────────────────────────────────

    fun addSource(sourceId: String, spec: JSObject) {
        val type = spec.getString("type") ?: throw IllegalArgumentException("source type required")
        when (type) {
            "geojson" -> {
                val data = spec.get("data")?.toString() ?: throw IllegalArgumentException("source data required")
                val style = mapView.mapboxMap.getStyle() ?: throw IllegalStateException("Style not loaded")
                style.addSource(com.mapbox.maps.extension.style.sources.generated.geoJsonSource(sourceId) {
                    data(data)
                })
            }
            else -> throw IllegalArgumentException("Unsupported source type '$type'")
        }
    }

    fun removeSource(sourceId: String) {
        mapView.mapboxMap.getStyle()?.removeStyleSource(sourceId)
    }

    fun addLayer(spec: JSObject) {
        val layerId  = spec.getString("id") ?: throw IllegalArgumentException("layer id required")
        val type     = spec.getString("type") ?: throw IllegalArgumentException("layer type required")
        val sourceId = spec.getString("source") ?: throw IllegalArgumentException("layer source required")
        val beforeId = spec.optString("beforeId", null)
        val paint    = spec.optJSONObject("paint")
        val mapStyle = mapView.mapboxMap.getStyle() ?: throw IllegalStateException("Style not loaded")

        when (type) {
            "fill" -> {
                mapStyle.addLayer(com.mapbox.maps.extension.style.layers.generated.fillLayer(layerId, sourceId) {
                    paint?.optString("fill-color")?.let { fillColor(it) }
                    paint?.optDouble("fill-opacity")?.let { fillOpacity(it) }
                }, if (beforeId != null) com.mapbox.maps.extension.style.layers.LayerPosition(above = null, below = beforeId, at = null) else null)
            }
            "line" -> {
                mapStyle.addLayer(com.mapbox.maps.extension.style.layers.generated.lineLayer(layerId, sourceId) {
                    paint?.optString("line-color")?.let { lineColor(it) }
                    paint?.optDouble("line-width")?.let { lineWidth(it) }
                }, if (beforeId != null) com.mapbox.maps.extension.style.layers.LayerPosition(above = null, below = beforeId, at = null) else null)
            }
            "circle" -> {
                mapStyle.addLayer(com.mapbox.maps.extension.style.layers.generated.circleLayer(layerId, sourceId) {
                    paint?.optString("circle-color")?.let { circleColor(it) }
                    paint?.optDouble("circle-radius")?.let { circleRadius(it) }
                }, if (beforeId != null) com.mapbox.maps.extension.style.layers.LayerPosition(above = null, below = beforeId, at = null) else null)
            }
            "symbol" -> {
                val layout = spec.optJSONObject("layout")
                mapStyle.addLayer(com.mapbox.maps.extension.style.layers.generated.symbolLayer(layerId, sourceId) {
                    layout?.optString("icon-image")?.let { iconImage(it) }
                    layout?.optString("text-field")?.let { textField(it) }
                }, if (beforeId != null) com.mapbox.maps.extension.style.layers.LayerPosition(above = null, below = beforeId, at = null) else null)
            }
            else -> throw IllegalArgumentException("Unsupported layer type '$type'")
        }
    }

    fun removeLayer(layerId: String) {
        mapView.mapboxMap.getStyle()?.removeStyleLayer(layerId)
    }

    // ── Location ───────────────────────────────────────────────────────────────

    fun enableLocation(showPuck: Boolean, followUser: Boolean) {
        mapView.location.updateSettings {
            enabled = true
            pulsingEnabled = showPuck
        }

        mapView.location.addOnIndicatorPositionChangedListener { point ->
            plugin.notifyMap(mapId, "locationUpdate", JSObject().apply {
                put("coordinate", JSObject().apply {
                    put("lat", point.latitude())
                    put("lng", point.longitude())
                })
                put("accuracy", 0.0)
                put("timestamp", System.currentTimeMillis().toDouble())
            })
        }

        if (followUser) {
            mapView.viewport.transitionTo(
                mapView.viewport.makeFollowPuckViewportState(FollowPuckViewportStateOptions.Builder().build())
            )
        }
    }

    fun disableLocation() {
        mapView.location.updateSettings { enabled = false }
    }
}
