// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSMatrixTypes_h
#define MPSMatrixTypes_h

#import <MetalPerformanceShaders/MPSKernel.h>

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSMatrixUnaryKernel : MPSKernel {
#if !__OBJC2__
    MTLOrigin _sourceMatrixOrigin, _resultMatrixOrigin;
    NSUInteger _batchStart, _batchSize;
#endif
}
@property (nonatomic) MTLOrigin sourceMatrixOrigin;
@property (nonatomic) MTLOrigin resultMatrixOrigin;
@property (nonatomic) NSUInteger batchStart;
@property (nonatomic) NSUInteger batchSize;
@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSMatrixBinaryKernel : MPSKernel {
#if !__OBJC2__
    MTLOrigin _primarySourceMatrixOrigin, _secondarySourceMatrixOrigin, _resultMatrixOrigin;
    NSUInteger _batchStart, _batchSize;
#endif
}
@property (nonatomic) MTLOrigin primarySourceMatrixOrigin;
@property (nonatomic) MTLOrigin secondarySourceMatrixOrigin;
@property (nonatomic) MTLOrigin resultMatrixOrigin;
@property (nonatomic) NSUInteger batchStart;
@property (nonatomic) NSUInteger batchSize;
@end

#endif
