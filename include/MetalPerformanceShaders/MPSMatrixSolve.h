// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSMatrixSolve_h
#define MPSMatrixSolve_h

#import <MetalPerformanceShaders/MPSMatrix.h>
#import <MetalPerformanceShaders/MPSMatrixTypes.h>

NS_ASSUME_NONNULL_BEGIN

API_AVAILABLE(macos(10.13), ios(11), macCatalyst(13.0), tvos(11))
@interface MPSMatrixSolveCholesky : MPSMatrixBinaryKernel
- (instancetype)initWithDevice:(id<MTLDevice>)device upper:(BOOL)upper order:(NSUInteger)order
         numberOfRightHandSides:(NSUInteger)numberOfRightHandSides;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceMatrix:(MPSMatrix *)sourceMatrix
            rightHandSideMatrix:(MPSMatrix *)rightHandSideMatrix

                 solutionMatrix:(MPSMatrix *)solutionMatrix
    NS_SWIFT_NAME(encode(commandBuffer:sourceMatrix:rightHandSideMatrix:solutionMatrix:));
@end

API_AVAILABLE(macos(10.13), ios(11), macCatalyst(13.0), tvos(11))
@interface MPSMatrixSolveLU : MPSMatrixBinaryKernel
- (instancetype)initWithDevice:(id<MTLDevice>)device transpose:(BOOL)transpose order:(NSUInteger)order
         numberOfRightHandSides:(NSUInteger)numberOfRightHandSides;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceMatrix:(MPSMatrix *)sourceMatrix
            rightHandSideMatrix:(MPSMatrix *)rightHandSideMatrix
                   pivotIndices:(MPSMatrix *)pivotIndices

                 solutionMatrix:(MPSMatrix *)solutionMatrix
    NS_SWIFT_NAME(encode(commandBuffer:sourceMatrix:rightHandSideMatrix:pivotIndices:solutionMatrix:));
@end

API_AVAILABLE(macos(10.13), ios(11), macCatalyst(13.0), tvos(11))
@interface MPSMatrixSolveTriangular : MPSMatrixBinaryKernel
- (instancetype)initWithDevice:(id<MTLDevice>)device right:(BOOL)right upper:(BOOL)upper transpose:(BOOL)transpose unit:(BOOL)unit order:(NSUInteger)order
         numberOfRightHandSides:(NSUInteger)numberOfRightHandSides alpha:(double)alpha;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceMatrix:(MPSMatrix *)sourceMatrix
            rightHandSideMatrix:(MPSMatrix *)rightHandSideMatrix

                 solutionMatrix:(MPSMatrix *)solutionMatrix
    NS_SWIFT_NAME(encode(commandBuffer:sourceMatrix:rightHandSideMatrix:solutionMatrix:));
@end

NS_ASSUME_NONNULL_END
#endif
