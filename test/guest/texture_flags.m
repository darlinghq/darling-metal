// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
//
// is_null_texture and sRGB textures that shaders write, through the Metal API:
// - a texture argument that has nil bound at the draw or dispatch tests as null, one that has a texture bound
//   does not, and the binding changes between draws under one pipeline state (Metal Shading Language
//   specification, texture functions; -setFragmentTexture:atIndex: accepts nil);
// - a texture with an sRGB pixel format that a shader writes holds the sRGB-encoded value, as a texture with the
//   plain format holds the value as written.
// Exits 77 when there is no Metal device.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

static int failures;
#define CHECK(c, ...) do { if (!(c)) { printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); failures++; } } while (0)

static NSString *const source =
    @"#include <metal_stdlib>\n"
    "using namespace metal;\n"
    "kernel void probe(texture2d<float> in [[texture(0)]], texture2d<float, access::write> out [[texture(1)]],\n"
    "                  device uint *result [[buffer(0)]]) {\n"
    "    result[0] = is_null_texture(in) ? 1u : 0u;\n"
    "    out.write(float4(0.5f, 0.25f, 0.1f, 0.75f), uint2(0, 0));\n"
    "}\n"
    "vertex float4 fullscreen(uint i [[vertex_id]]) {\n"
    "    float2 p = float2((i << 1) & 2, i & 2);\n"
    "    return float4(p * 2.0f - 1.0f, 0.0f, 1.0f);\n"
    "}\n"
    "fragment float4 shade(texture2d<float> normals [[texture(3)]]) {\n"
    "    return is_null_texture(normals) ? float4(1.0f, 0.0f, 0.0f, 1.0f) : float4(0.0f, 1.0f, 0.0f, 1.0f);\n"
    "}\n";

static id<MTLTexture> makeTexture(id<MTLDevice> device, MTLPixelFormat format, MTLTextureUsage usage) {
    MTLTextureDescriptor *descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:format width:4 height:4 mipmapped:NO];
    descriptor.usage = usage;
    descriptor.storageMode = MTLStorageModeShared;
    return [device newTextureWithDescriptor:descriptor];
}

static void readTexel(id<MTLTexture> texture, uint8_t out[4]) {
    [texture getBytes:out bytesPerRow:16 fromRegion:MTLRegionMake2D(0, 0, 1, 1) mipmapLevel:0];
}

static int encoded(float linear) {
    float value = linear <= 0.0031308f ? 12.92f * linear : 1.055f * powf(linear, 1.0f / 2.4f) - 0.055f;
    return (int)lroundf(value * 255.0f);
}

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
        id<MTLCommandQueue> queue = [device newCommandQueue];

        // compute: a texture bound, then none, under one pipeline state
        id<MTLComputePipelineState> compute = [device newComputePipelineStateWithFunction:[library newFunctionWithName:@"probe"] error:&error];
        CHECK(compute != nil, "the kernel is a pipeline: %s", error.description.UTF8String);
        id<MTLBuffer> result = [device newBufferWithLength:4 options:MTLResourceStorageModeShared];
        id<MTLTexture> bound = makeTexture(device, MTLPixelFormatRGBA8Unorm, MTLTextureUsageShaderRead);
        id<MTLTexture> srgb = makeTexture(device, MTLPixelFormatRGBA8Unorm_sRGB, MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite);
        id<MTLTexture> unorm = makeTexture(device, MTLPixelFormatRGBA8Unorm, MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite);
        CHECK(srgb != nil && unorm != nil, "textures that shaders write are made, an sRGB one among them");
        if (compute == nil || srgb == nil || unorm == nil) {
            return 1;
        }
        uint32_t nullAnswers[3];
        id<MTLTexture> inputs[3] = { bound, nil, bound };
        id<MTLTexture> outputs[3] = { srgb, unorm, unorm };
        for (int i = 0; i < 3; i++) {
            *(uint32_t *)result.contents = 0xdeadbeef;
            id<MTLCommandBuffer> commands = [queue commandBuffer];
            id<MTLComputeCommandEncoder> encoder = [commands computeCommandEncoder];
            [encoder setComputePipelineState:compute];
            [encoder setBuffer:result offset:0 atIndex:0];
            [encoder setTexture:inputs[i] atIndex:0];
            [encoder setTexture:outputs[i] atIndex:1];
            [encoder dispatchThreadgroups:MTLSizeMake(1, 1, 1) threadsPerThreadgroup:MTLSizeMake(1, 1, 1)];
            [encoder endEncoding];
            [commands commit];
            [commands waitUntilCompleted];
            nullAnswers[i] = *(uint32_t *)result.contents;
        }
        CHECK(nullAnswers[0] == 0, "is_null_texture is false with a texture bound (got %u)", nullAnswers[0]);
        CHECK(nullAnswers[1] == 1, "is_null_texture is true with nil bound (got %u)", nullAnswers[1]);
        CHECK(nullAnswers[2] == 0, "is_null_texture is false again once a texture is bound (got %u)", nullAnswers[2]);
        uint8_t srgbTexel[4], unormTexel[4];
        readTexel(srgb, srgbTexel);
        readTexel(unorm, unormTexel);
        const float colour[3] = { 0.5f, 0.25f, 0.1f };
        for (int c = 0; c < 3; c++) {
            CHECK(abs(srgbTexel[c] - encoded(colour[c])) <= 1, "sRGB channel %d holds the encoded value: %d, expected %d", c, srgbTexel[c], encoded(colour[c]));
            CHECK(abs(unormTexel[c] - (int)lroundf(colour[c] * 255.0f)) <= 1, "plain channel %d holds the value as written: %d", c, unormTexel[c]);
        }
        CHECK(abs(srgbTexel[3] - 191) <= 1 && abs(unormTexel[3] - 191) <= 1, "alpha is not encoded");

        // render: the same pipeline state draws twice, with a texture and with nil at the fragment texture index
        MTLRenderPipelineDescriptor *descriptor = [[MTLRenderPipelineDescriptor alloc] init];
        descriptor.vertexFunction = [library newFunctionWithName:@"fullscreen"];
        descriptor.fragmentFunction = [library newFunctionWithName:@"shade"];
        descriptor.colorAttachments[0].pixelFormat = MTLPixelFormatRGBA8Unorm;
        id<MTLRenderPipelineState> render = [device newRenderPipelineStateWithDescriptor:descriptor error:&error];
        CHECK(render != nil, "the render pipeline is made: %s", error.description.UTF8String);
        if (render == nil) {
            return 1;
        }
        id<MTLTexture> sampled = makeTexture(device, MTLPixelFormatRGBA8Unorm, MTLTextureUsageShaderRead);
        id<MTLTexture> fragmentInputs[2] = { sampled, nil };
        const uint8_t expected[2][4] = { { 0, 255, 0, 255 }, { 255, 0, 0, 255 } };
        for (int i = 0; i < 2; i++) {
            id<MTLTexture> target = makeTexture(device, MTLPixelFormatRGBA8Unorm, MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead);
            MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
            pass.colorAttachments[0].texture = target;
            pass.colorAttachments[0].loadAction = MTLLoadActionClear;
            pass.colorAttachments[0].storeAction = MTLStoreActionStore;
            pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 1, 1);
            id<MTLCommandBuffer> commands = [queue commandBuffer];
            id<MTLRenderCommandEncoder> encoder = [commands renderCommandEncoderWithDescriptor:pass];
            [encoder setRenderPipelineState:render];
            [encoder setFragmentTexture:fragmentInputs[i] atIndex:3];
            [encoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
            [encoder endEncoding];
            [commands commit];
            [commands waitUntilCompleted];
            uint8_t pixel[4];
            readTexel(target, pixel);
            CHECK(memcmp(pixel, expected[i], 4) == 0, "draw %d with %s bound: pixel %d,%d,%d,%d", i, fragmentInputs[i] ? "a texture" : "nil", pixel[0], pixel[1], pixel[2], pixel[3]);
        }
    }
    if (failures == 0)
        printf("PASS\n");
    return failures ? 1 : 0;
}
