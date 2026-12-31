#include <stdbool.h>
#include <stdint.h>
#include <string.h>

#include "webgpu/webgpu.h"
#include "webgpu/wgpu.h"

#include "rays.h"

#define MESSAGE_LIMIT 2048
#define MAP_SLOTS 5

static char message[MESSAGE_LIMIT];
static size_t message_length;
static uint32_t faults;
static bool lost;
static WGPUAdapter adapter_found;
static WGPUDevice device_found;
static uint32_t map_states[MAP_SLOTS];

const void *gpu_address(const void *data, size_t count) {
  (void)count;
  return data;
}

static size_t text_length(WGPUStringView text) {
  if (text.data == NULL) {
    return 0;
  }
  return text.length == WGPU_STRLEN ? strlen(text.data) : text.length;
}

static void message_keep(WGPUStringView text) {
  size_t length = text_length(text);
  size_t room = MESSAGE_LIMIT - message_length;
  if (length + 1 > room) {
    return;
  }
  memcpy(message + message_length, text.data, length);
  message_length += length;
  message[message_length++] = '\n';
}

void gpu_fault_add(const char *text, const char *detail) {
  faults += 1;
  message_keep((WGPUStringView){.data = text, .length = WGPU_STRLEN});
  if (detail[0] != 0) {
    message_keep((WGPUStringView){.data = detail, .length = WGPU_STRLEN});
  }
}

static void on_error(WGPUDevice const *device, WGPUErrorType type, WGPUStringView text, void *a, void *b) {
  (void)device;
  (void)type;
  (void)a;
  (void)b;
  faults += 1;
  message_keep(text);
}

static void on_lost(WGPUDevice const *device, WGPUDeviceLostReason reason, WGPUStringView text, void *a, void *b) {
  (void)device;
  (void)reason;
  (void)a;
  (void)b;
  lost = true;
  message_keep(text);
}

static void on_adapter(WGPURequestAdapterStatus status, WGPUAdapter adapter, WGPUStringView text, void *a, void *b) {
  (void)text;
  (void)a;
  (void)b;
  adapter_found = status == WGPURequestAdapterStatus_Success ? adapter : NULL;
}

static void on_device(WGPURequestDeviceStatus status, WGPUDevice device, WGPUStringView text, void *a, void *b) {
  (void)a;
  (void)b;
  device_found = status == WGPURequestDeviceStatus_Success ? device : NULL;
  if (device_found == NULL) {
    message_keep(text);
  }
}

static void on_mapped(WGPUMapAsyncStatus status, WGPUStringView text, void *slot, void *b) {
  (void)text;
  (void)b;
  *(uint32_t *)slot = status == WGPUMapAsyncStatus_Success ? 1 : 2;
}

WGPUSurface gpu_surface_create(WGPUInstance instance, uint32_t kind, uint64_t first, uint64_t second) {
  WGPUSurfaceDescriptor descriptor = {0};
  WGPUSurfaceSourceMetalLayer metal = {.chain = {.sType = WGPUSType_SurfaceSourceMetalLayer}, .layer = (void *)(uintptr_t)first};
  WGPUSurfaceSourceWaylandSurface wayland = {
    .chain = {.sType = WGPUSType_SurfaceSourceWaylandSurface}, .display = (void *)(uintptr_t)first, .surface = (void *)(uintptr_t)second};
  WGPUSurfaceSourceXlibWindow xlib = {
    .chain = {.sType = WGPUSType_SurfaceSourceXlibWindow}, .display = (void *)(uintptr_t)first, .window = second};
  WGPUSurfaceSourceWindowsHWND windows = {
    .chain = {.sType = WGPUSType_SurfaceSourceWindowsHWND}, .hinstance = (void *)(uintptr_t)first, .hwnd = (void *)(uintptr_t)second};
  switch (kind) {
  case 1: descriptor.nextInChain = &metal.chain; break;
  case 2: descriptor.nextInChain = &wayland.chain; break;
  case 3: descriptor.nextInChain = &xlib.chain; break;
  case 4: descriptor.nextInChain = &windows.chain; break;
  default: return NULL;
  }
  return wgpuInstanceCreateSurface(instance, &descriptor);
}

uint32_t gpu_surface_format(WGPUSurface surface, WGPUAdapter adapter) {
  WGPUSurfaceCapabilities capabilities = {0};
  uint32_t found = WGPUTextureFormat_BGRA8Unorm;
  wgpuSurfaceGetCapabilities(surface, adapter, &capabilities);
  for (size_t index = 0; index < capabilities.formatCount; index += 1) {
    WGPUTextureFormat format = capabilities.formats[index];
    if (format == WGPUTextureFormat_BGRA8Unorm || format == WGPUTextureFormat_RGBA8Unorm) {
      found = format;
      break;
    }
  }
  wgpuSurfaceCapabilitiesFreeMembers(capabilities);
  return found;
}

uint64_t gpu_surface_texture(WGPUSurface surface, uint32_t *status) {
  WGPUSurfaceTexture current = {0};
  wgpuSurfaceGetCurrentTexture(surface, &current);
  *status = current.status;
  return (uint64_t)(uintptr_t)current.texture;
}

WGPUAdapter gpu_adapter_request(WGPUInstance instance, WGPURequestAdapterOptions const *options) {
  adapter_found = NULL;
  WGPURequestAdapterCallbackInfo info = {.mode = WGPUCallbackMode_AllowSpontaneous, .callback = on_adapter};
  wgpuInstanceRequestAdapter(instance, options, info);
  return adapter_found;
}

WGPUDevice gpu_device_request(WGPUAdapter adapter, bool timed) {
  WGPUFeatureName features[] = {WGPUFeatureName_TimestampQuery};
  WGPUDeviceDescriptor descriptor = {
    .requiredFeatureCount = timed ? 1 : 0,
    .requiredFeatures = features,
    .deviceLostCallbackInfo = {.mode = WGPUCallbackMode_AllowSpontaneous, .callback = on_lost},
    .uncapturedErrorCallbackInfo = {.callback = on_error},
  };
  WGPURequestDeviceCallbackInfo info = {.mode = WGPUCallbackMode_AllowSpontaneous, .callback = on_device};
  device_found = NULL;
  faults = 0;
  lost = false;
  message_length = 0;
  gpu_rays_watch();
  wgpuAdapterRequestDevice(adapter, &descriptor, info);
  gpu_rays_found();
  return device_found;
}

uint64_t gpu_adapter_text(WGPUAdapter adapter, uint32_t which, char *text, size_t limit) {
  static const char *const backends[] = {"Undefined", "Null", "WebGPU", "D3D11", "D3D12", "Metal", "Vulkan", "OpenGL", "OpenGLES"};
  WGPUAdapterInfo info = {0};
  if (wgpuAdapterGetInfo(adapter, &info) != WGPUStatus_Success) {
    return 0;
  }
  WGPUStringView view = {0};
  switch (which) {
  case 0: view = info.device; break;
  case 1: view = info.description; break;
  case 2: view = info.vendor; break;
  case 3: view = info.architecture; break;
  case 4: view = (WGPUStringView){.data = info.backendType <= WGPUBackendType_OpenGLES ? backends[info.backendType] : "", .length = WGPU_STRLEN}; break;
  default: break;
  }
  size_t length = text_length(view);
  length = length < limit ? length : limit;
  if (length > 0) {
    memcpy(text, view.data, length);
  }
  wgpuAdapterInfoFreeMembers(info);
  return length;
}

uint32_t gpu_faults(void) {
  return faults;
}

bool gpu_lost(void) {
  return lost;
}

uint64_t gpu_message_take(char *text, size_t limit) {
  size_t length = message_length < limit ? message_length : limit;
  memcpy(text, message, length);
  message_length = 0;
  return length;
}

void gpu_map_start(WGPUBuffer buffer, uint64_t size, uint32_t slot) {
  map_states[slot] = 0;
  WGPUBufferMapCallbackInfo info = {.mode = WGPUCallbackMode_AllowSpontaneous, .callback = on_mapped, .userdata1 = &map_states[slot]};
  wgpuBufferMapAsync(buffer, WGPUMapMode_Read, 0, size, info);
}

uint32_t gpu_map_state(uint32_t slot) {
  return map_states[slot];
}

bool gpu_map_read(WGPUBuffer buffer, uint8_t *bytes, size_t size) {
  const void *mapped = wgpuBufferGetConstMappedRange(buffer, 0, size);
  if (mapped == NULL) {
    return false;
  }
  memcpy(bytes, mapped, size);
  return true;
}
