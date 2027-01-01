# frozen_string_literal: true

require_relative "../tools/bindings"

def blood_bindings
  {
    "src/engine/sdl/sdl3.blood" => ["sdl", Bindings.new(
      header: "SDL3/SDL.h", includes: ["#{sdl_directory(HOST_PLATFORM)}/include"], prefix: "SDL_", short: "Sdl", service: "Sdl",
      functions: %w[
        SDL_CloseGamepad SDL_CreateWindow SDL_DestroyWindow SDL_DetachVirtualJoystick SDL_GetBasePath SDL_GetCurrentVideoDriver
        SDL_GetDisplayBounds SDL_GetDisplayContentScale SDL_GetDisplayForWindow SDL_GetDisplayUsableBounds SDL_GetError
        SDL_GetGamepadAxis SDL_GetGamepadButtonLabelForType SDL_GetGamepadID SDL_GetGamepadStringForButton
        SDL_GetGamepadType SDL_GetKeyFromScancode SDL_GetKeyName SDL_GetModState SDL_GetScancodeName
        SDL_GetWindowBordersSize SDL_GetWindowDisplayScale SDL_GetWindowFlags SDL_GetWindowPixelDensity
        SDL_GetWindowPosition SDL_GetWindowSize SDL_GetWindowSizeInPixels SDL_HideCursor SDL_Init SDL_InitSubSystem
        SDL_OpenGamepad SDL_Quit SDL_QuitSubSystem SDL_SetAppMetadata SDL_SetHint SDL_SetModState SDL_SetWindowFullscreen
        SDL_SetWindowMinimumSize SDL_SetWindowPosition SDL_SetWindowSize SDL_ShowCursor SDL_ShowWindow SDL_StartTextInput
        SDL_StopTextInput
      ],
      constants: %w[SDL_SCANCODE_* SDL_GAMEPAD_* SDL_EVENT_*]
    )],
    "src/engine/physics/box3d.blood" => ["physics", Bindings.new(
      header: "box3d/box3d.h", includes: ["#{box3d_source}/include"], prefix: "b3", short: "B3", service: "Box3d",
      functions: %w[
        b3Body_ApplyForceToCenter b3Body_GetLinearVelocity b3Body_GetPosition b3Body_SetLinearDamping b3Body_SetMassData
        b3CreateBody b3CreateDistanceJoint b3CreateSphereShape b3CreateSphericalJoint b3CreateWorld b3DefaultBodyDef
        b3DefaultDistanceJointDef b3DefaultShapeDef b3DefaultSphericalJointDef b3DefaultWorldDef b3DestroyBody b3DestroyWorld
        b3MakeBoxHull b3Shape_ApplyWind b3Shape_GetBody b3World_GetContactEvents b3World_Step
      ],
      structs: %w[b3BoxHull b3ContactHitEvent],
      extra: [
        'priv fn create_box_shape(move body_id: B3BodyId, def: B3ShapeDef, hull: B3BoxHull) -> B3ShapeId = "b3CreateHullShape"',
        'priv fn copy_hits(@ptr mut hits: [B3ContactHitEvent], events: Option<std.ffi.Ptr<u8>>, size: std.ffi.CSize) -> Option<std.ffi.Ptr<u8>> = "memcpy"'
      ]
    )],
    "src/engine/gpu/webgpu.blood" => ["gpu", Bindings.new(
      header: ["webgpu/webgpu.h", "webgpu/wgpu.h"], includes: ["#{wgpu_directory(HOST_PLATFORM)}/include"], prefix: "wgpu", short: "Wgpu", service: "Wgpu",
      functions: %w[
        wgpuAdapterHasFeature wgpuAdapterRelease wgpuBindGroupLayoutRelease wgpuBindGroupRelease wgpuBufferDestroy
        wgpuBufferRelease wgpuBufferUnmap wgpuCommandBufferRelease wgpuCommandEncoderBeginRenderPass
        wgpuCommandEncoderCopyBufferToBuffer wgpuCommandEncoderCopyTextureToBuffer wgpuCommandEncoderFinish
        wgpuCommandEncoderBeginComputePass wgpuCommandEncoderRelease wgpuCommandEncoderResolveQuerySet
        wgpuComputePassEncoderDispatchWorkgroups wgpuComputePassEncoderEnd wgpuComputePassEncoderRelease
        wgpuComputePassEncoderSetBindGroup wgpuComputePassEncoderSetPipeline wgpuComputePipelineRelease
        wgpuDeviceCreateComputePipeline wgpuCreateInstance wgpuDeviceCreateBindGroup
        wgpuDeviceCreateBindGroupLayout wgpuDeviceCreateBuffer wgpuDeviceCreateCommandEncoder
        wgpuDeviceCreatePipelineLayout wgpuDeviceCreateQuerySet wgpuDeviceCreateRenderPipeline wgpuDeviceCreateSampler
        wgpuDeviceCreateShaderModule wgpuDeviceCreateTexture wgpuDeviceGetQueue wgpuDevicePoll wgpuDeviceRelease
        wgpuInstanceRelease wgpuPipelineLayoutRelease wgpuQuerySetRelease wgpuQueueGetTimestampPeriod wgpuQueueRelease
        wgpuQueueSubmit wgpuQueueWriteBuffer wgpuQueueWriteTexture wgpuRenderPassEncoderDraw
        wgpuRenderPassEncoderDrawIndexed wgpuRenderPassEncoderEnd wgpuRenderPassEncoderRelease
        wgpuRenderPassEncoderSetBindGroup wgpuRenderPassEncoderSetIndexBuffer wgpuRenderPassEncoderSetPipeline
        wgpuRenderPassEncoderSetScissorRect wgpuRenderPassEncoderSetVertexBuffer wgpuRenderPassEncoderSetViewport
        wgpuRenderPipelineRelease wgpuSamplerRelease wgpuShaderModuleRelease wgpuSurfaceConfigure
        wgpuSurfacePresent wgpuSurfaceRelease wgpuSurfaceUnconfigure wgpuTextureCreateView
        wgpuTextureDestroy wgpuTextureRelease wgpuTextureViewRelease
      ],
      structs: %w[
        WGPUInstanceExtras WGPUShaderSourceWGSL WGPUVertexAttribute WGPUVertexBufferLayout WGPUColorTargetState
        WGPUBlendState WGPUDepthStencilState WGPUFragmentState WGPUBindGroupEntry WGPUBindGroupLayoutEntry
        WGPURenderPassColorAttachment WGPURenderPassDepthStencilAttachment WGPUPassTimestampWrites
        WGPURequestAdapterOptions
      ],
      constants: %w[
        WGPUTextureFormat_BGRA8Unorm WGPUTextureFormat_RGBA8Unorm WGPUTextureFormat_RGBA16Float WGPUTextureFormat_R32Float
        WGPUTextureFormat_RG16Float WGPUTextureFormat_Depth32Float WGPUTextureUsage_* WGPUBufferUsage_* WGPUShaderStage_*
        WGPUTextureDimension_2D WGPUTextureViewDimension_2D* WGPUAddressMode_* WGPUFilterMode_* WGPUMipmapFilterMode_*
        WGPUVertexFormat_Float32x* WGPUVertexFormat_Snorm8x4 WGPUVertexFormat_Unorm8x4 WGPUVertexFormat_Uint32
        WGPUVertexStepMode_* WGPUBlendFactor_Zero WGPUBlendFactor_One WGPUBlendFactor_Dst WGPUBlendFactor_SrcAlpha
        WGPUBlendFactor_OneMinusSrcAlpha WGPUBlendOperation_Add WGPUColorWriteMask_All WGPUCompareFunction_Always
        WGPUCompareFunction_Less WGPUStencilOperation_Keep WGPUOptionalBool_True WGPUPrimitiveTopology_TriangleList
        WGPUFrontFace_CCW WGPUCullMode_None WGPUTextureSampleType_* WGPUStorageTextureAccess_WriteOnly WGPUSamplerBindingType_* WGPUBufferBindingType_Uniform
        WGPULoadOp_* WGPUStoreOp_* WGPUIndexFormat_* WGPUFeatureName_TimestampQuery WGPUQueryType_Timestamp
        WGPUPowerPreference_HighPerformance WGPUBackendType_Undefined WGPUBackendType_Metal WGPUBackendType_Vulkan WGPUSType_ShaderSourceWGSL WGPUSType_InstanceExtras WGPUPresentMode_Fifo WGPUCompositeAlphaMode_*
        WGPUSurfaceGetCurrentTextureStatus_* WGPUStatus_Success
      ],
      nullable: %w[wgpuDevicePoll.submissionIndex wgpuDeviceCreateCommandEncoder.descriptor wgpuCommandEncoderFinish.descriptor]
    )]
  }
end

desc "Write the Blood bindings of the C libraries from their headers"
task bindings: %w[sdl:install wgpu:install] do
  blood_bindings.each { |path, (namespace, bindings)| bindings_write(path, namespace, bindings) }
end
