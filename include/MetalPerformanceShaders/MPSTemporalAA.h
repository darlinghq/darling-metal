// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSTemporalAA_h
#define MPSTemporalAA_h

#import <MetalPerformanceShaders/MPSKernel.h>

NS_ASSUME_NONNULL_BEGIN

API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0))
@interface MPSTemporalAA : MPSKernel
@property (nonatomic) float blendFactor;
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)decoder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (instancetype)copyWithZone:(nullable NSZone *)zone device:(nullable id<MTLDevice>)device;
- (void)encodeWithCoder:(NSCoder *)coder;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
               sourceTexture:(id<MTLTexture>)sourceTexture
             previousTexture:(id<MTLTexture>)previousTexture
          destinationTexture:(id<MTLTexture>)destinationTexture
         motionVectorTexture:(nullable id<MTLTexture>)motionVectorTexture
                depthTexture:(nullable id<MTLTexture>)depthTexture;
@end

NS_ASSUME_NONNULL_END
#endif
