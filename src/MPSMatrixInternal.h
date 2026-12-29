// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <MetalPerformanceShaders/MPSMatrix.h>

__attribute__((visibility("hidden"))) void MPSMatrixEncodeOrigin(NSCoder *coder, MTLOrigin origin, NSString *key);
__attribute__((visibility("hidden"))) MTLOrigin MPSMatrixDecodeOrigin(NSCoder *coder, NSString *key);

#if __OBJC2__

__attribute__((visibility("hidden"))) NSUInteger MPSPackedDataLength(NSUInteger count, MPSDataType dataType);
__attribute__((visibility("hidden"))) NSUInteger MPSAlignedDataLength(NSUInteger count, MPSDataType dataType);
__attribute__((visibility("hidden"))) NSUInteger MPSRecommendedRowBytes(NSUInteger count, MPSDataType dataType);
__attribute__((visibility("hidden"))) NSUInteger MPSMatrixStorageLength(MPSMatrixDescriptor *descriptor);
__attribute__((visibility("hidden"))) NSUInteger MPSVectorStorageLength(MPSVectorDescriptor *descriptor);

@interface MPSMatrix (MPSMatrixStorage)
- (void)mpsCheckCommandBuffer:(id<MTLCommandBuffer>)commandBuffer;
- (void)mpsConsumeRead;
- (void)mpsRelinquishBackingBuffer;
@end

@interface MPSVector (MPSVectorStorage)
- (void)mpsCheckCommandBuffer:(id<MTLCommandBuffer>)commandBuffer;
- (void)mpsConsumeRead;
- (void)mpsRelinquishBackingBuffer;
@end

#endif
