import Capacitor
import Foundation
import MapboxMaps

@objc(CapacitorMapboxPlugin)
public class CapacitorMapboxPlugin: CAPPlugin {

    private var maps = [String: MapboxMapView]()
    private let mapQueue = DispatchQueue(label: "io.capacitor.mapbox.maps")

    // MARK: – Lifecycle

    @objc func createMap(_ call: CAPPluginCall) {
        guard
            let mapId       = call.getString("mapId"),
            let accessToken = call.getString("accessToken"),
            let boundsObj   = call.getObject("bounds")
        else {
            call.reject("mapId, accessToken, and bounds are required")
            return
        }

        let bounds = MapboxMapView.Bounds(from: boundsObj)
        let style  = call.getString("style") ?? StyleURI.streets.rawValue

        let center: CLLocationCoordinate2D?
        if let lat = call.getObject("center")?["lat"] as? Double,
           let lng = call.getObject("center")?["lng"] as? Double {
            center = CLLocationCoordinate2D(latitude: lat, longitude: lng)
        } else {
            center = nil
        }

        let zoom    = call.getDouble("zoom")    ?? 10
        let bearing = call.getDouble("bearing") ?? 0
        let pitch   = call.getDouble("pitch")   ?? 0

        DispatchQueue.main.async {
            guard let bridge = self.bridge,
                  let vc = bridge.viewController else {
                call.reject("Bridge not ready")
                return
            }

            // Destroy any existing map with the same ID (WebView reload recovery).
            self.mapQueue.sync { self.maps.removeValue(forKey: mapId) }?.destroy()

            let mapView = MapboxMapView(
                mapId: mapId,
                accessToken: accessToken,
                style: style,
                center: center,
                zoom: zoom,
                bearing: bearing,
                pitch: pitch,
                bounds: bounds,
                viewController: vc,
                plugin: self
            )

            self.mapQueue.sync { self.maps[mapId] = mapView }
            call.resolve()
        }
    }

    @objc func destroyMap(_ call: CAPPluginCall) {
        guard let mapId = call.getString("mapId") else { call.reject("mapId required"); return }
        DispatchQueue.main.async {
            self.mapQueue.sync { self.maps.removeValue(forKey: mapId) }?.destroy()
            call.resolve()
        }
    }

    // MARK: – App lifecycle

    override public func load() {
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(appDidBackground),    name: UIApplication.didEnterBackgroundNotification,    object: nil)
        nc.addObserver(self, selector: #selector(appWillForeground),   name: UIApplication.willEnterForegroundNotification,   object: nil)
        nc.addObserver(self, selector: #selector(appMemoryWarning),    name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
    }

    @objc private func appDidBackground() {
        // Pause Metal rendering — frees GPU resources while backgrounded or during camera/intent.
        eachMap { $0.pause() }
    }

    @objc private func appWillForeground() {
        eachMap { $0.resume() }
    }

    @objc private func appMemoryWarning() {
        // Flush tile caches without destroying the maps.
        eachMap { $0.reduceMemory() }
    }

    private func eachMap(_ work: @escaping (MapboxMapView) -> Void) {
        let all = mapQueue.sync { Array(maps.values) }
        DispatchQueue.main.async { all.forEach { work($0) } }
    }

    // MARK: – Visibility

    @objc func setVisible(_ call: CAPPluginCall) {
        guard let mapId   = call.getString("mapId"),
              let visible = call.getBool("visible")
        else { call.reject("mapId and visible required"); return }
        withMap(mapId, call) { map in
            visible ? map.resume() : map.pause()
            call.resolve()
        }
    }

    @objc func updateBounds(_ call: CAPPluginCall) {
        guard let mapId     = call.getString("mapId"),
              let boundsObj = call.getObject("bounds") else {
            call.reject("mapId and bounds required"); return
        }
        withMap(mapId, call) { $0.updateBounds(MapboxMapView.Bounds(from: boundsObj)); call.resolve() }
    }

    // MARK: – Camera

    @objc func setCamera(_ call: CAPPluginCall) {
        guard let mapId = call.getString("mapId") else { call.reject("mapId required"); return }
        withMap(mapId, call) { map in
            let center: CLLocationCoordinate2D?
            if let lat = call.getObject("center")?["lat"] as? Double,
               let lng = call.getObject("center")?["lng"] as? Double {
                center = CLLocationCoordinate2D(latitude: lat, longitude: lng)
            } else {
                center = nil
            }
            let zoom     = call.getDouble("zoom")
            let bearing  = call.getDouble("bearing")
            let pitch    = call.getDouble("pitch")
            let animate  = call.getBool("animate") ?? true
            let duration = call.getDouble("duration") ?? 500

            map.setCamera(center: center, zoom: zoom, bearing: bearing, pitch: pitch, animate: animate, duration: duration)
            call.resolve()
        }
    }

    @objc func fitBounds(_ call: CAPPluginCall) {
        guard let mapId = call.getString("mapId"),
              let swObj = call.getObject("southwest"),
              let neObj = call.getObject("northeast"),
              let swLat = swObj["lat"] as? Double, let swLng = swObj["lng"] as? Double,
              let neLat = neObj["lat"] as? Double, let neLng = neObj["lng"] as? Double
        else { call.reject("mapId, southwest, northeast required"); return }

        withMap(mapId, call) { map in
            let sw      = CLLocationCoordinate2D(latitude: swLat, longitude: swLng)
            let ne      = CLLocationCoordinate2D(latitude: neLat, longitude: neLng)
            let padding = call.getDouble("padding") ?? 0
            let animate = call.getBool("animate") ?? true
            let duration = call.getDouble("duration") ?? 500
            map.fitBounds(southwest: sw, northeast: ne, padding: padding, animate: animate, duration: duration)
            call.resolve()
        }
    }

    // MARK: – Markers

    @objc func addMarker(_ call: CAPPluginCall) {
        guard let mapId = call.getString("mapId"),
              let coord = call.getObject("coordinate"),
              let lat = coord["lat"] as? Double,
              let lng = coord["lng"] as? Double
        else { call.reject("mapId and coordinate required"); return }

        withMap(mapId, call) { map in
            let coordinate = CLLocationCoordinate2D(latitude: lat, longitude: lng)
            let markerId = map.addMarker(
                coordinate: coordinate,
                title: call.getString("title"),
                snippet: call.getString("snippet"),
                iconUrl: call.getString("iconUrl"),
                draggable: call.getBool("draggable") ?? false
            )
            call.resolve(["markerId": markerId])
        }
    }

    @objc func removeMarker(_ call: CAPPluginCall) {
        guard let mapId    = call.getString("mapId"),
              let markerId = call.getString("markerId")
        else { call.reject("mapId and markerId required"); return }
        withMap(mapId, call) { map in map.removeMarker(markerId); call.resolve() }
    }

    // MARK: – Sources & Layers

    @objc func addSource(_ call: CAPPluginCall) {
        guard let mapId    = call.getString("mapId"),
              let sourceId = call.getString("sourceId"),
              let source   = call.getObject("source")
        else { call.reject("mapId, sourceId, source required"); return }
        withMap(mapId, call) { map in
            do {
                try map.addSource(sourceId: sourceId, spec: source)
                call.resolve()
            } catch { call.reject(error.localizedDescription) }
        }
    }

    @objc func removeSource(_ call: CAPPluginCall) {
        guard let mapId    = call.getString("mapId"),
              let sourceId = call.getString("sourceId")
        else { call.reject("mapId and sourceId required"); return }
        withMap(mapId, call) { map in
            do { try map.removeSource(sourceId: sourceId); call.resolve() }
            catch { call.reject(error.localizedDescription) }
        }
    }

    @objc func addLayer(_ call: CAPPluginCall) {
        guard let mapId = call.getString("mapId"),
              let layer = call.getObject("layer")
        else { call.reject("mapId and layer required"); return }
        withMap(mapId, call) { map in
            do { try map.addLayer(spec: layer); call.resolve() }
            catch { call.reject(error.localizedDescription) }
        }
    }

    @objc func removeLayer(_ call: CAPPluginCall) {
        guard let mapId   = call.getString("mapId"),
              let layerId = call.getString("layerId")
        else { call.reject("mapId and layerId required"); return }
        withMap(mapId, call) { map in
            do { try map.removeLayer(layerId: layerId); call.resolve() }
            catch { call.reject(error.localizedDescription) }
        }
    }

    // MARK: – Location

    @objc func enableLocation(_ call: CAPPluginCall) {
        guard let mapId = call.getString("mapId") else { call.reject("mapId required"); return }
        withMap(mapId, call) { map in
            map.enableLocation(
                showPuck: call.getBool("showUserLocation") ?? true,
                followUser: call.getBool("followUser") ?? false
            )
            call.resolve()
        }
    }

    @objc func disableLocation(_ call: CAPPluginCall) {
        guard let mapId = call.getString("mapId") else { call.reject("mapId required"); return }
        withMap(mapId, call) { map in map.disableLocation(); call.resolve() }
    }

    // MARK: – City Tour

    @objc func startCityTour(_ call: CAPPluginCall) {
        guard let mapId = call.getString("mapId"),
              let centerObj = call.getObject("center"),
              let lat = centerObj["lat"] as? Double,
              let lng = centerObj["lng"] as? Double
        else { call.reject("mapId and center required"); return }

        let center = CLLocationCoordinate2D(latitude: lat, longitude: lng)
        let zoom             = call.getDouble("zoom")             ?? 17
        let pitch            = call.getDouble("pitch")            ?? 60
        let degreesPerSecond = call.getDouble("degreesPerSecond") ?? 8

        withMap(mapId, call) { map in
            map.startCityTour(center: center, zoom: zoom, pitch: pitch, degreesPerSecond: degreesPerSecond)
            call.resolve()
        }
    }

    @objc func stopCityTour(_ call: CAPPluginCall) {
        guard let mapId = call.getString("mapId") else { call.reject("mapId required"); return }
        withMap(mapId, call) { map in map.stopCityTour(); call.resolve() }
    }

    // MARK: – Signal Trace

    @objc func startSignalTrace(_ call: CAPPluginCall) {
        guard let mapId = call.getString("mapId") else { call.reject("mapId required"); return }
        withMap(mapId, call) { map in map.startSignalTrace(); call.resolve() }
    }

    @objc func stopSignalTrace(_ call: CAPPluginCall) {
        guard let mapId = call.getString("mapId") else { call.reject("mapId required"); return }
        withMap(mapId, call) { map in map.stopSignalTrace(); call.resolve() }
    }

    // MARK: – Model Walk

    @objc func startModelWalk(_ call: CAPPluginCall) {
        guard let mapId = call.getString("mapId") else { call.reject("mapId required"); return }
        withMap(mapId, call) { map in map.startModelWalk(); call.resolve() }
    }

    @objc func stopModelWalk(_ call: CAPPluginCall) {
        guard let mapId = call.getString("mapId") else { call.reject("mapId required"); return }
        withMap(mapId, call) { map in map.stopModelWalk(); call.resolve() }
    }

    // MARK: – Helpers

    private func withMap(_ mapId: String, _ call: CAPPluginCall, work: @escaping (MapboxMapView) -> Void) {
        guard let map = mapQueue.sync(execute: { maps[mapId] }) else {
            call.reject("No map found with id \"\(mapId)\"")
            return
        }
        DispatchQueue.main.async { work(map) }
    }

    internal func notifyMap(mapId: String, event: String, data: JSObject) {
        var payload = data
        payload["mapId"] = mapId
        notifyListeners(event, data: payload)
    }
}
