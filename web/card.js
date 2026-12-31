"use strict";

const UNIFORM_CAPACITY = 256 * 1024;
const UNIFORM_WINDOW = 4096;
const UNIFORM_STEP = 256;
const FORMATS = ["rgba8unorm", "bgra8unorm", "rgba16float", "r32float", "rg16float", "depth32float"];
const FACTORS = ["zero", "one", "src-alpha", "one-minus-src-alpha"];
const VERTEX_FORMATS = ["float32x2", "float32x3", "float32x4", "snorm8x4", "unorm8x4", "uint32"];
const CARD_STATES = { waiting: 0, ready: 1, failed: 2 };
const SURFACE = { ready: 0, skipped: 1, failed: 2 };
const CLEAR_NUMBERS = 6;

const card = {
  state: CARD_STATES.waiting,
  failure: "",
  faults: 0,
  name: "unknown",
  things: [null],
  free: [],
  uniformBytes: new Uint8Array(UNIFORM_CAPACITY),
  uniformUsed: 0,
  vertexAt: 0,
  fragmentAt: 0,
  computeAt: 0,
  surfaceView: 0,
};

function cardKeep(thing) {
  const index = card.free.pop() ?? card.things.length;
  card.things[index] = thing;
  return index;
}

function cardFail(message) {
  card.state = CARD_STATES.failed;
  card.failure = message;
}

async function cardStart(canvas) {
  const adapter = await navigator.gpu.requestAdapter({ powerPreference: "high-performance" });
  if (!adapter) {
    cardFail("The browser found no graphics card for WebGPU");
    return;
  }
  const device = await adapter.requestDevice();
  card.device = device;
  card.name = [adapter.info?.vendor, adapter.info?.architecture, adapter.info?.description].filter(Boolean).join(" ") || card.name;
  device.addEventListener("uncapturederror", ({ error }) => {
    card.faults += 1;
    console.error("WebGPU:", error.message);
  });
  device.lost.then(() => cardFail("The graphics card stopped"));
  card.context = canvas.getContext("webgpu");
  card.format = navigator.gpu.getPreferredCanvasFormat();
  card.context.configure({ device, format: card.format, usage: GPUTextureUsage.RENDER_ATTACHMENT, alphaMode: "opaque" });
  card.uniforms = device.createBuffer({ size: UNIFORM_CAPACITY, usage: GPUBufferUsage.UNIFORM | GPUBufferUsage.COPY_DST });
  card.emptyLayout = device.createBindGroupLayout({ entries: [] });
  card.emptyGroup = device.createBindGroup({ layout: card.emptyLayout, entries: [] });
  card.uniformLayout = device.createBindGroupLayout({
    entries: [{ binding: 0, visibility: GPUShaderStage.VERTEX | GPUShaderStage.FRAGMENT | GPUShaderStage.COMPUTE, buffer: { type: "uniform", hasDynamicOffset: true } }],
  });
  card.uniformGroup = device.createBindGroup({
    layout: card.uniformLayout,
    entries: [{ binding: 0, resource: { buffer: card.uniforms, size: UNIFORM_WINDOW } }],
  });
  card.surfaceView = cardKeep(null);
  card.state = CARD_STATES.ready;
}

function textureUsage(use) {
  const { COPY_DST, COPY_SRC, TEXTURE_BINDING, STORAGE_BINDING, RENDER_ATTACHMENT } = GPUTextureUsage;
  return COPY_DST | [
    TEXTURE_BINDING, TEXTURE_BINDING | RENDER_ATTACHMENT, RENDER_ATTACHMENT, RENDER_ATTACHMENT | COPY_SRC, TEXTURE_BINDING | STORAGE_BINDING,
  ][use];
}

function pipelineRead(plan) {
  let at = 0;
  const next = () => plan[at++];
  const info = { samplers: next(), linear: next(), arrays: next(), vertex: next(), depth: next(), inputs: [], colors: [] };
  const inputs = next();
  const colors = next();
  for (let index = 0; index < inputs; index += 1) {
    const input = { arrayStride: next(), stepMode: next() ? "instance" : "vertex", attributes: [] };
    const attributes = next();
    for (let attribute = 0; attribute < attributes; attribute += 1) {
      input.attributes.push({ shaderLocation: next(), format: VERTEX_FORMATS[next()], offset: next() });
    }
    info.inputs.push(input);
  }
  for (let index = 0; index < colors; index += 1) {
    const color = { format: FORMATS[next()] };
    if (next()) {
      color.blend = {
        color: { operation: "add", srcFactor: FACTORS[next()], dstFactor: FACTORS[next()] },
        alpha: { operation: "add", srcFactor: FACTORS[next()], dstFactor: FACTORS[next()] },
      };
    }
    info.colors.push(color);
  }
  return info;
}

function texturesLayout(info) {
  const entries = [];
  for (let slot = 0; slot < info.samplers; slot += 1) {
    const linear = (info.linear >>> slot) & 1;
    const visibility = GPUShaderStage.FRAGMENT | ((info.vertex >>> slot) & 1 ? GPUShaderStage.VERTEX : 0);
    entries.push({
      binding: slot * 2,
      visibility,
      texture: { sampleType: linear ? "float" : "unfilterable-float", viewDimension: (info.arrays >>> slot) & 1 ? "2d-array" : "2d" },
    });
    entries.push({ binding: slot * 2 + 1, visibility, sampler: { type: linear ? "filtering" : "non-filtering" } });
  }
  return card.device.createBindGroupLayout({ entries });
}

function pipelineKeep(pipeline, promise) {
  promise.then(
    (handle) => { pipeline.handle = handle; },
    (error) => {
      console.error(error);
      cardFail("The graphics card cannot run a shader of the game");
    },
  );
}

function computeCreate(code, reads, output, arrays) {
  const { device } = card;
  const entries = [];
  for (let binding = 0; binding <= reads; binding += 1) {
    const viewDimension = (arrays >>> binding) & 1 ? "2d-array" : "2d";
    const entry = { binding, visibility: GPUShaderStage.COMPUTE };
    if (binding < reads) {
      entry.texture = { sampleType: "unfilterable-float", viewDimension };
    } else {
      entry.storageTexture = { access: "write-only", format: FORMATS[output], viewDimension };
    }
    entries.push(entry);
  }
  const pipeline = { textures: device.createBindGroupLayout({ entries }), handle: null };
  pipelineKeep(pipeline, device.createComputePipelineAsync({
    layout: device.createPipelineLayout({ bindGroupLayouts: [card.emptyLayout, card.emptyLayout, pipeline.textures, card.uniformLayout] }),
    compute: { module: device.createShaderModule({ code }), entryPoint: "compute_main" },
  }));
  return pipeline;
}

function uniformPush(pointer, length) {
  const at = card.uniformUsed;
  if (length * 4 > UNIFORM_WINDOW || at + UNIFORM_WINDOW > UNIFORM_CAPACITY) {
    throw new Error("There is no room for the uniforms");
  }
  card.uniformBytes.set(programBytes(pointer, length * 4), at);
  card.uniformUsed = at + Math.ceil((length * 4) / UNIFORM_STEP) * UNIFORM_STEP;
  return at;
}

function pipelineCreate(vertex, fragment, plan) {
  const info = pipelineRead(plan);
  const pipeline = { textures: texturesLayout(info), handle: null };
  const { device } = card;
  pipelineKeep(pipeline, device.createRenderPipelineAsync({
    layout: device.createPipelineLayout({ bindGroupLayouts: [card.emptyLayout, card.uniformLayout, pipeline.textures, card.uniformLayout] }),
    vertex: { module: device.createShaderModule({ code: vertex }), entryPoint: "vertex_main", buffers: info.inputs },
    fragment: { module: device.createShaderModule({ code: fragment }), entryPoint: "fragment_main", targets: info.colors },
    primitive: { topology: "triangle-list", frontFace: "ccw", cullMode: "none" },
    depthStencil: info.depth ? { format: "depth32float", depthWriteEnabled: true, depthCompare: "less" } : undefined,
  }));
  return pipeline;
}

function cardWrite(buffer, bytes) {
  card.device.queue.writeBuffer(card.things[buffer], 0, bytes);
}

const cardImports = {
  card_state: () => card.state,
  card_failure: (pointer, length) => programWrite(card.failure, pointer, length),
  card_faults: () => card.faults,
  card_name: (pointer, length) => programWrite(card.name, pointer, length),
  card_texture_create(width, height, layers, levels, format, use) {
    return cardKeep(card.device.createTexture({
      size: [width, height, layers], mipLevelCount: levels, format: FORMATS[format], usage: textureUsage(use),
    }));
  },
  card_texture_view(texture, array, layer, layers, level, levels) {
    return cardKeep(card.things[texture].createView({
      dimension: array ? "2d-array" : "2d", baseArrayLayer: layer, arrayLayerCount: layers, baseMipLevel: level, mipLevelCount: levels,
    }));
  },
  card_texture_write(texture, layer, width, height, pointer, length) {
    card.device.queue.writeTexture(
      { texture: card.things[texture], origin: [0, 0, layer] }, programBytes(pointer, length),
      { bytesPerRow: width * 4, rowsPerImage: height }, [width, height, 1],
    );
  },
  card_buffer_create(indices, size) {
    return cardKeep(card.device.createBuffer({ size, usage: GPUBufferUsage.COPY_DST | (indices ? GPUBufferUsage.INDEX : GPUBufferUsage.VERTEX) }));
  },
  card_buffer_write: (buffer, pointer, length) => cardWrite(buffer, programBytes(pointer, length)),
  card_buffer_write_words: (buffer, pointer, length) => cardWrite(buffer, programWords(pointer, length)),
  card_sampler_create(linear, repeats) {
    const mode = repeats ? "repeat" : "clamp-to-edge";
    const filter = linear ? "linear" : "nearest";
    return cardKeep(card.device.createSampler({
      addressModeU: mode, addressModeV: mode, addressModeW: mode, magFilter: filter, minFilter: filter, mipmapFilter: "nearest", lodMaxClamp: 16,
    }));
  },
  card_pipeline_create(vertex, vertexLength, fragment, fragmentLength, plan, planLength) {
    return cardKeep(pipelineCreate(programText(vertex, vertexLength), programText(fragment, fragmentLength), programWords(plan, planLength)));
  },
  card_pipeline_ready: (pipeline) => Number(Boolean(card.things[pipeline]?.handle)),
  card_compute_create(code, length, reads, output, arrays) {
    return cardKeep(computeCreate(programText(code, length), reads, output, arrays));
  },
  card_drop(index) {
    card.things[index]?.destroy?.();
    card.things[index] = null;
    card.free.push(index);
  },
  card_begin() {
    card.encoder = card.device.createCommandEncoder();
    card.uniformUsed = 0;
  },
  card_submit() {
    if (card.uniformUsed > 0) {
      card.device.queue.writeBuffer(card.uniforms, 0, card.uniformBytes, 0, card.uniformUsed);
    }
    card.device.queue.submit([card.encoder.finish()]);
    card.encoder = null;
  },
  card_uniforms(fragment, pointer, length) {
    card[fragment ? "fragmentAt" : "vertexAt"] = uniformPush(pointer, length);
  },
  card_compute_uniforms(pointer, length) {
    card.computeAt = uniformPush(pointer, length);
  },
  card_compute_begin() {
    card.compute = card.encoder.beginComputePass();
  },
  card_compute_end: () => card.compute.end(),
  card_dispatch(index, pointer, length, x, y, z) {
    const pipeline = card.things[index];
    const entries = Array.from(programWords(pointer, length), (thing, binding) => ({ binding, resource: card.things[thing] }));
    card.compute.setPipeline(pipeline.handle);
    card.compute.setBindGroup(0, card.emptyGroup);
    card.compute.setBindGroup(1, card.emptyGroup);
    card.compute.setBindGroup(2, card.device.createBindGroup({ layout: pipeline.textures, entries }));
    card.compute.setBindGroup(3, card.uniformGroup, [card.computeAt]);
    card.compute.dispatchWorkgroups(x, y, z);
  },
  card_pass_begin(pointer, length, depth) {
    const numbers = programNumbers(pointer, length);
    const colorAttachments = [];
    for (let at = 0; at < length; at += CLEAR_NUMBERS) {
      colorAttachments.push({
        view: card.things[numbers[at]], loadOp: numbers[at + 1] ? "clear" : "load", storeOp: "store", clearValue: Array.from(numbers.subarray(at + 2, at + CLEAR_NUMBERS)),
      });
    }
    card.pass = card.encoder.beginRenderPass({
      colorAttachments,
      depthStencilAttachment: depth ? { view: card.things[depth], depthLoadOp: "clear", depthStoreOp: "discard", depthClearValue: 1 } : undefined,
    });
  },
  card_pass_end: () => card.pass.end(),
  card_bind_pipeline(index) {
    card.pipeline = card.things[index];
    card.pass.setPipeline(card.pipeline.handle);
    card.pass.setBindGroup(0, card.emptyGroup);
    card.pass.setBindGroup(1, card.uniformGroup, [card.vertexAt]);
    card.pass.setBindGroup(3, card.uniformGroup, [card.fragmentAt]);
  },
  card_bind_vertex_buffer: (slot, buffer) => card.pass.setVertexBuffer(slot, card.things[buffer]),
  card_bind_index_buffer: (buffer) => card.pass.setIndexBuffer(card.things[buffer], "uint32"),
  card_bind_textures(pointer, length) {
    const pairs = programWords(pointer, length);
    const entries = Array.from(pairs, (thing, binding) => ({ binding, resource: card.things[thing] }));
    card.pass.setBindGroup(2, card.device.createBindGroup({ layout: card.pipeline.textures, entries }));
  },
  card_scissor: (x, y, width, height) => card.pass.setScissorRect(x, y, width, height),
  card_viewport: (x, y, width, height) => card.pass.setViewport(x, y, width, height, 0, 1),
  card_draw: (vertices, instances) => card.pass.draw(vertices, instances),
  card_draw_indexed: (indices, instances, firstIndex, firstVertex, firstInstance) => {
    card.pass.drawIndexed(indices, instances, firstIndex, firstVertex, firstInstance);
  },
  card_surface_acquire() {
    if (card.state !== CARD_STATES.ready) {
      return SURFACE.failed;
    }
    try {
      card.things[card.surfaceView] = card.context.getCurrentTexture().createView();
      return SURFACE.ready;
    } catch (error) {
      console.warn(error);
      return SURFACE.skipped;
    }
  },
  card_surface_view: () => card.surfaceView,
  card_surface_format: () => FORMATS.indexOf(card.format),
};
