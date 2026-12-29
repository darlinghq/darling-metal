// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSSVGF_h
#define MPSSVGF_h

#import <MetalPerformanceShaders/MPSKernel.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSUInteger, MPSTemporalWeighting) {
    MPSTemporalWeightingAverage,
    MPSTemporalWeightingExponentialMovingAverage,
};

API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0))
@interface MPSSVGF : MPSKernel
@property (nonatomic) float depthWeight;
@property (nonatomic) float normalWeight;
@property (nonatomic) float luminanceWeight;
@property (nonatomic) MPSTemporalWeighting temporalWeighting;
@property (nonatomic) float temporalReprojectionBlendFactor;
@property (nonatomic) float reprojectionThreshold;
@property (nonatomic) NSUInteger minimumFramesForVarianceEstimation;
@property (nonatomic) NSUInteger varianceEstimationRadius;
@property (nonatomic) float varianceEstimationSigma;
@property (nonatomic) float variancePrefilterSigma;
@property (nonatomic) NSUInteger variancePrefilterRadius;
@property (nonatomic) float bilateralFilterSigma;
@property (nonatomic) NSUInteger bilateralFilterRadius;
@property (nonatomic) NSUInteger channelCount;
@property (nonatomic) NSUInteger channelCount2;
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)decoder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (instancetype)copyWithZone:(nullable NSZone *)zone device:(nullable id<MTLDevice>)device;
- (void)encodeWithCoder:(NSCoder *)coder;

- (void)encodeReprojectionToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                            sourceTexture:(id<MTLTexture>)source
                          previousTexture:(id<MTLTexture>)previous
                       destinationTexture:(id<MTLTexture>)destination
          previousLuminanceMomentsTexture:(id<MTLTexture>)previousMoments
       destinationLuminanceMomentsTexture:(id<MTLTexture>)destinationMoments
                previousFrameCountTexture:(id<MTLTexture>)previousCount
             destinationFrameCountTexture:(id<MTLTexture>)destinationCount
                      motionVectorTexture:(nullable id<MTLTexture>)motion
                       depthNormalTexture:(nullable id<MTLTexture>)depthNormal
               previousDepthNormalTexture:(nullable id<MTLTexture>)previousDepthNormal;
- (void)encodeReprojectionToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                            sourceTexture:(id<MTLTexture>)source
                          previousTexture:(id<MTLTexture>)previous
                       destinationTexture:(id<MTLTexture>)destination
          previousLuminanceMomentsTexture:(id<MTLTexture>)previousMoments
       destinationLuminanceMomentsTexture:(id<MTLTexture>)destinationMoments
                           sourceTexture2:(nullable id<MTLTexture>)source2
                         previousTexture2:(nullable id<MTLTexture>)previous2
                      destinationTexture2:(nullable id<MTLTexture>)destination2
         previousLuminanceMomentsTexture2:(nullable id<MTLTexture>)previousMoments2
      destinationLuminanceMomentsTexture2:(nullable id<MTLTexture>)destinationMoments2
                previousFrameCountTexture:(id<MTLTexture>)previousCount
             destinationFrameCountTexture:(id<MTLTexture>)destinationCount
                      motionVectorTexture:(nullable id<MTLTexture>)motion
                       depthNormalTexture:(nullable id<MTLTexture>)depthNormal
               previousDepthNormalTexture:(nullable id<MTLTexture>)previousDepthNormal;

- (void)encodeVarianceEstimationToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                                  sourceTexture:(id<MTLTexture>)source
                        luminanceMomentsTexture:(id<MTLTexture>)moments
                             destinationTexture:(id<MTLTexture>)destination
                              frameCountTexture:(id<MTLTexture>)frameCount
                             depthNormalTexture:(nullable id<MTLTexture>)depthNormal;
- (void)encodeVarianceEstimationToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                                  sourceTexture:(id<MTLTexture>)source
                        luminanceMomentsTexture:(id<MTLTexture>)moments
                             destinationTexture:(id<MTLTexture>)destination
                                 sourceTexture2:(nullable id<MTLTexture>)source2
                       luminanceMomentsTexture2:(nullable id<MTLTexture>)moments2
                            destinationTexture2:(nullable id<MTLTexture>)destination2
                              frameCountTexture:(id<MTLTexture>)frameCount
                             depthNormalTexture:(nullable id<MTLTexture>)depthNormal;

- (void)encodeBilateralFilterToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                                stepDistance:(NSUInteger)stepDistance
                               sourceTexture:(id<MTLTexture>)source
                          destinationTexture:(id<MTLTexture>)destination
                          depthNormalTexture:(id<MTLTexture>)depthNormal;
- (void)encodeBilateralFilterToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                                stepDistance:(NSUInteger)stepDistance
                               sourceTexture:(id<MTLTexture>)source
                          destinationTexture:(id<MTLTexture>)destination
                              sourceTexture2:(nullable id<MTLTexture>)source2
                         destinationTexture2:(nullable id<MTLTexture>)destination2
                          depthNormalTexture:(id<MTLTexture>)depthNormal;
@end

API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0))
@protocol MPSSVGFTextureAllocator
- (nullable id<MTLTexture>)textureWithPixelFormat:(MTLPixelFormat)pixelFormat width:(NSUInteger)width height:(NSUInteger)height;
- (void)returnTexture:(id<MTLTexture>)texture;
@end

API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0))
@interface MPSSVGFDefaultTextureAllocator : NSObject <MPSSVGFTextureAllocator>
@property (nonatomic, readonly) id<MTLDevice> device;
@property (nonatomic, readonly) NSUInteger allocatedTextureCount;
- (instancetype)initWithDevice:(id<MTLDevice>)device;
- (nullable id<MTLTexture>)textureWithPixelFormat:(MTLPixelFormat)pixelFormat width:(NSUInteger)width height:(NSUInteger)height;
- (void)returnTexture:(id<MTLTexture>)texture;
- (void)reset;
@end

API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0))
@interface MPSSVGFDenoiser : NSObject
@property (nonatomic, readonly) MPSSVGF *svgf;
@property (nonatomic, readonly) id<MPSSVGFTextureAllocator> textureAllocator;
@property (nonatomic) NSUInteger bilateralFilterIterations;
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_SWIFT_NAME(init(device:));
- (instancetype)initWithSVGF:(MPSSVGF *)svgf textureAllocator:(id<MPSSVGFTextureAllocator>)textureAllocator
    NS_SWIFT_NAME(init(SVGF:textureAllocator:));
- (void)clearTemporalHistory;
- (void)releaseTemporaryTextures;
- (id<MTLTexture>)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                         sourceTexture:(id<MTLTexture>)source
                   motionVectorTexture:(nullable id<MTLTexture>)motion
                    depthNormalTexture:(id<MTLTexture>)depthNormal
            previousDepthNormalTexture:(nullable id<MTLTexture>)previousDepthNormal
    NS_SWIFT_NAME(encode(commandBuffer:sourceTexture:motionVectorTexture:depthNormalTexture:previousDepthNormalTexture:));
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
               sourceTexture:(id<MTLTexture>)source
          destinationTexture:(id<MTLTexture> _Nonnull * _Nonnull)destination
              sourceTexture2:(nullable id<MTLTexture>)source2
         destinationTexture2:(id<MTLTexture> _Nonnull * _Nullable)destination2
         motionVectorTexture:(nullable id<MTLTexture>)motion
          depthNormalTexture:(id<MTLTexture>)depthNormal
  previousDepthNormalTexture:(nullable id<MTLTexture>)previousDepthNormal
    NS_SWIFT_NAME(encode(commandBuffer:sourceTexture:destinationTexture:sourceTexture2:destinationTexture2:motionVectorTexture:depthNormalTexture:previousDepthNormalTexture:));
@end

NS_ASSUME_NONNULL_END
#endif
