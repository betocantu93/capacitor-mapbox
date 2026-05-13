import type { PluginListenerHandle } from '@capacitor/core';

import { Mapbox } from './plugin';
import type {
  CameraOptions,
  CameraMoveEvent,
  Coordinate,
  FitBoundsArgs,
  LayerSpec,
  LocationOptions,
  LocationUpdateEvent,
  MapBounds,
  MapClickEvent,
  MapEventName,
  MapEventPayloads,
  MarkerClickEvent,
  MarkerOptions,
  SourceSpec,
} from './definitions';

export interface CreateMapOptions {
  /** Unique ID for this map. Must be unique per page. */
  id: string;
  /** The div element that will display the map. */
  element: HTMLElement;
  /** Mapbox public access token. */
  accessToken: string;
  /** Mapbox style URL. Default: mapbox://styles/mapbox/streets-v12 */
  style?: string;
  center?: Coordinate;
  zoom?: number;
  bearing?: number;
  pitch?: number;
}

type EventHandler<K extends MapEventName> = (event: MapEventPayloads[K]) => void;

export class MapboxMap {
  private readonly id: string;
  private readonly element: HTMLElement;
  private readonly listeners = new Map<string, PluginListenerHandle[]>();
  private resizeObserver?: ResizeObserver;
  private scrollParents: Array<{ el: Element | Window; listener: () => void }> = [];
  private destroyed = false;

  private constructor(id: string, element: HTMLElement) {
    this.id = id;
    this.element = element;
  }

  // ─── Factory ───────────────────────────────────────────────────────────────

  static async create(options: CreateMapOptions): Promise<MapboxMap> {
    const { id, element, accessToken, style, center, zoom, bearing, pitch } = options;

    // Tag the element so web.ts can find its container
    element.setAttribute('data-mapbox-id', id);

    const bounds = MapboxMap.readBounds(element);

    await Mapbox.createMap({
      mapId: id,
      accessToken,
      style,
      center,
      zoom,
      bearing,
      pitch,
      bounds,
    });

    const instance = new MapboxMap(id, element);
    instance.startTracking();
    return instance;
  }

  // ─── Camera ────────────────────────────────────────────────────────────────

  async setCamera(
    options: Omit<CameraOptions, 'mapId'>,
  ): Promise<void> {
    this.assertAlive();
    await Mapbox.setCamera({ ...options, mapId: this.id });
  }

  async fitBounds(
    options: Omit<FitBoundsArgs, 'mapId'>,
  ): Promise<void> {
    this.assertAlive();
    await Mapbox.fitBounds({ ...options, mapId: this.id });
  }

  // ─── Markers ───────────────────────────────────────────────────────────────

  async addMarker(options: Omit<MarkerOptions, 'mapId'>): Promise<string> {
    this.assertAlive();
    const result = await Mapbox.addMarker({ ...options, mapId: this.id });
    return result.markerId;
  }

  async removeMarker(markerId: string): Promise<void> {
    this.assertAlive();
    await Mapbox.removeMarker({ mapId: this.id, markerId });
  }

  // ─── Sources & Layers ──────────────────────────────────────────────────────

  async addSource(sourceId: string, source: SourceSpec): Promise<void> {
    this.assertAlive();
    await Mapbox.addSource({ mapId: this.id, sourceId, source });
  }

  async removeSource(sourceId: string): Promise<void> {
    this.assertAlive();
    await Mapbox.removeSource({ mapId: this.id, sourceId });
  }

  async addLayer(layer: LayerSpec): Promise<void> {
    this.assertAlive();
    await Mapbox.addLayer({ mapId: this.id, layer });
  }

  async removeLayer(layerId: string): Promise<void> {
    this.assertAlive();
    await Mapbox.removeLayer({ mapId: this.id, layerId });
  }

  // ─── Location ──────────────────────────────────────────────────────────────

  async enableLocation(options: Omit<LocationOptions, 'mapId'>): Promise<void> {
    this.assertAlive();
    await Mapbox.enableLocation({ ...options, mapId: this.id });
  }

  async disableLocation(): Promise<void> {
    this.assertAlive();
    await Mapbox.disableLocation({ mapId: this.id });
  }

  // ─── City Tour ─────────────────────────────────────────────────────────────

  async startCityTour(options: { center: Coordinate; zoom?: number; pitch?: number; degreesPerSecond?: number }): Promise<void> {
    this.assertAlive();
    await Mapbox.startCityTour({ ...options, mapId: this.id });
  }

  async stopCityTour(): Promise<void> {
    this.assertAlive();
    await Mapbox.stopCityTour({ mapId: this.id });
  }

  async startSignalTrace(): Promise<void> {
    this.assertAlive();
    await Mapbox.startSignalTrace({ mapId: this.id });
  }

  async stopSignalTrace(): Promise<void> {
    this.assertAlive();
    await Mapbox.stopSignalTrace({ mapId: this.id });
  }

  async startModelWalk(): Promise<void> {
    this.assertAlive();
    await Mapbox.startModelWalk({ mapId: this.id });
  }

  async stopModelWalk(): Promise<void> {
    this.assertAlive();
    await Mapbox.stopModelWalk({ mapId: this.id });
  }

  // ─── Events ────────────────────────────────────────────────────────────────

  on<K extends MapEventName>(eventName: K, handler: EventHandler<K>): Promise<void>;
  async on(
    eventName: MapEventName,
    // eslint-disable-next-line @typescript-eslint/no-explicit-any
    handler: (event: any) => void,
  ): Promise<void> {
    this.assertAlive();
    const handle = await (Mapbox.addListener as (name: string, fn: (e: unknown) => void) => Promise<PluginListenerHandle>)(
      eventName,
      (event) => {
        // Only forward events for this map instance
        if ((event as { mapId: string }).mapId === this.id) {
          handler(event);
        }
      },
    );

    const existing = this.listeners.get(eventName) ?? [];
    existing.push(handle);
    this.listeners.set(eventName, existing);
  }

  // ─── Cleanup ───────────────────────────────────────────────────────────────

  async destroy(): Promise<void> {
    if (this.destroyed) return;
    this.destroyed = true;

    this.stopTracking();

    for (const handles of this.listeners.values()) {
      for (const h of handles) await h.remove();
    }
    this.listeners.clear();

    this.element.removeAttribute('data-mapbox-id');
    await Mapbox.destroyMap({ mapId: this.id });
  }

  // ─── Position tracking ─────────────────────────────────────────────────────

  // ─── Visibility ────────────────────────────────────────────────────────────

  async setVisible(visible: boolean): Promise<void> {
    this.assertAlive();
    await Mapbox.setVisible({ mapId: this.id, visible });
  }

  private startTracking(): void {
    const sync = () => this.syncBounds();

    this.resizeObserver = new ResizeObserver(sync);
    this.resizeObserver.observe(this.element);

    // Automatically pause/resume Metal rendering based on viewport visibility.
    const observer = new IntersectionObserver(
      ([entry]) => { Mapbox.setVisible({ mapId: this.id, visible: entry.isIntersecting }).catch(() => {}); },
      { threshold: 0 },
    );
    observer.observe(this.element);
    this.scrollParents.push({ el: this.element, listener: () => observer.disconnect() } as any);
    (this as any)._intersectionObserver = observer;

    // Walk up the DOM and attach scroll listeners to every scrollable ancestor
    let node: Element | null = this.element.parentElement;
    while (node) {
      const listener = () => sync();
      node.addEventListener('scroll', listener, { passive: true });
      this.scrollParents.push({ el: node, listener });
      node = node.parentElement;
    }

    // Also listen on window (for cases where the root scrolls)
    const windowListener = () => sync();
    window.addEventListener('scroll', windowListener, { passive: true });
    this.scrollParents.push({ el: window, listener: windowListener });
  }

  private stopTracking(): void {
    (this as any)._intersectionObserver?.disconnect();
    this.resizeObserver?.disconnect();
    this.resizeObserver = undefined;

    for (const { el, listener } of this.scrollParents) {
      el.removeEventListener('scroll', listener);
    }
    this.scrollParents = [];
  }

  private syncBounds(): void {
    if (this.destroyed) return;
    const bounds = MapboxMap.readBounds(this.element);
    Mapbox.updateBounds({ mapId: this.id, bounds }).catch(() => {
      // Map may have been destroyed; ignore.
    });
  }

  private static readBounds(el: HTMLElement): MapBounds {
    const rect = el.getBoundingClientRect();
    return {
      x: rect.x,
      y: rect.y,
      width: rect.width,
      height: rect.height,
      devicePixelRatio: window.devicePixelRatio,
    };
  }

  private assertAlive(): void {
    if (this.destroyed) throw new Error(`MapboxMap "${this.id}" has been destroyed.`);
  }
}
