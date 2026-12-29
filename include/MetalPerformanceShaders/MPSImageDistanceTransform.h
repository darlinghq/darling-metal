// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSImageDistanceTransform_h
#define MPSImageDistanceTransform_h

#import <MetalPerformanceShaders/MPSImageKernel.h>

NS_ASSUME_NONNULL_BEGIN

API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3))
@interface MPSImageEuclideanDistanceTransform : MPSUnaryImageKernel

@property (nonatomic) float searchLimitRadius API_AVAILABLE(macos(11.0), ios(14.0), tvos(14.0));

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)decoder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

NS_ASSUME_NONNULL_END
#endif
