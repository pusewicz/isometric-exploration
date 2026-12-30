#ifndef TRACKS_SLANG
#define TRACKS_SLANG

#include "frame.slang"

[[vk::binding(TEXTURE_SLOT(2), 2)]]
Sampler2D<float4> track_texture;

static const int TRACK_TEXELS = 2;
static const int RIGHT_FOOT = 8;
static const int PAW = 16;
static const float FOOT_SIDE = 0.115;
static const float PAW_SIDE = 0.05;
static const float PRINT_EDGE = 0.026;
static const float RIM_WIDTH = 0.05;

struct Track {
  float depth;
  float rim;
}

float oval(float2 at, float2 middle, float2 size) {
  return (length((at - middle) / size) - 1.0) * min(size.x, size.y);
}

float boot(float2 at) {
  float front = oval(at, float2(0.065, 0.0), float2(0.125, 0.068));
  float heel = oval(at, float2(-0.115, 0.0), float2(0.062, 0.052));
  return min(front, heel);
}

float paws(float2 at) {
  float nearest = 1.0;
  for (int i = 0; i < 4; i++) {
    float2 middle = float2((float(i) - 1.5) * 0.24, (i & 1) != 0 ? PAW_SIDE : -PAW_SIDE);
    nearest = min(nearest, length(at - middle) - 0.026);
  }
  return nearest;
}

float2 track_hex(float2 at, out float2 place) {
  float2 middle = floor(frame.tracks.xy * 0.5);
  float guess = floor(at.y / frame.tracks.z + 0.5) + middle.y;
  float2 best = 0.0;
  float nearest = 100.0;
  place = 0.0;
  for (int i = -1; i <= 1; i++) {
    float row = guess + float(i);
    float shift = 0.5 * float(int(row) & 1);
    float column = floor(at.x + middle.x - shift + 0.5);
    float2 center = float2(column + shift - middle.x, (row - middle.y) * frame.tracks.z);
    float away = dot(center - at, center - at);
    if (away < nearest) {
      nearest = away;
      best = float2(column, row);
      place = center;
    }
  }
  return best;
}

void print_add(inout Track track, float2 offset, float2 print) {
  if (print.y <= 0.0) {
    return;
  }
  int mark = int(print.x * 255.0 + 0.5);
  int variant = mark >> 5;
  float angle = (float(mark & 7) - 1.0) * 1.0471976 + (float(variant & 3) - 1.5) * 0.07;
  float2 way = float2(cos(angle), sin(angle));
  float2 at = float2(dot(offset, way), dot(offset, float2(-way.y, way.x)));
  at.x += (float(variant >> 1) - 1.5) * 0.035;
  float away;
  if ((mark & PAW) != 0) {
    away = paws(at);
  } else {
    away = boot(at + float2(0.0, (mark & RIGHT_FOOT) != 0 ? FOOT_SIDE : -FOOT_SIDE));
  }
  float inside = smoothstep(PRINT_EDGE, -PRINT_EDGE, away) * print.y;
  float rim = smoothstep(RIM_WIDTH, PRINT_EDGE * 0.5, away) * print.y;
  track.depth = max(track.depth, inside);
  track.rim = max(track.rim, rim);
}

Track track_at(float2 at) {
  Track track;
  track.depth = 0.0;
  track.rim = 0.0;
  if (frame.tracks.w <= 0.0) {
    return track;
  }
  float2 place;
  float2 hex = track_hex(at, place);
  if (any(hex < 0.0) || any(hex >= frame.tracks.xy)) {
    return track;
  }
  float2 size = float2(frame.tracks.x * float(TRACK_TEXELS), frame.tracks.y);
  for (int i = 0; i < TRACK_TEXELS; i++) {
    float2 texel = float2(hex.x * float(TRACK_TEXELS) + float(i), hex.y);
    float4 prints = track_texture.SampleLevel((texel + 0.5) / size, 0.0);
    print_add(track, at - place, prints.xy);
    print_add(track, at - place, prints.zw);
  }
  track.rim *= 1.0 - track.depth;
  track.depth *= frame.tracks.w;
  track.rim *= frame.tracks.w;
  return track;
}

#endif
