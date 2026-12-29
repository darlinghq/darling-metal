// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSAccelerationStructureGroup_h
#define MPSAccelerationStructureGroup_h

#import <Metal/Metal.h>

NS_ASSUME_NONNULL_BEGIN

API_DEPRECATED("Use Metal ray tracing API instead", macos(10.14, 14.0), ios(12.0, 17.0), tvos(12.0, 17.0))
@interface MPSAccelerationStructureGroup : NSObject
@property (nonatomic, readonly) id<MTLDevice> device;
- (instancetype)init NS_UNAVAILABLE;
- (instancetype)initWithDevice:(id<MTLDevice>)device;
@end

NS_ASSUME_NONNULL_END
#endif
