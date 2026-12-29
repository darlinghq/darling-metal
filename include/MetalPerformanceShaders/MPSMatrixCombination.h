// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSMatrixCombination_h
#define MPSMatrixCombination_h

#import <MetalPerformanceShaders/MPSMatrix.h>
#import <MetalPerformanceShaders/MPSMatrixTypes.h>

NS_ASSUME_NONNULL_BEGIN

typedef struct {
    uint32_t sourceRowOffset;
    uint32_t sourceColumnOffset;
    uint32_t destinationRowOffset;
    uint32_t destinationColumnOffset;
} MPSMatrixCopyOffsets;

@class MPSMatrixCopyDescriptor;

API_AVAILABLE(macos(10.13), ios(11), macCatalyst(13.0), tvos(11))
@interface MPSMatrixCopy : MPSKernel
@property (nonatomic, readonly) NSUInteger copyRows;
@property (nonatomic, readonly) NSUInteger copyColumns;
@property (nonatomic, readonly) BOOL sourcesAreTransposed;
@property (nonatomic, readonly) BOOL destinationsAreTransposed;

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;
- (instancetype)initWithDevice:(id<MTLDevice>)device copyRows:(NSUInteger)copyRows copyColumns:(NSUInteger)copyColumns
          sourcesAreTransposed:(BOOL)sourcesAreTransposed destinationsAreTransposed:(BOOL)destinationsAreTransposed
    NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer copyDescriptor:(MPSMatrixCopyDescriptor *)copyDescriptor
    NS_SWIFT_NAME(encode(commandBuffer:copyDescriptor:));
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer copyDescriptor:(MPSMatrixCopyDescriptor *)copyDescriptor
             rowPermuteIndices:(nullable MPSVector *)rowPermuteIndices rowPermuteOffset:(NSUInteger)rowPermuteOffset
          columnPermuteIndices:(nullable MPSVector *)columnPermuteIndices columnPermuteOffset:(NSUInteger)columnPermuteOffset
    NS_SWIFT_NAME(encode(commandBuffer:copyDescriptor:rowPermuteIndices:rowPermuteOffset:columnPermuteIndices:columnPermuteOffset:));
@end

API_AVAILABLE(macos(10.13), ios(11), macCatalyst(13.0), tvos(11))
@interface MPSMatrixCopyDescriptor : NSObject
- (instancetype)init NS_UNAVAILABLE;
+ (instancetype)descriptorWithSourceMatrix:(MPSMatrix *)sourceMatrix destinationMatrix:(MPSMatrix *)destinationMatrix
                                    offsets:(MPSMatrixCopyOffsets)offsets;
- (instancetype)initWithDevice:(id<MTLDevice>)device count:(NSUInteger)count NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithSourceMatrices:(NSArray<MPSMatrix *> *)sourceMatrices
                   destinationMatrices:(NSArray<MPSMatrix *> *)destinationMatrices
                          offsetVector:(nullable MPSVector *)offsets offset:(NSUInteger)byteOffset NS_DESIGNATED_INITIALIZER;
- (void)setCopyOperationAtIndex:(NSUInteger)index sourceMatrix:(MPSMatrix *)sourceMatrix
              destinationMatrix:(MPSMatrix *)destinationMatrix offsets:(MPSMatrixCopyOffsets)offsets;
@end

NS_ASSUME_NONNULL_END
#endif
