// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSImageReduce_h
#define MPSImageReduce_h

#import <MetalPerformanceShaders/MPSImageKernel.h>

NS_ASSUME_NONNULL_BEGIN

API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3))
@interface MPSImageReduceUnary : MPSUnaryImageKernel

@property (nonatomic) MTLRegion clipRectSource;

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3))
@interface MPSImageReduceColumnMax : MPSImageReduceUnary

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3))
@interface MPSImageReduceColumnMean : MPSImageReduceUnary

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3))
@interface MPSImageReduceColumnMin : MPSImageReduceUnary

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3))
@interface MPSImageReduceColumnSum : MPSImageReduceUnary

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3))
@interface MPSImageReduceRowMax : MPSImageReduceUnary

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3))
@interface MPSImageReduceRowMean : MPSImageReduceUnary

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3))
@interface MPSImageReduceRowMin : MPSImageReduceUnary

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3))
@interface MPSImageReduceRowSum : MPSImageReduceUnary

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

NS_ASSUME_NONNULL_END
#endif
