// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#import <Metal/stubs.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#import "MPSImageInternal.h"

#if __OBJC2__

typedef struct {
    int32_t kernelWidth, kernelHeight;
    uint32_t clampEdge;
} MPSPyramidPass;

// A level holds the filtered pixels of the level above at the even rows and columns.
// GUESS: the weights are applied as laid out, without the flip of a convolution (the same for symmetric ones),
// and an even sized kernel has its centre at size / 2.
static NSString *const pyramidShader =
    @"#include <metal_stdlib>\n"
    "using namespace metal;\n"
    "struct PyramidPass {\n"
    "    int kernelWidth, kernelHeight;\n"
    "    uint clampEdge;\n"
    "};\n"
    "kernel void reducePyramid(texture2d<float, access::read> src [[texture(0)]],\n"
    "                          texture2d<float, access::write> dst [[texture(1)]],\n"
    "                          constant PyramidPass& p [[buffer(0)]],\n"
    "                          constant float* weights [[buffer(1)]],\n"
    "                          uint2 gid [[thread_position_in_grid]]) {\n"
    "    if (gid.x >= dst.get_width() || gid.y >= dst.get_height()) return;\n"
    "    int lastX = int(src.get_width()) - 1, lastY = int(src.get_height()) - 1;\n"
    "    float4 color = float4(0.0f);\n"
    "    for (int j = 0; j < p.kernelHeight; ++j) {\n"
    "        for (int i = 0; i < p.kernelWidth; ++i) {\n"
    "            int x = 2 * int(gid.x) + i - p.kernelWidth / 2;\n"
    "            int y = 2 * int(gid.y) + j - p.kernelHeight / 2;\n"
    "            if (p.clampEdge || (x >= 0 && y >= 0 && x <= lastX && y <= lastY)) {\n"
    "                uint2 at = uint2(uint(clamp(x, 0, lastX)), uint(clamp(y, 0, lastY)));\n"
    "                color += weights[j * p.kernelWidth + i] * src.read(at);\n"
    "            }\n"
    "        }\n"
    "    }\n"
    "    dst.write(color, gid);\n"
    "}\n";

@implementation MPSImagePyramid {
@protected
    NSUInteger _kernelWidth;
    NSUInteger _kernelHeight;
    float *_weights;
}

@synthesize kernelWidth = _kernelWidth;
@synthesize kernelHeight = _kernelHeight;

- (instancetype)initWithDevice:(id<MTLDevice>)device
                   kernelWidth:(NSUInteger)kernelWidth
                  kernelHeight:(NSUInteger)kernelHeight
                       weights:(const float *)kernelWeights {
    // GUESS: the bound keeps the sizes usable; the framework documents none.
    if (!kernelWidth || !kernelHeight || kernelWidth > 1024 || kernelHeight > 1024 || !kernelWeights) {
        [self release];
        [NSException raise:NSInvalidArgumentException format:@"Invalid MPS image pyramid kernel"];
    }
    if ((self = [super initWithDevice:device])) {
        _kernelWidth = kernelWidth;
        _kernelHeight = kernelHeight;
        const size_t length = kernelWidth * kernelHeight * sizeof(float);
        _weights = malloc(length);
        if (!_weights) {
            [self release];
            return nil;
        }
        memcpy(_weights, kernelWeights, length);
        // GUESS: the edge mode of the documentation's blur is unspecified; clamp does not darken the borders.
        self.edgeMode = MPSImageEdgeModeClamp;
    }
    return self;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device centerWeight:(float)centerWeight {
    const float side = 0.25f - centerWeight / 2;
    const float taps[5] = { side, 0.25f, centerWeight, 0.25f, side };
    float weights[25];
    for (int i = 0; i < 25; i++) {
        weights[i] = taps[i / 5] * taps[i % 5];
    }
    return [self initWithDevice:device kernelWidth:5 kernelHeight:5 weights:weights];
}

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    return [self initWithDevice:device centerWeight:0.375f];
}

- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSImagePyramid *copy = [[[self class] allocWithZone:zone] initWithDevice:device ?: self.device
                                                                  kernelWidth:_kernelWidth
                                                                 kernelHeight:_kernelHeight weights:_weights];
    copy.clipRect = self.clipRect;
    copy.offset = self.offset;
    copy.edgeMode = self.edgeMode;
    copy.label = self.label;
    return copy;
}

- (void)dealloc {
    free(_weights);
    [super dealloc];
}

@end

@implementation MPSImageGaussianPyramid {
    id<MTLComputePipelineState> _pipeline;
}

- (void)dealloc {
    [_pipeline release];
    [super dealloc];
}

// Fills the levels below the first in place; the clip rectangle and the offset do not apply, and the copy
// allocator is not used.
- (BOOL)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
               inPlaceTexture:(id<MTLTexture> *)texture
        fallbackCopyAllocator:(MPSCopyAllocator)copyAllocator {
    id<MTLTexture> target = texture ? *texture : nil;
    MPSImageCheckTextures(self, commandBuffer, &target, 1, 1);
    @synchronized (self) {
        if (!_pipeline) {
            _pipeline = MPSImageNewPipeline(self.device, pyramidShader, @"reducePyramid");
        }
    }
    const MPSPyramidPass pass = {
        .kernelWidth = (int32_t)_kernelWidth,
        .kernelHeight = (int32_t)_kernelHeight,
        .clampEdge = self.edgeMode == MPSImageEdgeModeClamp,
    };
    id<MTLBuffer> weights = [self.device newBufferWithBytes:_weights
                                                    length:_kernelWidth * _kernelHeight * sizeof(float)
                                                   options:MTLResourceStorageModeShared];
    if (!weights) {
        [NSException raise:NSGenericException format:@"Couldn't allocate the MPS image pyramid weights"];
    }
    MPSImageKeepAlive(commandBuffer, @[weights]);
    NSMutableArray *levels = [NSMutableArray array];
    for (NSUInteger level = 0; level < target.mipmapLevelCount; level++) {
        id<MTLTexture> view = [target newTextureViewWithPixelFormat:target.pixelFormat textureType:MTLTextureType2D
                                                             levels:NSMakeRange(level, 1) slices:NSMakeRange(0, 1)];
        if (!view) {
            [weights release];
            [NSException raise:NSInvalidArgumentException format:@"Couldn't view a mipmap level of the texture"];
        }
        [levels addObject:view];
        [view release];
    }
    MPSImageKeepAlive(commandBuffer, levels);
    for (NSUInteger level = 1; level < levels.count; level++) {
        const id<MTLTexture> textures[] = { levels[level - 1], levels[level] };
        MPSImageDispatch(commandBuffer, _pipeline, textures, 2, &pass, sizeof(pass), weights,
                         textures[1].width, textures[1].height);
    }
    [weights release];
    return YES;
}

@end

#else

@implementation MPSImagePyramid
MTL_UNSUPPORTED_CLASS
@dynamic kernelWidth, kernelHeight;
@end

@implementation MPSImageGaussianPyramid
@end

#endif
