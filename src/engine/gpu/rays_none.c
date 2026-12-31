#include "rays.h"

void gpu_rays_watch(void) {
}

void gpu_rays_found(void) {
}

uint32_t gpu_rays_support(WGPUDevice device) {
  (void)device;
  return 0;
}

void gpu_rays_close(void) {
}

void gpu_rays_collect(void) {
}

uint64_t gpu_ray_models_create(uint64_t vertex_bytes, uint64_t index_bytes, uint64_t stride, uint64_t meshes) {
  (void)vertex_bytes;
  (void)index_bytes;
  (void)stride;
  (void)meshes;
  return 0;
}

void gpu_ray_models_fill(uint64_t models, uint64_t vertex_at, const uint32_t *vertices, size_t vertex_words, uint64_t index_at,
                         const uint32_t *indices, size_t index_words) {
  (void)models;
  (void)vertex_at;
  (void)vertices;
  (void)vertex_words;
  (void)index_at;
  (void)indices;
  (void)index_words;
}

void gpu_ray_models_set_mesh(uint64_t models, uint64_t index, uint32_t first_index, uint32_t index_count, uint32_t first_vertex, bool solid) {
  (void)models;
  (void)index;
  (void)first_index;
  (void)index_count;
  (void)first_vertex;
  (void)solid;
}

void gpu_ray_models_release(uint64_t models) {
  (void)models;
}

uint64_t gpu_ray_pipeline_create(const uint8_t *code, size_t code_bytes, const uint8_t *names, size_t names_bytes, const uint32_t *filters,
                                 size_t count) {
  (void)code;
  (void)code_bytes;
  (void)names;
  (void)names_bytes;
  (void)filters;
  (void)count;
  return 0;
}

void gpu_ray_pipeline_release(uint64_t pipeline) {
  (void)pipeline;
}

bool gpu_ray_scene_prepare(uint64_t models, const uint32_t *things, size_t words, const uint32_t *meshes, size_t count, uint64_t bent,
                           uint64_t vertices) {
  (void)models;
  (void)things;
  (void)words;
  (void)meshes;
  (void)count;
  (void)bent;
  (void)vertices;
  return false;
}

void gpu_ray_scene_build(uint64_t models, uint64_t bend, const uint32_t *frame, size_t words, uint32_t set, uint32_t work) {
  (void)models;
  (void)bend;
  (void)frame;
  (void)words;
  (void)set;
  (void)work;
}

void gpu_ray_scene_release(void) {
}

void gpu_ray_dispatch(uint64_t pipeline, uint64_t models, const uint32_t *frame, size_t words, const uint64_t *textures, size_t count,
                      uint64_t output, uint32_t width, uint32_t height, uint32_t set, uint32_t work) {
  (void)pipeline;
  (void)models;
  (void)frame;
  (void)words;
  (void)textures;
  (void)count;
  (void)output;
  (void)width;
  (void)height;
  (void)set;
  (void)work;
}

bool gpu_ray_timing(uint32_t set, uint32_t work, double *times, size_t count) {
  (void)set;
  (void)work;
  (void)times;
  (void)count;
  return false;
}

void gpu_ray_timings_end(uint32_t set) {
  (void)set;
}
