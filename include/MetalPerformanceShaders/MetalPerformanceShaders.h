// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#ifndef _MPS_MPS_H_
#define _MPS_MPS_H_

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

// Darling has no image kernels. The classes below exist so that code that creates and encodes them links;
// every use is refused when it is attempted (see src/MPSKernel.m).

@interface MPSKernel : NSObject <NSCopying>

@end

@interface MPSUnaryImageKernel : MPSKernel

- (void)encodeToCommandBuffer: (id<MTLCommandBuffer>)commandBuffer
                sourceTexture: (id<MTLTexture>)sourceTexture
           destinationTexture: (id<MTLTexture>)destinationTexture;

@end

@interface MPSImageGaussianBlur : MPSUnaryImageKernel

@property (nonatomic, readonly) float sigma;

- (instancetype)initWithDevice: (id<MTLDevice>)device sigma: (float)sigma;

@end

#endif // _MPS_MPS_H_
