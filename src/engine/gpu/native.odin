#+build !js
package gpu

import sdl "vendor:sdl3"

CreateTexture :: sdl.CreateGPUTexture
CreateBuffer :: sdl.CreateGPUBuffer
CreateTransferBuffer :: sdl.CreateGPUTransferBuffer
CreateSampler :: sdl.CreateGPUSampler
CreateGraphicsPipeline :: sdl.CreateGPUGraphicsPipeline
ReleaseTexture :: sdl.ReleaseGPUTexture
ReleaseBuffer :: sdl.ReleaseGPUBuffer
ReleaseTransferBuffer :: sdl.ReleaseGPUTransferBuffer
ReleaseSampler :: sdl.ReleaseGPUSampler
ReleaseGraphicsPipeline :: sdl.ReleaseGPUGraphicsPipeline
ReleaseShader :: sdl.ReleaseGPUShader
MapTransferBuffer :: sdl.MapGPUTransferBuffer
UnmapTransferBuffer :: sdl.UnmapGPUTransferBuffer
AcquireCommandBuffer :: sdl.AcquireGPUCommandBuffer
SubmitCommandBuffer :: sdl.SubmitGPUCommandBuffer
BeginCopyPass :: sdl.BeginGPUCopyPass
EndCopyPass :: sdl.EndGPUCopyPass
UploadToTexture :: sdl.UploadToGPUTexture
UploadToBuffer :: sdl.UploadToGPUBuffer
GenerateMipmaps :: sdl.GenerateMipmapsForGPUTexture
PushVertexUniformData :: sdl.PushGPUVertexUniformData
PushFragmentUniformData :: sdl.PushGPUFragmentUniformData
BeginRenderPass :: sdl.BeginGPURenderPass
EndRenderPass :: sdl.EndGPURenderPass
BindGraphicsPipeline :: sdl.BindGPUGraphicsPipeline
BindVertexBuffers :: sdl.BindGPUVertexBuffers
BindIndexBuffer :: sdl.BindGPUIndexBuffer
BindFragmentSamplers :: sdl.BindGPUFragmentSamplers
DrawPrimitives :: sdl.DrawGPUPrimitives
DrawIndexedPrimitives :: sdl.DrawGPUIndexedPrimitives

CreateShader :: proc(
  device: ^sdl.GPUDevice,
  info: sdl.GPUShaderCreateInfo,
  slots: Slots,
) -> ^sdl.GPUShader {
  return sdl.CreateGPUShader(device, info)
}

PipelineReady :: proc(pipeline: ^sdl.GPUGraphicsPipeline) -> bool {
  return pipeline != nil
}
