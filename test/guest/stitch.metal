// Copyright (C) 2026 Lubos Dolezel
// Functions for function_stitching.m. Compiled on macOS: xcrun metal -std=metal3.2 -o stitch.metallib stitch.metal
#include <metal_stdlib>
using namespace metal;

constant float weights[4] = { 1.0f, 10.0f, 100.0f, 1000.0f };
float weighted(float value, uint at) { return value * weights[at & 3]; }

[[stitchable]] float add2(float a, float b) { return a + b; }
[[stitchable]] float scale2(float a, float b) { return a * b; }

// Two functions that use the same helper function and the same program scope table.
[[stitchable]] float firstWeight(float a) { return weighted(a, 1); }
[[stitchable]] float secondWeight(float a) { return weighted(a, 2); }

[[stitchable]] bool4 makeFlags(float x) { return bool4(x > 0.5f, x > 1.5f, x > 2.5f, x > 3.5f); }
[[stitchable]] bool4 combineFlags(bool4 a, bool4 b) { return a && b; }
[[stitchable]] float countFlags(bool4 f) { return float(f.x) + float(f.y) * 2 + float(f.z) * 4 + float(f.w) * 8; }

[[stitchable]] void toShared(threadgroup float *values, float value) { values[1] = value; }
[[stitchable]] float fromShared(threadgroup const float *values) { return values[1]; }

[[stitchable]] float4 fromTexture(texture2d<float> t, sampler s, float2 p) { return t.sample(s, p, level(0)); }

constant float scaleConstant [[function_constant(0)]];
[[stitchable]] float scaled(float a) { return a * scaleConstant; }

// What the stitched functions are called through.
[[visible]] float combined(float a, float b);
[[visible]] float single(float a);
[[visible]] float shared(threadgroup float *values, float value);
[[visible]] float4 sampled(texture2d<float> t, sampler s, float2 p);

kernel void callCombined(device const float *in [[buffer(0)]], device float *out [[buffer(1)]], uint at [[thread_position_in_grid]])
{
	out[at] = combined(in[at], float(at));
}

kernel void callSingle(device float *out [[buffer(0)]], uint at [[thread_position_in_grid]])
{
	out[at] = single(float(at + 1));
}

kernel void callShared(device float *out [[buffer(0)]], threadgroup float *values [[threadgroup(0)]], uint at [[thread_position_in_grid]])
{
	out[at] = shared(values, float(at) + 7);
}

kernel void callSampled(device float4 *out [[buffer(0)]], texture2d<float> t [[texture(0)]], uint at [[thread_position_in_grid]])
{
	constexpr sampler s(filter::nearest);
	out[at] = sampled(t, s, float2((float(at) + 0.5f) / 4.0f, 0.5f));
}
