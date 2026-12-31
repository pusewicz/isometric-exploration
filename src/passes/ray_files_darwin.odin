package passes

@(private = "file")
SHADERS :: "../../build/shaders/"

@(private)
RAYS_BEND :: #load(SHADERS + "rays_bend.ray.metal")
@(private)
RAYS_LAMPS :: #load(SHADERS + "rays_lamps.ray.metal")
