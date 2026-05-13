import { WebPlugin } from '@capacitor/core';
import mapboxgl from 'mapbox-gl';

import type {
  AddLayerArgs,
  AddSourceArgs,
  CameraOptions,
  CameraMoveEvent,
  Coordinate,
  CreateMapArgs,
  DestroyMapArgs,
  FitBoundsArgs,
  LocationOptions,
  LocationUpdateEvent,
  MapboxPlugin,
  MapClickEvent,
  MarkerClickEvent,
  MarkerOptions,
  MarkerResult,
  RemoveLayerArgs,
  RemoveMarkerArgs,
  RemoveSourceArgs,
  UpdateBoundsArgs,
} from './definitions';

interface MapEntry {
  map: mapboxgl.Map;
  markers: Map<string, mapboxgl.Marker>;
  watchId?: number;
}

export class MapboxWeb extends WebPlugin implements MapboxPlugin {
  private maps = new Map<string, MapEntry>();
  private markerCounter = 0;

  async createMap(args: CreateMapArgs): Promise<void> {
    const { mapId, accessToken, style, center, zoom, bearing, pitch, bounds } = args;

    mapboxgl.accessToken = accessToken;

    // Find the element the JS orchestrator registered
    const el = document.querySelector<HTMLElement>(`[data-mapbox-id="${mapId}"]`);
    if (!el) throw new Error(`No element with data-mapbox-id="${mapId}" found`);

    el.style.position = 'relative';

    const map = new mapboxgl.Map({
      container: el,
      style: style ?? 'mapbox://styles/mapbox/streets-v12',
      center: center ? [center.lng, center.lat] : [0, 0],
      zoom: zoom ?? 10,
      bearing: bearing ?? 0,
      pitch: pitch ?? 0,
    });

    map.addControl(new mapboxgl.NavigationControl(), 'top-right');

    map.on('click', (e) => {
      this.notifyListeners('mapClick', {
        mapId,
        coordinate: { lat: e.lngLat.lat, lng: e.lngLat.lng },
      } satisfies MapClickEvent);
    });

    map.on('moveend', () => {
      const c = map.getCenter();
      this.notifyListeners('cameraMove', {
        mapId,
        center: { lat: c.lat, lng: c.lng },
        zoom: map.getZoom(),
        bearing: map.getBearing(),
        pitch: map.getPitch(),
      } satisfies CameraMoveEvent);
    });

    this.maps.set(mapId, { map, markers: new Map() });
    await map.once('load');
  }

  async destroyMap(args: DestroyMapArgs): Promise<void> {
    const entry = this.requireMap(args.mapId);
    if (entry.watchId !== undefined) navigator.geolocation.clearWatch(entry.watchId);
    entry.map.remove();
    this.maps.delete(args.mapId);
  }

  async updateBounds(_args: UpdateBoundsArgs): Promise<void> {
    // Web: the map fills its container; the container is already sized by CSS.
    // Nothing to do — Mapbox GL JS resizes automatically.
    const entry = this.maps.get(_args.mapId);
    entry?.map.resize();
  }

  // ─── Camera ────────────────────────────────────────────────────────────────

  async setCamera(args: CameraOptions): Promise<void> {
    const { map } = this.requireMap(args.mapId);
    const opts: mapboxgl.CameraOptions & mapboxgl.AnimationOptions = {
      center: args.center ? [args.center.lng, args.center.lat] : map.getCenter(),
      zoom: args.zoom ?? map.getZoom(),
      bearing: args.bearing ?? map.getBearing(),
      pitch: args.pitch ?? map.getPitch(),
      duration: args.duration ?? 500,
    };
    if (args.animate === false) {
      map.jumpTo(opts);
    } else {
      map.flyTo(opts);
    }
  }

  async fitBounds(args: FitBoundsArgs): Promise<void> {
    const { map } = this.requireMap(args.mapId);
    map.fitBounds(
      [
        [args.southwest.lng, args.southwest.lat],
        [args.northeast.lng, args.northeast.lat],
      ],
      {
        padding: args.padding ?? 0,
        duration: args.duration ?? 500,
        animate: args.animate !== false,
      },
    );
  }

  // ─── Markers ───────────────────────────────────────────────────────────────

  async addMarker(args: MarkerOptions): Promise<MarkerResult> {
    const { map, markers } = this.requireMap(args.mapId);
    const markerId = `marker-${++this.markerCounter}`;

    const markerOpts: mapboxgl.MarkerOptions = {
      anchor: args.iconAnchor ?? 'bottom',
      draggable: args.draggable ?? false,
    };

    if (args.iconUrl) {
      const img = document.createElement('img');
      img.src = args.iconUrl;
      img.style.width = '32px';
      img.style.height = '32px';
      markerOpts.element = img;
    }

    const marker = new mapboxgl.Marker(markerOpts)
      .setLngLat([args.coordinate.lng, args.coordinate.lat])
      .addTo(map);

    if (args.title || args.snippet) {
      const popup = new mapboxgl.Popup({ offset: 25 }).setHTML(
        `<strong>${args.title ?? ''}</strong><p>${args.snippet ?? ''}</p>`,
      );
      marker.setPopup(popup);
    }

    marker.getElement().addEventListener('click', () => {
      this.notifyListeners('markerClick', {
        mapId: args.mapId,
        markerId,
        coordinate: args.coordinate,
      } satisfies MarkerClickEvent);
    });

    markers.set(markerId, marker);
    return { markerId };
  }

  async removeMarker(args: RemoveMarkerArgs): Promise<void> {
    const { markers } = this.requireMap(args.mapId);
    const marker = markers.get(args.markerId);
    if (!marker) return;
    marker.remove();
    markers.delete(args.markerId);
  }

  // ─── Sources & Layers ──────────────────────────────────────────────────────

  async addSource(args: AddSourceArgs): Promise<void> {
    const { map } = this.requireMap(args.mapId);
    if (!map.getSource(args.sourceId)) {
      // eslint-disable-next-line @typescript-eslint/no-explicit-any
      map.addSource(args.sourceId, args.source as any);
    }
  }

  async removeSource(args: RemoveSourceArgs): Promise<void> {
    const { map } = this.requireMap(args.mapId);
    if (map.getSource(args.sourceId)) {
      map.removeSource(args.sourceId);
    }
  }

  async addLayer(args: AddLayerArgs): Promise<void> {
    const { map } = this.requireMap(args.mapId);
    const { beforeId, ...layerDef } = args.layer;
    if (!map.getLayer(layerDef.id)) {
      // eslint-disable-next-line @typescript-eslint/no-explicit-any
      map.addLayer(layerDef as any, beforeId);
    }
  }

  async removeLayer(args: RemoveLayerArgs): Promise<void> {
    const { map } = this.requireMap(args.mapId);
    if (map.getLayer(args.layerId)) {
      map.removeLayer(args.layerId);
    }
  }

  // ─── Location ──────────────────────────────────────────────────────────────

  async enableLocation(args: LocationOptions): Promise<void> {
    const entry = this.requireMap(args.mapId);

    if (args.showUserLocation) {
      entry.map.addControl(new mapboxgl.GeolocateControl({
        positionOptions: { enableHighAccuracy: true },
        trackUserLocation: args.followUser ?? false,
      }));
    }

    const watchId = navigator.geolocation.watchPosition(
      (pos) => {
        this.notifyListeners('locationUpdate', {
          mapId: args.mapId,
          coordinate: { lat: pos.coords.latitude, lng: pos.coords.longitude },
          accuracy: pos.coords.accuracy,
          altitude: pos.coords.altitude ?? undefined,
          speed: pos.coords.speed ?? undefined,
          heading: pos.coords.heading ?? undefined,
          timestamp: pos.timestamp,
        } satisfies LocationUpdateEvent);
      },
      undefined,
      { enableHighAccuracy: true },
    );
    entry.watchId = watchId;
  }

  async disableLocation(args: { mapId: string }): Promise<void> {
    const entry = this.requireMap(args.mapId);
    if (entry.watchId !== undefined) {
      navigator.geolocation.clearWatch(entry.watchId);
      entry.watchId = undefined;
    }
  }

  async setVisible(args: { mapId: string; visible: boolean }): Promise<void> {
    const { map } = this.requireMap(args.mapId);
    (map.getContainer() as HTMLElement).style.visibility = args.visible ? '' : 'hidden';
  }

  // ─── City Tour (web: simple bearing animation via requestAnimationFrame) ────

  async startCityTour(args: { mapId: string; center: Coordinate; zoom?: number; pitch?: number; degreesPerSecond?: number }): Promise<void> {
    const { map } = this.requireMap(args.mapId);
    const { center, zoom = 17, pitch = 65, degreesPerSecond = 8 } = args;
    map.flyTo({ center: [center.lng, center.lat], zoom, pitch, duration: 3000 });
    let lastTime: number | null = null;
    const tick = (time: number) => {
      if (!this.maps.has(args.mapId)) return;
      const dt = lastTime ? (time - lastTime) / 1000 : 0;
      lastTime = time;
      map.setBearing((map.getBearing() + degreesPerSecond * dt) % 360);
      (map as any)._cityTourRaf = requestAnimationFrame(tick);
    };
    (map as any)._cityTourRaf = requestAnimationFrame(tick);
  }

  async stopCityTour(args: { mapId: string }): Promise<void> {
    const { map } = this.requireMap(args.mapId);
    if ((map as any)._cityTourRaf) {
      cancelAnimationFrame((map as any)._cityTourRaf);
      delete (map as any)._cityTourRaf;
    }
  }

  // ─── Signal Trace ──────────────────────────────────────────────────────────

  async startSignalTrace(args: { mapId: string }): Promise<void> {
    const { map } = this.requireMap(args.mapId);
    this._stopSignalTrace(map);

    map.flyTo({ center: [-20, 20], zoom: 1.5, pitch: 0, bearing: 0, duration: 2000 });

    const routes: Array<{ from: [number,number]; to: [number,number]; color: string }> = [
      { from: [-74.01, 40.71], to: [139.69, 35.68], color: '#00ffcc' },
      { from: [ -0.12, 51.51], to: [-46.63, -23.55], color: '#ff00ff' },
      { from: [-118.25, 34.05], to: [55.27, 25.20], color: '#44ff44' },
      { from: [151.21, -33.87], to: [2.35, 48.85], color: '#ffdd00' },
      { from: [-87.63, 41.88], to: [103.82, 1.35], color: '#ff4400' },
    ];

    const gcPoints = (from: [number,number], to: [number,number], n = 64): [number,number][] => {
      const [l1, p1] = [from[0]*Math.PI/180, from[1]*Math.PI/180];
      const [l2, p2] = [to[0]*Math.PI/180, to[1]*Math.PI/180];
      const d = 2*Math.asin(Math.sqrt(Math.sin((p2-p1)/2)**2 + Math.cos(p1)*Math.cos(p2)*Math.sin((l2-l1)/2)**2));
      return Array.from({length: n+1}, (_, i) => {
        const t = i/n;
        if (d < 1e-6) return from;
        const a = Math.sin((1-t)*d)/Math.sin(d), b = Math.sin(t*d)/Math.sin(d);
        const x = a*Math.cos(p1)*Math.cos(l1) + b*Math.cos(p2)*Math.cos(l2);
        const y = a*Math.cos(p1)*Math.sin(l1) + b*Math.cos(p2)*Math.sin(l2);
        const z = a*Math.sin(p1) + b*Math.sin(p2);
        return [Math.atan2(y,x)*180/Math.PI, Math.atan2(z,Math.sqrt(x*x+y*y))*180/Math.PI] as [number,number];
      });
    };

    for (let i = 0; i < routes.length; i++) {
      const r = routes[i];
      const coords = gcPoints(r.from, r.to);
      const geojson: GeoJSON.FeatureCollection = {
        type: 'FeatureCollection',
        features: [{ type: 'Feature', geometry: { type: 'LineString', coordinates: coords }, properties: {} }],
      };
      map.addSource(`sig-src-${i}`, { type: 'geojson', data: geojson });
      map.addLayer({ id: `sig-trail-${i}`, type: 'line', source: `sig-src-${i}`,
        paint: { 'line-color': r.color, 'line-width': 1.5, 'line-opacity': 0.18, 'line-blur': 3 } });
      map.addLayer({ id: `sig-head-${i}`, type: 'line', source: `sig-src-${i}`,
        paint: { 'line-color': r.color, 'line-width': 3.5, 'line-opacity': 1,
                 'line-blur': 1.5, 'line-trim-offset': [0, 1] } });
    }

    let progress = 0, lastTime: number|null = null;
    const tick = (time: number) => {
      if (!(map as any)._signalRaf) return;
      const dt = lastTime ? (time - lastTime)/1000 : 0;
      lastTime = time;
      progress += dt * 0.033;
      map.setBearing((map.getBearing() + dt * 2.5) % 360);
      for (let i = 0; i < routes.length; i++) {
        const p = (progress + i/routes.length) % 1;
        map.setPaintProperty(`sig-head-${i}`, 'line-trim-offset', [p, 1]);
      }
      (map as any)._signalRaf = requestAnimationFrame(tick);
    };
    (map as any)._signalRaf = requestAnimationFrame(tick);
    (map as any)._signalRouteCount = routes.length;
  }

  async stopSignalTrace(args: { mapId: string }): Promise<void> {
    const { map } = this.requireMap(args.mapId);
    this._stopSignalTrace(map);
  }

  // ─── Model Walk (web: animated GeoJSON circle — no ModelLayer in GL JS v3) ─

  async startModelWalk(args: { mapId: string }): Promise<void> {
    const { map } = this.requireMap(args.mapId);
    this._stopModelWalk(map);

    map.flyTo({ center: [-73.9854, 40.7546], zoom: 17, pitch: 60, bearing: 0, duration: 2000 });

    const route: [number, number][] = [
      [-73.9866, 40.7536], [-73.9843, 40.7536],
      [-73.9843, 40.7557], [-73.9866, 40.7557],
    ];

    const geojson: GeoJSON.FeatureCollection = {
      type: 'FeatureCollection',
      features: [{ type: 'Feature', geometry: { type: 'Point', coordinates: route[0] }, properties: {} }],
    };

    map.addSource('model-walk-src', { type: 'geojson', data: geojson });
    map.addLayer({ id: 'model-walk-layer', type: 'circle', source: 'model-walk-src',
      paint: { 'circle-radius': 10, 'circle-color': '#ffdd00', 'circle-stroke-width': 3, 'circle-stroke-color': '#ff8800' } });

    const haversine = (a: [number,number], b: [number,number]) => {
      const R = 6371000, [l1,p1] = [a[0]*Math.PI/180, a[1]*Math.PI/180];
      const [l2,p2] = [b[0]*Math.PI/180, b[1]*Math.PI/180];
      const dφ = p2-p1, dλ = l2-l1;
      return 2*R*Math.asin(Math.sqrt(Math.sin(dφ/2)**2 + Math.cos(p1)*Math.cos(p2)*Math.sin(dλ/2)**2));
    };

    let seg = 0, t = 0, last: number|null = null;
    const tick = (time: number) => {
      if (!(map as any)._modelWalkRaf) return;
      const dt = last ? (time - last) / 1000 : 0; last = time;
      const from = route[seg], to = route[(seg+1) % route.length];
      t += dt * 5 / Math.max(haversine(from, to), 0.1);
      if (t >= 1) { t -= 1; seg = (seg + 1) % route.length; }
      const cur = route[seg], nxt = route[(seg+1) % route.length];
      const coord: [number,number] = [cur[0]+(nxt[0]-cur[0])*t, cur[1]+(nxt[1]-cur[1])*t];
      (map.getSource('model-walk-src') as mapboxgl.GeoJSONSource).setData({
        type: 'FeatureCollection',
        features: [{ type: 'Feature', geometry: { type: 'Point', coordinates: coord }, properties: {} }],
      });
      (map as any)._modelWalkRaf = requestAnimationFrame(tick);
    };
    (map as any)._modelWalkRaf = requestAnimationFrame(tick);
  }

  async stopModelWalk(args: { mapId: string }): Promise<void> {
    const { map } = this.requireMap(args.mapId);
    this._stopModelWalk(map);
  }

  private _stopModelWalk(map: mapboxgl.Map): void {
    if ((map as any)._modelWalkRaf) { cancelAnimationFrame((map as any)._modelWalkRaf); delete (map as any)._modelWalkRaf; }
    if (map.getLayer('model-walk-layer')) map.removeLayer('model-walk-layer');
    if (map.getSource('model-walk-src'))  map.removeSource('model-walk-src');
  }

  private _stopSignalTrace(map: mapboxgl.Map): void {
    if ((map as any)._signalRaf) {
      cancelAnimationFrame((map as any)._signalRaf);
      delete (map as any)._signalRaf;
    }
    const n: number = (map as any)._signalRouteCount ?? 5;
    for (let i = 0; i < n; i++) {
      if (map.getLayer(`sig-head-${i}`))  map.removeLayer(`sig-head-${i}`);
      if (map.getLayer(`sig-trail-${i}`)) map.removeLayer(`sig-trail-${i}`);
      if (map.getSource(`sig-src-${i}`))  map.removeSource(`sig-src-${i}`);
    }
    delete (map as any)._signalRouteCount;
  }

  // ─── Helpers ───────────────────────────────────────────────────────────────

  private requireMap(mapId: string): MapEntry {
    const entry = this.maps.get(mapId);
    if (!entry) throw new Error(`No map found with id "${mapId}". Did you call MapboxMap.create()?`);
    return entry;
  }
}
