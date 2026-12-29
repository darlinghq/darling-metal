// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSPolygonBuffer_h
#define MPSPolygonBuffer_h

#import <Metal/Metal.h>

NS_ASSUME_NONNULL_BEGIN

API_DEPRECATED("Use Metal ray tracing API instead", macos(10.15, 14.0), ios(13.0, 17.0), tvos(13.0, 17.0))
@interface MPSPolygonBuffer : NSObject <NSCopying, NSSecureCoding>
#if !__OBJC2__
{
    void *_private;
}
#endif
@property (nonatomic, retain, nullable) id<MTLBuffer> vertexBuffer;
@property (nonatomic) NSUInteger vertexBufferOffset;
@property (nonatomic, retain, nullable) id<MTLBuffer> indexBuffer;
@property (nonatomic) NSUInteger indexBufferOffset;
@property (nonatomic, retain, nullable) id<MTLBuffer> maskBuffer;
@property (nonatomic) NSUInteger maskBufferOffset;
@property (nonatomic) NSUInteger polygonCount;

- (instancetype)init NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)decoder NS_DESIGNATED_INITIALIZER;
+ (instancetype)polygonBuffer;
- (instancetype)copyWithZone:(nullable NSZone *)zone;
@end

NS_ASSUME_NONNULL_END
#endif
