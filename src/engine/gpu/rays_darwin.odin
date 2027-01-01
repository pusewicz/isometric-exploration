package gpu

import "core:log"
import "core:slice"
import "core:strings"
import NS "core:sys/darwin/Foundation"
import ObjC "core:sys/darwin/ObjectiveC"
import MTL "vendor:darwin/Metal"
import sdl "vendor:sdl3"
import "webgpu:wgpu"

@(private = "file")
RAY_GROUP :: 8
@(private = "file")
RAY_ENTRY :: "compute_main"
@(private = "file")
SCRATCH_ALIGNMENT :: 256
@(private = "file")
MAX_WORKS :: 32
@(private = "file")
GENERATIONS :: 4
@(private = "file")
POSITION_BYTES :: size_of([3]f32)
@(private = "file")
NOT_BOUND :: -1
@(private = "file")
QUEUE_SELECTOR :: "newCommandQueueWithMaxCommandBufferCount:"
@(private = "file")
BUFFER_SELECTOR :: "newBufferWithLength:options:"

@(private = "file")
Queue_Create :: #type proc "c" (
  device: ObjC.id,
  selector: ObjC.SEL,
  count: NS.UInteger,
) -> ^MTL.CommandQueue

@(private = "file")
Buffer_Create :: #type proc "c" (
  device: ObjC.id,
  selector: ObjC.SEL,
  length: NS.UInteger,
  options: MTL.ResourceOptions,
) -> ^MTL.Buffer

@(private = "file")
Watch :: struct {
  method: ObjC.Method,
  create: ObjC.IMP,
}

@(private = "file")
Bound :: struct {
  texture: int,
  sampler: int,
  filter:  Ray_Filter,
}

@(private = "file")
Ray_Buffer :: enum {
  Frame,
  Scene,
  Things,
  Vertices,
  Indices,
  Output,
}

@(private = "file", rodata)
RAY_BUFFER_NAMES := [Ray_Buffer]string {
  .Frame    = "frame",
  .Scene    = "scene",
  .Things   = "things",
  .Vertices = "vertices",
  .Indices  = "indices",
  .Output   = "output",
}

Ray_Models :: struct {
  vertices:   ^MTL.Buffer,
  indices:    ^MTL.Buffer,
  stride:     int,
  meshes:     []Ray_Mesh,
  structures: []^MTL.AccelerationStructure,
}

Ray_Scene :: struct {
  top:     ^MTL.AccelerationStructure,
  things:  ^MTL.Buffer,
  used:    [dynamic]^MTL.AccelerationStructure,
  owned:   [GENERATIONS][dynamic]^NS.Object,
  current: int,
}

Ray_Pipeline :: struct {
  state:   ^MTL.ComputePipelineState,
  buffers: [Ray_Buffer]int,
  bound:   [MAX_SLOTS]Bound,
  count:   int,
  output:  int,
}

@(private = "file")
Ray_Work :: struct {
  name:   string,
  buffer: ^MTL.CommandBuffer,
  set:    ^Timing_Set,
  place:  int,
}

@(private = "file")
Rays :: struct {
  samplers: [Ray_Filter]^MTL.SamplerState,
  works:    [dynamic; MAX_WORKS]Ray_Work,
  queue:    ^MTL.CommandQueue,
  created:  ^MTL.Buffer,
  watch:    Watch,
}

@(private = "file")
rays: Rays

@(private = "file")
@(default_calling_convention = "c")
foreign _ {
  wgpuTextureGetNativeMetalTexture :: proc(texture: wgpu.Texture) -> rawptr ---
}

@(private = "file")
metal_device :: proc() -> ^MTL.Device {
  return (^MTL.Device)(wgpu.DeviceGetNativeMetalDevice(graphics.device))
}

@(private = "file")
metal_commands :: proc() -> ^MTL.CommandBuffer {
  return rays.queue->commandBuffer()
}

rays_supported :: proc() -> bool {
  device := metal_device()
  if device == nil || !device->supportsRaytracing() || !device->supportsFamily(.Apple9) {
    return false
  }
  if rays.queue == nil {
    log.warn("The rays are off, because the queue of the graphics card is unknown")
  }
  return rays.queue != nil
}

@(private = "file")
watch_start :: proc(device: ^MTL.Device, selector: cstring, seen: ObjC.IMP) {
  class := ObjC.object_getClass(ObjC.id(device))
  method := ObjC.class_getInstanceMethod(class, ObjC.sel_registerName(selector))
  if method != nil {
    rays.watch = {method, ObjC.method_getImplementation(method)}
    ObjC.method_setImplementation(method, seen)
  }
}

@(private = "file")
watch_end :: proc() {
  if rays.watch.method != nil {
    ObjC.method_setImplementation(rays.watch.method, rays.watch.create)
    rays.watch = {}
  }
}

@(private)
rays_queue_watch :: proc() {
  device := MTL.CreateSystemDefaultDevice()
  if device != nil {
    watch_start(device, QUEUE_SELECTOR, ObjC.IMP(queue_create))
    device->release()
  }
}

@(private)
rays_queue_found :: proc() {
  watch_end()
}

@(private)
rays_queue_release :: proc() {
  if rays.queue != nil {
    rays.queue->release()
    rays.queue = nil
  }
}

@(private = "file")
queue_create :: proc "c" (
  device: ObjC.id,
  selector: ObjC.SEL,
  count: NS.UInteger,
) -> ^MTL.CommandQueue {
  queue := Queue_Create(rays.watch.create)(device, selector, count)
  if queue != nil && rays.queue == nil {
    rays.queue = queue->retain()
  }
  return queue
}

@(private = "file")
buffer_create :: proc "c" (
  device: ObjC.id,
  selector: ObjC.SEL,
  length: NS.UInteger,
  options: MTL.ResourceOptions,
) -> ^MTL.Buffer {
  rays.created = Buffer_Create(rays.watch.create)(device, selector, length, options)
  return rays.created
}

ray_buffer_create :: proc(
  device: ^sdl.GPUDevice,
  info: sdl.GPUBufferCreateInfo,
) -> ^sdl.GPUBuffer {
  rays.created = nil
  watch_start(metal_device(), BUFFER_SELECTOR, ObjC.IMP(buffer_create))
  handle := CreateBuffer(device, info)
  watch_end()
  if handle != nil {
    (^Buffer)(handle).metal = rays.created
  }
  return handle
}

ray_models_create :: proc(vertices, indices: ^sdl.GPUBuffer, stride, meshes: int) -> ^Ray_Models {
  vertex_buffer := (^MTL.Buffer)((^Buffer)(vertices).metal)
  index_buffer := (^MTL.Buffer)((^Buffer)(indices).metal)
  if vertex_buffer == nil || index_buffer == nil {
    log.warn("The rays are off, because the memory of the models is unknown")
    return nil
  }
  models := new(Ray_Models)
  models.stride = stride
  models.vertices = vertex_buffer->retain()
  models.indices = index_buffer->retain()
  models.meshes = make([]Ray_Mesh, meshes)
  models.structures = make([]^MTL.AccelerationStructure, meshes)
  return models
}

ray_models_set_mesh :: proc(models: ^Ray_Models, index: int, mesh: Ray_Mesh) {
  models.meshes[index] = mesh
}

ray_models_destroy :: proc(models: ^Ray_Models) {
  if models == nil {
    return
  }
  for structure in models.structures {
    if structure != nil {
      structure->release()
    }
  }
  models.vertices->release()
  models.indices->release()
  delete(models.structures)
  delete(models.meshes)
  free(models)
}

ray_scene_create :: proc() -> ^Ray_Scene {
  return new(Ray_Scene)
}

ray_scene_destroy :: proc(scene: ^Ray_Scene) {
  if scene == nil {
    return
  }
  for _ in 0 ..< GENERATIONS {
    scene_next(scene)
  }
  for list in scene.owned {
    delete(list)
  }
  delete(scene.used)
  free(scene)
}

@(private = "file")
scene_next :: proc(scene: ^Ray_Scene) {
  scene.top = nil
  scene.things = nil
  clear(&scene.used)
  scene.current = (scene.current + 1) % GENERATIONS
  oldest := &scene.owned[scene.current]
  for object in oldest {
    object->release()
  }
  clear(oldest)
}

@(private = "file")
scene_own :: proc(scene: ^Ray_Scene, object: ^$T) {
  if object != nil {
    append(&scene.owned[scene.current], (^NS.Object)(object))
  }
}

@(private = "file")
buffer_from :: proc(device: ^MTL.Device, bytes: []u8) -> ^MTL.Buffer {
  return device->newBufferWithBytes(raw_data(bytes), NS.UInteger(len(bytes)), {})
}

@(private = "file")
Build :: struct {
  structure:  ^MTL.AccelerationStructure,
  descriptor: ^MTL.AccelerationStructureDescriptor,
  offset:     int,
}

ray_scene_build :: proc(
  handle: ^sdl.GPUCommandBuffer,
  scene: ^Ray_Scene,
  info: Ray_Build,
) -> bool {
  NS.scoped_autoreleasepool()
  commands := (^Commands)(handle)
  device := metal_device()
  models := info.models
  scene_next(scene)
  if len(info.things) == 0 {
    return false
  }
  scene.things = buffer_from(device, info.data)
  scene_own(scene, scene.things)
  positions: ^MTL.Buffer
  if info.bent > 0 {
    length := NS.UInteger(info.vertices * POSITION_BYTES)
    positions = device->newBufferWithLength(length, {.StorageModePrivate})
    scene_own(scene, positions)
  }
  builds := make([dynamic]Build, context.temp_allocator)
  scratch := 0
  places := make([]u32, len(models.meshes), context.temp_allocator)
  instances := make(
    []MTL.AccelerationStructureUserIDInstanceDescriptor,
    len(info.things),
    context.temp_allocator,
  )
  for &thing, index in info.things {
    place := places[thing.mesh]
    rows := thing.rows
    if thing.bent > 0 {
      descriptor := mesh_descriptor(models, int(thing.mesh), positions, thing.place)
      structure := structure_create(device, &builds, &scratch, descriptor)
      if structure == nil {
        return false
      }
      scene_own(scene, structure)
      append(&scene.used, structure)
      place = u32(len(scene.used))
      rows = {{1, 0, 0, 0}, {0, 1, 0, 0}, {0, 0, 1, 0}}
    } else if place == 0 {
      structure := models.structures[thing.mesh]
      if structure == nil {
        descriptor := mesh_descriptor(models, int(thing.mesh))
        structure = structure_create(device, &builds, &scratch, descriptor)
        if structure == nil {
          return false
        }
        models.structures[thing.mesh] = structure
      }
      append(&scene.used, structure)
      place = u32(len(scene.used))
      places[thing.mesh] = place
    }
    instance := &instances[index]
    instance.mask = thing.mask
    instance.accelerationStructureIndex = place - 1
    instance.userID = u32(index)
    instance.options = {.DisableTriangleCulling}
    columns := (^[4][3]f32)(&instance.transformationMatrix)
    for column in 0 ..< 4 {
      for row in 0 ..< 3 {
        columns[column][row] = rows[row][column]
      }
    }
  }
  bytes := slice.to_bytes(instances)
  instance_buffer := buffer_from(device, bytes)
  defer instance_buffer->release()
  descriptor := MTL.InstanceAccelerationStructureDescriptor.descriptor()
  descriptor->setInstanceDescriptorBuffer(instance_buffer)
  descriptor->setInstanceDescriptorType(.UserID)
  descriptor->setInstanceDescriptorStride(
    size_of(MTL.AccelerationStructureUserIDInstanceDescriptor),
  )
  descriptor->setInstanceCount(NS.UInteger(len(instances)))
  descriptor->setInstancedAccelerationStructures(
    NS.Array.arrayWithObjects((^NS.id)(raw_data(scene.used)), NS.UInteger(len(scene.used))),
  )
  below := len(builds)
  scene.top = structure_create(device, &builds, &scratch, descriptor)
  if scene.top == nil {
    return false
  }
  scene_own(scene, scene.top)
  scratch_buffer := device->newBufferWithLength(NS.UInteger(scratch), {.StorageModePrivate})
  defer scratch_buffer->release()

  commands_split(commands)
  work := metal_commands()
  if info.bent > 0 {
    bend_encode(work, scene, info, positions)
  }
  if below > 0 {
    encoder := work->accelerationStructureCommandEncoder()
    for build in builds[:below] {
      encoder->buildAccelerationStructure(
        build.structure,
        build.descriptor,
        scratch_buffer,
        NS.UInteger(build.offset),
      )
    }
    encoder->endEncoding()
  }
  encoder := work->accelerationStructureCommandEncoder()
  encoder->useResources(slice.reinterpret([]^MTL.Resource, scene.used[:]), {.Read})
  last := builds[below]
  encoder->buildAccelerationStructure(
    last.structure,
    last.descriptor,
    scratch_buffer,
    NS.UInteger(last.offset),
  )
  encoder->endEncoding()
  work_commit(commands, work)
  return true
}

@(private = "file")
bend_encode :: proc(
  work: ^MTL.CommandBuffer,
  scene: ^Ray_Scene,
  info: Ray_Build,
  positions: ^MTL.Buffer,
) {
  frame := buffer_from(metal_device(), info.frame)
  defer frame->release()
  longest := 0
  for thing in info.things[:info.bent] {
    longest = max(longest, thing.bent)
  }
  encoder := work->computeCommandEncoder()
  encoder->setComputePipelineState(info.bend.state)
  buffers_bind(
    encoder,
    info.bend,
    {
      .Frame = frame,
      .Scene = nil,
      .Things = scene.things,
      .Vertices = info.models.vertices,
      .Indices = info.models.indices,
      .Output = positions,
    },
  )
  encoder->dispatchThreads(
    {NS.UInteger(longest), NS.UInteger(info.bent), 1},
    {RAY_GROUP, RAY_GROUP, 1},
  )
  encoder->endEncoding()
}

@(private = "file")
buffers_bind :: proc(
  encoder: ^MTL.ComputeCommandEncoder,
  pipeline: ^Ray_Pipeline,
  buffers: [Ray_Buffer]^MTL.Buffer,
) {
  for buffer, name in buffers {
    if buffer != nil && pipeline.buffers[name] != NOT_BOUND {
      encoder->setBuffer(buffer, 0, NS.UInteger(pipeline.buffers[name]))
    }
  }
}

@(private = "file")
mesh_descriptor :: proc(
  models: ^Ray_Models,
  index: int,
  bent: ^MTL.Buffer = nil,
  place := 0,
) -> ^MTL.AccelerationStructureDescriptor {
  mesh := models.meshes[index]
  shape := MTL.AccelerationStructureTriangleGeometryDescriptor.descriptor()
  if bent != nil {
    shape->setVertexBuffer(bent)
    shape->setVertexBufferOffset(NS.UInteger(place * POSITION_BYTES))
    shape->setVertexStride(POSITION_BYTES)
  } else {
    shape->setVertexBuffer(models.vertices)
    shape->setVertexBufferOffset(NS.UInteger(int(mesh.first_vertex) * models.stride))
    shape->setVertexStride(NS.UInteger(models.stride))
  }
  shape->setVertexFormat(.Float3)
  shape->setIndexBuffer(models.indices)
  shape->setIndexBufferOffset(NS.UInteger(mesh.first_index * size_of(u32)))
  shape->setIndexType(.UInt32)
  shape->setTriangleCount(NS.UInteger(mesh.index_count / 3))
  shape->setOpaque(mesh.solid)
  descriptor := MTL.PrimitiveAccelerationStructureDescriptor.descriptor()
  object := NS.id(shape)
  descriptor->setGeometryDescriptors(NS.Array.arrayWithObjects(&object, 1))
  if bent != nil {
    descriptor->setUsage({.PreferFastBuild})
  }
  return descriptor
}

@(private = "file")
structure_create :: proc(
  device: ^MTL.Device,
  builds: ^[dynamic]Build,
  scratch: ^int,
  descriptor: ^MTL.AccelerationStructureDescriptor,
) -> ^MTL.AccelerationStructure {
  sizes := device->accelerationStructureSizesWithDescriptor(descriptor)
  structure := device->newAccelerationStructureWithSize(sizes.accelerationStructureSize)
  if structure == nil {
    graphics.errors += 1
    log.error("Metal has no memory for the shapes of the rays")
    return nil
  }
  append(builds, Build{structure, descriptor, scratch^})
  size := int(sizes.buildScratchBufferSize)
  scratch^ += (size + SCRATCH_ALIGNMENT - 1) / SCRATCH_ALIGNMENT * SCRATCH_ALIGNMENT
  scratch^ = max(scratch^, SCRATCH_ALIGNMENT)
  return structure
}

ray_pipeline_create :: proc(code: []u8, names: []Ray_Name) -> ^Ray_Pipeline {
  NS.scoped_autoreleasepool()
  device := metal_device()
  samplers_create(device)
  text := strings.clone_to_cstring(string(code), context.temp_allocator)
  source := NS.String.alloc()->initWithUTF8String(text)
  defer source->release()
  library, fault := device->newLibraryWithSource(source, nil)
  if library == nil {
    log_fault("Metal cannot compile a shader for rays", fault)
    return nil
  }
  defer library->release()
  function := library->newFunctionWithName(NS.AT(RAY_ENTRY))
  if function == nil {
    log.error("A shader for rays has no entry point")
    return nil
  }
  defer function->release()
  reflection: ^MTL.ComputePipelineReflection
  problem: ^NS.Error
  state := device->newComputePipelineStateWithFunction_options_reflection_error(
    function,
    {.BindingInfo},
    &reflection,
    &problem,
  )
  if state == nil {
    log_fault("Metal cannot create a pipeline for rays", problem)
    return nil
  }
  pipeline := new(Ray_Pipeline)
  pipeline.state = state
  if !pipeline_bind(pipeline, reflection, names) {
    ray_pipeline_destroy(pipeline)
    return nil
  }
  return pipeline
}

@(private = "file")
log_fault :: proc(text: string, fault: ^NS.Error) {
  graphics.errors += 1
  detail := cstring("")
  if fault != nil {
    detail = fault->localizedDescription()->UTF8String()
  }
  log.errorf("%s: %s", text, detail)
}

@(private = "file")
pipeline_bind :: proc(
  pipeline: ^Ray_Pipeline,
  reflection: ^MTL.ComputePipelineReflection,
  names: []Ray_Name,
) -> bool {
  assert(len(names) <= MAX_SLOTS, "MAX_SLOTS is too small")
  pipeline.count = len(names)
  pipeline.output = NOT_BOUND
  for &place in pipeline.buffers {
    place = NOT_BOUND
  }
  for &bound, slot in pipeline.bound {
    bound = {NOT_BOUND, NOT_BOUND, names[slot].filter if slot < len(names) else .Nearest}
  }
  bindings := reflection->bindings()
  if bindings->count() == 0 {
    graphics.errors += 1
    log.error("Metal does not tell what a shader for rays reads")
    return false
  }
  for position in 0 ..< bindings->count() {
    binding := (^MTL.Binding)(bindings->objectAtIndex(position))
    name := string(binding->name()->UTF8String())
    if !binding_place(pipeline, names, name, binding->type(), int(binding->index())) {
      graphics.errors += 1
      log.errorf("A shader for rays needs %s, which has no value", name)
      return false
    }
  }
  return true
}

@(private = "file")
binding_place :: proc(
  pipeline: ^Ray_Pipeline,
  names: []Ray_Name,
  name: string,
  type: MTL.BindingType,
  index: int,
) -> bool {
  for buffer_name, buffer in RAY_BUFFER_NAMES {
    if type != .Texture && is_name(name, buffer_name) {
      pipeline.buffers[buffer] = index
      return true
    }
  }
  if is_name(name, "output") {
    pipeline.output = index
    return true
  }
  for known, slot in names {
    if is_name(name, known.name) {
      if type == .Sampler {
        pipeline.bound[slot].sampler = index
      } else {
        pipeline.bound[slot].texture = index
      }
      return true
    }
  }
  return false
}

@(private = "file")
is_name :: proc(found, name: string) -> bool {
  return strings.has_prefix(found, name) && len(found) > len(name) && found[len(name)] == '_'
}

@(private = "file")
samplers_create :: proc(device: ^MTL.Device) {
  if rays.samplers[.Nearest] != nil {
    return
  }
  for filter in Ray_Filter {
    descriptor := MTL.new(MTL.SamplerDescriptor)
    defer descriptor->release()
    if filter != .Nearest {
      descriptor->setMinFilter(.Linear)
      descriptor->setMagFilter(.Linear)
    }
    if filter == .Repeat {
      descriptor->setSAddressMode(.Repeat)
      descriptor->setTAddressMode(.Repeat)
    }
    descriptor->setMipFilter(.Nearest)
    rays.samplers[filter] = device->newSamplerStateWithDescriptor(descriptor)
  }
}

ray_pipeline_destroy :: proc(pipeline: ^Ray_Pipeline) {
  if pipeline == nil {
    return
  }
  pipeline.state->release()
  free(pipeline)
}

ray_dispatch :: proc(
  handle: ^sdl.GPUCommandBuffer,
  pipeline: ^Ray_Pipeline,
  scene: ^Ray_Scene,
  models: ^Ray_Models,
  info: Ray_Dispatch,
) -> bool {
  assert(len(info.textures) == pipeline.count, "The shader reads another number of textures")
  NS.scoped_autoreleasepool()
  commands := (^Commands)(handle)
  commands_split(commands)
  frame := buffer_from(metal_device(), info.frame)
  defer frame->release()
  work := metal_commands()
  encoder := work->computeCommandEncoder()
  encoder->setComputePipelineState(pipeline.state)
  buffers_bind(
    encoder,
    pipeline,
    {
      .Frame = frame,
      .Scene = nil,
      .Things = scene.things,
      .Vertices = models.vertices,
      .Indices = models.indices,
      .Output = nil,
    },
  )
  if pipeline.buffers[.Scene] != NOT_BOUND {
    encoder->setAccelerationStructure(scene.top, NS.UInteger(pipeline.buffers[.Scene]))
    encoder->useResources(slice.reinterpret([]^MTL.Resource, scene.used[:]), {.Read})
  }
  for texture, slot in info.textures {
    bound := pipeline.bound[slot]
    if bound.texture != NOT_BOUND {
      encoder->setTexture(metal_texture(texture), NS.UInteger(bound.texture))
    }
    if bound.sampler != NOT_BOUND {
      encoder->setSamplerState(rays.samplers[bound.filter], NS.UInteger(bound.sampler))
    }
  }
  encoder->setTexture(metal_texture(info.output), NS.UInteger(pipeline.output))
  encoder->dispatchThreads(
    {NS.UInteger(info.threads.x), NS.UInteger(info.threads.y), 1},
    {RAY_GROUP, RAY_GROUP, 1},
  )
  encoder->endEncoding()
  work_commit(commands, work)
  return true
}

@(private = "file")
metal_texture :: proc(texture: ^sdl.GPUTexture) -> ^MTL.Texture {
  return (^MTL.Texture)(wgpuTextureGetNativeMetalTexture((^Texture)(texture).handle))
}

@(private = "file")
work_commit :: proc(commands: ^Commands, work: ^MTL.CommandBuffer) {
  name := commands.timing_name if graphics.timer.on else ""
  commands.timing_name = ""
  rays_collect()
  if len(rays.works) < MAX_WORKS {
    set := timing_set(commands) if name != "" else nil
    place := len(set.names) if set != nil else 0
    append(&rays.works, Ray_Work{name, work->retain(), set, place})
  }
  work->commit()
}

@(private)
rays_timings :: proc(timer: ^Timer, set: ^Timing_Set, place: int, scale: f64) {
  for work in rays.works {
    if work.set != set || work.place != place || work.buffer->status() != .Completed {
      continue
    }
    if len(timer.results) == cap(timer.results) {
      return
    }
    start := u64(f64(work.buffer->GPUStartTime()) * 1000 / scale)
    end := u64(f64(work.buffer->GPUEndTime()) * 1000 / scale)
    timing_add(timer, work.name, start, end, scale)
  }
}

@(private)
rays_timings_end :: proc(set: ^Timing_Set) {
  for &work in rays.works {
    if work.set == set {
      work.set = nil
    }
  }
}

@(private)
rays_collect :: proc() {
  for index := 0; index < len(rays.works); {
    work := rays.works[index]
    if work.set != nil || work.buffer->status() < .Completed {
      index += 1
      continue
    }
    if work.buffer->status() == .Error {
      log_fault("Metal stopped the work for the rays", work.buffer->error())
    }
    work.buffer->release()
    ordered_remove(&rays.works, index)
  }
}
