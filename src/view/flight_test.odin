#+build !js
#+build !freestanding
package view

import "core:math/linalg"
import "core:slice"
import "core:testing"

import "../game"
import "../shared"

@(private = "file")
FREE_AIR :: 1.0
@(private = "file")
TICKS_PER_SAMPLE :: 6
@(private = "file")
SAMPLES :: 12 * game.FLIGHT_POINT_TICKS / TICKS_PER_SAMPLE

@(private = "file")
is_near :: proc(eye, low, high: [3]f32) -> bool {
  return linalg.distance(eye, linalg.clamp(eye, low, high)) < FREE_AIR
}

@(private = "file")
distance_to_segment :: proc(p, a, b: [3]f32) -> f32 {
  along := b - a
  part := clamp(linalg.dot(p - a, along) / max(linalg.dot(along, along), 1e-9), 0, 1)
  return linalg.distance(p, a + along * part)
}

@(private = "file")
distance_to_triangle :: proc(p, a, b, c: [3]f32) -> f32 {
  distance := min(
    distance_to_segment(p, a, b),
    distance_to_segment(p, b, c),
    distance_to_segment(p, c, a),
  )
  normal := linalg.cross(b - a, c - a)
  length := linalg.length(normal)
  if length < 1e-9 {
    return distance
  }
  normal /= length
  if linalg.dot(linalg.cross(b - a, p - a), normal) >= 0 &&
     linalg.dot(linalg.cross(c - b, p - b), normal) >= 0 &&
     linalg.dot(linalg.cross(a - c, p - c), normal) >= 0 {
    distance = min(distance, abs(linalg.dot(p - a, normal)))
  }
  return distance
}

@(test)
the_flight_stays_away_from_the_models :: proc(t: ^testing.T) {
  assets := SCENE_ASSETS
  pack, opened := shared.pack_open(assets[.Camp].models)
  testing.expect(t, opened)
  indices := slice.reinterpret([]u32le, pack.indices)
  eyes: [SAMPLES][3]f32
  for &eye, index in eyes {
    eye, _ = flight_at(f32(index * TICKS_PER_SAMPLE))
  }
  for &node in pack.nodes {
    if node.mesh < 0 {
      continue
    }
    mesh := &pack.meshes[node.mesh]
    rows := shared.pack_rows(&node)
    points := make([][3]f32, int(mesh.index_count))
    defer delete(points)
    low, high := [3]f32{1e9, 1e9, 1e9}, [3]f32{-1e9, -1e9, -1e9}
    for &point, index in points {
      vertex := pack.vertices[mesh.first_vertex + indices[int(mesh.first_index) + index]]
      p := [4]f32{f32(vertex.position.x), f32(vertex.position.y), f32(vertex.position.z), 1}
      point = {linalg.dot(rows[0], p), linalg.dot(rows[1], p), linalg.dot(rows[2], p)}
      low, high = linalg.min(low, point), linalg.max(high, point)
    }
    nearest := f32(FREE_AIR)
    for eye in eyes {
      if !is_near(eye, low, high) {
        continue
      }
      for corner := 0; corner < len(points); corner += 3 {
        a, b, c := points[corner], points[corner + 1], points[corner + 2]
        if is_near(eye, linalg.min(a, b, c), linalg.max(a, b, c)) {
          nearest = min(nearest, distance_to_triangle(eye, a, b, c))
        }
      }
    }
    testing.expectf(
      t,
      nearest >= FREE_AIR,
      "%s is %.2f units from the flight",
      shared.pack_text(&node.name),
      nearest,
    )
  }
}
