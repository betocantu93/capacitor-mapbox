import Capacitor
import CoreLocation
import MapboxMaps
import UIKit
import WebKit

/// Transparent view placed above the WKWebView that routes map-area touches to the native MapView.
private final class MapTouchForwarder: UIView {
    weak var mapView: UIView?
    var mapRect: CGRect = .zero

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !mapRect.isEmpty, mapRect.contains(point), let mapView else { return nil }
        let localPoint = convert(point, to: mapView)
        return mapView.hitTest(localPoint, with: event) ?? mapView
    }
}

/// Manages a single Mapbox MapView instance overlaid beneath the WKWebView.
final class MapboxMapView: NSObject {

    // MARK: – Inner types

    struct Bounds {
        let x, y, width, height: CGFloat
        let devicePixelRatio: CGFloat

        init(from js: JSObject) {
            x                = (js["x"]               as? Double).map { CGFloat($0) } ?? 0
            y                = (js["y"]               as? Double).map { CGFloat($0) } ?? 0
            width            = (js["width"]            as? Double).map { CGFloat($0) } ?? 0
            height           = (js["height"]           as? Double).map { CGFloat($0) } ?? 0
            devicePixelRatio = (js["devicePixelRatio"] as? Double).map { CGFloat($0) } ?? 1
        }
    }

    // MARK: – Properties

    private let mapId: String
    private let mapView: MapView
    private weak var viewController: UIViewController?
    private weak var plugin: CapacitorMapboxPlugin?

    private var markers = [String: PointAnnotation]()
    private var markerManager: PointAnnotationManager?
    private var markerCounter = 0
    private var cancelables = Set<MapboxMaps.AnyCancelable>()
    private var locationCancelables: [MapboxMaps.AnyCancelable] = []
    private var touchForwarder: MapTouchForwarder?
    private var orbitLink: CADisplayLink?
    private var orbitBearing: Double = 0

    // MARK: – Init

    init(
        mapId: String,
        accessToken: String,
        style: String,
        center: CLLocationCoordinate2D?,
        zoom: Double,
        bearing: Double,
        pitch: Double,
        bounds: Bounds,
        viewController: UIViewController,
        plugin: CapacitorMapboxPlugin
    ) {
        self.mapId = mapId
        self.viewController = viewController
        self.plugin = plugin

        MapboxOptions.accessToken = accessToken

        let frame = CGRect(x: bounds.x, y: bounds.y, width: bounds.width, height: bounds.height)
        let cameraOptions = CameraOptions(
            center: center,
            zoom: CGFloat(zoom),
            bearing: CGFloat(bearing),
            pitch: CGFloat(pitch)
        )
        let initOptions = MapInitOptions(
            cameraOptions: cameraOptions,
            styleURI: StyleURI(rawValue: style) ?? .streets
        )
        mapView = MapView(frame: frame, mapInitOptions: initOptions)
        mapView.autoresizingMask = []

        super.init()

        setup(in: viewController)
    }

    // MARK: – Setup

    private func setup(in vc: UIViewController) {
        // Insert the MapView behind the WebView so it shows through the transparent div.
        vc.view.insertSubview(mapView, at: 0)

        // Use the bridge's webView directly — more reliable than subview search.
        let webView = plugin?.bridge?.webView as? WKWebView
            ?? vc.view.subviews.first(where: { $0 is WKWebView }) as? WKWebView

        if let webView {
            webView.isOpaque = false
            webView.backgroundColor = .clear
            webView.scrollView.backgroundColor = .clear
            if #available(iOS 15.0, *) {
                webView.underPageBackgroundColor = .clear
            }
            // Inject a persistent style so body/html don't paint over the native layer.
            webView.evaluateJavaScript("""
                (function(){
                  if (document.getElementById('__cap_mapbox_bg__')) return;
                  var s = document.createElement('style');
                  s.id = '__cap_mapbox_bg__';
                  s.textContent = 'html,body{background:transparent!important}';
                  document.head.appendChild(s);
                })();
            """, completionHandler: nil)
        }

        // Add a full-screen transparent forwarder above the WebView that routes
        // map-area touches to the native MapView and passes the rest to the WebView.
        let forwarder = MapTouchForwarder()
        forwarder.frame = vc.view.bounds
        forwarder.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        forwarder.backgroundColor = .clear
        forwarder.isUserInteractionEnabled = true
        forwarder.mapView = mapView
        forwarder.mapRect = mapView.frame
        vc.view.addSubview(forwarder)
        touchForwarder = forwarder

        // Wire up map events after style loads
        mapView.mapboxMap.onMapLoaded.observe { [weak self] _ in
            guard let self else { return }
            self.markerManager = self.mapView.annotations.makePointAnnotationManager()
            self.markerManager?.delegate = self
            self.setupEventListeners()
        }.store(in: &cancelables)
    }

    private func setupEventListeners() {
        // Map tap
        mapView.gestures.onMapTap.observe { [weak self] context in
            guard let self else { return }
            plugin?.notifyMap(mapId: mapId, event: "mapClick", data: [
                "coordinate": ["lat": context.coordinate.latitude, "lng": context.coordinate.longitude]
            ])
        }.store(in: &cancelables)

        // Camera move
        mapView.mapboxMap.onCameraChanged.observe { [weak self] _ in
            guard let self else { return }
            let cam = mapView.mapboxMap.cameraState
            plugin?.notifyMap(mapId: mapId, event: "cameraMove", data: [
                "center":  ["lat": cam.center.latitude, "lng": cam.center.longitude],
                "zoom":    Double(cam.zoom),
                "bearing": Double(cam.bearing),
                "pitch":   Double(cam.pitch)
            ])
        }.store(in: &cancelables)
    }

    // MARK: – Bounds

    func updateBounds(_ bounds: Bounds) {
        let frame = CGRect(x: bounds.x, y: bounds.y, width: bounds.width, height: bounds.height)
        UIView.animate(withDuration: 0.1) {
            self.mapView.frame = frame
        }
        touchForwarder?.mapRect = frame
    }

    func pause() {
        mapView.isHidden = true
        touchForwarder?.isUserInteractionEnabled = false
    }

    func resume() {
        mapView.isHidden = false
        touchForwarder?.isUserInteractionEnabled = true
    }

    func reduceMemory() {
        mapView.mapboxMap.reduceMemoryUse()
    }

    func destroy() {
        stopCityTour()
        stopModelWalk()
        stopSignalTrace()
        cancelables.removeAll()
        locationCancelables.removeAll()
        touchForwarder?.removeFromSuperview()
        touchForwarder = nil
        mapView.removeFromSuperview()
    }

    // MARK: – City Tour

    func startCityTour(center: CLLocationCoordinate2D, zoom: Double, pitch: Double, degreesPerSecond: Double) {
        stopCityTour()
        orbitBearing = mapView.mapboxMap.cameraState.bearing

        // Fly to the city first, then start orbiting once animation settles
        let cam = CameraOptions(center: center, zoom: CGFloat(zoom), bearing: CGFloat(orbitBearing), pitch: CGFloat(pitch))
        mapView.camera.fly(to: cam, duration: 3.0) { [weak self] _ in
            self?.beginOrbit(degreesPerSecond: degreesPerSecond)
        }
    }

    private func beginOrbit(degreesPerSecond: Double) {
        orbitBearing = mapView.mapboxMap.cameraState.bearing
        let link = CADisplayLink(target: self, selector: #selector(orbitTick(_:)))
        link.add(to: .main, forMode: .common)
        orbitLink = link
        // Store degrees/second in the link's preferredFrameRateRange for retrieval in tick
        objc_setAssociatedObject(link, &orbitSpeedKey, degreesPerSecond, .OBJC_ASSOCIATION_RETAIN)
    }

    @objc private func orbitTick(_ link: CADisplayLink) {
        let speed = objc_getAssociatedObject(link, &orbitSpeedKey) as? Double ?? 10
        orbitBearing += speed * link.duration
        mapView.mapboxMap.setCamera(to: CameraOptions(bearing: CGFloat(orbitBearing)))
    }

    func stopCityTour() {
        orbitLink?.invalidate()
        orbitLink = nil
    }

    // MARK: – 3D Model Walk

    private static let modelWalkUrl = "https://raw.githubusercontent.com/KhronosGroup/glTF-Sample-Models/master/2.0/Duck/glTF-Binary/Duck.glb"

    private var modelWalkLink: CADisplayLink?
    private var modelWalkSegment = 0
    private var modelWalkSegmentT = 0.0

    // Bryant Park loop, NYC
    private let modelWalkRoute: [CLLocationCoordinate2D] = [
        .init(latitude: 40.7536, longitude: -73.9866),
        .init(latitude: 40.7536, longitude: -73.9843),
        .init(latitude: 40.7557, longitude: -73.9843),
        .init(latitude: 40.7557, longitude: -73.9866),
    ]

    func startModelWalk() {
        stopModelWalk()
        let center = CLLocationCoordinate2D(latitude: 40.7546, longitude: -73.9854)
        let cam = CameraOptions(center: center, zoom: CGFloat(17), bearing: CGFloat(0), pitch: CGFloat(60))
        mapView.camera.fly(to: cam, duration: 2.0) { [weak self] _ in
            self?.buildModelWalk()
        }
    }

    private func buildModelWalk() {
        let start = modelWalkRoute[0]

        var src = ModelSource(id: "model-walk-src")
        src.models = [
            "duck": Model(
                uri: URL(string: Self.modelWalkUrl)!,
                position: [start.longitude, start.latitude],
                orientation: [0.0, 0.0, 0.0]
            )
        ]
        try? mapView.mapboxMap.addSource(src)

        var layer = ModelLayer(id: "model-walk-layer", source: "model-walk-src")
        layer.modelId        = .constant("duck")
        layer.modelType      = .constant(.common3d)
        layer.modelScale     = .constant([3.0, 3.0, 3.0])
        layer.modelScaleMode = .constant(.map)
        layer.modelOpacity   = .constant(1.0)
        try? mapView.mapboxMap.addLayer(layer)

        modelWalkSegment  = 0
        modelWalkSegmentT = 0.0

        let link = CADisplayLink(target: self, selector: #selector(modelWalkTick(_:)))
        link.add(to: .main, forMode: .common)
        modelWalkLink = link
    }

    @objc private func modelWalkTick(_ link: CADisplayLink) {
        let route = modelWalkRoute
        let n     = route.count
        let from  = route[modelWalkSegment]
        let to    = route[(modelWalkSegment + 1) % n]

        let segLen = haversineM(from: from, to: to)
        let speed  = 5.0 // m/s
        modelWalkSegmentT += link.duration * speed / max(segLen, 0.1)

        if modelWalkSegmentT >= 1.0 {
            modelWalkSegmentT -= 1.0
            modelWalkSegment   = (modelWalkSegment + 1) % n
        }

        let cur   = route[modelWalkSegment]
        let nxt   = route[(modelWalkSegment + 1) % n]
        let coord = lerpCoord(from: cur, to: nxt, t: modelWalkSegmentT)
        let hdg   = compassBearing(from: cur, to: nxt)

        try? mapView.mapboxMap.setSourceProperty(
            for: "model-walk-src",
            property: "models",
            value: [
                "duck": [
                    "uri":         Self.modelWalkUrl,
                    "position":    [coord.longitude, coord.latitude],
                    "orientation": [0.0, 0.0, hdg]
                ] as [String: Any]
            ]
        )
    }

    func stopModelWalk() {
        modelWalkLink?.invalidate()
        modelWalkLink = nil
        try? mapView.mapboxMap.removeLayer(withId: "model-walk-layer")
        try? mapView.mapboxMap.removeSource(withId: "model-walk-src")
    }

    private func haversineM(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D) -> Double {
        let R = 6_371_000.0
        let φ1 = from.latitude  * .pi / 180, φ2 = to.latitude  * .pi / 180
        let dφ = (to.latitude  - from.latitude)  * .pi / 180
        let dλ = (to.longitude - from.longitude) * .pi / 180
        let a  = sin(dφ/2)*sin(dφ/2) + cos(φ1)*cos(φ2)*sin(dλ/2)*sin(dλ/2)
        return 2 * R * atan2(sqrt(a), sqrt(1-a))
    }

    private func compassBearing(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D) -> Double {
        let φ1 = from.latitude  * .pi / 180, φ2 = to.latitude  * .pi / 180
        let dλ = (to.longitude - from.longitude) * .pi / 180
        let y  = sin(dλ) * cos(φ2)
        let x  = cos(φ1) * sin(φ2) - sin(φ1) * cos(φ2) * cos(dλ)
        let b  = atan2(y, x) * 180 / .pi
        return (b + 360).truncatingRemainder(dividingBy: 360)
    }

    private func lerpCoord(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D, t: Double) -> CLLocationCoordinate2D {
        .init(latitude:  from.latitude  + (to.latitude  - from.latitude)  * t,
              longitude: from.longitude + (to.longitude - from.longitude) * t)
    }

    // MARK: – Signal Trace

    private struct SignalRoute {
        let sourceId: String
        let trailLayerId: String
        let headLayerId: String
    }

    private var signalTraceLink: CADisplayLink?
    private var signalProgress: Double = 0
    private var signalRoutes: [SignalRoute] = []

    func startSignalTrace() {
        stopSignalTrace()
        let cam = CameraOptions(
            center: CLLocationCoordinate2D(latitude: 20, longitude: -20),
            zoom: CGFloat(1.5), bearing: CGFloat(0), pitch: CGFloat(0)
        )
        mapView.camera.fly(to: cam, duration: 2.0) { [weak self] _ in
            self?.buildSignalRoutes()
        }
    }

    private func buildSignalRoutes() {
        let specs: [(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D, color: String)] = [
            (.init(latitude: 40.71, longitude: -74.01), .init(latitude: 35.68, longitude: 139.69), "#00ffcc"),
            (.init(latitude: 51.51, longitude: -0.12),  .init(latitude: -23.55, longitude: -46.63), "#ff00ff"),
            (.init(latitude: 34.05, longitude: -118.25),.init(latitude: 25.20, longitude:  55.27), "#44ff44"),
            (.init(latitude: -33.87, longitude: 151.21),.init(latitude: 48.85, longitude:   2.35), "#ffdd00"),
            (.init(latitude: 41.88, longitude: -87.63), .init(latitude:  1.35, longitude: 103.82), "#ff4400"),
        ]

        try? mapView.mapboxMap.setProjection(StyleProjection(name: .globe))

        var built: [SignalRoute] = []
        for (i, spec) in specs.enumerated() {
            let sid    = "sig-src-\(i)"
            let trlId  = "sig-trail-\(i)"
            let headId = "sig-head-\(i)"

            let coords = greatCirclePoints(from: spec.from, to: spec.to, count: 64)
            let geojson: [String: Any] = [
                "type": "FeatureCollection",
                "features": [["type": "Feature",
                               "geometry": ["type": "LineString", "coordinates": coords],
                               "properties": [:] as [String: Any]]]
            ]
            guard let data = try? JSONSerialization.data(withJSONObject: geojson),
                  let str  = String(data: data, encoding: .utf8) else { continue }

            var src = GeoJSONSource(id: sid)
            src.data = .string(str)
            try? mapView.mapboxMap.addSource(src)

            // Dim background glow
            var trail = LineLayer(id: trlId, source: sid)
            trail.lineColor   = .constant(StyleColor(UIColor.from(hex: spec.color)))
            trail.lineWidth   = .constant(1.5)
            trail.lineOpacity = .constant(0.18)
            trail.lineBlur    = .constant(3.0)
            try? mapView.mapboxMap.addLayer(trail)

            // Bright animated head — starts fully trimmed (invisible)
            var head = LineLayer(id: headId, source: sid)
            head.lineColor   = .constant(StyleColor(UIColor.from(hex: spec.color)))
            head.lineWidth   = .constant(3.5)
            head.lineOpacity = .constant(1.0)
            head.lineBlur    = .constant(1.5)
            head.lineTrimOffset = .constant([0.0, 1.0])
            try? mapView.mapboxMap.addLayer(head)

            built.append(SignalRoute(sourceId: sid, trailLayerId: trlId, headLayerId: headId))
        }

        signalRoutes   = built
        signalProgress = 0

        let link = CADisplayLink(target: self, selector: #selector(signalTick(_:)))
        link.add(to: .main, forMode: .common)
        signalTraceLink = link
    }

    @objc private func signalTick(_ link: CADisplayLink) {
        let speed = 0.033 // full loop ≈ 30 s
        signalProgress += link.duration * speed

        // Slowly drift the camera bearing for a "floating globe" feel
        let bearing = mapView.mapboxMap.cameraState.bearing + link.duration * 2.5
        mapView.mapboxMap.setCamera(to: CameraOptions(bearing: CGFloat(bearing)))

        let n = Double(signalRoutes.count)
        for (i, route) in signalRoutes.enumerated() {
            let p = (signalProgress + Double(i) / n).truncatingRemainder(dividingBy: 1.0)
            // trimOffset [p, 1.0] → hides p…1.0, shows 0…p (progressive reveal)
            try? mapView.mapboxMap.setLayerProperty(for: route.headLayerId,
                                                    property: "line-trim-offset",
                                                    value: [p, 1.0])
        }
    }

    func stopSignalTrace() {
        signalTraceLink?.invalidate()
        signalTraceLink = nil
        for route in signalRoutes {
            try? mapView.mapboxMap.removeLayer(withId: route.headLayerId)
            try? mapView.mapboxMap.removeLayer(withId: route.trailLayerId)
            try? mapView.mapboxMap.removeSource(withId: route.sourceId)
        }
        signalRoutes = []
        try? mapView.mapboxMap.setProjection(StyleProjection(name: .mercator))
    }

    private func greatCirclePoints(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D, count: Int) -> [[Double]] {
        let φ1 = from.latitude  * .pi / 180, λ1 = from.longitude * .pi / 180
        let φ2 = to.latitude    * .pi / 180, λ2 = to.longitude   * .pi / 180
        let d  = 2 * asin(sqrt(pow(sin((φ2-φ1)/2), 2) + cos(φ1)*cos(φ2)*pow(sin((λ2-λ1)/2), 2)))
        return (0...count).map { step in
            let t = Double(step) / Double(count)
            guard d > 1e-6 else { return [from.longitude, from.latitude] }
            let a = sin((1-t)*d)/sin(d), b = sin(t*d)/sin(d)
            let x = a*cos(φ1)*cos(λ1) + b*cos(φ2)*cos(λ2)
            let y = a*cos(φ1)*sin(λ1) + b*cos(φ2)*sin(λ2)
            let z = a*sin(φ1)          + b*sin(φ2)
            let toDeg = 180.0 / Double.pi
            return [atan2(y, x) * toDeg, atan2(z, sqrt(x*x+y*y)) * toDeg]
        }
    }

    // MARK: – Camera

    func setCamera(center: CLLocationCoordinate2D?, zoom: Double?, bearing: Double?, pitch: Double?, animate: Bool, duration: Double) {
        let cam = CameraOptions(
            center: center,
            zoom:    zoom.map    { CGFloat($0) },
            bearing: bearing.map { CGFloat($0) },
            pitch:   pitch.map   { CGFloat($0) }
        )
        if animate {
            mapView.camera.fly(to: cam, duration: duration / 1000)
        } else {
            mapView.mapboxMap.setCamera(to: cam)
        }
    }

    func fitBounds(southwest: CLLocationCoordinate2D, northeast: CLLocationCoordinate2D, padding: Double, animate: Bool, duration: Double) {
        let insets = UIEdgeInsets(top: CGFloat(padding), left: CGFloat(padding),
                                  bottom: CGFloat(padding), right: CGFloat(padding))
        let cam = mapView.mapboxMap.camera(for: [southwest, northeast], padding: insets, bearing: nil, pitch: nil)
        if animate {
            mapView.camera.fly(to: cam, duration: duration / 1000)
        } else {
            mapView.mapboxMap.setCamera(to: cam)
        }
    }

    // MARK: – Markers

    func addMarker(coordinate: CLLocationCoordinate2D, title: String?, snippet: String?, iconUrl: String?, draggable: Bool) -> String {
        let markerId = "marker-\(mapId)-\(markerCounter)"
        markerCounter += 1

        var annotation = PointAnnotation(coordinate: coordinate)
        annotation.textField = title
        annotation.isDraggable = draggable

        if let iconUrl, let url = URL(string: iconUrl) {
            URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
                guard let data, let image = UIImage(data: data), let self else { return }
                DispatchQueue.main.async {
                    try? self.mapView.mapboxMap.addImage(image, id: iconUrl)
                    if var ann = self.markers[markerId] {
                        ann.image = .init(image: image, name: iconUrl)
                        self.markers[markerId] = ann
                        self.markerManager?.annotations = Array(self.markers.values)
                    }
                }
            }.resume()
        }

        markers[markerId] = annotation
        markerManager?.annotations = Array(markers.values)
        return markerId
    }

    func removeMarker(_ markerId: String) {
        markers.removeValue(forKey: markerId)
        markerManager?.annotations = Array(markers.values)
    }

    // MARK: – Sources & Layers

    func addSource(sourceId: String, spec: JSObject) throws {
        guard let data = spec["data"] else { throw MapboxError.invalidSpec("source missing 'data'") }

        var source = GeoJSONSource(id: sourceId)
        if let urlString = data as? String, let url = URL(string: urlString) {
            source.data = .url(url)
        } else {
            let jsonData = try JSONSerialization.data(withJSONObject: data)
            guard let jsonString = String(data: jsonData, encoding: .utf8) else {
                throw MapboxError.invalidSpec("could not serialize GeoJSON data")
            }
            source.data = .string(jsonString)
        }
        try mapView.mapboxMap.addSource(source)
    }

    func removeSource(sourceId: String) throws {
        try mapView.mapboxMap.removeSource(withId: sourceId)
    }

    func addLayer(spec: JSObject) throws {
        guard let layerId   = spec["id"]     as? String,
              let layerType = spec["type"]   as? String,
              let sourceId  = spec["source"] as? String
        else { throw MapboxError.invalidSpec("layer requires id, type, source") }

        let beforeId = spec["beforeId"] as? String
        let position = beforeId.map { LayerPosition.below($0) }

        switch layerType {
        case "fill":
            var layer = FillLayer(id: layerId, source: sourceId)
            if let paint = spec["paint"] as? [String: Any] {
                if let color   = paint["fill-color"]   as? String { layer.fillColor   = .constant(StyleColor(UIColor.from(hex: color))) }
                if let opacity = paint["fill-opacity"]  as? Double { layer.fillOpacity = .constant(opacity) }
            }
            try mapView.mapboxMap.addLayer(layer, layerPosition: position)

        case "line":
            var layer = LineLayer(id: layerId, source: sourceId)
            if let paint = spec["paint"] as? [String: Any] {
                if let color = paint["line-color"] as? String { layer.lineColor = .constant(StyleColor(UIColor.from(hex: color))) }
                if let width = paint["line-width"] as? Double { layer.lineWidth = .constant(width) }
            }
            try mapView.mapboxMap.addLayer(layer, layerPosition: position)

        case "circle":
            var layer = CircleLayer(id: layerId, source: sourceId)
            if let paint = spec["paint"] as? [String: Any] {
                if let color  = paint["circle-color"]  as? String { layer.circleColor  = .constant(StyleColor(UIColor.from(hex: color))) }
                if let radius = paint["circle-radius"] as? Double { layer.circleRadius = .constant(radius) }
            }
            try mapView.mapboxMap.addLayer(layer, layerPosition: position)

        case "symbol":
            var layer = SymbolLayer(id: layerId, source: sourceId)
            if let layout = spec["layout"] as? [String: Any] {
                if let iconImage = layout["icon-image"] as? String { layer.iconImage = .constant(.name(iconImage)) }
                if let textField = layout["text-field"] as? String { layer.textField = .constant(.init(stringLiteral: textField)) }
            }
            try mapView.mapboxMap.addLayer(layer, layerPosition: position)

        default:
            throw MapboxError.invalidSpec("Unsupported layer type '\(layerType)'")
        }
    }

    func removeLayer(layerId: String) throws {
        try mapView.mapboxMap.removeLayer(withId: layerId)
    }

    // MARK: – Location

    func enableLocation(showPuck: Bool, followUser: Bool) {
        mapView.location.options.puckType = showPuck ? .puck2D() : .none
        mapView.location.options.puckBearingEnabled = true

        let c: MapboxMaps.AnyCancelable = mapView.location.onLocationChange.observe(onLocations(_:))
        locationCancelables.append(c)

        if followUser {
            mapView.viewport.transition(to: mapView.viewport.makeFollowPuckViewportState())
        }
    }

    private func onLocations(_ locations: [MapboxMaps.Location]) {
        guard let loc = locations.last else { return }
        let coordinate: JSObject = ["lat": loc.coordinate.latitude, "lng": loc.coordinate.longitude]
        let data: JSObject = [
            "coordinate": coordinate,
            "accuracy":   loc.horizontalAccuracy ?? 0,
            "altitude":   loc.altitude ?? 0,
            "speed":      loc.speed ?? 0,
            "timestamp":  loc.timestamp.timeIntervalSince1970 * 1000
        ]
        plugin?.notifyMap(mapId: mapId, event: "locationUpdate", data: data)
    }

    func disableLocation() {
        locationCancelables.removeAll()
        mapView.location.options.puckType = .none
    }
}

// MARK: – AnnotationInteractionDelegate

extension MapboxMapView: AnnotationInteractionDelegate {
    func annotationManager(_ manager: AnnotationManager, didDetectTappedAnnotations annotations: [Annotation]) {
        for ann in annotations {
            guard let markerId = markers.first(where: { $0.value.id == ann.id })?.key,
                  let pointAnn = ann as? PointAnnotation else { continue }
            let coord = pointAnn.point.coordinates
            plugin?.notifyMap(mapId: mapId, event: "markerClick", data: [
                "markerId":   markerId,
                "coordinate": ["lat": coord.latitude, "lng": coord.longitude]
            ])
        }
    }
}

private var orbitSpeedKey: UInt8 = 0

// MARK: – Errors

enum MapboxError: Error {
    case invalidSpec(String)
    var localizedDescription: String {
        if case .invalidSpec(let msg) = self { return msg }
        return "Unknown error"
    }
}

// MARK: – Helpers

private extension UIColor {
    static func from(hex: String) -> UIColor {
        var hex = hex.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
        guard hex.count == 6, let value = UInt64(hex, radix: 16) else { return .black }
        return UIColor(
            red:   CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8)  & 0xFF) / 255,
            blue:  CGFloat( value        & 0xFF) / 255,
            alpha: 1
        )
    }
}
