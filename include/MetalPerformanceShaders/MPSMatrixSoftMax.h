// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSMatrixSoftMax_h
#define MPSMatrixSoftMax_h

#import <MetalPerformanceShaders/MPSMatrix.h>
#import <MetalPerformanceShaders/MPSMatrixTypes.h>

NS_ASSUME_NONNULL_BEGIN

API_AVAILABLE(macos(10.13), ios(11), macCatalyst(13.0), tvos(11))
@interface MPSMatrixSoftMax : MPSMatrixUnaryKernel
@property (nonatomic) NSUInteger sourceRows;
@property (nonatomic) NSUInteger sourceColumns;

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (instancetype)copyWithZone:(nullable NSZone *)zone device:(nullable id<MTLDevice>)device;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer inputMatrix:(MPSMatrix *)inputMatrix resultMatrix:(MPSMatrix *)resultMatrix
    NS_SWIFT_NAME(encode(commandBuffer:inputMatrix:resultMatrix:));
@end

API_AVAILABLE(macos(10.13), ios(11), macCatalyst(13.0), tvos(11))
@interface MPSMatrixLogSoftMax : MPSMatrixSoftMax

@end

API_AVAILABLE(macos(10.14), ios(12), macCatalyst(13.0), tvos(12))
@interface MPSMatrixSoftMaxGradient : MPSMatrixBinaryKernel
@property (nonatomic) NSUInteger sourceRows;
@property (nonatomic) NSUInteger sourceColumns;

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (instancetype)copyWithZone:(nullable NSZone *)zone device:(nullable id<MTLDevice>)device;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer gradientMatrix:(MPSMatrix *)gradientMatrix
            forwardOutputMatrix:(MPSMatrix *)forwardOutputMatrix resultMatrix:(MPSMatrix *)resultMatrix;
@end

API_AVAILABLE(macos(10.14), ios(12), macCatalyst(13.0), tvos(12))
@interface MPSMatrixLogSoftMaxGradient : MPSMatrixSoftMaxGradient

@end

NS_ASSUME_NONNULL_END
#endif
