package passes

@(private = "file")
SHADERS :: "../../build/shaders/"

@(private)
RAYS_BEND :: #load(SHADERS + "rays_bend.ray.metal")
@(private)
RAYS_OCCLUSION :: #load(SHADERS + "rays_occlusion.ray.metal")
@(private)
RAYS_WHOLE :: #load(SHADERS + "rays_whole.ray.metal")
@(private)
RAYS_EDGES :: #load(SHADERS + "rays_edges.ray.metal")
