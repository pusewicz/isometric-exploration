#ifndef CLOTH_SLANG
#define CLOTH_SLANG

float4 spline(float t) {
  return 0.5 * float4(t * (-1.0 + t * (2.0 - t)), 2.0 + t * t * (-5.0 + 3.0 * t), t * (1.0 + t * (4.0 - 3.0 * t)), t * t * (t - 1.0));
}

float4 spline_slope(float t) {
  return 0.5 * float4(-1.0 + t * (4.0 - 3.0 * t), t * (-10.0 + 9.0 * t), 1.0 + t * (8.0 - 9.0 * t), t * (-2.0 + 3.0 * t));
}

float3 cloth_offset(int index, float2 place, out float3 slope_x, out float3 slope_y) {
  float2 cells = float2(CLOTH_COLUMNS - 1, CLOTH_ROWS - 1);
  float2 at = saturate(place) * cells;
  int2 cell = min(int2(at), int2(CLOTH_COLUMNS - 2, CLOTH_ROWS - 2));
  float2 part = at - float2(cell);
  float4 x = spline(part.x);
  float4 y = spline(part.y);
  float4 dx = spline_slope(part.x) * cells.x;
  float4 dy = spline_slope(part.y) * cells.y;
  float3 sum = 0.0;
  slope_x = 0.0;
  slope_y = 0.0;
  for (int row = 0; row < 4; row++) {
    for (int column = 0; column < 4; column++) {
      int2 from = clamp(cell + int2(column, row) - 1, int2(0), int2(CLOTH_COLUMNS - 1, CLOTH_ROWS - 1));
      float3 offset = frame.cloth_points[(index * CLOTH_ROWS + from.y) * CLOTH_COLUMNS + from.x].xyz;
      sum += offset * x[column] * y[row];
      slope_x += offset * dx[column] * y[row];
      slope_y += offset * x[column] * dy[row];
    }
  }
  return sum;
}
#endif
