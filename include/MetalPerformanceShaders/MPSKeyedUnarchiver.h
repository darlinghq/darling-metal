// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSKeyedUnarchiver_h
#define MPSKeyedUnarchiver_h

#import <MetalPerformanceShaders/MPSCoreTypes.h>

NS_ASSUME_NONNULL_BEGIN

API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3))
@interface MPSKeyedUnarchiver : NSKeyedUnarchiver <MPSDeviceProvider> {
    id<MTLDevice> _mpsDevice;
}

+ (nullable id)unarchivedObjectOfClasses:(NSSet<Class> *)classes fromData:(NSData *)data
                                 device:(id<MTLDevice>)device error:(NSError * _Nullable * _Nullable)error
    API_AVAILABLE(macos(10.14), ios(12.0), tvos(12.0));
+ (nullable id)unarchivedObjectOfClass:(Class)cls fromData:(NSData *)data
                               device:(id<MTLDevice>)device error:(NSError * _Nullable * _Nullable)error
    API_AVAILABLE(macos(10.14), ios(12.0), tvos(12.0));
- (instancetype)initForReadingFromData:(NSData *)data device:(id<MTLDevice>)device
                                 error:(NSError * _Nullable * _Nullable)error
    API_AVAILABLE(macos(10.14), ios(12.0), tvos(12.0));
- (id<MTLDevice>)mpsMTLDevice;

+ (nullable id)unarchivedObjectOfClasses:(NSSet<Class> *)classes fromData:(NSData *)data
                                  error:(NSError * _Nullable * _Nullable)error NS_UNAVAILABLE;
+ (nullable id)unarchivedObjectOfClass:(Class)cls fromData:(NSData *)data
                                error:(NSError * _Nullable * _Nullable)error NS_UNAVAILABLE;
- (instancetype)init NS_UNAVAILABLE;
- (instancetype)initForReadingFromData:(NSData *)data error:(NSError * _Nullable * _Nullable)error NS_UNAVAILABLE;
+ (nullable id)unarchiveObjectWithData:(NSData *)data NS_UNAVAILABLE;
+ (nullable id)unarchiveTopLevelObjectWithData:(NSData *)data error:(NSError * _Nullable * _Nullable)error NS_UNAVAILABLE;
+ (nullable id)unarchiveObjectWithFile:(NSString *)path NS_UNAVAILABLE;
- (instancetype)initForReadingWithData:(NSData *)data NS_UNAVAILABLE;

+ (nullable id)unarchiveObjectWithData:(NSData *)data device:(id<MTLDevice>)device
    API_DEPRECATED("Use unarchivedObjectOfClass:fromData:device:error:", macos(10.13.4, 10.14), ios(11.3, 12.0), tvos(11.3, 12.0));
+ (nullable id)unarchiveTopLevelObjectWithData:(NSData *)data device:(id<MTLDevice>)device
                                        error:(NSError * _Nullable * _Nullable)error
    API_DEPRECATED("Use unarchivedObjectOfClass:fromData:device:error:", macos(10.13.4, 10.14), ios(11.3, 12.0), tvos(11.3, 12.0));
+ (nullable id)unarchiveObjectWithFile:(NSString *)path device:(id<MTLDevice>)device
    API_DEPRECATED("Use initForReadingFromData:device:error:", macos(10.13.4, 10.14), ios(11.3, 12.0), tvos(11.3, 12.0));
- (nullable instancetype)initWithDevice:(id<MTLDevice>)device
    API_DEPRECATED("Use initForReadingFromData:device:error:", macos(10.13.4, 10.14), ios(11.3, 12.0), tvos(11.3, 12.0));
- (instancetype)initForReadingWithData:(NSData *)data device:(id<MTLDevice>)device
    API_DEPRECATED("Use initForReadingFromData:device:error:", macos(10.13.4, 10.14), ios(11.3, 12.0), tvos(11.3, 12.0));
@end

NS_ASSUME_NONNULL_END
#endif
