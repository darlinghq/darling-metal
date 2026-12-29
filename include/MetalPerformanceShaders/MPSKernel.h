// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSKernel_h
#define MPSKernel_h

#import <Metal/Metal.h>
#import <MetalPerformanceShaders/MPSCoreTypes.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_OPTIONS(NSUInteger, MPSDeviceOptions) {
    MPSDeviceOptionsDefault = 0,
    MPSDeviceOptionsLowPower = 1,
    MPSDeviceOptionsSkipRemovable = 2,
};

FOUNDATION_EXPORT BOOL MPSSupportsMTLDevice(id<MTLDevice> _Nullable device) API_AVAILABLE(macos(10.13), ios(9.0), tvos(9.0));
FOUNDATION_EXPORT id<MTLDevice> _Nullable MPSGetPreferredDevice(MPSDeviceOptions options) API_AVAILABLE(macos(10.14.4), ios(12.2), tvos(12.2));

API_AVAILABLE(macos(10.13), ios(9.0), tvos(9.0))
@interface MPSKernel : NSObject <NSCopying, NSSecureCoding>

@property (nonatomic, readonly, retain) id<MTLDevice> device;
@property (nonatomic) MPSKernelOptions options;
@property (atomic, copy, nullable) NSString *label;

- (nonnull instancetype)initWithDevice: (nonnull id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(nonnull NSCoder *)decoder;
- (nullable instancetype)initWithCoder:(nonnull NSCoder *)decoder device:(nonnull id<MTLDevice>)device
    NS_DESIGNATED_INITIALIZER API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));
- (nonnull instancetype)copyWithZone:(nullable NSZone *)zone
                              device:(nullable id<MTLDevice>)device;

@end

NS_ASSUME_NONNULL_END
#endif
