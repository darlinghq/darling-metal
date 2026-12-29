// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSQuadrilateralAccelerationStructure_h
#define MPSQuadrilateralAccelerationStructure_h

#import <MetalPerformanceShaders/MPSPolygonAccelerationStructure.h>

NS_ASSUME_NONNULL_BEGIN

API_DEPRECATED("Use Metal ray tracing API instead", macos(10.15, 14.0), ios(13.0, 17.0), tvos(13.0, 17.0))
@interface MPSQuadrilateralAccelerationStructure : MPSPolygonAccelerationStructure
@property (nonatomic) NSUInteger quadrilateralCount;
@end

NS_ASSUME_NONNULL_END
#endif
