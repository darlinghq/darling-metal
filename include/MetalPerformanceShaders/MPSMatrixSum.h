// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSMatrixSum_h
#define MPSMatrixSum_h

#import <MetalPerformanceShaders/MPSMatrix.h>
#import <MetalPerformanceShaders/MPSMatrixTypes.h>
#import <MetalPerformanceShaders/MPSCNNNeuronType.h>

NS_ASSUME_NONNULL_BEGIN

API_AVAILABLE(macos(10.13), ios(11), macCatalyst(13.0), tvos(11))
@interface MPSMatrixSum : MPSKernel
@property (nonatomic, readonly) NSUInteger rows;
@property (nonatomic, readonly) NSUInteger columns;
@property (nonatomic, readonly) NSUInteger count;
@property (nonatomic, readonly) BOOL transpose;
@property (nonatomic) MTLOrigin resultMatrixOrigin;
@property (nonatomic, readonly) float neuronParameterA;
@property (nonatomic, readonly) float neuronParameterB;
@property (nonatomic, readonly) float neuronParameterC;

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;
- (instancetype)initWithDevice:(id<MTLDevice>)device count:(NSUInteger)count rows:(NSUInteger)rows columns:(NSUInteger)columns
                      transpose:(BOOL)transpose NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (void)setNeuronType:(MPSCNNNeuronType)neuronType parameterA:(float)a parameterB:(float)b parameterC:(float)c;
- (MPSCNNNeuronType)neuronType;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceMatrices:(NSArray<MPSMatrix *> *)sourceMatrices
                  resultMatrix:(MPSMatrix *)resultMatrix scaleVector:(nullable MPSVector *)scaleVector
                  offsetVector:(nullable MPSVector *)offsetVector biasVector:(nullable MPSVector *)biasVector
                    startIndex:(NSUInteger)startIndex;
@end

NS_ASSUME_NONNULL_END
#endif
