// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSMatrixMultiplication_h
#define MPSMatrixMultiplication_h

#import <MetalPerformanceShaders/MPSMatrix.h>
#import <MetalPerformanceShaders/MPSMatrixTypes.h>

NS_ASSUME_NONNULL_BEGIN

API_AVAILABLE(macos(10.13), ios(11), macCatalyst(13.0), tvos(11))
@interface MPSMatrixMultiplication : MPSKernel
@property (nonatomic) MTLOrigin resultMatrixOrigin;
@property (nonatomic) MTLOrigin leftMatrixOrigin;
@property (nonatomic) MTLOrigin rightMatrixOrigin;
@property (nonatomic) NSUInteger batchStart;
@property (nonatomic) NSUInteger batchSize;

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;
- (instancetype)initWithDevice:(id<MTLDevice>)device
                 transposeLeft:(BOOL)transposeLeft transposeRight:(BOOL)transposeRight
                     resultRows:(NSUInteger)resultRows resultColumns:(NSUInteger)resultColumns
                interiorColumns:(NSUInteger)interiorColumns alpha:(double)alpha beta:(double)beta;
- (instancetype)initWithDevice:(id<MTLDevice>)device
                     resultRows:(NSUInteger)resultRows resultColumns:(NSUInteger)resultColumns
                interiorColumns:(NSUInteger)interiorColumns;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                   leftMatrix:(MPSMatrix *)leftMatrix rightMatrix:(MPSMatrix *)rightMatrix
                 resultMatrix:(MPSMatrix *)resultMatrix
    NS_SWIFT_NAME(encode(commandBuffer:leftMatrix:rightMatrix:resultMatrix:));
@end

API_AVAILABLE(macos(10.13), ios(11), macCatalyst(13.0), tvos(11))
@interface MPSMatrixVectorMultiplication : MPSMatrixBinaryKernel
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;
- (instancetype)initWithDevice:(id<MTLDevice>)device transpose:(BOOL)transpose
                           rows:(NSUInteger)rows columns:(NSUInteger)columns alpha:(double)alpha beta:(double)beta;
- (instancetype)initWithDevice:(id<MTLDevice>)device rows:(NSUInteger)rows columns:(NSUInteger)columns;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer inputMatrix:(MPSMatrix *)inputMatrix
                   inputVector:(MPSVector *)inputVector resultVector:(MPSVector *)resultVector
    NS_SWIFT_NAME(encode(commandBuffer:inputMatrix:inputVector:resultVector:));
@end

NS_ASSUME_NONNULL_END
#endif
