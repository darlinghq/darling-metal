// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#import <Metal/stubs.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#import "MPSImageFilterInternal.h"

#if __OBJC2__

typedef struct {
    MPSFilterRegion region;
    int32_t kernelWidth, kernelHeight;
    float bias, scale;
} MPSPyramidPass;

static NSString *const pyramidShader = @""
#include "mps/filter-region.metal.inc"
#include "mps/filter-pyramid.metal.inc"
;

static NSArray *mipLevels(id<MTLTexture> texture) {
    NSMutableArray *levels = [NSMutableArray arrayWithCapacity:texture.mipmapLevelCount];
    for (NSUInteger level = 0; level < texture.mipmapLevelCount; level++) {
        id<MTLTexture> view = [[texture newTextureViewWithPixelFormat:texture.pixelFormat textureType:MTLTextureType2D
                                                               levels:NSMakeRange(level, 1) slices:NSMakeRange(0, 1)] autorelease];
        if (!view) {
            [NSException raise:NSInvalidArgumentException format:@"Couldn't view an MPS pyramid mipmap level"];
        }
        [levels addObject:view];
    }
    return levels;
}

static void pyramidCopy(id<MTLCommandBuffer> commandBuffer, id<MTLTexture> source, id<MTLTexture> destination,
                        MPSFilterRegion region) {
    MPSPyramidPass pass = {.region = region};
    const id<MTLTexture> textures[] = {source, destination};
    MPSFilterDispatch(commandBuffer, pyramidShader, @"mpsPyramidCopy", textures, 2, &pass, sizeof(pass),
                      nil, region.width, region.height);
}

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
    // GUESS: the documentation is silent on custom size limits; bound the kernel allocation.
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
        // QUIRK: the edge mode starts as Zero, so the borders of the next level darken. Undocumented; observed on macOS 27.3,
        // arm64 (tier 2). Test: mps_filters.
        self.edgeMode = MPSImageEdgeModeZero;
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

- (instancetype)newKernelWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    return [[[self class] allocWithZone:zone] initWithDevice:device kernelWidth:_kernelWidth
                                                kernelHeight:_kernelHeight weights:_weights];
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        @try {
            _kernelWidth = [coder decodeInt64ForKey:@"kernelWidth"];
            _kernelHeight = [coder decodeInt64ForKey:@"kernelHeight"];
            NSData *weights = MPSFilterDecodeWeights(coder, _kernelWidth, _kernelHeight, NO);
            _weights = malloc(weights.length);
            if (!_weights) {
                [NSException raise:NSMallocException format:@"Couldn't restore the MPS pyramid weights"];
            }
            memcpy(_weights, weights.bytes, weights.length);
        } @catch (id exception) {
            [self release];
            @throw;
        }
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [coder encodeInt64:_kernelWidth forKey:@"kernelWidth"];
    [coder encodeInt64:_kernelHeight forKey:@"kernelHeight"];
    [coder encodeObject:[NSData dataWithBytes:_weights length:_kernelWidth * _kernelHeight * sizeof(float)]
                 forKey:@"weights"];
}

- (void)dealloc {
    free(_weights);
    [super dealloc];
}

- (uint32_t)mpsPyramidKind {
    if ([self isKindOfClass:[MPSImageLaplacianPyramidSubtract class]]) return 1;
    if ([self isKindOfClass:[MPSImageLaplacianPyramidAdd class]]) return 2;
    if ([self isKindOfClass:[MPSImageGaussianPyramid class]]) return 0;
    [NSException raise:NSInvalidArgumentException format:@"%@ requires a concrete pyramid operation", self.class];
    return 0;
}

- (void)mpsEncodeLevels:(id<MTLCommandBuffer>)commandBuffer source:(NSArray *)source destination:(NSArray *)destination
                   kind:(uint32_t)kind {
    MPSPyramidPass pass = {.kernelWidth = (int32_t)_kernelWidth, .kernelHeight = (int32_t)_kernelHeight};
    pass.region.kind = kind;
    pass.region.edgeMode = self.edgeMode;
    if (kind) {
        MPSImageLaplacianPyramid *laplacian = (MPSImageLaplacianPyramid *)self;
        pass.bias = laplacian.laplacianBias;
        pass.scale = laplacian.laplacianScale;
        if (kind == 2 && pass.scale == 0.0f) {
            [NSException raise:NSInvalidArgumentException format:@"Laplacian pyramid reconstruction requires a nonzero scale"];
        }
    }
    NSUInteger count = source.count;
    if (!count || !destination.count || (kind && destination.count < count - 1)) {
        [NSException raise:NSInvalidArgumentException format:@"Incompatible MPS pyramid mipmap chains"];
    }
    MPSImageKeepAlive(commandBuffer, @[source, destination]);
    if (kind == 2 && destination.count >= count) {
        id<MTLTexture> top = source[count - 1], output = destination[count - 1];
        pyramidCopy(commandBuffer, top, output, (MPSFilterRegion){.width = (uint32_t)top.width, .height = (uint32_t)top.height});
    }
    if (count < 2) {
        return;
    }
    id<MTLBuffer> weights = MPSFilterBuffer(commandBuffer, _weights, _kernelWidth * _kernelHeight * sizeof(float));
    for (NSUInteger i = 1; i < count; i++) {
        NSUInteger level = kind == 2 ? count - i - 1 : kind == 1 ? i - 1 : i;
        id<MTLTexture> dst = destination[level];
        pass.region.width = (uint32_t)dst.width;
        pass.region.height = (uint32_t)dst.height;
        if (!kind) {
            const id<MTLTexture> textures[] = {source[level - 1], dst};
            MPSFilterDispatch(commandBuffer, pyramidShader, @"reducePyramid", textures, 2, &pass, sizeof(pass),
                              weights, dst.width, dst.height);
        } else {
            id<MTLTexture> coarse = kind == 2 && i > 1 ? destination[level + 1] : source[level + 1];
            const id<MTLTexture> textures[] = {source[level], coarse, dst};
            MPSFilterDispatch(commandBuffer, pyramidShader, @"mpsPyramidCombine", textures, 3, &pass, sizeof(pass),
                              weights, dst.width, dst.height);
        }
    }
}

- (BOOL)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer inPlaceTexture:(id<MTLTexture> *)texture
        fallbackCopyAllocator:(MPSCopyAllocator)allocator {
    id<MTLTexture> target = texture ? *texture : nil;
    if (!target || [self mpsPyramidKind] != 0) {
        return NO;
    }
    MPSImageCheckTextures(self, commandBuffer, &target, 1, 1);
    NSArray *levels = mipLevels(target);
    [self mpsEncodeLevels:commandBuffer source:levels destination:levels kind:0];
    return YES;
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceTexture:(id<MTLTexture>)source
           destinationTexture:(id<MTLTexture>)destination {
    uint32_t kind = [self mpsPyramidKind];
    if (!kind) {
        [NSException raise:NSInvalidArgumentException format:@"MPSImageGaussianPyramid requires in-place encoding"];
    }
    const id<MTLTexture> textures[] = {source, destination};
    MPSImageCheckTextures(self, commandBuffer, textures, 1, 2);
    if (source.width != destination.width || source.height != destination.height ||
        MPSFilterChannels(source.pixelFormat) != MPSFilterChannels(destination.pixelFormat)) {
        [NSException raise:NSInvalidArgumentException format:@"Laplacian pyramid textures must have matching dimensions and channel counts"];
    }
    [self mpsEncodeLevels:commandBuffer source:mipLevels(source) destination:mipLevels(destination) kind:kind];
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceImage:(MPSImage *)sourceImage
            destinationImage:(MPSImage *)destinationImage {
    if (!sourceImage || !destinationImage || sourceImage.featureChannels != destinationImage.featureChannels) {
        [NSException raise:NSInvalidArgumentException format:@"MPS pyramid images must have matching feature channels"];
    }
    MPSImageEncodePlanesWithLevels(self, commandBuffer, @[sourceImage], destinationImage, MPSRectNoClip, YES,
                                  ^(NSArray *inputs, id<MTLTexture> output) {
        [self encodeToCommandBuffer:commandBuffer sourceTexture:inputs[0] destinationTexture:output];
    });
}

@end

@implementation MPSImageGaussianPyramid
@end

#else

@implementation MPSImagePyramid
MTL_UNSUPPORTED_CLASS
@dynamic kernelWidth, kernelHeight;
@end

@implementation MPSImageGaussianPyramid
@end

#endif
