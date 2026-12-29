// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#import <Metal/stubs.h>
#include <float.h>
#include <stdint.h>
#import "MPSImageFilterInternal.h"

#if __OBJC2__

// Keep the members scalar so the Objective-C and MSL layouts agree.
typedef struct {
    float primaryScale, secondaryScale, bias, minimum, maximum;
    int32_t primaryX, primaryY, secondaryX, secondaryY;
    uint32_t primaryStrideX, primaryStrideY, secondaryStrideX, secondaryStrideY;
    uint32_t width, height, originX, originY;
    uint32_t primaryEdge, secondaryEdge, operation;
} MPSArithmeticPass;

static NSString *const arithmeticShader = @""
#include "mps/filter-region.metal.inc"
#include "mps/filter-arithmetic.metal.inc"
;

// The source pixels read for the clip rectangle of a destination of the given size, stepping by the stride.
static MPSRegion sourceRegion(MTLRegion clip, MTLSize destination, MPSOffset offset, MTLSize stride) {
    const NSUInteger width = clip.origin.x < destination.width ? MIN(clip.size.width, destination.width - clip.origin.x) : 0;
    const NSUInteger height = clip.origin.y < destination.height ? MIN(clip.size.height, destination.height - clip.origin.y) : 0;
    const BOOL empty = !width || !height;
    return (MPSRegion){
        .origin = { (double)offset.x, (double)offset.y, (double)offset.z },
        .size = {
            empty ? 0 : (double)((width - 1) * stride.width + 1),
            empty ? 0 : (double)((height - 1) * stride.height + 1),
            empty ? 0 : 1,
        },
    };
}

@implementation MPSBinaryImageKernel

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    if ((self = [super initWithDevice:device])) {
        _clipRect = MPSRectNoClip;
    }
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        _clipRect = MPSImageDecodeClip(coder);
        _primaryOffset = MPSImageDecodeOffset(coder, @"primaryOffset");
        _secondaryOffset = MPSImageDecodeOffset(coder, @"secondaryOffset");
        _primaryEdgeMode = (MPSImageEdgeMode)[coder decodeInt64ForKey:@"primaryEdgeMode"];
        _secondaryEdgeMode = (MPSImageEdgeMode)[coder decodeInt64ForKey:@"secondaryEdgeMode"];
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    MPSImageEncodeClip(coder, _clipRect);
    MPSImageEncodeOffset(coder, _primaryOffset, @"primaryOffset");
    MPSImageEncodeOffset(coder, _secondaryOffset, @"secondaryOffset");
    [coder encodeInt64:(int64_t)_primaryEdgeMode forKey:@"primaryEdgeMode"];
    [coder encodeInt64:(int64_t)_secondaryEdgeMode forKey:@"secondaryEdgeMode"];
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer primaryImage:(MPSImage *)primaryImage
              secondaryImage:(MPSImage *)secondaryImage destinationImage:(MPSImage *)destinationImage {
    if (_primaryOffset.z || _secondaryOffset.z) {
        [NSException raise:NSGenericException format:@"This MPS texture kernel does not sample across feature slices"];
    }
    if (!primaryImage || !secondaryImage || !destinationImage) {
        [NSException raise:NSInvalidArgumentException format:@"The MPS binary image kernel requires three images"];
    }
    MPSBinaryImageKernel *planeKernel = self;
    if (_clipRect.origin.z) {
        planeKernel = [[self copy] autorelease];
        planeKernel.clipRect = MTLRegionMake2D(_clipRect.origin.x, _clipRect.origin.y, _clipRect.size.width, _clipRect.size.height);
    }
    BOOL debugGroup = (self.options & MPSKernelOptionsInsertDebugGroups) != 0;
    if (debugGroup) {
        [commandBuffer pushDebugGroup:self.label ?: NSStringFromClass(self.class)];
    }
    @try {
        NSUInteger depthStrides[] = {1, 1};
        if ([self isKindOfClass:[MPSImageArithmetic class]]) {
            MPSImageArithmetic *arithmetic = (MPSImageArithmetic *)self;
            depthStrides[0] = arithmetic.primaryStrideInPixels.depth;
            depthStrides[1] = arithmetic.secondaryStrideInPixels.depth;
        }
        MPSImageEncodePlanesWithSliceStrides(self, commandBuffer, @[primaryImage, secondaryImage], destinationImage,
                                           _clipRect, NO, depthStrides, ^(NSArray *inputs, id<MTLTexture> output) {
                [planeKernel encodeToCommandBuffer:commandBuffer primaryTexture:[inputs objectAtIndex:0]
                                   secondaryTexture:[inputs objectAtIndex:1] destinationTexture:output];
            });
    } @finally {
        if (debugGroup) {
            [commandBuffer popDebugGroup];
        }
    }
}

- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSBinaryImageKernel *copy = [super copyWithZone:zone device:device];
    copy.primaryOffset = _primaryOffset;
    copy.secondaryOffset = _secondaryOffset;
    copy.primaryEdgeMode = _primaryEdgeMode;
    copy.secondaryEdgeMode = _secondaryEdgeMode;
    copy.clipRect = _clipRect;
    return copy;
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
               primaryTexture:(id<MTLTexture>)primaryTexture
             secondaryTexture:(id<MTLTexture>)secondaryTexture
           destinationTexture:(id<MTLTexture>)destinationTexture {
    [NSException raise:NSGenericException format:@"%@ requires a concrete binary image kernel", self.class];
}

- (MPSRegion)primarySourceRegionForDestinationSize:(MTLSize)destinationSize {
    return sourceRegion(_clipRect, destinationSize, _primaryOffset, MTLSizeMake(1, 1, 1));
}

- (MPSRegion)secondarySourceRegionForDestinationSize:(MTLSize)destinationSize {
    return sourceRegion(_clipRect, destinationSize, _secondaryOffset, MTLSizeMake(1, 1, 1));
}

// The kernels do not work within one texture, so they are in place only through the copy allocator,
// which hands over a retained texture that replaces the original one.
- (BOOL)encodeInPlace:(id<MTLTexture> *)texture other:(id<MTLTexture>)other primary:(BOOL)primary
        commandBuffer:(id<MTLCommandBuffer>)commandBuffer allocator:(MPSCopyAllocator)copyAllocator {
    if (!texture || !*texture || !copyAllocator) {
        return NO;
    }
    id<MTLTexture> original = *texture;
    id<MTLTexture> result = copyAllocator(self, commandBuffer, original);
    if (!result) {
        return NO;
    }
    @try {
        [self encodeToCommandBuffer:commandBuffer primaryTexture:primary ? original : other
                   secondaryTexture:primary ? other : original destinationTexture:result];
    } @catch (id exception) {
        [result release];
        @throw;
    }
    MPSImageKeepAlive(commandBuffer, @[original]);
    [original release];
    *texture = result;
    return YES;
}

- (BOOL)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
        inPlacePrimaryTexture:(id<MTLTexture> *)primaryTexture
             secondaryTexture:(id<MTLTexture>)secondaryTexture
        fallbackCopyAllocator:(MPSCopyAllocator)copyAllocator {
    return [self encodeInPlace:primaryTexture other:secondaryTexture primary:YES
                 commandBuffer:commandBuffer allocator:copyAllocator];
}

- (BOOL)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
               primaryTexture:(id<MTLTexture>)primaryTexture
      inPlaceSecondaryTexture:(id<MTLTexture> *)secondaryTexture
        fallbackCopyAllocator:(MPSCopyAllocator)copyAllocator {
    return [self encodeInPlace:secondaryTexture other:primaryTexture primary:NO
                 commandBuffer:commandBuffer allocator:copyAllocator];
}

@end

@implementation MPSImageArithmetic

- (instancetype)mpsInitWithDevice:(id<MTLDevice>)device {
    if ((self = [super initWithDevice:device])) {
        _primaryScale = 1.0f;
        _secondaryScale = 1.0f;
        _minimumValue = -FLT_MAX;
        _maximumValue = FLT_MAX;
        _primaryStrideInPixels = MTLSizeMake(1, 1, 1);
        _secondaryStrideInPixels = MTLSizeMake(1, 1, 1);
    }
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        _primaryScale = [coder containsValueForKey:@"primaryScale"] ? [coder decodeFloatForKey:@"primaryScale"] : 1.0f;
        _secondaryScale = [coder containsValueForKey:@"secondaryScale"] ? [coder decodeFloatForKey:@"secondaryScale"] : 1.0f;
        _bias = [coder containsValueForKey:@"bias"] ? [coder decodeFloatForKey:@"bias"] : 0.0f;
        _minimumValue = [coder containsValueForKey:@"minimumValue"] ? [coder decodeFloatForKey:@"minimumValue"] : -FLT_MAX;
        _maximumValue = [coder containsValueForKey:@"maximumValue"] ? [coder decodeFloatForKey:@"maximumValue"] : FLT_MAX;
        _primaryStrideInPixels = [coder containsValueForKey:@"primaryStride.x"]
            ? MPSFilterDecodeRegion(coder, @"primaryStride").size : MTLSizeMake(1, 1, 1);
        _secondaryStrideInPixels = [coder containsValueForKey:@"secondaryStride.x"]
            ? MPSFilterDecodeRegion(coder, @"secondaryStride").size : MTLSizeMake(1, 1, 1);
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [coder encodeFloat:_primaryScale forKey:@"primaryScale"];
    [coder encodeFloat:_secondaryScale forKey:@"secondaryScale"];
    [coder encodeFloat:_bias forKey:@"bias"];
    [coder encodeFloat:_minimumValue forKey:@"minimumValue"];
    [coder encodeFloat:_maximumValue forKey:@"maximumValue"];
    MPSFilterEncodeRegion(coder, (MTLRegion){{0, 0, 0}, _primaryStrideInPixels}, @"primaryStride");
    MPSFilterEncodeRegion(coder, (MTLRegion){{0, 0, 0}, _secondaryStrideInPixels}, @"secondaryStride");
}

- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSImageArithmetic *copy = [super copyWithZone:zone device:device];
    copy.primaryScale = _primaryScale;
    copy.secondaryScale = _secondaryScale;
    copy.bias = _bias;
    copy.minimumValue = _minimumValue;
    copy.maximumValue = _maximumValue;
    copy.primaryStrideInPixels = _primaryStrideInPixels;
    copy.secondaryStrideInPixels = _secondaryStrideInPixels;
    return copy;
}

- (MPSRegion)primarySourceRegionForDestinationSize:(MTLSize)destinationSize {
    return sourceRegion(self.clipRect, destinationSize, self.primaryOffset, _primaryStrideInPixels);
}

- (MPSRegion)secondarySourceRegionForDestinationSize:(MTLSize)destinationSize {
    return sourceRegion(self.clipRect, destinationSize, self.secondaryOffset, _secondaryStrideInPixels);
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
               primaryTexture:(id<MTLTexture>)primaryTexture
             secondaryTexture:(id<MTLTexture>)secondaryTexture
           destinationTexture:(id<MTLTexture>)destinationTexture {
    const id<MTLTexture> textures[] = { primaryTexture, secondaryTexture, destinationTexture };
    MPSImageCheckTextures(self, commandBuffer, textures, 2, 3);
    MTLRegion clip;
    if (!MPSImageClip(self.clipRect, destinationTexture, &clip)) {
        return;
    }
    const MTLSize first = self.primaryStrideInPixels, second = self.secondaryStrideInPixels;
    if (first.width > 1 || first.height > 1 || first.depth > 1 ||
        second.width > 1 || second.height > 1 || second.depth > 1) {
        [NSException raise:NSInvalidArgumentException format:@"MPS image arithmetic strides must be 0 or 1"];
    }
    const MPSArithmeticPass pass = {
        .primaryScale = self.primaryScale,
        .secondaryScale = self.secondaryScale,
        .bias = self.bias,
        .minimum = self.minimumValue,
        .maximum = self.maximumValue,
        .primaryX = MPSImageShaderOffset(self.primaryOffset.x),
        .primaryY = MPSImageShaderOffset(self.primaryOffset.y),
        .secondaryX = MPSImageShaderOffset(self.secondaryOffset.x),
        .secondaryY = MPSImageShaderOffset(self.secondaryOffset.y),
        .primaryStrideX = (uint32_t)first.width,
        .primaryStrideY = (uint32_t)first.height,
        .secondaryStrideX = (uint32_t)second.width,
        .secondaryStrideY = (uint32_t)second.height,
        .width = (uint32_t)clip.size.width,
        .height = (uint32_t)clip.size.height,
        .originX = (uint32_t)clip.origin.x,
        .originY = (uint32_t)clip.origin.y,
        .primaryEdge = (uint32_t)self.primaryEdgeMode,
        .secondaryEdge = (uint32_t)self.secondaryEdgeMode,
        .operation = [self isKindOfClass:[MPSImageSubtract class]] ? 1 :
                     [self isKindOfClass:[MPSImageMultiply class]] ? 2 :
                     [self isKindOfClass:[MPSImageDivide class]] ? 3 : 0,
    };

    MPSFilterPixelType type = MPSFilterTexturePixelType(primaryTexture.pixelFormat);
    if (type != MPSFilterTexturePixelType(secondaryTexture.pixelFormat) ||
        type != MPSFilterTexturePixelType(destinationTexture.pixelFormat)) {
        [NSException raise:NSInvalidArgumentException format:@"MPS image arithmetic requires matching texture scalar types"];
    }
    NSString *entry = type == MPSFilterPixelSigned ? @"mpsArithmeticSigned" :
                      type == MPSFilterPixelUnsigned ? @"mpsArithmeticUnsigned" : @"addImages";
    id<MTLComputePipelineState> pipeline = [MPSImageNewPipeline(self.device, arithmeticShader, entry) autorelease];
    MPSImageDispatch(commandBuffer, pipeline, textures, 3, &pass, sizeof(pass), nil,
                     clip.size.width, clip.size.height);
}

@end

#else

@implementation MPSBinaryImageKernel
MTL_UNSUPPORTED_CLASS
@dynamic primaryOffset, secondaryOffset, primaryEdgeMode, secondaryEdgeMode, clipRect;
@end

@implementation MPSImageArithmetic
MTL_UNSUPPORTED_CLASS
@dynamic primaryScale, secondaryScale, bias, minimumValue, maximumValue;
@dynamic primaryStrideInPixels, secondaryStrideInPixels;
@end

#endif

@implementation MPSImageAdd
#if __OBJC2__
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    return [super mpsInitWithDevice:device];
}
#else
MTL_UNSUPPORTED_CLASS
#endif
@end
