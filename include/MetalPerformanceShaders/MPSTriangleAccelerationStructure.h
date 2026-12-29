// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSTriangleAccelerationStructure_h
#define MPSTriangleAccelerationStructure_h

#import <MetalPerformanceShaders/MPSPolygonAccelerationStructure.h>

NS_ASSUME_NONNULL_BEGIN

API_DEPRECATED("Use Metal ray tracing API instead", macos(10.14, 14.0), ios(12.0, 17.0), tvos(12.0, 17.0))
@interface MPSTriangleAccelerationStructure : MPSPolygonAccelerationStructure
@property (nonatomic) NSUInteger triangleCount;
@end

NS_ASSUME_NONNULL_END
#endif
