import type { PluginListenerHandle } from '@capacitor/core';

// ─── Primitives ──────────────────────────────────────────────────────────────

export interface Coordinate {
  lat: number;
  lng: number;
}

export interface MapBounds {
  /** Left edge in CSS pixels from the viewport origin */
  x: number;
  /** Top edge in CSS pixels from the viewport origin */
  y: number;
  width: number;
  height: number;
  devicePixelRatio: number;
}

// ─── Map creation ────────────────────────────────────────────────────────────

export interface CreateMapArgs {
  /** Unique identifier for this map instance. */
  mapId: string;
  /** Mapbox public access token (pk.*). */
  accessToken: string;
  /** Mapbox style URL. Default: streets-v12. */
  style?: string;
  center?: Coordinate;
  zoom?: number;
  bearing?: number;
  pitch?: number;
  bounds: MapBounds;
}

// ─── Camera ──────────────────────────────────────────────────────────────────

export interface CameraOptions {
  mapId: string;
  center?: Coordinate;
  zoom?: number;
  bearing?: number;
  pitch?: number;
  /** Animate the transition. Default: true. */
  animate?: boolean;
  /** Animation duration in milliseconds. Default: 500. */
  duration?: number;
}

export interface FitBoundsArgs {
  mapId: string;
  southwest: Coordinate;
  northeast: Coordinate;
  /** Padding in pixels applied to all sides. Default: 0. */
  padding?: number;
  animate?: boolean;
  duration?: number;
}

// ─── Markers / Annotations ───────────────────────────────────────────────────

export interface MarkerOptions {
  mapId: string;
  coordinate: Coordinate;
  title?: string;
  snippet?: string;
  /** URL of a custom icon image. If omitted, the default Mapbox teardrop pin is used. */
  iconUrl?: string;
  /** Anchor point of the icon relative to its coordinate. Default: 'bottom'. */
  iconAnchor?: 'center' | 'top' | 'bottom' | 'left' | 'right';
  draggable?: boolean;
}

export interface MarkerResult {
  markerId: string;
}

export interface RemoveMarkerArgs {
  mapId: string;
  markerId: string;
}

// ─── GeoJSON Sources & Layers ────────────────────────────────────────────────

export interface GeoJSONSourceSpec {
  type: 'geojson';
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  data: Record<string, any> | string;
  cluster?: boolean;
  clusterRadius?: number;
  clusterMaxZoom?: number;
}

export type SourceSpec = GeoJSONSourceSpec;

export interface AddSourceArgs {
  mapId: string;
  sourceId: string;
  source: SourceSpec;
}

export interface RemoveSourceArgs {
  mapId: string;
  sourceId: string;
}

export type LayerType = 'fill' | 'line' | 'symbol' | 'circle' | 'heatmap' | 'fill-extrusion' | 'raster' | 'hillshade' | 'background';

export interface LayerSpec {
  id: string;
  type: LayerType;
  source: string;
  'source-layer'?: string;
  minzoom?: number;
  maxzoom?: number;
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  filter?: any[];
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  paint?: Record<string, any>;
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  layout?: Record<string, any>;
  /** Insert before this layer ID. If omitted, layer is added on top. */
  beforeId?: string;
}

export interface AddLayerArgs {
  mapId: string;
  layer: LayerSpec;
}

export interface RemoveLayerArgs {
  mapId: string;
  layerId: string;
}

// ─── User Location ───────────────────────────────────────────────────────────

export interface LocationOptions {
  mapId: string;
  showUserLocation?: boolean;
  /** Keep the camera centered on the user. Default: false. */
  followUser?: boolean;
  /** Required on iOS. If omitted, NSLocationWhenInUseUsageDescription from Info.plist is used. */
  requestPermission?: boolean;
}

// ─── Map update ──────────────────────────────────────────────────────────────

export interface UpdateBoundsArgs {
  mapId: string;
  bounds: MapBounds;
}

export interface DestroyMapArgs {
  mapId: string;
}

// ─── Events ──────────────────────────────────────────────────────────────────

export interface MapClickEvent {
  mapId: string;
  coordinate: Coordinate;
}

export interface MarkerClickEvent {
  mapId: string;
  markerId: string;
  coordinate: Coordinate;
}

export interface CameraMoveEvent {
  mapId: string;
  center: Coordinate;
  zoom: number;
  bearing: number;
  pitch: number;
}

export interface LocationUpdateEvent {
  mapId: string;
  coordinate: Coordinate;
  accuracy: number;
  altitude?: number;
  speed?: number;
  heading?: number;
  timestamp: number;
}

export type MapEventName = 'mapClick' | 'markerClick' | 'cameraMove' | 'locationUpdate';

export interface MapEventPayloads {
  mapClick: MapClickEvent;
  markerClick: MarkerClickEvent;
  cameraMove: CameraMoveEvent;
  locationUpdate: LocationUpdateEvent;
}

// ─── Raw plugin bridge interface ─────────────────────────────────────────────

export interface MapboxPlugin {
  createMap(args: CreateMapArgs): Promise<void>;
  destroyMap(args: DestroyMapArgs): Promise<void>;
  updateBounds(args: UpdateBoundsArgs): Promise<void>;

  // Camera
  setCamera(args: CameraOptions): Promise<void>;
  fitBounds(args: FitBoundsArgs): Promise<void>;

  // Markers
  addMarker(args: MarkerOptions): Promise<MarkerResult>;
  removeMarker(args: RemoveMarkerArgs): Promise<void>;

  // Layers
  addSource(args: AddSourceArgs): Promise<void>;
  removeSource(args: RemoveSourceArgs): Promise<void>;
  addLayer(args: AddLayerArgs): Promise<void>;
  removeLayer(args: RemoveLayerArgs): Promise<void>;

  // Location
  enableLocation(args: LocationOptions): Promise<void>;
  disableLocation(args: { mapId: string }): Promise<void>;

  // Visibility / memory
  setVisible(args: { mapId: string; visible: boolean }): Promise<void>;

  // City tour
  startCityTour(args: { mapId: string; center: Coordinate; zoom?: number; pitch?: number; degreesPerSecond?: number }): Promise<void>;
  stopCityTour(args: { mapId: string }): Promise<void>;

  // Signal trace
  startSignalTrace(args: { mapId: string }): Promise<void>;
  stopSignalTrace(args: { mapId: string }): Promise<void>;

  // 3D model walk
  startModelWalk(args: { mapId: string }): Promise<void>;
  stopModelWalk(args: { mapId: string }): Promise<void>;

  // Events
  addListener(eventName: 'mapClick', listenerFunc: (event: MapClickEvent) => void): Promise<PluginListenerHandle>;
  addListener(eventName: 'markerClick', listenerFunc: (event: MarkerClickEvent) => void): Promise<PluginListenerHandle>;
  addListener(eventName: 'cameraMove', listenerFunc: (event: CameraMoveEvent) => void): Promise<PluginListenerHandle>;
  addListener(eventName: 'locationUpdate', listenerFunc: (event: LocationUpdateEvent) => void): Promise<PluginListenerHandle>;
  removeAllListeners(): Promise<void>;
}
