#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <objc/runtime.h>

#include <stdlib.h>
#include <string.h>

#include "rays.h"

#define RAY_GROUP 8
#define SCRATCH_ALIGNMENT 256
#define MAX_WORKS 32
#define MAX_BOUND 16
#define GENERATIONS 4
#define POSITION_BYTES 12
#define THING_WORDS 20
#define NOT_BOUND (-1)
#define NO_SET 0xffffffffu
#define NAME_LIMIT 32
#define KNOWN_BUFFERS 4

enum { BUFFER_FRAME, BUFFER_SCENE, BUFFER_THINGS, BUFFER_VERTICES, BUFFER_INDICES, BUFFER_OUTPUT, BUFFERS };
enum { FILTER_NEAREST, FILTER_SMOOTH, FILTER_REPEAT, FILTERS };

static const char *const buffer_names[BUFFERS] = {"frame", "scene", "things", "vertices", "indices", "output"};

typedef void *(*QueueCreate)(void *device, SEL selector, NSUInteger count);
typedef void *(*BufferCreate)(void *device, SEL selector, NSUInteger length, MTLResourceOptions options);

typedef struct {
  uint64_t handle;
  void *metal;
} KnownBuffer;

typedef struct {
  uint32_t first_index;
  uint32_t index_count;
  uint32_t first_vertex;
  bool solid;
} Mesh;

typedef struct {
  id<MTLBuffer> vertices;
  id<MTLBuffer> indices;
  size_t stride;
  size_t count;
  Mesh *meshes;
  id<MTLAccelerationStructure> *structures;
} Models;

typedef struct {
  char name[NAME_LIMIT];
  int texture;
  int sampler;
  uint32_t filter;
} Bound;

typedef struct {
  id<MTLComputePipelineState> state;
  int buffers[BUFFERS];
  Bound bound[MAX_BOUND];
  size_t count;
  int output;
} Pipeline;

typedef struct {
  id<MTLCommandBuffer> buffer;
  uint32_t set;
  uint32_t work;
} Work;

static id<MTLDevice> device_metal;
static id<MTLCommandQueue> queue_metal;
static Method watch_method;
static IMP watch_original;
static void *created_buffer;
static KnownBuffer known_buffers[KNOWN_BUFFERS];
static size_t known_next;
static id<MTLSamplerState> samplers[FILTERS];
static Work works[MAX_WORKS];
static size_t work_count;

static NSMutableArray *owned[GENERATIONS];
static size_t generation;
static NSMutableArray *used;
static id<MTLAccelerationStructure> top;
static id<MTLBuffer> things_buffer;
static id<MTLBuffer> positions_buffer;
static id<MTLBuffer> scratch_buffer;
static NSMutableArray *build_structures;
static NSMutableArray *build_descriptors;
static size_t *build_offsets;
static size_t build_room;
static size_t scratch_bytes;
static size_t bent_count;
static size_t bent_longest;

static void *queue_create(void *device, SEL selector, NSUInteger count) {
  void *queue = ((QueueCreate)watch_original)(device, selector, count);
  if (queue != NULL && queue_metal == nil) {
    queue_metal = [(id<MTLCommandQueue>)queue retain];
  }
  return queue;
}

static void *buffer_create(void *device, SEL selector, NSUInteger length, MTLResourceOptions options) {
  created_buffer = ((BufferCreate)watch_original)(device, selector, length, options);
  return created_buffer;
}

static void watch_start(id<MTLDevice> device, const char *selector, IMP seen) {
  watch_method = class_getInstanceMethod(object_getClass(device), sel_registerName(selector));
  if (watch_method != NULL) {
    watch_original = method_getImplementation(watch_method);
    method_setImplementation(watch_method, seen);
  }
}

static void watch_end(void) {
  if (watch_method != NULL) {
    method_setImplementation(watch_method, watch_original);
    watch_method = NULL;
  }
}

void gpu_rays_watch(void) {
  id<MTLDevice> device = MTLCreateSystemDefaultDevice();
  if (device != nil) {
    watch_start(device, "newCommandQueueWithMaxCommandBufferCount:", (IMP)queue_create);
    [device release];
  }
}

void gpu_rays_found(void) {
  watch_end();
}

void gpu_ray_buffer_watch(void) {
  created_buffer = NULL;
  watch_start(device_metal, "newBufferWithLength:options:", (IMP)buffer_create);
}

void gpu_ray_buffer_found(uint64_t buffer) {
  watch_end();
  known_buffers[known_next] = (KnownBuffer){buffer, created_buffer};
  known_next = (known_next + 1) % KNOWN_BUFFERS;
}

static id<MTLBuffer> buffer_known(uint64_t buffer) {
  for (size_t age = 1; age <= KNOWN_BUFFERS; age += 1) {
    KnownBuffer *known = &known_buffers[(known_next + KNOWN_BUFFERS - age) % KNOWN_BUFFERS];
    if (known->handle == buffer) {
      return (id<MTLBuffer>)known->metal;
    }
  }
  return nil;
}

uint32_t gpu_rays_support(WGPUDevice device) {
  id<MTLDevice> found = (id<MTLDevice>)wgpuDeviceGetNativeMetalDevice(device);
  if (found == nil || ![found supportsRaytracing] || ![found supportsFamily:MTLGPUFamilyApple9]) {
    return 0;
  }
  if (queue_metal == nil) {
    return 2;
  }
  device_metal = found;
  return 1;
}

void gpu_rays_close(void) {
  gpu_rays_collect();
  gpu_ray_scene_release();
  for (size_t index = 0; index < work_count; index += 1) {
    [works[index].buffer release];
  }
  work_count = 0;
  for (size_t index = 0; index < FILTERS; index += 1) {
    [samplers[index] release];
    samplers[index] = nil;
  }
  [queue_metal release];
  queue_metal = nil;
  device_metal = nil;
}

uint64_t gpu_ray_models_create(uint64_t vertices, uint64_t indices, uint64_t stride, uint64_t meshes) {
  id<MTLBuffer> vertex_buffer = buffer_known(vertices);
  id<MTLBuffer> index_buffer = buffer_known(indices);
  if (vertex_buffer == nil || index_buffer == nil) {
    return 0;
  }
  Models *models = calloc(1, sizeof(Models));
  models->stride = stride;
  models->count = meshes;
  models->vertices = [vertex_buffer retain];
  models->indices = [index_buffer retain];
  models->meshes = calloc(meshes, sizeof(Mesh));
  models->structures = calloc(meshes, sizeof(id));
  return (uint64_t)(uintptr_t)models;
}

void gpu_ray_models_set_mesh(uint64_t handle, uint64_t index, uint32_t first_index, uint32_t index_count, uint32_t first_vertex, bool solid) {
  Models *models = (Models *)(uintptr_t)handle;
  models->meshes[index] = (Mesh){first_index, index_count, first_vertex, solid};
}

void gpu_ray_models_release(uint64_t handle) {
  Models *models = (Models *)(uintptr_t)handle;
  if (models == NULL) {
    return;
  }
  for (size_t index = 0; index < models->count; index += 1) {
    [models->structures[index] release];
  }
  [models->vertices release];
  [models->indices release];
  free(models->structures);
  free(models->meshes);
  free(models);
}

static void fault(const char *text, NSError *error) {
  gpu_fault_add(text, error == nil ? "" : [[error localizedDescription] UTF8String]);
}

static void samplers_create(void) {
  if (samplers[FILTER_NEAREST] != nil) {
    return;
  }
  for (uint32_t filter = 0; filter < FILTERS; filter += 1) {
    MTLSamplerDescriptor *descriptor = [[MTLSamplerDescriptor alloc] init];
    if (filter != FILTER_NEAREST) {
      descriptor.minFilter = MTLSamplerMinMagFilterLinear;
      descriptor.magFilter = MTLSamplerMinMagFilterLinear;
    }
    if (filter == FILTER_REPEAT) {
      descriptor.sAddressMode = MTLSamplerAddressModeRepeat;
      descriptor.tAddressMode = MTLSamplerAddressModeRepeat;
    }
    descriptor.mipFilter = MTLSamplerMipFilterNearest;
    samplers[filter] = [device_metal newSamplerStateWithDescriptor:descriptor];
    [descriptor release];
  }
}

static bool is_name(const char *found, const char *name) {
  size_t length = strlen(name);
  return strncmp(found, name, length) == 0 && found[length] == '_';
}

static bool binding_place(Pipeline *pipeline, const char *name, MTLBindingType type, int index) {
  for (size_t buffer = 0; buffer < BUFFERS; buffer += 1) {
    if (type != MTLBindingTypeTexture && is_name(name, buffer_names[buffer])) {
      pipeline->buffers[buffer] = index;
      return true;
    }
  }
  if (is_name(name, "output")) {
    pipeline->output = index;
    return true;
  }
  for (size_t slot = 0; slot < pipeline->count; slot += 1) {
    if (is_name(name, pipeline->bound[slot].name)) {
      if (type == MTLBindingTypeSampler) {
        pipeline->bound[slot].sampler = index;
      } else {
        pipeline->bound[slot].texture = index;
      }
      return true;
    }
  }
  return false;
}

static bool pipeline_bind(Pipeline *pipeline, MTLComputePipelineReflection *reflection) {
  NSArray<id<MTLBinding>> *bindings = [reflection bindings];
  if ([bindings count] == 0) {
    fault("Metal does not tell what a shader for rays reads", nil);
    return false;
  }
  for (id<MTLBinding> binding in bindings) {
    const char *name = [[binding name] UTF8String];
    if (!binding_place(pipeline, name, [binding type], (int)[binding index])) {
      gpu_fault_add("A shader for rays needs a thing that has no value", name);
      return false;
    }
  }
  return true;
}

static void pipeline_names(Pipeline *pipeline, const uint8_t *names, size_t bytes, const uint32_t *filters, size_t count) {
  size_t at = 0;
  pipeline->count = count < MAX_BOUND ? count : MAX_BOUND;
  for (size_t slot = 0; slot < pipeline->count; slot += 1) {
    Bound *bound = &pipeline->bound[slot];
    size_t length = 0;
    while (at < bytes && names[at] != '\n') {
      if (length + 1 < NAME_LIMIT) {
        bound->name[length++] = (char)names[at];
      }
      at += 1;
    }
    at += 1;
    bound->texture = NOT_BOUND;
    bound->sampler = NOT_BOUND;
    bound->filter = filters[slot];
  }
}

uint64_t gpu_ray_pipeline_create(const uint8_t *code, size_t code_bytes, const uint8_t *names, size_t names_bytes, const uint32_t *filters,
                                 size_t count) {
  Pipeline *pipeline = NULL;
  @autoreleasepool {
    samplers_create();
    NSString *source = [[[NSString alloc] initWithBytes:code length:code_bytes encoding:NSUTF8StringEncoding] autorelease];
    NSError *error = nil;
    id<MTLLibrary> library = [[device_metal newLibraryWithSource:source options:nil error:&error] autorelease];
    if (library == nil) {
      fault("Metal cannot compile a shader for rays", error);
      return 0;
    }
    id<MTLFunction> function = [[library newFunctionWithName:@"compute_main"] autorelease];
    if (function == nil) {
      fault("A shader for rays has no entry point", nil);
      return 0;
    }
    MTLComputePipelineReflection *reflection = nil;
    error = nil;
    id<MTLComputePipelineState> state = [device_metal newComputePipelineStateWithFunction:function
                                                                                  options:MTLPipelineOptionBindingInfo
                                                                               reflection:&reflection
                                                                                    error:&error];
    if (state == nil) {
      fault("Metal cannot create a pipeline for rays", error);
      return 0;
    }
    pipeline = calloc(1, sizeof(Pipeline));
    pipeline->state = state;
    pipeline->output = NOT_BOUND;
    for (size_t buffer = 0; buffer < BUFFERS; buffer += 1) {
      pipeline->buffers[buffer] = NOT_BOUND;
    }
    pipeline_names(pipeline, names, names_bytes, filters, count);
    if (!pipeline_bind(pipeline, reflection)) {
      gpu_ray_pipeline_release((uint64_t)(uintptr_t)pipeline);
      pipeline = NULL;
    }
  }
  return (uint64_t)(uintptr_t)pipeline;
}

void gpu_ray_pipeline_release(uint64_t handle) {
  Pipeline *pipeline = (Pipeline *)(uintptr_t)handle;
  if (pipeline == NULL) {
    return;
  }
  [pipeline->state release];
  free(pipeline);
}

static void scene_next(void) {
  top = nil;
  things_buffer = nil;
  positions_buffer = nil;
  scratch_buffer = nil;
  if (used == nil) {
    used = [[NSMutableArray alloc] init];
    build_structures = [[NSMutableArray alloc] init];
    build_descriptors = [[NSMutableArray alloc] init];
  }
  [used removeAllObjects];
  [build_structures removeAllObjects];
  [build_descriptors removeAllObjects];
  scratch_bytes = 0;
  generation = (generation + 1) % GENERATIONS;
  if (owned[generation] == nil) {
    owned[generation] = [[NSMutableArray alloc] init];
  }
  [owned[generation] removeAllObjects];
}

static id scene_own(id object) {
  if (object != nil) {
    [owned[generation] addObject:object];
    [object release];
  }
  return object;
}

void gpu_ray_scene_release(void) {
  for (size_t index = 0; index < GENERATIONS; index += 1) {
    [owned[index] release];
    owned[index] = nil;
  }
  [used release];
  [build_structures release];
  [build_descriptors release];
  free(build_offsets);
  used = nil;
  build_structures = nil;
  build_descriptors = nil;
  build_offsets = NULL;
  build_room = 0;
  top = nil;
  things_buffer = nil;
  positions_buffer = nil;
  scratch_buffer = nil;
}

static MTLAccelerationStructureDescriptor *mesh_descriptor(Models *models, size_t index, id<MTLBuffer> bent, size_t place) {
  Mesh mesh = models->meshes[index];
  MTLAccelerationStructureTriangleGeometryDescriptor *shape = [MTLAccelerationStructureTriangleGeometryDescriptor descriptor];
  if (bent != nil) {
    shape.vertexBuffer = bent;
    shape.vertexBufferOffset = place * POSITION_BYTES;
    shape.vertexStride = POSITION_BYTES;
  } else {
    shape.vertexBuffer = models->vertices;
    shape.vertexBufferOffset = mesh.first_vertex * models->stride;
    shape.vertexStride = models->stride;
  }
  shape.vertexFormat = MTLAttributeFormatFloat3;
  shape.indexBuffer = models->indices;
  shape.indexBufferOffset = (NSUInteger)mesh.first_index * 4;
  shape.indexType = MTLIndexTypeUInt32;
  shape.triangleCount = mesh.index_count / 3;
  shape.opaque = mesh.solid;
  MTLPrimitiveAccelerationStructureDescriptor *descriptor = [MTLPrimitiveAccelerationStructureDescriptor descriptor];
  descriptor.geometryDescriptors = @[shape];
  if (bent != nil) {
    descriptor.usage = MTLAccelerationStructureUsagePreferFastBuild;
  }
  return descriptor;
}

static id<MTLAccelerationStructure> structure_create(MTLAccelerationStructureDescriptor *descriptor) {
  MTLAccelerationStructureSizes sizes = [device_metal accelerationStructureSizesWithDescriptor:descriptor];
  id<MTLAccelerationStructure> structure = [device_metal newAccelerationStructureWithSize:sizes.accelerationStructureSize];
  if (structure == nil) {
    fault("Metal has no memory for the shapes of the rays", nil);
    return nil;
  }
  size_t index = [build_structures count];
  if (index == build_room) {
    build_room = build_room == 0 ? 64 : build_room * 2;
    build_offsets = realloc(build_offsets, build_room * sizeof(size_t));
  }
  build_offsets[index] = scratch_bytes;
  [build_structures addObject:structure];
  [build_descriptors addObject:descriptor];
  scratch_bytes += (sizes.buildScratchBufferSize + SCRATCH_ALIGNMENT - 1) / SCRATCH_ALIGNMENT * SCRATCH_ALIGNMENT;
  scratch_bytes = MAX(scratch_bytes, SCRATCH_ALIGNMENT);
  return structure;
}

static bool instances_fill(Models *models, const uint32_t *things, const uint32_t *meshes, size_t count, uint32_t *places,
                           MTLAccelerationStructureUserIDInstanceDescriptor *instances) {
  for (size_t index = 0; index < count; index += 1) {
    const uint32_t *thing = things + index * THING_WORDS;
    uint32_t mesh = meshes[index];
    uint32_t place = places[mesh];
    uint32_t bent = thing[19];
    float rows[3][4];
    memcpy(rows, thing, sizeof(rows));
    if (bent > 0) {
      id<MTLAccelerationStructure> structure = scene_own(structure_create(mesh_descriptor(models, mesh, positions_buffer, thing[18])));
      if (structure == nil) {
        return false;
      }
      bent_longest = MAX(bent_longest, bent);
      [used addObject:structure];
      place = (uint32_t)[used count];
      memset(rows, 0, sizeof(rows));
      rows[0][0] = rows[1][1] = rows[2][2] = 1.0f;
    } else if (place == 0) {
      if (models->structures[mesh] == nil) {
        models->structures[mesh] = structure_create(mesh_descriptor(models, mesh, nil, 0));
        if (models->structures[mesh] == nil) {
          return false;
        }
      }
      [used addObject:models->structures[mesh]];
      place = (uint32_t)[used count];
      places[mesh] = place;
    }
    instances[index].mask = 1;
    instances[index].accelerationStructureIndex = place - 1;
    instances[index].userID = (uint32_t)index;
    instances[index].options = MTLAccelerationStructureInstanceOptionDisableTriangleCulling;
    for (size_t column = 0; column < 4; column += 1) {
      for (size_t row = 0; row < 3; row += 1) {
        instances[index].transformationMatrix.columns[column].elements[row] = rows[row][column];
      }
    }
  }
  return true;
}

bool gpu_ray_scene_prepare(uint64_t handle, const uint32_t *things, size_t words, const uint32_t *meshes, size_t count, uint64_t bent,
                           uint64_t vertices) {
  Models *models = (Models *)(uintptr_t)handle;
  bool ready = false;
  scene_next();
  bent_count = bent;
  bent_longest = 0;
  if (count == 0) {
    return false;
  }
  @autoreleasepool {
    things_buffer = scene_own([device_metal newBufferWithBytes:things length:words * 4 options:0]);
    if (bent > 0) {
      positions_buffer = scene_own([device_metal newBufferWithLength:vertices * POSITION_BYTES options:MTLResourceStorageModePrivate]);
    }
    uint32_t *places = calloc(models->count, sizeof(uint32_t));
    MTLAccelerationStructureUserIDInstanceDescriptor *instances = calloc(count, sizeof(*instances));
    if (instances_fill(models, things, meshes, count, places, instances)) {
      MTLInstanceAccelerationStructureDescriptor *descriptor = [MTLInstanceAccelerationStructureDescriptor descriptor];
      descriptor.instanceDescriptorBuffer = scene_own([device_metal newBufferWithBytes:instances length:count * sizeof(*instances) options:0]);
      descriptor.instanceDescriptorType = MTLAccelerationStructureInstanceDescriptorTypeUserID;
      descriptor.instanceDescriptorStride = sizeof(*instances);
      descriptor.instanceCount = count;
      descriptor.instancedAccelerationStructures = [NSArray arrayWithArray:used];
      top = scene_own(structure_create(descriptor));
      ready = top != nil;
    }
    if (ready) {
      scratch_buffer = scene_own([device_metal newBufferWithLength:scratch_bytes options:MTLResourceStorageModePrivate]);
    }
    free(places);
    free(instances);
  }
  return ready;
}

static void work_commit(id<MTLCommandBuffer> buffer, uint32_t set, uint32_t work) {
  gpu_rays_collect();
  if (work_count < MAX_WORKS) {
    works[work_count] = (Work){[buffer retain], set, work};
    work_count += 1;
  }
  [buffer commit];
}

static void buffers_bind(id<MTLComputeCommandEncoder> encoder, Pipeline *pipeline, id<MTLBuffer> const buffers[BUFFERS]) {
  for (size_t index = 0; index < BUFFERS; index += 1) {
    if (buffers[index] != nil && pipeline->buffers[index] != NOT_BOUND) {
      [encoder setBuffer:buffers[index] offset:0 atIndex:pipeline->buffers[index]];
    }
  }
}

static void resources_use(id encoder) {
  for (id<MTLAccelerationStructure> structure in used) {
    [encoder useResource:structure usage:MTLResourceUsageRead];
  }
}

static void structures_build(id<MTLCommandBuffer> buffer, size_t first, size_t last, bool above) {
  if (first == last) {
    return;
  }
  id<MTLAccelerationStructureCommandEncoder> encoder = [buffer accelerationStructureCommandEncoder];
  if (above) {
    resources_use(encoder);
  }
  for (size_t index = first; index < last; index += 1) {
    [encoder buildAccelerationStructure:build_structures[index]
                             descriptor:build_descriptors[index]
                          scratchBuffer:scratch_buffer
                    scratchBufferOffset:build_offsets[index]];
  }
  [encoder endEncoding];
}

void gpu_ray_scene_build(uint64_t handle, uint64_t bend, const uint32_t *frame, size_t words, uint32_t set, uint32_t work) {
  Models *models = (Models *)(uintptr_t)handle;
  Pipeline *pipeline = (Pipeline *)(uintptr_t)bend;
  @autoreleasepool {
    id<MTLCommandBuffer> buffer = [queue_metal commandBuffer];
    if (bent_count > 0) {
      id<MTLBuffer> frame_buffer = [[device_metal newBufferWithBytes:frame length:words * 4 options:0] autorelease];
      id<MTLComputeCommandEncoder> encoder = [buffer computeCommandEncoder];
      [encoder setComputePipelineState:pipeline->state];
      id<MTLBuffer> const buffers[BUFFERS] = {frame_buffer, nil, things_buffer, models->vertices, models->indices, positions_buffer};
      buffers_bind(encoder, pipeline, buffers);
      [encoder dispatchThreads:MTLSizeMake(bent_longest, bent_count, 1) threadsPerThreadgroup:MTLSizeMake(RAY_GROUP, RAY_GROUP, 1)];
      [encoder endEncoding];
    }
    size_t last = [build_structures count] - 1;
    structures_build(buffer, 0, last, false);
    structures_build(buffer, last, last + 1, true);
    work_commit(buffer, set, work);
  }
}

static id<MTLTexture> metal_texture(uint64_t handle) {
  return (id<MTLTexture>)wgpuTextureGetNativeMetalTexture((WGPUTexture)(uintptr_t)handle);
}

void gpu_ray_dispatch(uint64_t handle, uint64_t models_handle, const uint32_t *frame, size_t words, const uint64_t *textures, size_t count,
                      uint64_t output, uint32_t width, uint32_t height, uint32_t set, uint32_t work) {
  Pipeline *pipeline = (Pipeline *)(uintptr_t)handle;
  Models *models = (Models *)(uintptr_t)models_handle;
  if (count != pipeline->count) {
    gpu_fault_add("A shader for rays reads another number of textures", "");
    return;
  }
  @autoreleasepool {
    id<MTLCommandBuffer> buffer = [queue_metal commandBuffer];
    id<MTLBuffer> frame_buffer = [[device_metal newBufferWithBytes:frame length:words * 4 options:0] autorelease];
    id<MTLComputeCommandEncoder> encoder = [buffer computeCommandEncoder];
    [encoder setComputePipelineState:pipeline->state];
    id<MTLBuffer> const buffers[BUFFERS] = {frame_buffer, nil, things_buffer, models->vertices, models->indices, nil};
    buffers_bind(encoder, pipeline, buffers);
    if (pipeline->buffers[BUFFER_SCENE] != NOT_BOUND) {
      [encoder setAccelerationStructure:top atBufferIndex:pipeline->buffers[BUFFER_SCENE]];
      resources_use(encoder);
    }
    for (size_t slot = 0; slot < count; slot += 1) {
      Bound *bound = &pipeline->bound[slot];
      if (bound->texture != NOT_BOUND) {
        [encoder setTexture:metal_texture(textures[slot]) atIndex:bound->texture];
      }
      if (bound->sampler != NOT_BOUND) {
        [encoder setSamplerState:samplers[bound->filter] atIndex:bound->sampler];
      }
    }
    [encoder setTexture:metal_texture(output) atIndex:pipeline->output];
    [encoder dispatchThreads:MTLSizeMake(width, height, 1) threadsPerThreadgroup:MTLSizeMake(RAY_GROUP, RAY_GROUP, 1)];
    [encoder endEncoding];
    work_commit(buffer, set, work);
  }
}

bool gpu_ray_timing(uint32_t set, uint32_t work, double *times, size_t count) {
  for (size_t index = 0; index < work_count; index += 1) {
    if (works[index].set == set && works[index].work == work && [works[index].buffer status] == MTLCommandBufferStatusCompleted && count >= 2) {
      times[0] = [works[index].buffer GPUStartTime];
      times[1] = [works[index].buffer GPUEndTime];
      return true;
    }
  }
  return false;
}

void gpu_ray_timings_end(uint32_t set) {
  for (size_t index = 0; index < work_count; index += 1) {
    if (works[index].set == set) {
      works[index].set = NO_SET;
    }
  }
}

void gpu_rays_collect(void) {
  size_t kept = 0;
  for (size_t index = 0; index < work_count; index += 1) {
    Work work = works[index];
    if (work.set != NO_SET || [work.buffer status] < MTLCommandBufferStatusCompleted) {
      works[kept++] = work;
      continue;
    }
    if ([work.buffer status] == MTLCommandBufferStatusError) {
      fault("Metal stopped the work for the rays", [work.buffer error]);
    }
    [work.buffer release];
  }
  work_count = kept;
}
