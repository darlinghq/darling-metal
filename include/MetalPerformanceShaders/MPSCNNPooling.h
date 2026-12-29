// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSCNNPooling_h
#define MPSCNNPooling_h

#import <MetalPerformanceShaders/MPSCNNKernel.h>

NS_ASSUME_NONNULL_BEGIN

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSCNNPooling : MPSCNNKernel

- (instancetype)initWithDevice:(id<MTLDevice>)device kernelWidth:(NSUInteger)kernelWidth
    kernelHeight:(NSUInteger)kernelHeight;
- (instancetype)initWithDevice:(id<MTLDevice>)device kernelWidth:(NSUInteger)kernelWidth
    kernelHeight:(NSUInteger)kernelHeight strideInPixelsX:(NSUInteger)strideInPixelsX
    strideInPixelsY:(NSUInteger)strideInPixelsY NS_DESIGNATED_INITIALIZER;
- (instancetype _Nullable)initWithCoder:(NSCoder *)aDecoder
    device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3))
@interface MPSCNNPoolingGradient : MPSCNNGradientKernel

@property (nonatomic) MTLSize sourceSize;

- (instancetype)initWithDevice:(id<MTLDevice>)device kernelWidth:(NSUInteger)kernelWidth
    kernelHeight:(NSUInteger)kernelHeight;
- (instancetype)initWithDevice:(id<MTLDevice>)device kernelWidth:(NSUInteger)kernelWidth
    kernelHeight:(NSUInteger)kernelHeight strideInPixelsX:(NSUInteger)strideInPixelsX
    strideInPixelsY:(NSUInteger)strideInPixelsY NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;
- (instancetype _Nullable)initWithCoder:(NSCoder *)aDecoder
    device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSCNNDilatedPoolingMax : MPSCNNPooling

@property (nonatomic, readonly) NSUInteger dilationRateX;
@property (nonatomic, readonly) NSUInteger dilationRateY;

- (instancetype)initWithDevice:(id<MTLDevice>)device kernelWidth:(NSUInteger)kernelWidth
    kernelHeight:(NSUInteger)kernelHeight dilationRateX:(NSUInteger)dilationRateX
    dilationRateY:(NSUInteger)dilationRateY strideInPixelsX:(NSUInteger)strideInPixelsX
    strideInPixelsY:(NSUInteger)strideInPixelsY NS_DESIGNATED_INITIALIZER;
- (instancetype _Nullable)initWithCoder:(NSCoder *)aDecoder
    device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3))
@interface MPSCNNDilatedPoolingMaxGradient : MPSCNNPoolingGradient

- (instancetype)initWithDevice:(id<MTLDevice>)device kernelWidth:(NSUInteger)kernelWidth
    kernelHeight:(NSUInteger)kernelHeight dilationRateX:(NSUInteger)dilationRateX
    dilationRateY:(NSUInteger)dilationRateY strideInPixelsX:(NSUInteger)strideInPixelsX
    strideInPixelsY:(NSUInteger)strideInPixelsY NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithDevice:(id<MTLDevice>)device kernelWidth:(NSUInteger)kernelWidth
    kernelHeight:(NSUInteger)kernelHeight strideInPixelsX:(NSUInteger)strideInPixelsX
    strideInPixelsY:(NSUInteger)strideInPixelsY NS_UNAVAILABLE;
- (instancetype _Nullable)initWithCoder:(NSCoder *)aDecoder
    device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSCNNPoolingAverage : MPSCNNPooling

@property (nonatomic) NSUInteger zeroPadSizeX;
@property (nonatomic) NSUInteger zeroPadSizeY;

- (instancetype)initWithDevice:(id<MTLDevice>)device kernelWidth:(NSUInteger)kernelWidth
    kernelHeight:(NSUInteger)kernelHeight strideInPixelsX:(NSUInteger)strideInPixelsX
    strideInPixelsY:(NSUInteger)strideInPixelsY NS_DESIGNATED_INITIALIZER;
- (instancetype _Nullable)initWithCoder:(NSCoder *)aDecoder
    device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3))
@interface MPSCNNPoolingAverageGradient : MPSCNNPoolingGradient

@property (nonatomic) NSUInteger zeroPadSizeX;
@property (nonatomic) NSUInteger zeroPadSizeY;

- (instancetype)initWithDevice:(id<MTLDevice>)device kernelWidth:(NSUInteger)kernelWidth
    kernelHeight:(NSUInteger)kernelHeight strideInPixelsX:(NSUInteger)strideInPixelsX
    strideInPixelsY:(NSUInteger)strideInPixelsY NS_DESIGNATED_INITIALIZER;
- (instancetype _Nullable)initWithCoder:(NSCoder *)aDecoder
    device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSCNNPoolingL2Norm : MPSCNNPooling

- (instancetype)initWithDevice:(id<MTLDevice>)device kernelWidth:(NSUInteger)kernelWidth
    kernelHeight:(NSUInteger)kernelHeight strideInPixelsX:(NSUInteger)strideInPixelsX
    strideInPixelsY:(NSUInteger)strideInPixelsY NS_DESIGNATED_INITIALIZER;
- (instancetype _Nullable)initWithCoder:(NSCoder *)aDecoder
    device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3))
@interface MPSCNNPoolingL2NormGradient : MPSCNNPoolingGradient

- (instancetype)initWithDevice:(id<MTLDevice>)device kernelWidth:(NSUInteger)kernelWidth
    kernelHeight:(NSUInteger)kernelHeight strideInPixelsX:(NSUInteger)strideInPixelsX
    strideInPixelsY:(NSUInteger)strideInPixelsY NS_DESIGNATED_INITIALIZER;
- (instancetype _Nullable)initWithCoder:(NSCoder *)aDecoder
    device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSCNNPoolingMax : MPSCNNPooling

- (instancetype)initWithDevice:(id<MTLDevice>)device kernelWidth:(NSUInteger)kernelWidth
    kernelHeight:(NSUInteger)kernelHeight strideInPixelsX:(NSUInteger)strideInPixelsX
    strideInPixelsY:(NSUInteger)strideInPixelsY NS_DESIGNATED_INITIALIZER;
- (instancetype _Nullable)initWithCoder:(NSCoder *)aDecoder
    device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3))
@interface MPSCNNPoolingMaxGradient : MPSCNNPoolingGradient

- (instancetype)initWithDevice:(id<MTLDevice>)device kernelWidth:(NSUInteger)kernelWidth
    kernelHeight:(NSUInteger)kernelHeight strideInPixelsX:(NSUInteger)strideInPixelsX
    strideInPixelsY:(NSUInteger)strideInPixelsY NS_DESIGNATED_INITIALIZER;
- (instancetype _Nullable)initWithCoder:(NSCoder *)aDecoder
    device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

NS_ASSUME_NONNULL_END
#endif
