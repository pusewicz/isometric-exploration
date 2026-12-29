[shader("vertex")]
float4 vertex_main(uint index : SV_VertexID) : SV_Position {
  float2 corner = float2(float((index << 1) & 2), float(index & 2));
  return float4(corner * float2(2.0, -2.0) + float2(-1.0, 1.0), 0.0, 1.0);
}
