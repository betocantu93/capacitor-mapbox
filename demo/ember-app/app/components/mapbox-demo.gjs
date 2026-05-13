import Component from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { action } from '@ember/object';
import { on } from '@ember/modifier';
import { modifier } from 'ember-modifier';
import { MapboxMap } from 'capacitor-mapbox';

const ACCESS_TOKEN = import.meta.env.VITE_MAPBOX_TOKEN ?? '';

export default class MapboxDemo extends Component {
  @tracked log = [];
  @tracked markerId = null;
  @tracked touring = false;
  @tracked tracing = false;
  @tracked walking = false;

  #map = null;
  #logItems = [];

  get hasMarker() { return Boolean(this.markerId); }
  get noMarker() { return !this.markerId; }

  addLog = (msg) => {
    this.#logItems = [...this.#logItems.slice(-9), msg];
    this.log = this.#logItems;
  };

  setupMap = modifier(async (element) => {
    await this.#map?.destroy();
    this.#map = null;
    this.addLog('setupMap running…');

    if (!ACCESS_TOKEN) {
      this.addLog('⚠ Set VITE_MAPBOX_TOKEN in .env');
      return;
    }

    try {
      this.#map = await MapboxMap.create({
        id: 'demo-map',
        element,
        accessToken: ACCESS_TOKEN,
        style: 'mapbox://styles/mapbox/streets-v12',
        center: { lat: 40.758, lng: -73.985 },
        zoom: 12,
      });

      await this.#map.on('mapClick', ({ coordinate }) => {
        this.addLog(`Click: ${coordinate.lat.toFixed(4)}, ${coordinate.lng.toFixed(4)}`);
      });

      await this.#map.on('cameraMove', ({ zoom }) => {
        this.addLog(`Zoom: ${zoom.toFixed(1)}`);
      });

      await this.#map.on('markerClick', ({ markerId }) => {
        this.addLog(`Marker clicked: ${markerId}`);
      });

      this.addLog('Map ready');
    } catch (err) {
      this.addLog(`Error: ${err?.message ?? err}`);
      console.error('[MapboxDemo] map init failed', err);
    }

    return () => this.#map?.destroy();
  });

  @action
  async flyToLondon() {
    await this.#map?.setCamera({
      center: { lat: 51.505, lng: -0.09 },
      zoom: 13,
      animate: true,
      duration: 1500,
    });
    this.addLog('Flying to London');
  }

  @action
  async addMarker() {
    this.markerId = await this.#map?.addMarker({
      coordinate: { lat: 40.758, lng: -73.985 },
      title: 'Times Square',
      snippet: 'NYC',
    });
    this.addLog(`Added marker ${this.markerId}`);
  }

  @action
  async removeMarker() {
    if (!this.markerId) return;
    await this.#map?.removeMarker(this.markerId);
    this.addLog(`Removed marker ${this.markerId}`);
    this.markerId = null;
  }

  @action
  async addGeoJsonLayer() {
    await this.#map?.addSource('demo-source', {
      type: 'geojson',
      data: {
        type: 'FeatureCollection',
        features: [
          {
            type: 'Feature',
            geometry: {
              type: 'Polygon',
              coordinates: [[
                [-74.01, 40.74], [-73.97, 40.74],
                [-73.97, 40.77], [-74.01, 40.77],
                [-74.01, 40.74],
              ]],
            },
          },
        ],
      },
    });
    await this.#map?.addLayer({
      id: 'demo-fill',
      type: 'fill',
      source: 'demo-source',
      paint: { 'fill-color': '#ff6600', 'fill-opacity': 0.4 },
    });
    this.addLog('GeoJSON layer added');
  }

  @action
  async removeGeoJsonLayer() {
    await this.#map?.removeLayer('demo-fill');
    await this.#map?.removeSource('demo-source');
    this.addLog('GeoJSON layer removed');
  }

  @action
  async enableLocation() {
    await this.#map?.enableLocation({ showUserLocation: true, followUser: true });
    this.addLog('Location enabled');
  }

  @action
  async toggleModelWalk() {
    if (this.walking) {
      await this.#map?.stopModelWalk();
      this.walking = false;
      this.addLog('Duck stopped');
    } else {
      await this.#map?.startModelWalk();
      this.walking = true;
      this.addLog('🦆 3D duck walking — native ModelLayer');
    }
  }

  @action
  async toggleSignalTrace() {
    if (this.tracing) {
      await this.#map?.stopSignalTrace();
      this.tracing = false;
      this.addLog('Signal trace stopped');
    } else {
      await this.#map?.startSignalTrace();
      this.tracing = true;
      this.addLog('🌐 Signal trace started — Metal @ 60fps');
    }
  }

  @action
  async toggleCityTour() {
    if (this.touring) {
      await this.#map?.stopCityTour();
      this.touring = false;
      this.addLog('City tour stopped');
    } else {
      // New York City — densely packed 3D buildings, looks stunning on native Metal
      await this.#map?.startCityTour({
        center: { lat: 40.7128, lng: -74.006 },
        zoom: 17,
        pitch: 65,
        degreesPerSecond: 8,
      });
      this.touring = true;
      this.addLog('🏙 City tour started — native Metal @ 60fps');
    }
  }

  <template>
    <div class="demo-layout">
      <div class="map-container" {{this.setupMap}}></div>

      <aside class="demo-controls">
        <h2>capacitor-mapbox demo</h2>

        <section>
          <h3>Camera</h3>
          <button type="button" {{on "click" this.flyToLondon}}>Fly to London</button>
        </section>

        <section>
          <h3>Markers</h3>
          <button type="button" {{on "click" this.addMarker}} disabled={{this.hasMarker}}>Add marker</button>
          <button type="button" {{on "click" this.removeMarker}} disabled={{this.noMarker}}>Remove marker</button>
        </section>

        <section>
          <h3>GeoJSON Layer</h3>
          <button type="button" {{on "click" this.addGeoJsonLayer}}>Add layer</button>
          <button type="button" {{on "click" this.removeGeoJsonLayer}}>Remove layer</button>
        </section>

        <section>
          <h3>Location</h3>
          <button type="button" {{on "click" this.enableLocation}}>Enable location</button>
        </section>

        <section>
          <h3>🏙 City Tour <small style="color:#e94560">native Metal</small></h3>
          <button type="button" {{on "click" this.toggleCityTour}}>
            {{if this.touring "Stop tour" "Start NYC tour"}}
          </button>
        </section>

        <section>
          <h3>🦆 3D Model Walk <small style="color:#ffdd00">native only</small></h3>
          <button type="button" {{on "click" this.toggleModelWalk}}>
            {{if this.walking "Stop duck" "Start duck walk"}}
          </button>
        </section>

        <section>
          <h3>🌐 Signal Trace <small style="color:#00ffcc">60fps Metal</small></h3>
          <button type="button" {{on "click" this.toggleSignalTrace}}>
            {{if this.tracing "Stop trace" "Start global trace"}}
          </button>
        </section>

        <section>
          <h3>Log</h3>
          <ul class="log">
            {{#each this.log as |entry|}}
              <li>{{entry}}</li>
            {{/each}}
          </ul>
        </section>
      </aside>
    </div>
  </template>
}
