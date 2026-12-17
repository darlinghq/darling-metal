// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
//
// A sampler declared in the Metal source with a compare function (constexpr sampler with compare_func::less, the
// kind a shadow lookup uses) compiles, and its function becomes a pipeline: the reflection that mslc emits names the
// compare function, and the embedded sampler that Indium creates has to keep it. The expectation follows the Metal
// Shading Language specification, in which a sampler declared in the source can carry any compare function.
// Exits 77 when there is no Metal device.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdio.h>

static int failures;
#define CHECK(c, ...) do { if (!(c)) { printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); failures++; } } while (0)

static NSString *const source =
    @"#include <metal_stdlib>\n"
    "using namespace metal;\n"
    "constexpr sampler shadowSampler(coord::normalized, filter::linear, mip_filter::none,\n"
    "                                address::clamp_to_edge, compare_func::less);\n"
    "kernel void lookup(depth2d<float> shadowMap [[texture(0)]], device float *out [[buffer(0)]]) {\n"
    "    out[0] = shadowMap.sample_compare(shadowSampler, float2(0.5f), 0.25f);\n"
    "}\n"
    "fragment float4 shade(float4 position [[position]], depth2d<float> shadowMap [[texture(0)]]) {\n"
    "    return float4(shadowMap.sample_compare(shadowSampler, position.xy, position.z));\n"
    "}\n";

int main(void) {
    @autoreleasepool {
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (device == nil) {
            printf("no Metal device\n");
            return 77;
        }
        NSError *error = nil;
        id<MTLLibrary> library = [device newLibraryWithSource:source options:nil error:&error];
        CHECK(library != nil, "the source compiles: %s", error.description.UTF8String);
        if (library == nil) {
            return 1;
        }
        id<MTLFunction> kernel = [library newFunctionWithName:@"lookup"];
        CHECK(kernel != nil, "the kernel is a function");
        id<MTLComputePipelineState> pipeline = [device newComputePipelineStateWithFunction:kernel error:&error];
        CHECK(pipeline != nil, "the kernel with the comparing sampler is a pipeline: %s", error.description.UTF8String);

        id<MTLFunction> vertex = [[device newLibraryWithSource:@"#include <metal_stdlib>\nusing namespace metal;\n"
            "vertex float4 v(uint i [[vertex_id]]) { return float4(0.0f, 0.0f, 0.0f, 1.0f); }\n" options:nil error:&error]
            newFunctionWithName:@"v"];
        MTLRenderPipelineDescriptor *descriptor = [[MTLRenderPipelineDescriptor alloc] init];
        descriptor.vertexFunction = vertex;
        descriptor.fragmentFunction = [library newFunctionWithName:@"shade"];
        descriptor.colorAttachments[0].pixelFormat = MTLPixelFormatRGBA8Unorm;
        id<MTLRenderPipelineState> render = [device newRenderPipelineStateWithDescriptor:descriptor error:&error];
        CHECK(render != nil, "the fragment function with the comparing sampler is a pipeline: %s", error.description.UTF8String);
    }
    if (failures == 0)
        printf("PASS\n");
    return failures ? 1 : 0;
}
