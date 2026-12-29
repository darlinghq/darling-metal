// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSImageFilterInternal.h"
#import <Metal/stubs.h>
#include <string.h>

#if __OBJC2__
static NSString *const pointShader = @""
#include "mps/filter-region.metal.inc"
#include "mps/filter-point.metal.inc"
;

typedef struct {
    float threshold, maximum;
    float transform[3];
} MPSThreshold;

static MPSThreshold thresholdWithValues(float threshold, float maximum, const float *transform) {
    MPSThreshold values = {threshold, maximum, {0.299f, 0.587f, 0.114f}};
    if (transform) {
        memcpy(values.transform, transform, sizeof(values.transform));
    }
    return values;
}

static void encodePoint(MPSUnaryImageKernel *kernel, id<MTLCommandBuffer> commandBuffer, id<MTLTexture> source,
                        id<MTLTexture> destination, uint32_t kind, MPSThreshold threshold) {
    struct {
        MPSFilterRegion region;
        MPSThreshold threshold;
        uint32_t gray;
    } pass;
    if (!MPSFilterRegionForTextures(kernel, commandBuffer, source, destination, &pass.region)) {
        return;
    }
    pass.region.kind = kind;
    pass.threshold = threshold;
    pass.gray = kind != 5 && MPSFilterChannels(source.pixelFormat) > 1;
    const id<MTLTexture> textures[] = {source, destination};
    MPSFilterPixelType sourceType = MPSFilterTexturePixelType(source.pixelFormat);
    MPSFilterPixelType destinationType = MPSFilterTexturePixelType(destination.pixelFormat);
    if (sourceType != destinationType || (sourceType != MPSFilterPixelFloat && kind != 5)) {
        [NSException raise:NSInvalidArgumentException format:@"Incompatible MPS threshold or transpose pixel formats"];
    }
    NSString *entry = sourceType == MPSFilterPixelSigned ? @"mpsFilterTransposeSigned" :
                      sourceType == MPSFilterPixelUnsigned ? @"mpsFilterTransposeUnsigned" : @"mpsFilterPoint";
    MPSFilterDispatch(commandBuffer, pointShader, entry, textures, 2, &pass, sizeof(pass),
                      nil, pass.region.width, pass.region.height);
}

#define THRESHOLD_METHODS(kind, arguments) \
- (instancetype)initWithDevice:(id<MTLDevice>)device { \
    [self release]; \
    [NSException raise:NSInvalidArgumentException format:@"Use the MPS threshold initializer with a threshold value"]; \
    return nil; \
} \
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device { \
    if ((self = [super initWithCoder:coder device:device])) { \
        const float transform[] = {[coder decodeFloatForKey:@"red"], [coder decodeFloatForKey:@"green"], \
                                   [coder decodeFloatForKey:@"blue"]}; \
        _values = thresholdWithValues([coder decodeFloatForKey:@"threshold"], [coder decodeFloatForKey:@"maximum"], transform); \
    } \
    return self; \
} \
- (void)encodeWithCoder:(NSCoder *)coder { \
    [super encodeWithCoder:coder]; \
    [coder encodeFloat:_values.threshold forKey:@"threshold"]; \
    [coder encodeFloat:_values.maximum forKey:@"maximum"]; \
    [coder encodeFloat:_values.transform[0] forKey:@"red"]; \
    [coder encodeFloat:_values.transform[1] forKey:@"green"]; \
    [coder encodeFloat:_values.transform[2] forKey:@"blue"]; \
} \
- (instancetype)newKernelWithZone:(NSZone *)zone device:(id<MTLDevice>)device { \
    return [[[self class] allocWithZone:zone] initWithDevice:device thresholdValue:_values.threshold \
                                                arguments linearGrayColorTransform:_values.transform]; \
} \
- (float)thresholdValue { return _values.threshold; } \
- (const float *)transform { return _values.transform; } \
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceTexture:(id<MTLTexture>)source \
           destinationTexture:(id<MTLTexture>)destination { \
    encodePoint(self, commandBuffer, source, destination, kind, _values); \
}

#define BINARY_THRESHOLD(kind) \
- (instancetype)initWithDevice:(id<MTLDevice>)device thresholdValue:(float)threshold maximumValue:(float)maximum \
       linearGrayColorTransform:(const float *)transform { \
    if ((self = [super initWithDevice:device])) { \
        _values = thresholdWithValues(threshold, maximum, transform); \
    } \
    return self; \
} \
- (float)maximumValue { return _values.maximum; } \
THRESHOLD_METHODS(kind, maximumValue:_values.maximum)

#define VALUE_THRESHOLD(kind) \
- (instancetype)initWithDevice:(id<MTLDevice>)device thresholdValue:(float)threshold \
       linearGrayColorTransform:(const float *)transform { \
    if ((self = [super initWithDevice:device])) { \
        _values = thresholdWithValues(threshold, 0, transform); \
    } \
    return self; \
} \
THRESHOLD_METHODS(kind, )

@implementation MPSImageThresholdBinary {
    MPSThreshold _values;
}
BINARY_THRESHOLD(0)
@end
@implementation MPSImageThresholdBinaryInverse {
    MPSThreshold _values;
}
BINARY_THRESHOLD(1)
@end
@implementation MPSImageThresholdToZero {
    MPSThreshold _values;
}
VALUE_THRESHOLD(2)
@end
@implementation MPSImageThresholdToZeroInverse {
    MPSThreshold _values;
}
VALUE_THRESHOLD(3)
@end
@implementation MPSImageThresholdTruncate {
    MPSThreshold _values;
}
VALUE_THRESHOLD(4)
@end

@implementation MPSImageTranspose
- (MPSRegion)sourceRegionForDestinationSize:(MTLSize)size {
    MPSRegion region = [super sourceRegionForDestinationSize:size];
    double width = region.size.width;
    region.size.width = region.size.height;
    region.size.height = width;
    return region;
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceTexture:(id<MTLTexture>)source
           destinationTexture:(id<MTLTexture>)destination {
    encodePoint(self, commandBuffer, source, destination, 5, (MPSThreshold){0});
}
@end

#else
@implementation MPSImageThresholdBinary
@dynamic thresholdValue, maximumValue, transform;
@end
@implementation MPSImageThresholdBinaryInverse
@dynamic thresholdValue, maximumValue, transform;
@end
@implementation MPSImageThresholdToZero
@dynamic thresholdValue, transform;
@end
@implementation MPSImageThresholdToZeroInverse
@dynamic thresholdValue, transform;
@end
@implementation MPSImageThresholdTruncate
@dynamic thresholdValue, transform;
@end
@implementation MPSImageTranspose
@end
#endif
