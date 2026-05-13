#import <Foundation/Foundation.h>
#import <Capacitor/Capacitor.h>

CAP_PLUGIN(CapacitorMapboxPlugin, "Mapbox",
  CAP_PLUGIN_METHOD(createMap, CAPPluginReturnPromise);
  CAP_PLUGIN_METHOD(destroyMap, CAPPluginReturnPromise);
  CAP_PLUGIN_METHOD(updateBounds, CAPPluginReturnPromise);
  CAP_PLUGIN_METHOD(setCamera, CAPPluginReturnPromise);
  CAP_PLUGIN_METHOD(fitBounds, CAPPluginReturnPromise);
  CAP_PLUGIN_METHOD(addMarker, CAPPluginReturnPromise);
  CAP_PLUGIN_METHOD(removeMarker, CAPPluginReturnPromise);
  CAP_PLUGIN_METHOD(addSource, CAPPluginReturnPromise);
  CAP_PLUGIN_METHOD(removeSource, CAPPluginReturnPromise);
  CAP_PLUGIN_METHOD(addLayer, CAPPluginReturnPromise);
  CAP_PLUGIN_METHOD(removeLayer, CAPPluginReturnPromise);
  CAP_PLUGIN_METHOD(enableLocation, CAPPluginReturnPromise);
  CAP_PLUGIN_METHOD(disableLocation, CAPPluginReturnPromise);
  CAP_PLUGIN_METHOD(startCityTour, CAPPluginReturnPromise);
  CAP_PLUGIN_METHOD(stopCityTour, CAPPluginReturnPromise);
  CAP_PLUGIN_METHOD(setVisible, CAPPluginReturnPromise);
  CAP_PLUGIN_METHOD(startSignalTrace, CAPPluginReturnPromise);
  CAP_PLUGIN_METHOD(stopSignalTrace, CAPPluginReturnPromise);
  CAP_PLUGIN_METHOD(startModelWalk, CAPPluginReturnPromise);
  CAP_PLUGIN_METHOD(stopModelWalk, CAPPluginReturnPromise);
)
