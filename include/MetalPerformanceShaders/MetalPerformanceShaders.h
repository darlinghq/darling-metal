// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#ifndef _MPS_MPS_H_
#define _MPS_MPS_H_

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

typedef struct MPSOffset {
    NSInteger x;
    NSInteger y;
    NSInteger z;
} MPSOffset;

typedef NS_ENUM(NSUInteger, MPSImageEdgeMode) {
    MPSImageEdgeModeZero = 0,
    MPSImageEdgeModeClamp = 1,
};

typedef struct MPSScaleTransform {
    double scaleX;
    double scaleY;
    double translateX;
    double translateY;
} MPSScaleTransform;

FOUNDATION_EXPORT const MTLRegion MPSRectNoClip;
FOUNDATION_EXPORT BOOL MPSSupportsMTLDevice(id<MTLDevice> device);

@interface MPSKernel : NSObject <NSCopying>

@property (nonatomic, readonly, retain) id<MTLDevice> device;
@property (atomic, copy) NSString *label;

- (instancetype)initWithDevice: (id<MTLDevice>)device;

@end

@interface MPSUnaryImageKernel : MPSKernel

@property (nonatomic) MTLRegion clipRect;
@property (nonatomic) MPSOffset offset;
@property (nonatomic) MPSImageEdgeMode edgeMode;

- (void)encodeToCommandBuffer: (id<MTLCommandBuffer>)commandBuffer
                sourceTexture: (id<MTLTexture>)sourceTexture
           destinationTexture: (id<MTLTexture>)destinationTexture;

@end

@interface MPSImageScale : MPSUnaryImageKernel

@property (nonatomic, assign) const MPSScaleTransform *scaleTransform;

@end

@interface MPSImageBilinearScale : MPSImageScale
@end

@interface MPSImageLanczosScale : MPSImageScale
@end

@interface MPSImageGaussianBlur : MPSUnaryImageKernel

@property (nonatomic, readonly) float sigma;

- (instancetype)initWithDevice: (id<MTLDevice>)device sigma: (float)sigma;

@end

#endif // _MPS_MPS_H_
