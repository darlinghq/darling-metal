// Copyright (C) 2026 Lubos Dolezel
#include <metal_stdlib>
using namespace metal;

// Writes a texel of the mipmap level given in a buffer: the level is only known when the kernel runs.
kernel void write_level(texture2d<float, access::write> target [[texture(0)]],
	constant uint& level [[buffer(0)]],
	uint2 gid [[thread_position_in_grid]])
{
	target.write(float4(float(level) + 1.0, float(gid.x), float(gid.y), 1.0), gid, level);
}

// Writes level 1, a level that is not 0 but is known when the kernel is compiled.
kernel void write_level_one(texture2d<float, access::write> target [[texture(0)]],
	uint2 gid [[thread_position_in_grid]])
{
	target.write(float4(0.5, float(gid.x), float(gid.y), 1.0), gid, 1);
}
