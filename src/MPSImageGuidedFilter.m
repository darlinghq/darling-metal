// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#import <Metal/stubs.h>
#include <stdint.h>
#import "MPSImageInternal.h"

#if __OBJC2__

// Keep the members scalar so the Objective-C and MSL layouts agree.
typedef struct {
    int32_t before, after;
    uint32_t combined, grayGuide, weighted;
    float epsilon, scale, offset;
} MPSGuidedPass;

// Fit the local linear model of He, Sun and Tang.
// GUESS: the documentation is silent on coefficient resampling; use bilinear interpolation.
static NSString *const guidedShader = @""
#include "mps/filter-guided.metal.inc"
;

static BOOL isSingleChannel(MTLPixelFormat format) {
    switch (format) {
        case MTLPixelFormatR8Unorm:
        case MTLPixelFormatR8Unorm_sRGB:
        case MTLPixelFormatR8Snorm:
        case MTLPixelFormatR16Unorm:
        case MTLPixelFormatR16Snorm:
        case MTLPixelFormatR16Float:
        case MTLPixelFormatR32Float:
            return YES;
        default:
            return NO;
    }
}

static void requireSameSize(id<MTLTexture> first, id<MTLTexture> other) {
    if (first.width != other.width || first.height != other.height) {
        [NSException raise:NSInvalidArgumentException format:@"MPS guided filter textures differ in size"];
    }
}

@implementation MPSImageGuidedFilter {
    NSUInteger _kernelDiameter;
    id<MTLComputePipelineState> _regress, _average, _reconstruct;
}

@synthesize kernelDiameter = _kernelDiameter;

- (instancetype)initWithDevice:(id<MTLDevice>)device kernelDiameter:(NSUInteger)kernelDiameter {
    // GUESS: the documentation is silent on the diameter bound; keep window arithmetic in range.
    if (!kernelDiameter || kernelDiameter > (1 << 16)) {
        [self release];
        [NSException raise:NSInvalidArgumentException format:@"Invalid MPS guided filter kernel diameter"];
    }
    if ((self = [super initWithDevice:device])) {
        _kernelDiameter = kernelDiameter;
        // QUIRK: epsilon starts at 0. Undocumented; observed on macOS 27.3, arm64 (tier 2). Test: mps_filters.
        _epsilon = 0.0f;
        _reconstructScale = 1.0f;
    }
    return self;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    [self release];
    [NSException raise:NSInvalidArgumentException format:@"Use initWithDevice:kernelDiameter:"];
    return nil;
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        _kernelDiameter = [coder decodeInt64ForKey:@"kernelDiameter"];
        if (!_kernelDiameter || _kernelDiameter > (1 << 16)) {
            [self release];
            [NSException raise:NSInvalidUnarchiveOperationException format:@"Invalid MPS guided filter diameter in archive"];
        }
        _epsilon = [coder decodeFloatForKey:@"epsilon"];
        _reconstructScale = [coder decodeFloatForKey:@"reconstructScale"];
        _reconstructOffset = [coder decodeFloatForKey:@"reconstructOffset"];
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [coder encodeInt64:_kernelDiameter forKey:@"kernelDiameter"];
    [coder encodeFloat:_epsilon forKey:@"epsilon"];
    [coder encodeFloat:_reconstructScale forKey:@"reconstructScale"];
    [coder encodeFloat:_reconstructOffset forKey:@"reconstructOffset"];
}

- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSImageGuidedFilter *copy = [[[self class] allocWithZone:zone] initWithDevice:device ?: self.device
                                                                   kernelDiameter:_kernelDiameter];
    copy.epsilon = _epsilon;
    copy.reconstructScale = _reconstructScale;
    copy.reconstructOffset = _reconstructOffset;
    copy.label = self.label;
    copy.options = self.options;
    return copy;
}

- (void)dealloc {
    [_regress release];
    [_average release];
    [_reconstruct release];
    [super dealloc];
}

- (id<MTLComputePipelineState>)pipeline:(id<MTLComputePipelineState> *)pipeline name:(NSString *)name {
    @synchronized (self) {
        if (!*pipeline) {
            *pipeline = MPSImageNewPipeline(self.device, guidedShader, name);
        }
        return *pipeline;
    }
}

// An even diameter has one pixel more before the centre than after it (GUESS).
- (MPSGuidedPass)passCombined:(BOOL)combined guidance:(id<MTLTexture>)guidance {
    return (MPSGuidedPass){
        .before = (int32_t)(_kernelDiameter / 2),
        .after = (int32_t)(_kernelDiameter - 1 - _kernelDiameter / 2),
        .combined = combined,
        .grayGuide = !combined && isSingleChannel(guidance.pixelFormat),
        .epsilon = _epsilon,
        .scale = _reconstructScale,
        .offset = _reconstructOffset,
    };
}

- (void)regress:(id<MTLCommandBuffer>)commandBuffer source:(id<MTLTexture>)source guidance:(id<MTLTexture>)guidance
        weights:(id<MTLTexture>)weights a:(id<MTLTexture>)a b:(id<MTLTexture>)b combined:(BOOL)combined {
    if (b && a == b) {
        [NSException raise:NSInvalidArgumentException format:@"MPS guided filter needs two distinct coefficient textures"];
    }
    const id<MTLTexture> used[] = { source, guidance, weights ?: guidance, a, b ?: a };
    MPSImageCheckTextures(self, commandBuffer, used, 3, 5);
    for (int i = 1; i < 5; i++) {
        requireSameSize(source, used[i]);
    }
    MPSGuidedPass pass = [self passCombined:combined guidance:guidance];
    pass.weighted = weights != nil;
    const NSUInteger width = source.width, height = source.height;
    id<MTLComputePipelineState> regress = [self pipeline:&_regress name:@"guidedRegress"];
    // QUIRK: the regression writes each window's own coefficients; the reconstruction averages
    // them over the windows. Evidence: black box on macOS 27.3, arm64 (tier 2).
    // Test: guest/mps_measured.m.
    id<MTLTexture> unused = nil;
    @try {
        if (!b) {
            unused = MPSImageNewIntermediate(self.device, width, height);
            MPSImageKeepAlive(commandBuffer, @[unused]);
        }
        const id<MTLTexture> textures[] = { source, guidance, weights ?: guidance, a, b ?: unused };
        MPSImageDispatch(commandBuffer, regress, textures, 5, &pass, sizeof(pass), nil, width, height);
    } @finally {
        [unused release];
    }
}

- (void)reconstruct:(id<MTLCommandBuffer>)commandBuffer guidance:(id<MTLTexture>)guidance a:(id<MTLTexture>)a
                  b:(id<MTLTexture>)b destination:(id<MTLTexture>)destination combined:(BOOL)combined {
    const id<MTLTexture> textures[] = { guidance, a, b ?: a, destination };
    MPSImageCheckTextures(self, commandBuffer, textures, 3, 4);
    requireSameSize(guidance, destination);
    requireSameSize(a, textures[2]);
    const MPSGuidedPass pass = [self passCombined:combined guidance:guidance];
    id<MTLComputePipelineState> average = [self pipeline:&_average name:@"guidedAverage"];
    id<MTLTexture> meanA = nil, meanB = nil;
    @try {
        meanA = MPSImageNewIntermediate(self.device, a.width, a.height);
        meanB = MPSImageNewIntermediate(self.device, a.width, a.height);
        MPSImageKeepAlive(commandBuffer, @[meanA, meanB]);
        const id<MTLTexture> averageA[] = { a, meanA };
        MPSImageDispatch(commandBuffer, average, averageA, 2, &pass, sizeof(pass), nil, a.width, a.height);
        const id<MTLTexture> averageB[] = { textures[2], meanB };
        MPSImageDispatch(commandBuffer, average, averageB, 2, &pass, sizeof(pass), nil, a.width, a.height);
        const id<MTLTexture> means[] = { guidance, meanA, meanB, destination };
        MPSImageDispatch(commandBuffer, [self pipeline:&_reconstruct name:@"guidedReconstruct"], means, 4,
                         &pass, sizeof(pass), nil, destination.width, destination.height);
    } @finally {
        [meanA release];
        [meanB release];
    }
}

- (void)encodeRegressionToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                          sourceTexture:(id<MTLTexture>)sourceTexture
                        guidanceTexture:(id<MTLTexture>)guidanceTexture
                         weightsTexture:(id<MTLTexture>)weightsTexture
         destinationCoefficientsTexture:(id<MTLTexture>)destinationCoefficientsTexture {
    [self regress:commandBuffer source:sourceTexture guidance:guidanceTexture weights:weightsTexture
                a:destinationCoefficientsTexture b:nil combined:YES];
}

- (void)encodeRegressionToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                          sourceTexture:(id<MTLTexture>)sourceTexture
                        guidanceTexture:(id<MTLTexture>)guidanceTexture
                         weightsTexture:(id<MTLTexture>)weightsTexture
        destinationCoefficientsTextureA:(id<MTLTexture>)destinationCoefficientsTextureA
        destinationCoefficientsTextureB:(id<MTLTexture>)destinationCoefficientsTextureB {
    if (!destinationCoefficientsTextureB) {
        [NSException raise:NSInvalidArgumentException format:@"MPS guided filter needs both coefficient textures"];
    }
    [self regress:commandBuffer source:sourceTexture guidance:guidanceTexture weights:weightsTexture
                a:destinationCoefficientsTextureA b:destinationCoefficientsTextureB combined:NO];
}

- (void)encodeReconstructionToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                            guidanceTexture:(id<MTLTexture>)guidanceTexture
                        coefficientsTexture:(id<MTLTexture>)coefficientsTexture
                         destinationTexture:(id<MTLTexture>)destinationTexture {
    [self reconstruct:commandBuffer guidance:guidanceTexture a:coefficientsTexture b:nil
          destination:destinationTexture combined:YES];
}

- (void)encodeReconstructionToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                            guidanceTexture:(id<MTLTexture>)guidanceTexture
                       coefficientsTextureA:(id<MTLTexture>)coefficientsTextureA
                       coefficientsTextureB:(id<MTLTexture>)coefficientsTextureB
                         destinationTexture:(id<MTLTexture>)destinationTexture {
    if (!coefficientsTextureB) {
        [NSException raise:NSInvalidArgumentException format:@"MPS guided filter needs both coefficient textures"];
    }
    [self reconstruct:commandBuffer guidance:guidanceTexture a:coefficientsTextureA b:coefficientsTextureB
          destination:destinationTexture combined:NO];
}

@end

#else

@implementation MPSImageGuidedFilter
MTL_UNSUPPORTED_CLASS
@dynamic kernelDiameter, epsilon, reconstructScale, reconstructOffset;
@end

#endif
