// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSNNResize_h
#define MPSNNResize_h

#import <MetalPerformanceShaders/MPSCNNKernel.h>

NS_ASSUME_NONNULL_BEGIN

API_AVAILABLE(macos(10.14), ios(12.0), macCatalyst(13.0), tvos(12.0))
@interface MPSNNResizeBilinear : MPSCNNKernel

@property (nonatomic, readonly) NSUInteger resizeWidth;
@property (nonatomic, readonly) NSUInteger resizeHeight;
@property (nonatomic, readonly) BOOL alignCorners;

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;
- (instancetype)initWithDevice:(id<MTLDevice>)device
    resizeWidth:(NSUInteger)resizeWidth resizeHeight:(NSUInteger)resizeHeight
    alignCorners:(BOOL)alignCorners NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.14), ios(12.0), macCatalyst(13.0), tvos(12.0))
@interface MPSNNCropAndResizeBilinear : MPSCNNKernel

@property (nonatomic, readonly) NSUInteger resizeWidth;
@property (nonatomic, readonly) NSUInteger resizeHeight;
@property (nonatomic, readonly) NSUInteger numberOfRegions;
@property (nonatomic, readonly) const MPSRegion * regions;

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;
- (instancetype)initWithDevice:(id<MTLDevice>)device
    resizeWidth:(NSUInteger)resizeWidth resizeHeight:(NSUInteger)resizeHeight
    numberOfRegions:(NSUInteger)numberOfRegions regions:(const MPSRegion *)regions NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

NS_ASSUME_NONNULL_END

#endif
