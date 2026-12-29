// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSMatrixDecomposition_h
#define MPSMatrixDecomposition_h

#import <MetalPerformanceShaders/MPSMatrix.h>
#import <MetalPerformanceShaders/MPSMatrixTypes.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(int, MPSMatrixDecompositionStatus) {
    MPSMatrixDecompositionStatusSuccess = 0,
    MPSMatrixDecompositionStatusFailure = -1,
    MPSMatrixDecompositionStatusSingular = -2,
    MPSMatrixDecompositionStatusNonPositiveDefinite = -3,
};

API_AVAILABLE(macos(10.13), ios(11), macCatalyst(13.0), tvos(11))
@interface MPSMatrixDecompositionCholesky : MPSMatrixUnaryKernel
- (instancetype)initWithDevice:(id<MTLDevice>)device lower:(BOOL)lower order:(NSUInteger)order;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceMatrix:(MPSMatrix *)sourceMatrix
                  resultMatrix:(MPSMatrix *)resultMatrix status:(nullable id<MTLBuffer>)status
    NS_SWIFT_NAME(encode(commandBuffer:sourceMatrix:resultMatrix:status:));
@end

API_AVAILABLE(macos(10.13), ios(11), macCatalyst(13.0), tvos(11))
@interface MPSMatrixDecompositionLU : MPSMatrixUnaryKernel
- (instancetype)initWithDevice:(id<MTLDevice>)device rows:(NSUInteger)rows columns:(NSUInteger)columns;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceMatrix:(MPSMatrix *)sourceMatrix
                  resultMatrix:(MPSMatrix *)resultMatrix pivotIndices:(MPSMatrix *)pivotIndices
                         status:(nullable id<MTLBuffer>)status
    NS_SWIFT_NAME(encode(commandBuffer:sourceMatrix:resultMatrix:pivotIndices:info:));
@end

NS_ASSUME_NONNULL_END
#endif
