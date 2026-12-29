// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSNNReduce_h
#define MPSNNReduce_h

#import <MetalPerformanceShaders/MPSCNNKernel.h>

NS_ASSUME_NONNULL_BEGIN

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSNNReduceUnary : MPSCNNKernel

@property (nonatomic) MTLRegion clipRectSource;
@property (nonatomic) MPSOffset offset API_DEPRECATED("Use the source clip rectangle", macos(10.13.4, 10.15), ios(11.3, 13.0), tvos(11.3, 13.0)) API_UNAVAILABLE(macCatalyst);

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSNNReduceBinary : MPSCNNBinaryKernel

@property (nonatomic) MTLRegion primarySourceClipRect;
@property (nonatomic) MTLRegion secondarySourceClipRect;
@property (nonatomic) MPSOffset primaryOffset API_DEPRECATED("Use the source clip rectangle", macos(10.13.4, 10.15), ios(11.3, 13.0), tvos(11.3, 13.0)) API_UNAVAILABLE(macCatalyst);
@property (nonatomic) MPSOffset secondaryOffset API_DEPRECATED("Use the source clip rectangle", macos(10.13.4, 10.15), ios(11.3, 13.0), tvos(11.3, 13.0)) API_UNAVAILABLE(macCatalyst);

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSNNReduceRowSum : MPSNNReduceUnary

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSNNReduceRowMean : MPSNNReduceUnary

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSNNReduceRowMin : MPSNNReduceUnary

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSNNReduceRowMax : MPSNNReduceUnary

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSNNReduceColumnSum : MPSNNReduceUnary

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSNNReduceColumnMean : MPSNNReduceUnary

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSNNReduceColumnMin : MPSNNReduceUnary

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSNNReduceColumnMax : MPSNNReduceUnary

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSNNReduceFeatureChannelsSum : MPSNNReduceUnary

@property (nonatomic) float weight;

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSNNReduceFeatureChannelsMean : MPSNNReduceUnary

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSNNReduceFeatureChannelsMin : MPSNNReduceUnary

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSNNReduceFeatureChannelsMax : MPSNNReduceUnary

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.14), ios(12.0), macCatalyst(13.0), tvos(12.0))
@interface MPSNNReduceFeatureChannelsArgumentMin : MPSNNReduceUnary

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.14), ios(12.0), macCatalyst(13.0), tvos(12.0))
@interface MPSNNReduceFeatureChannelsArgumentMax : MPSNNReduceUnary

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSNNReduceFeatureChannelsAndWeightsMean : MPSNNReduceBinary

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSNNReduceFeatureChannelsAndWeightsSum : MPSNNReduceBinary

@property (nonatomic, readonly) bool doWeightedSumByNonZeroWeights;

- (instancetype)initWithDevice:(id<MTLDevice>)device;
- (instancetype)initWithDevice:(id<MTLDevice>)device doWeightedSumByNonZeroWeights:(bool)doWeightedSumByNonZeroWeights NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.15), ios(13.0), macCatalyst(13.0), tvos(13.0))
@interface MPSNNLocalCorrelation : MPSNNReduceBinary

@property (nonatomic) NSUInteger windowInX;
@property (nonatomic) NSUInteger windowInY;
@property (nonatomic) NSUInteger strideInX;
@property (nonatomic) NSUInteger strideInY;

- (instancetype)initWithDevice:(id<MTLDevice>)device;
- (instancetype)initWithDevice:(id<MTLDevice>)device
    windowInX:(NSUInteger)windowInX windowInY:(NSUInteger)windowInY
    strideInX:(NSUInteger)strideInX strideInY:(NSUInteger)strideInY NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

NS_ASSUME_NONNULL_END

#endif
