// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#import <Metal/stubs.h>
#import "MPSImageFilterInternal.h"
#include <math.h>
#include <stdint.h>

#if __OBJC2__

// Keep the members scalar so the Objective-C and MSL layouts agree.
typedef struct {
    float sigma;
    int32_t radius;
    uint32_t width, height;
    int32_t sourceOffset;
    uint32_t originX, originY;
    uint32_t vertical, edgeMode;
} MPSBlurPass;

// A Gaussian is separable: a horizontal and a vertical pass, with a float texture between them. A pixel
// beyond the image is zero, or the nearest edge pixel with the clamp edge mode; the weights always sum to one over
// the whole window, so the zero mode darkens the borders.
static NSString *const blurShader = @""
#include "mps/filter-region.metal.inc"
#include "mps/filter-gaussian.metal.inc"
;

static void encodePass(id<MTLCommandBuffer> commandBuffer, id<MTLComputePipelineState> pipeline,
                       id<MTLTexture> source, id<MTLTexture> destination, const MPSBlurPass *pass) {
    id<MTLTexture> textures[] = {source, destination};
    MPSImageDispatch(commandBuffer, pipeline, textures, 2, pass, sizeof(*pass), nil, pass->width, pass->height);
}

@implementation MPSImageGaussianBlur {
    float _sigma;
    float _radius;
    id<MTLComputePipelineState> _pipeline;
}

- (void)mpsSetRadius:(float)radius {
    _radius = radius;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device sigma:(float)sigma {
    if (!(sigma > 0.0f) || !isfinite(sigma)) {
        [self release];
        [NSException raise:NSInvalidArgumentException format:@"The sigma of a Gaussian blur has to be greater than 0"];
    }
    if ((self = [super initWithDevice:device])) {
        _sigma = sigma;
    }
    return self;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    [self release];
    [NSException raise:NSInvalidArgumentException format:@"Use initWithDevice:sigma: to create an MPSImageGaussianBlur"];
    return nil;
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        _sigma = [coder decodeFloatForKey:@"sigma"];
        if (!(_sigma > 0.0f) || !isfinite(_sigma)) {
            [self release];
            [NSException raise:NSInvalidUnarchiveOperationException format:@"Invalid MPS Gaussian sigma in archive"];
        }
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [coder encodeFloat:_sigma forKey:@"sigma"];
}

- (MPSRegion)sourceRegionForDestinationSize:(MTLSize)size {
    NSUInteger diameter = 2 * (NSUInteger)MIN(ceil(3.7 * _sigma), 1024.0) + 1;
    return MPSFilterWindowSourceRegion(self, size, diameter, diameter);
}

- (void)dealloc {
    [_pipeline release];
    [super dealloc];
}

- (float)sigma {
    return _sigma;
}

- (instancetype)newKernelWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    return [[[self class] allocWithZone:zone] initWithDevice:device sigma:_sigma];
}

- (id<MTLComputePipelineState>)blurPipeline {
    @synchronized (self) {
        if (!_pipeline) {
            _pipeline = MPSImageNewPipeline(self.device, blurShader, @"blurImage");
        }
        return _pipeline;
    }
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                sourceTexture:(id<MTLTexture>)sourceTexture
           destinationTexture:(id<MTLTexture>)destinationTexture {
    if (!self.device || commandBuffer.device != self.device ||
        sourceTexture.device != self.device || destinationTexture.device != self.device ||
        sourceTexture == destinationTexture || sourceTexture.textureType != MTLTextureType2D ||
        destinationTexture.textureType != MTLTextureType2D) {
        [NSException raise:NSInvalidArgumentException
                    format:@"MPS Gaussian blur requires distinct 2D textures and a command buffer on the kernel device"];
    }
    const MTLRegion clip = self.clipRect;
    if (clip.origin.x >= destinationTexture.width || clip.origin.y >= destinationTexture.height ||
        clip.origin.z != 0 || !clip.size.depth) {
        return;
    }
    const NSUInteger width = MIN(clip.size.width, destinationTexture.width - clip.origin.x);
    const NSUInteger height = MIN(clip.size.height, destinationTexture.height - clip.origin.y);
    if (!width || !height) {
        return;
    }
    const MPSOffset offset = self.offset;
    const uint32_t edgeMode = (uint32_t)self.edgeMode;
    // Use the documented extent estimate for the Gaussian taps.
    const int32_t radius = (int32_t)MIN(_radius > 0.0f ? _radius : ceil(3.7 * _sigma), 1024.0);

    // The pass over the rows reads the source at the offset horizontally and keeps the rows of the source; the pass over
    // the columns reads those at the offset vertically and writes the clip rectangle.
    MPSBlurPass horizontal = { .sigma = _sigma, .radius = radius, .edgeMode = edgeMode };
    horizontal.width = (uint32_t)width;
    horizontal.height = (uint32_t)sourceTexture.height;
    horizontal.sourceOffset = MPSImageShaderOffset(offset.x);
    MPSBlurPass vertical = horizontal;
    vertical.width = (uint32_t)width;
    vertical.height = (uint32_t)height;
    vertical.sourceOffset = MPSImageShaderOffset(offset.y);
    vertical.originX = (uint32_t)clip.origin.x;
    vertical.originY = (uint32_t)clip.origin.y;
    vertical.vertical = 1;

    id<MTLComputePipelineState> pipeline = [self blurPipeline];
    MTLTextureDescriptor *descriptor = [MTLTextureDescriptor
        texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA32Float
                                      width:width height:sourceTexture.height mipmapped:NO];
    descriptor.storageMode = MTLStorageModePrivate;
    descriptor.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
    id<MTLTexture> intermediate = [self.device newTextureWithDescriptor:descriptor];
    if (!intermediate) {
        [NSException raise:NSGenericException format:@"Couldn't allocate an intermediate MPS Gaussian blur texture"];
    }
    @try {
        if (!commandBuffer.retainedReferences) {
            [commandBuffer addCompletedHandler:^(id<MTLCommandBuffer> buffer) {
                (void)[intermediate self];
                (void)[pipeline self];
            }];
        }
        encodePass(commandBuffer, pipeline, sourceTexture, intermediate, &horizontal);
        encodePass(commandBuffer, pipeline, intermediate, destinationTexture, &vertical);
    } @finally {
        [intermediate release];
    }
}

@end

#else

@implementation MPSImageGaussianBlur
MTL_UNSUPPORTED_CLASS
@end

#endif
