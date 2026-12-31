# frozen_string_literal: true

require_relative "../tools/bindings"

BLOOD_DIR = "#{TOOLS_DIR}/blood".freeze
BLOOD_VERSION = File.read("workspace.blood")[/toolchain: "([^"]+)"/, 1] || abort("workspace.blood has no toolchain")
BLOOD_CHECKSUMS = {
  "linux-x86_64" => ["linux-x86_64", "6722f48ec0407017595c0539682077132385607710f1657e3766884a6483365b"],
  "linux-aarch64" => ["linux-arm64", "657610f36a2c0b04148a651f2f1308f58ef304e11f2991a4b7e0ad2207db1bce"],
  "macos-aarch64" => ["macos-arm64", "67037f4b13d6e8eacfd9f320dac2a02f9f6fe393263bed06d02ba281db2d9ee1"],
}.freeze
BLOOD_PACKAGES = FileList["{src,src/engine,tools}/*/package.blood"].map { |path| File.dirname(path) }
BLOOD_BUILD_DIR = "#{HOST_BUILD_DIR}/blood".freeze
BLOOD_ASSETS_DIR = "#{BUILD_DIR}/assets".freeze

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
      header: "box3d/box3d.h", includes: ["#{odin_root}/vendor/box3d/src/include"], prefix: "b3", short: "B3", service: "Box3d",
      functions: %w[
        b3Body_ApplyForceToCenter b3Body_GetPosition b3Body_SetLinearDamping b3Body_SetMassData b3CreateBody
        b3CreateDistanceJoint b3CreateSphereShape b3CreateSphericalJoint b3CreateWorld b3DefaultBodyDef
        b3DefaultDistanceJointDef b3DefaultShapeDef b3DefaultSphericalJointDef b3DefaultWorldDef b3DestroyWorld
        b3Shape_ApplyWind b3World_Step
      ]
    )],
    "src/engine/gpu/webgpu.blood" => ["gpu", Bindings.new(
      header: ["webgpu/webgpu.h", "webgpu/wgpu.h"], includes: ["#{wgpu_directory(HOST_PLATFORM)}/include"], prefix: "wgpu", short: "Wgpu", service: "Wgpu",
      functions: %w[
        wgpuAdapterHasFeature wgpuAdapterRelease wgpuBindGroupLayoutRelease wgpuBindGroupRelease wgpuBufferDestroy
        wgpuBufferRelease wgpuBufferUnmap wgpuCommandBufferRelease wgpuCommandEncoderBeginRenderPass
        wgpuCommandEncoderCopyBufferToBuffer wgpuCommandEncoderCopyTextureToBuffer wgpuCommandEncoderFinish
        wgpuCommandEncoderRelease wgpuCommandEncoderResolveQuerySet wgpuCreateInstance wgpuDeviceCreateBindGroup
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
        WGPUVertexStepMode_* WGPUBlendFactor_Zero WGPUBlendFactor_One WGPUBlendFactor_SrcAlpha
        WGPUBlendFactor_OneMinusSrcAlpha WGPUBlendOperation_Add WGPUColorWriteMask_All WGPUCompareFunction_Always
        WGPUCompareFunction_Less WGPUStencilOperation_Keep WGPUOptionalBool_True WGPUPrimitiveTopology_TriangleList
        WGPUFrontFace_CCW WGPUCullMode_None WGPUTextureSampleType_* WGPUSamplerBindingType_* WGPUBufferBindingType_Uniform
        WGPULoadOp_* WGPUStoreOp_* WGPUIndexFormat_* WGPUFeatureName_TimestampQuery WGPUQueryType_Timestamp
        WGPUPowerPreference_HighPerformance WGPUBackendType_Undefined WGPUBackendType_Metal WGPUBackendType_Vulkan WGPUSType_ShaderSourceWGSL WGPUSType_InstanceExtras WGPUPresentMode_Fifo WGPUCompositeAlphaMode_*
        WGPUSurfaceGetCurrentTextureStatus_* WGPUStatus_Success
      ],
      nullable: %w[wgpuDevicePoll.submissionIndex wgpuDeviceCreateCommandEncoder.descriptor wgpuCommandEncoderFinish.descriptor]
    )]
  }
end

def blood_library(package, library, name = File.basename(library))
  directory = "src/engine/#{package}/vendor/lib"
  mkdir_p directory, verbose: false
  copy = "#{directory}/#{name}"
  cp library, copy, verbose: false unless File.exist?(copy) && FileUtils.identical?(library, copy)
end

def blood(*arguments)
  program = "#{BLOOD_DIR}/blood"
  abort "There is no Blood. Run: rake blood:install" unless File.exist?(program)
  target = HOST_PLATFORM.start_with?("macos") ? { "MACOSX_DEPLOYMENT_TARGET" => MACOS_MINIMUM_VERSION } : {}
  sh target, File.expand_path(program), *arguments
end

def blood_program(name, entry = "#{name}.main")
  program = "#{BLOOD_BUILD_DIR}/#{name}"
  mkdir_p BLOOD_BUILD_DIR, verbose: false
  blood "build", entry, "-o", program
  program
end

def blood_link_assets
  ln_sf File.expand_path(BLOOD_ASSETS_DIR), "#{BLOOD_BUILD_DIR}/assets", verbose: false unless File.exist?("#{BLOOD_BUILD_DIR}/assets")
end

def blood_game
  program = blood_program("dry-fathom", "desktop.main")
  blood_link_assets
  program
end

def blood_module
  pack_atlas
  staged = "#{BLOOD_BUILD_DIR}/module.staged"
  mkdir_p BLOOD_BUILD_DIR, verbose: false
  blood "build", "module.module_call", "--dev", "--emit", "dylib", "--state-type", "exchange.Exchange", "-o", staged
  mv staged, "#{BLOOD_BUILD_DIR}/module.library", verbose: false
end

def blood_workbench
  program = "#{BLOOD_BUILD_DIR}/workbench"
  rm_f FileList["#{BLOOD_BUILD_DIR}/module.library.*"], verbose: false
  blood_module
  blood "build", "workbench.main", "--dev", "--export-rt", "-o", program
  blood_link_assets
  program
end

namespace :blood do
  desc "Install the pinned Blood in #{BLOOD_DIR}"
  task :install do
    host, checksum = BLOOD_CHECKSUMS[HOST_PLATFORM] || abort("There is no pinned Blood for #{HOST_PLATFORM}")
    archive = "blood-#{BLOOD_VERSION}-#{host}.tar.gz"
    install_archive("https://github.com/anomalyco/blood/releases/download/v#{BLOOD_VERSION}/#{archive}", checksum, BLOOD_DIR)
  end

  desc "Write the Blood bindings of the C libraries from their headers"
  task bindings: "wgpu:install" do
    blood_bindings.each { |path, (namespace, bindings)| bindings_write(path, namespace, bindings) }
  end

  task libraries: ["box3d:install", "wgpu:install"] do
    blood_library "audio", miniaudio_library(HOST_PLATFORM), "libminiaudio.a"
    mkdir_p "src/engine/audio/vendor/include", verbose: false
    cp "#{MINIAUDIO_SOURCE_DIR}/miniaudio.h", "src/engine/audio/vendor/include", verbose: false
    cp_r "#{sdl_directory(HOST_PLATFORM)}/include/SDL3", "src/engine/audio/vendor/include", verbose: false
    blood_library "sdl", sdl_library(HOST_PLATFORM)
    cp_r "#{sdl_directory(HOST_PLATFORM)}/include", "src/engine/sdl/vendor", verbose: false
    blood_library "physics", "#{box3d_directory(HOST_PLATFORM)}/box3d/#{BOX3D_LIBRARIES.fetch(HOST_PLATFORM)}"
    blood_library "gpu", wgpu_library(HOST_PLATFORM)
    cp_r "#{wgpu_directory(HOST_PLATFORM)}/include", "src/engine/gpu/vendor", verbose: false
  end

  desc "Collect the files that the Blood game reads in #{BLOOD_ASSETS_DIR}"
  task assets: %i[shaders atlas] do
    mkdir_p BLOOD_ASSETS_DIR, verbose: false
    [SHADER_DIR, "#{ATLAS_DIR}/atlas.png", "assets/fire.png", "assets/icon.png", "assets/scenes", "assets/sounds"].each do |source|
      ln_sf File.expand_path(source), BLOOD_ASSETS_DIR, verbose: false unless File.exist?("#{BLOOD_ASSETS_DIR}/#{File.basename(source)}")
    end
  end

  desc "Check the types and the packages of the Blood code"
  task check: %i[libraries atlas blood_game_info] do
    blood "check", *BLOOD_PACKAGES
  end

  desc "Run the tests of the Blood code"
  task test: %i[libraries assets blood_game_info] do
    mkdir_p "build/fuzz", verbose: false
    blood "test", *BLOOD_PACKAGES
  end

  desc "Build the Blood game"
  task build: %i[libraries assets blood_game_info] do
    blood_game
  end

  desc "Build only the hot-reload library of the Blood game; a running `rake blood:run` loads it"
  task module: :blood_game_info do
    blood_module
  end

  desc "Build the Blood game with hot reload, run it, and build the library again after each change (ARGS)"
  task run: %i[libraries assets blood_game_info] do
    run_with_hot_reload(blood_workbench, *ENV.fetch("ARGS", "").split) { blood_module }
  end

  desc "Run the Blood game at full speed (ARGS)"
  task "run:release": :build do
    sh "#{BLOOD_BUILD_DIR}/dry-fathom", *ENV.fetch("ARGS", "").split
  end

  desc "Save a picture and the sound of the Blood game without a window (SEED, AT, SECONDS for a video)"
  task record: :build do
    options = { "--seed" => ENV.fetch("SEED", "7"), "--from" => ENV.fetch("AT", "4"), "--seconds" => ENV["SECONDS"] }.compact
    sh "#{BLOOD_BUILD_DIR}/dry-fathom", "--record", "#{BUILD_DIR}/blood-record", "--bot", *options.flatten
  end

  desc "Play SEEDS games with the Blood rules; the hash must be the one of rake playtest"
  task :playtest do
    sh blood_program("playtest"), ENV.fetch("SEEDS", "100")
  end

  desc "Build and run the Blood server (PORT, SEED, HOUR)"
  task :server do
    options = { "--port" => ENV["PORT"], "--seed" => ENV["SEED"], "--hour" => ENV["HOUR"] }.compact
    sh blood_program("server"), *options.flatten
  end

  desc "Send COUNT Blood bots to JOIN=host:port for SECONDS"
  task :bots do
    program = blood_program("visitor")
    join = ENV.fetch("JOIN", "localhost:8020")
    bots = Array.new(ENV.fetch("COUNT", "8").to_i) do |index|
      spawn(program, "--join", join, "--name", "Bot #{index + 1}", "--seconds", ENV.fetch("SECONDS", "20"), "--talk", "5")
    end
    failed = bots.count { |bot| !Process.wait2(bot).last.success? }
    abort "#{failed} of #{bots.length} bots failed" if failed.positive?
  end
end
