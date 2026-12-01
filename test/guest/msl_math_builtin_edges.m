// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
//
// Edge values of MSL math, relational and integer builtins, run on the GPU through a library compiled from source:
// sinh and cosh at the ends of their range (finite up to an argument of about 89.4, and not 1e-7 off near zero),
// median3 and min3/max3 of floats with NaN operands (median3 of two numbers and a NaN is the smaller number; a NaN
// first or second operand is ignored), the classification functions on -0.0, NaN and infinity, and the integer
// builtins at the edges of their types. The expected values are what an Apple M2 GPU (macOS 27.0.1) answers; the
// test passes there. Prints SKIP without a Metal device.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

static int g_failures;
#define CHECKF(cond, ...) do { if (!(cond)) { printf("FAIL %d: %s: ", __LINE__, #cond); printf(__VA_ARGS__); printf("\n"); g_failures++; } } while (0)

static id<MTLDevice> g_device;
static id<MTLCommandQueue> g_queue;

// Runs `expr` (over a, b, c as floats and ia, ib, ic as ints) once per row of the inputs, and returns the raw 32-bit results.
static uint32_t* run(const char* name, const char* conv, const char* expr, const float (*f)[3], const int32_t (*ints)[3], size_t count)
{
	NSString* src = [NSString stringWithFormat:@"#include <metal_stdlib>\nusing namespace metal;\n"
		"kernel void k(device const float* F [[buffer(0)]], device const int* I [[buffer(1)]], device uint* O [[buffer(2)]], uint i [[thread_position_in_grid]]) {\n"
		"	float a = F[3 * i], b = F[3 * i + 1], c = F[3 * i + 2]; int ia = I[3 * i], ib = I[3 * i + 1], ic = I[3 * i + 2];\n"
		"	uint ua = (uint)ia, ub = (uint)ib, uc = (uint)ic;\n"
		"	O[i] = %s(%s);\n}\n", conv, expr];
	MTLCompileOptions* opts = [[MTLCompileOptions alloc] init];
	opts.fastMathEnabled = NO;
	NSError* error = nil;
	id<MTLLibrary> lib = [g_device newLibraryWithSource:src options:opts error:&error];
	[opts release];
	if (lib == nil) { printf("FAIL: %s: library: %s\n", name, [[error localizedDescription] UTF8String]); g_failures++; return NULL; }
	id<MTLFunction> fn = [lib newFunctionWithName:@"k"];
	id<MTLComputePipelineState> ps = [g_device newComputePipelineStateWithFunction:fn error:&error];
	if (ps == nil) { printf("FAIL: %s: pipeline: %s\n", name, [[error localizedDescription] UTF8String]); g_failures++; return NULL; }
	id<MTLBuffer> bf = [g_device newBufferWithBytes:f length:count * 12 options:MTLResourceStorageModeShared];
	id<MTLBuffer> bi = [g_device newBufferWithBytes:ints length:count * 12 options:MTLResourceStorageModeShared];
	id<MTLBuffer> bo = [g_device newBufferWithLength:count * 4 options:MTLResourceStorageModeShared];
	id<MTLCommandBuffer> cb = [g_queue commandBuffer];
	id<MTLComputeCommandEncoder> e = [cb computeCommandEncoder];
	[e setComputePipelineState:ps];
	[e setBuffer:bf offset:0 atIndex:0]; [e setBuffer:bi offset:0 atIndex:1]; [e setBuffer:bo offset:0 atIndex:2];
	[e dispatchThreads:MTLSizeMake(count, 1, 1) threadsPerThreadgroup:MTLSizeMake(1, 1, 1)];
	[e endEncoding]; [cb commit]; [cb waitUntilCompleted];
	CHECKF(cb.status == MTLCommandBufferStatusCompleted, "%s: status %d", name, (int)cb.status);
	static uint32_t out[64];
	memcpy(out, bo.contents, count * 4);
	[bf release]; [bi release]; [bo release]; [ps release]; [fn release]; [lib release];
	return out;
}

int main(void)
{
	@autoreleasepool {
		g_device = MTLCreateSystemDefaultDevice();
		if (g_device == nil) { printf("SKIP: no Metal device\n"); return 77; }
		g_queue = [g_device newCommandQueue];
		const float inf = INFINITY, nan = NAN;
		const int32_t zeroInts[16][3] = { { 0 } };
		const float zeroFloats[16][3] = { { 0 } };

		// sinh and cosh: finite where the result is (an argument of 89 gives 2.2e38), exact to a relative 1e-5 on the way
		// there and near zero, signed zero and the special values as C gives them
		{
			const float xs[] = { 89.f, -89.f, 88.7f, 20.f, 1.f, 0.9999f, 0.03f, 1e-7f, -1e-7f, 0.f, -0.f, INFINITY, -INFINITY, NAN, 89.4f, 90.f };
			const size_t n = sizeof xs / sizeof xs[0];
			float f[16][3] = { { 0 } };
			for (size_t i = 0; i < n; i++) f[i][0] = xs[i];
			for (int which = 0; which < 2; which++) {
				uint32_t* r = run(which ? "cosh" : "sinh", "as_type<uint>", which ? "cosh(a)" : "sinh(a)", f, zeroInts, n);
				for (size_t i = 0; r && i < n; i++) {
					float got; memcpy(&got, &r[i], 4);
					double want = which ? cosh((double)xs[i]) : sinh((double)xs[i]);
					if (want > 3.4028234e38) want = INFINITY;
					if (want < -3.4028234e38) want = -INFINITY;
					if (isnan(want)) { CHECKF(isnan(got), "%s(%g): got %g, expected NaN", which ? "cosh" : "sinh", xs[i], got); continue; }
					if (isinf(want)) { CHECKF(got == want, "%s(%g): got %g, expected %g", which ? "cosh" : "sinh", xs[i], got, want); continue; }
					if (want == 0) { CHECKF(got == 0 && signbit(got) == signbit(want), "%s(%g): got %g", which ? "cosh" : "sinh", xs[i], got); continue; }
					CHECKF(fabs((got - want) / want) < 1e-5, "%s(%g): got %.9g, expected %.9g", which ? "cosh" : "sinh", xs[i], got, want);
				}
			}
		}
		// median3 / fmedian3: a NaN third operand answers the smaller of the first two (QUIRK in mslc, observed on Apple M2)
		{
			const float f[][3] = {
				{ 0.f, -1.f, nan }, { 1.f, 710.f, nan }, { inf, -100.f, nan }, { -3.4028235e38f, -inf, nan }, { 100.f, -0.f, nan },
				{ nan, 0.f, nan }, { 20.f, nan, nan },
				{ 1.f, 3.f, 2.f }, { 3.f, 1.f, 2.f }, { -inf, inf, 0.f },
			};
			const float expected[] = { -1.f, 1.f, -100.f, -inf, -0.f, 0.f, 20.f, 2.f, 2.f, 0.f };
			uint32_t* r = run("median3", "as_type<uint>", "median3(a, b, c)", f, zeroInts, 10);
			for (int i = 0; r && i < 10; i++)
				CHECKF(*(float*)&r[i] == expected[i], "median3(%g, %g, %g): got %g, expected %g", f[i][0], f[i][1], f[i][2], *(float*)&r[i], expected[i]);
		}
		// min3 / max3 ignore a NaN operand in every position
		{
			const float f[][3] = { { nan, 1.f, 2.f }, { 1.f, nan, 2.f }, { 1.f, 2.f, nan }, { nan, nan, 5.f }, { -inf, 7.f, inf } };
			const float mins[] = { 1.f, 1.f, 1.f, 5.f, -inf };
			const float maxs[] = { 2.f, 2.f, 2.f, 5.f, inf };
			uint32_t* r = run("min3", "as_type<uint>", "min3(a, b, c)", f, zeroInts, 5);
			for (int i = 0; r && i < 5; i++) CHECKF(*(float*)&r[i] == mins[i], "min3 row %d: got %g, expected %g", i, *(float*)&r[i], mins[i]);
			r = run("max3", "as_type<uint>", "max3(a, b, c)", f, zeroInts, 5);
			for (int i = 0; r && i < 5; i++) CHECKF(*(float*)&r[i] == maxs[i], "max3 row %d: got %g, expected %g", i, *(float*)&r[i], maxs[i]);
		}
		// classification
		{
			const float f[][3] = { { -0.f, 0.f, 0.f }, { nan, 1.f, 0.f }, { inf, -inf, 0.f }, { 1.f, 2.f, 0.f }, { 1e-40f, 0.f, 0.f } };
			const uint32_t signbitExpected[] = { 1, 0, 0, 0, 0 };
			const uint32_t isnanExpected[] = { 0, 1, 0, 0, 0 };
			const uint32_t isinfExpected[] = { 0, 0, 1, 0, 0 };
			const uint32_t isfiniteExpected[] = { 1, 0, 0, 1, 1 };
			const uint32_t isorderedExpected[] = { 1, 0, 1, 1, 1 };
			uint32_t* r = run("signbit", "(uint)", "signbit(a)", f, zeroInts, 5);
			for (int i = 0; r && i < 5; i++) CHECKF(r[i] == signbitExpected[i], "signbit row %d: %u", i, r[i]);
			r = run("isnan", "(uint)", "isnan(a)", f, zeroInts, 5);
			for (int i = 0; r && i < 5; i++) CHECKF(r[i] == isnanExpected[i], "isnan row %d: %u", i, r[i]);
			r = run("isinf", "(uint)", "isinf(a)", f, zeroInts, 5);
			for (int i = 0; r && i < 5; i++) CHECKF(r[i] == isinfExpected[i], "isinf row %d: %u", i, r[i]);
			r = run("isfinite", "(uint)", "isfinite(a)", f, zeroInts, 5);
			for (int i = 0; r && i < 5; i++) CHECKF(r[i] == isfiniteExpected[i], "isfinite row %d: %u", i, r[i]);
			r = run("isordered", "(uint)", "isordered(a, b)", f, zeroInts, 5);
			for (int i = 0; r && i < 5; i++) CHECKF(r[i] == isorderedExpected[i], "isordered row %d: %u", i, r[i]);
		}
		// integer builtins at the edges of their types
		{
			const int32_t v[][3] = { { INT32_MIN, INT32_MAX, 1 }, { INT32_MAX, 1, -1 }, { 0, 0, 0 }, { -1, 1, 5 } };
			uint32_t* r = run("absdiff", "(uint)", "absdiff(ia, ib)", zeroFloats, v, 4);
			CHECKF(r && r[0] == 0xFFFFFFFFu && r[1] == (uint32_t)(INT32_MAX - 1) && r[2] == 0 && r[3] == 2, "absdiff of ints");
			r = run("addsat", "as_type<uint>", "addsat(ia, ib)", zeroFloats, v, 4);
			CHECKF(r && (int32_t)r[0] == -1 && (int32_t)r[1] == INT32_MAX && (int32_t)r[3] == 0, "addsat of ints saturates");
			r = run("addsat uint", "(uint)", "addsat(ua, ub)", zeroFloats, v, 4);
			CHECKF(r && r[3] == 0xFFFFFFFFu && r[1] == 0x80000000u, "addsat of uints saturates at the maximum: %x %x", r ? r[3] : 0, r ? r[1] : 0);
			r = run("subsat", "as_type<uint>", "subsat(ia, ib)", zeroFloats, v, 4);
			CHECKF(r && (int32_t)r[0] == INT32_MIN && (int32_t)r[1] == INT32_MAX - 1 && (int32_t)r[3] == -2, "subsat of ints saturates");
			r = run("subsat uint", "(uint)", "subsat(ua, ub)", zeroFloats, v, 4);
			CHECKF(r && r[0] == 1 && r[1] == 0x7FFFFFFEu && r[2] == 0 && r[3] == 0xFFFFFFFEu, "subsat of uints: %x %x %x %x", r ? r[0] : 0, r ? r[1] : 0, r ? r[2] : 0, r ? r[3] : 0);
			r = run("subsat uint floor", "(uint)", "subsat(ub, ua)", zeroFloats, v, 4);
			CHECKF(r && r[0] == 0 && r[1] == 0 && r[3] == 0, "subsat of uints stops at 0: %x %x %x", r ? r[0] : 0, r ? r[1] : 0, r ? r[3] : 0);
			const int32_t w[][3] = { { 0, 0, 0 }, { 8, 0, 0 }, { INT32_MIN, 0, 0 }, { 1, 0, 0 } };
			r = run("ctz", "as_type<uint>", "ctz(ia)", zeroFloats, w, 4);
			CHECKF(r && r[0] == 32 && r[1] == 3 && r[2] == 31 && r[3] == 0, "ctz of ints: %u %u %u %u", r ? r[0] : 0, r ? r[1] : 0, r ? r[2] : 0, r ? r[3] : 0);
			r = run("ctz short", "(uint)", "ctz((short)ia)", zeroFloats, w, 4);
			CHECKF(r && r[0] == 16 && r[1] == 3, "ctz of shorts: %u %u", r ? r[0] : 0, r ? r[1] : 0);
		}
	}
	if (g_failures == 0) printf("PASS\n"); else printf("FAILED (%d)\n", g_failures);
	return g_failures ? 1 : 0;
}
