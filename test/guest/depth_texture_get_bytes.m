// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
//
// QUIRK test for the depth read of Indium's ConcreteTexture::downloadRegion: -getBytes:bytesPerRow:fromRegion:mipmapLevel:
// on a shared Depth32Float texture reads the depth that a render pass drew into it (storeAction store). The drawn
// triangle covers the whole target at depth 0.25 over a cleared 1.0. Exits 77 when there is no Metal device.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdio.h>

static int failures;
#define CHECK(c, ...) do { if (!(c)) { printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); failures++; } } while (0)

static NSString *const source =
    @"#include <metal_stdlib>\n"
    "using namespace metal;\n"
    "vertex float4 fullscreen(uint i [[vertex_id]]) {\n"
    "    float2 p = float2((i << 1) & 2, i & 2);\n"
    "    return float4(p * 2.0f - 1.0f, 0.25f, 1.0f);\n"
    "}\n"
    "fragment float4 shade() { return float4(1.0f); }\n";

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
        MTLTextureDescriptor *depthDescriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatDepth32Float width:16 height:12 mipmapped:NO];
        depthDescriptor.usage = MTLTextureUsageRenderTarget;
        depthDescriptor.storageMode = MTLStorageModeShared;
        id<MTLTexture> depth = [device newTextureWithDescriptor:depthDescriptor];
        MTLTextureDescriptor *colorDescriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:16 height:12 mipmapped:NO];
        colorDescriptor.usage = MTLTextureUsageRenderTarget;
        colorDescriptor.storageMode = MTLStorageModePrivate;
        id<MTLTexture> color = [device newTextureWithDescriptor:colorDescriptor];

        MTLRenderPipelineDescriptor *pipelineDescriptor = [[MTLRenderPipelineDescriptor alloc] init];
        pipelineDescriptor.vertexFunction = [library newFunctionWithName:@"fullscreen"];
        pipelineDescriptor.fragmentFunction = [library newFunctionWithName:@"shade"];
        pipelineDescriptor.colorAttachments[0].pixelFormat = MTLPixelFormatRGBA8Unorm;
        pipelineDescriptor.depthAttachmentPixelFormat = MTLPixelFormatDepth32Float;
        id<MTLRenderPipelineState> pipeline = [device newRenderPipelineStateWithDescriptor:pipelineDescriptor error:&error];
        MTLDepthStencilDescriptor *stateDescriptor = [[MTLDepthStencilDescriptor alloc] init];
        stateDescriptor.depthCompareFunction = MTLCompareFunctionLess;
        stateDescriptor.depthWriteEnabled = YES;
        id<MTLDepthStencilState> state = [device newDepthStencilStateWithDescriptor:stateDescriptor];
        CHECK(depth != nil && color != nil && pipeline != nil && state != nil, "the objects are made: %s", error.description.UTF8String);
        if (pipeline == nil || depth == nil) {
            return 1;
        }

        MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
        pass.colorAttachments[0].texture = color;
        pass.colorAttachments[0].loadAction = MTLLoadActionClear;
        pass.colorAttachments[0].storeAction = MTLStoreActionDontCare;
        pass.depthAttachment.texture = depth;
        pass.depthAttachment.loadAction = MTLLoadActionClear;
        pass.depthAttachment.clearDepth = 1.0;
        pass.depthAttachment.storeAction = MTLStoreActionStore;
        id<MTLCommandQueue> queue = [device newCommandQueue];
        id<MTLCommandBuffer> commands = [queue commandBuffer];
        id<MTLRenderCommandEncoder> encoder = [commands renderCommandEncoderWithDescriptor:pass];
        [encoder setRenderPipelineState:pipeline];
        [encoder setDepthStencilState:state];
        [encoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
        [encoder endEncoding];
        [commands commit];
        [commands waitUntilCompleted];

        float value = -1;
        [depth getBytes:&value bytesPerRow:16 * 4 fromRegion:MTLRegionMake2D(5, 4, 1, 1) mipmapLevel:0];
        CHECK(value > 0.249f && value < 0.251f, "the depth the pass stored is 0.25 (got %f)", value);
    }
    if (failures == 0)
        printf("PASS\n");
    return failures ? 1 : 0;
}
