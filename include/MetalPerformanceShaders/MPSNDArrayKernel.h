// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSNDArrayKernel_h
#define MPSNDArrayKernel_h

#import <MetalPerformanceShaders/MPSKernel.h>
#import <MetalPerformanceShaders/MPSNDArray.h>
#import <MetalPerformanceShaders/MPSNDArrayTypes.h>
#import <MetalPerformanceShaders/MPSState.h>

NS_ASSUME_NONNULL_BEGIN

API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0))
@interface MPSNDArrayMultiaryBase : MPSKernel
- (MPSNDArrayOffsets)offsetsAtSourceIndex:(NSUInteger)sourceIndex
    API_DEPRECATED("Use derived filter properties", macos(10.15, 11.0), ios(13.0, 14.0), tvos(13.0, 14.0));
- (MPSImageEdgeMode)edgeModeAtSourceIndex:(NSUInteger)sourceIndex
    API_DEPRECATED("Use derived filter properties", macos(10.15, 11.0), ios(13.0, 14.0), tvos(13.0, 14.0));
- (MPSNDArraySizes)kernelSizesForSourceIndex:(NSUInteger)sourceIndex
    API_DEPRECATED("Use derived filter properties", macos(10.15, 11.0), ios(13.0, 14.0), tvos(13.0, 14.0));
- (MPSNDArrayOffsets)stridesForSourceIndex:(NSUInteger)sourceIndex
    API_DEPRECATED("Use derived filter properties", macos(10.15, 11.0), ios(13.0, 14.0), tvos(13.0, 14.0));
- (MPSNDArraySizes)dilationRatesForSourceIndex:(NSUInteger)sourceIndex
    API_DEPRECATED("Use derived filter properties", macos(10.15, 11.0), ios(13.0, 14.0), tvos(13.0, 14.0));
@property (nonatomic, retain) id<MPSNDArrayAllocator> destinationArrayAllocator;
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;
- (instancetype)initWithDevice:(id<MTLDevice>)device sourceCount:(NSUInteger)sourceCount NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (void)encodeWithCoder:(NSCoder *)coder;
- (instancetype)copyWithZone:(nullable NSZone *)zone device:(nullable id<MTLDevice>)device;
- (nullable MPSState *)resultStateForSourceArrays:(NSArray<MPSNDArray *> *)sources
    sourceStates:(nullable NSArray<MPSState *> *)states destinationArray:(MPSNDArray *)destination;
- (MPSNDArrayDescriptor *)destinationArrayDescriptorForSourceArrays:(NSArray<MPSNDArray *> *)sources
    sourceState:(nullable MPSState *)state;
@end

API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0))
@interface MPSNDArrayMultiaryKernel : MPSNDArrayMultiaryBase
- (instancetype)initWithDevice:(id<MTLDevice>)device sourceCount:(NSUInteger)sourceCount NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (MPSNDArray *)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceArrays:(NSArray<MPSNDArray *> *)sources;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceArrays:(NSArray<MPSNDArray *> *)sources
    destinationArray:(MPSNDArray *)destination;
- (MPSNDArray *)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceArrays:(NSArray<MPSNDArray *> *)sources
    resultState:(MPSState * _Nullable * _Nullable)state outputStateIsTemporary:(BOOL)temporary;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceArrays:(NSArray<MPSNDArray *> *)sources
    resultState:(nullable MPSState *)state destinationArray:(MPSNDArray *)destination;
- (void)encodeToCommandEncoder:(nullable id<MTLComputeCommandEncoder>)encoder commandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceArrays:(NSArray<MPSNDArray *> *)sources destinationArray:(MPSNDArray *)destination
    API_AVAILABLE(macos(15.0), ios(18.0), macCatalyst(18.0), tvos(18.0), visionos(2.0));
@end

API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0))
@interface MPSNDArrayMultiaryGradientKernel : MPSNDArrayMultiaryBase
- (instancetype)initWithDevice:(id<MTLDevice>)device sourceCount:(NSUInteger)sourceCount NS_UNAVAILABLE;
- (instancetype)initWithDevice:(id<MTLDevice>)device sourceCount:(NSUInteger)sourceCount
    sourceGradientIndex:(NSUInteger)index NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (MPSNDArray *)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceArrays:(NSArray<MPSNDArray *> *)sources
    sourceGradient:(MPSNDArray *)gradient gradientState:(MPSState *)state;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceArrays:(NSArray<MPSNDArray *> *)sources
    sourceGradient:(MPSNDArray *)gradient gradientState:(MPSState *)state destinationArray:(MPSNDArray *)destination;
@end

API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0))
@interface MPSNDArrayUnaryKernel : MPSNDArrayMultiaryKernel
@property (nonatomic, readonly) MPSNDArrayOffsets offsets
    API_DEPRECATED("Use derived filter properties", macos(10.15, 11.0), ios(13.0, 14.0), tvos(13.0, 14.0));
@property (nonatomic, readonly) MPSImageEdgeMode edgeMode
    API_DEPRECATED("Use derived filter properties", macos(10.15, 11.0), ios(13.0, 14.0), tvos(13.0, 14.0));
@property (nonatomic, readonly) MPSNDArraySizes kernelSizes
    API_DEPRECATED("Use derived filter properties", macos(10.15, 11.0), ios(13.0, 14.0), tvos(13.0, 14.0));
@property (nonatomic, readonly) MPSNDArrayOffsets strides
    API_DEPRECATED("Use derived filter properties", macos(10.15, 11.0), ios(13.0, 14.0), tvos(13.0, 14.0));
@property (nonatomic, readonly) MPSNDArraySizes dilationRates
    API_DEPRECATED("Use derived filter properties", macos(10.15, 11.0), ios(13.0, 14.0), tvos(13.0, 14.0));
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithDevice:(id<MTLDevice>)device sourceCount:(NSUInteger)sourceCount NS_UNAVAILABLE;
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (MPSNDArray *)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceArray:(MPSNDArray *)source;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceArray:(MPSNDArray *)source
    destinationArray:(MPSNDArray *)destination;
- (MPSNDArray *)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceArray:(MPSNDArray *)source
    resultState:(MPSState * _Nullable * _Nullable)state outputStateIsTemporary:(BOOL)temporary;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceArray:(MPSNDArray *)source
    resultState:(nullable MPSState *)state destinationArray:(MPSNDArray *)destination;
@end

API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0))
@interface MPSNDArrayBinaryKernel : MPSNDArrayMultiaryKernel
@property (nonatomic, readonly) MPSNDArrayOffsets primaryOffsets
    API_DEPRECATED("Use derived filter properties", macos(10.15, 11.0), ios(13.0, 14.0), tvos(13.0, 14.0));
@property (nonatomic, readonly) MPSImageEdgeMode primaryEdgeMode
    API_DEPRECATED("Use derived filter properties", macos(10.15, 11.0), ios(13.0, 14.0), tvos(13.0, 14.0));
@property (nonatomic, readonly) MPSNDArraySizes primaryKernelSizes
    API_DEPRECATED("Use derived filter properties", macos(10.15, 11.0), ios(13.0, 14.0), tvos(13.0, 14.0));
@property (nonatomic, readonly) MPSNDArrayOffsets primaryStrides
    API_DEPRECATED("Use derived filter properties", macos(10.15, 11.0), ios(13.0, 14.0), tvos(13.0, 14.0));
@property (nonatomic, readonly) MPSNDArraySizes primaryDilationRates
    API_DEPRECATED("Use derived filter properties", macos(10.15, 11.0), ios(13.0, 14.0), tvos(13.0, 14.0));
@property (nonatomic, readonly) MPSNDArrayOffsets secondaryOffsets
    API_DEPRECATED("Use derived filter properties", macos(10.15, 11.0), ios(13.0, 14.0), tvos(13.0, 14.0));
@property (nonatomic, readonly) MPSImageEdgeMode secondaryEdgeMode
    API_DEPRECATED("Use derived filter properties", macos(10.15, 11.0), ios(13.0, 14.0), tvos(13.0, 14.0));
@property (nonatomic, readonly) MPSNDArraySizes secondaryKernelSizes
    API_DEPRECATED("Use derived filter properties", macos(10.15, 11.0), ios(13.0, 14.0), tvos(13.0, 14.0));
@property (nonatomic, readonly) MPSNDArrayOffsets secondaryStrides
    API_DEPRECATED("Use derived filter properties", macos(10.15, 11.0), ios(13.0, 14.0), tvos(13.0, 14.0));
@property (nonatomic, readonly) MPSNDArraySizes secondaryDilationRates
    API_DEPRECATED("Use derived filter properties", macos(10.15, 11.0), ios(13.0, 14.0), tvos(13.0, 14.0));
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithDevice:(id<MTLDevice>)device sourceCount:(NSUInteger)sourceCount NS_UNAVAILABLE;
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (MPSNDArray *)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    primarySourceArray:(MPSNDArray *)primary secondarySourceArray:(MPSNDArray *)secondary;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    primarySourceArray:(MPSNDArray *)primary secondarySourceArray:(MPSNDArray *)secondary destinationArray:(MPSNDArray *)destination;
- (MPSNDArray *)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    primarySourceArray:(MPSNDArray *)primary secondarySourceArray:(MPSNDArray *)secondary
    resultState:(MPSState * _Nullable * _Nullable)state outputStateIsTemporary:(BOOL)temporary;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    primarySourceArray:(MPSNDArray *)primary secondarySourceArray:(MPSNDArray *)secondary
    resultState:(nullable MPSState *)state destinationArray:(MPSNDArray *)destination;
@end

API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0))
@interface MPSNDArrayUnaryGradientKernel : MPSNDArrayMultiaryGradientKernel
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithDevice:(id<MTLDevice>)device sourceCount:(NSUInteger)sourceCount
    sourceGradientIndex:(NSUInteger)index NS_UNAVAILABLE;
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (MPSNDArray *)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceArray:(MPSNDArray *)source
    sourceGradient:(MPSNDArray *)gradient gradientState:(MPSState *)state;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceArray:(MPSNDArray *)source
    sourceGradient:(MPSNDArray *)gradient gradientState:(MPSState *)state destinationArray:(MPSNDArray *)destination;
@end

API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0))
@interface MPSNDArrayBinaryPrimaryGradientKernel : MPSNDArrayMultiaryGradientKernel
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithDevice:(id<MTLDevice>)device sourceCount:(NSUInteger)sourceCount
    sourceGradientIndex:(NSUInteger)index NS_UNAVAILABLE;
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (MPSNDArray *)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    primarySourceArray:(MPSNDArray *)primary secondarySourceArray:(MPSNDArray *)secondary
    sourceGradient:(MPSNDArray *)gradient gradientState:(MPSState *)state;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    primarySourceArray:(MPSNDArray *)primary secondarySourceArray:(MPSNDArray *)secondary
    sourceGradient:(MPSNDArray *)gradient gradientState:(MPSState *)state destinationArray:(MPSNDArray *)destination;
@end

API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0))
@interface MPSNDArrayBinarySecondaryGradientKernel : MPSNDArrayMultiaryGradientKernel
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithDevice:(id<MTLDevice>)device sourceCount:(NSUInteger)sourceCount
    sourceGradientIndex:(NSUInteger)index NS_UNAVAILABLE;
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (MPSNDArray *)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    primarySourceArray:(MPSNDArray *)primary secondarySourceArray:(MPSNDArray *)secondary
    sourceGradient:(MPSNDArray *)gradient gradientState:(MPSState *)state;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    primarySourceArray:(MPSNDArray *)primary secondarySourceArray:(MPSNDArray *)secondary
    sourceGradient:(MPSNDArray *)gradient gradientState:(MPSState *)state destinationArray:(MPSNDArray *)destination;
@end

NS_ASSUME_NONNULL_END

#endif
