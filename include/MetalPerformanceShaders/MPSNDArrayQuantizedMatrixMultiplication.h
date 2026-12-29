// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSNDArrayQuantizedMatrixMultiplication_h
#define MPSNDArrayQuantizedMatrixMultiplication_h

#import <MetalPerformanceShaders/MPSNDArrayMatrixMultiplication.h>
#import <MetalPerformanceShaders/MPSNDArrayQuantization.h>

NS_ASSUME_NONNULL_BEGIN

API_AVAILABLE(macos(15.0), ios(18.0), macCatalyst(18.0), tvos(18.0), visionos(2.0))
@interface MPSNDArrayAffineInt4Dequantize : MPSNDArrayMultiaryKernel
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;
- (instancetype)initWithDevice:(id<MTLDevice>)device sourceCount:(NSUInteger)sourceCount NS_UNAVAILABLE;
- (instancetype)initWithDevice:(id<MTLDevice>)device
    quantizationDescriptor:(MPSNDArrayAffineQuantizationDescriptor *)descriptor;
@end

API_AVAILABLE(macos(15.0), ios(18.0), macCatalyst(18.0), tvos(18.0), visionos(2.0))
@interface MPSNDArrayLUTDequantize : MPSNDArrayMultiaryKernel
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithDevice:(id<MTLDevice>)device sourceCount:(NSUInteger)sourceCount NS_UNAVAILABLE;
@end

API_AVAILABLE(macos(15.0), ios(18.0), macCatalyst(18.0), tvos(18.0), visionos(2.0))
@interface MPSNDArrayVectorLUTDequantize : MPSNDArrayMultiaryKernel
@property (nonatomic) NSUInteger vectorAxis;
- (instancetype)initWithDevice:(id<MTLDevice>)device axis:(NSUInteger)axis NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithDevice:(id<MTLDevice>)device sourceCount:(NSUInteger)sourceCount NS_UNAVAILABLE;
@end

API_AVAILABLE(macos(15.0), ios(18.0), macCatalyst(18.0), tvos(18.0), visionos(2.0))
@interface MPSNDArrayQuantizedMatrixMultiplication : MPSNDArrayMatrixMultiplication
- (instancetype)initWithDevice:(id<MTLDevice>)device sourceCount:(NSUInteger)sourceCount NS_UNAVAILABLE;
- (instancetype)initWithDevice:(id<MTLDevice>)device
    leftQuantizationDescriptor:(nullable MPSNDArrayQuantizationDescriptor *)left
    rightQuantizationDescriptor:(nullable MPSNDArrayQuantizationDescriptor *)right;
@end

NS_ASSUME_NONNULL_END

#endif
