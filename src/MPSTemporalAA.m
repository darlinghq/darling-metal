// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Metal/stubs.h>
#import "MPSRayImageInternal.h"

@implementation MPSTemporalAA
#if __OBJC2__
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    if ((self = [super initWithDevice:device])) {
        _blendFactor = 0.1f;
    }
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        _blendFactor = [coder decodeFloatForKey:@"blendFactor"];
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    // The archive key belongs to Darling's keyed format.
    [coder encodeFloat:_blendFactor forKey:@"blendFactor"];
}

- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSTemporalAA *copy = [super copyWithZone:zone device:device];
    copy.blendFactor = _blendFactor;
    return copy;
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
               sourceTexture:(id<MTLTexture>)source
             previousTexture:(id<MTLTexture>)previous
          destinationTexture:(id<MTLTexture>)destination
         motionVectorTexture:(id<MTLTexture>)motion
                depthTexture:(id<MTLTexture>)depth {
    static NSString *const shader = @
#include "mps/temporal-aa.metal.inc"
    ;
    if (!(_blendFactor >= 0.0f && _blendFactor <= 1.0f)) {
        [NSException raise:NSInvalidArgumentException format:@"MPSTemporalAA blendFactor must be in [0, 1]"];
    }
    MPSRayCheckFloatTexture(source, 1);
    MPSRayCheckFloatTexture(previous, 1);
    MPSRayCheckFloatTexture(destination, 1);
    if (motion) MPSRayCheckFloatTexture(motion, 2);
    if (depth && motion) MPSRayCheckFloatTexture(depth, 1);
    // GUESS: Use the caller-provided history on every encode, including the first.
    const id<MTLTexture> textures[] = {source, previous, motion ?: source, depth ?: source, destination};
    const MPSTemporalAAParameters params = {source.width, source.height, (motion ? 1 : 0) | (motion && depth ? 2 : 0), _blendFactor};
    MPSRayImageDispatch(self, commandBuffer, shader, @"mpsTemporalAA", textures, 4, 5, &params, sizeof(params));
}
#else
MTL_UNSUPPORTED_CLASS
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    return [super initWithDevice:device];
}
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    return [super initWithCoder:coder device:device];
}
#endif
@end
