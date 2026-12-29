// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSState_h
#define MPSState_h

#import <MetalPerformanceShaders/MPSImage.h>

NS_ASSUME_NONNULL_BEGIN

@class MPSState;
@class MPSStateResourceList;
typedef NSArray<MPSState *> MPSStateBatch;

typedef NS_ENUM(NSUInteger, MPSStateResourceType) {
    MPSStateResourceTypeNone = 0,
    MPSStateResourceTypeBuffer = 1,
    MPSStateResourceTypeTexture = 2,
};

typedef struct MPSStateTextureInfo {
    NSUInteger width;
    NSUInteger height;
    NSUInteger depth;
    NSUInteger arrayLength;
    MTLPixelFormat pixelFormat;
    MTLTextureType textureType;
    MTLTextureUsage usage;
    NSUInteger _reserved[4];
} MPSStateTextureInfo;

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSState : NSObject {
#if !__OBJC2__
@private
    void *_private;
#endif
}
+ (instancetype)temporaryStateWithCommandBuffer:(id<MTLCommandBuffer>)cmdBuf bufferSize:(size_t)bufferSize;
+ (instancetype)temporaryStateWithCommandBuffer:(id<MTLCommandBuffer>)cmdBuf textureDescriptor:(MTLTextureDescriptor *)descriptor;
+ (instancetype)temporaryStateWithCommandBuffer:(id<MTLCommandBuffer>)cmdBuf;
+ (instancetype)temporaryStateWithCommandBuffer:(id<MTLCommandBuffer>)cmdBuf resourceList:(MPSStateResourceList *)resourceList
    API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (nullable instancetype)init NS_UNAVAILABLE;
- (instancetype)initWithDevice:(id<MTLDevice>)device bufferSize:(size_t)bufferSize;
- (instancetype)initWithDevice:(id<MTLDevice>)device textureDescriptor:(MTLTextureDescriptor *)descriptor;
- (instancetype)initWithDevice:(id<MTLDevice>)device resourceList:(MPSStateResourceList *)resourceList
    API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (instancetype)initWithResource:(nullable id<MTLResource>)resource;
- (instancetype)initWithResources:(nullable NSArray<id<MTLResource>> *)resources;

@property (nonatomic, readonly) NSUInteger resourceCount;
@property (nonatomic) NSUInteger readCount;
@property (nonatomic, readonly) BOOL isTemporary;
@property (atomic, copy, nullable) NSString *label;
@property (nonatomic, readonly, retain, nullable) id<MTLResource> resource
    API_DEPRECATED("Use resourceAtIndex:allocateMemory:", macos(10.13, 10.13.4), ios(11.0, 12.0), tvos(11.0, 12.0));
- (nullable id<MTLResource>)resourceAtIndex:(NSUInteger)index allocateMemory:(BOOL)allocateMemory;
- (NSUInteger)bufferSizeAtIndex:(NSUInteger)index;
- (MPSStateTextureInfo)textureInfoAtIndex:(NSUInteger)index;
- (MPSStateResourceType)resourceTypeAtIndex:(NSUInteger)index;
- (void)synchronizeOnCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (NSUInteger)resourceSize API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (MPSImageDescriptor *)destinationImageDescriptorForSourceImages:(NSArray<MPSImage *> *)sourceImages
    sourceStates:(nullable NSArray<MPSState *> *)sourceStates forKernel:(MPSKernel *)kernel
    suggestedDescriptor:(MPSImageDescriptor *)inDescriptor;
@end

API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3))
@interface MPSStateResourceList : NSObject {
#if !__OBJC2__
@private
    void *_private;
#endif
}
+ (instancetype)resourceList;
+ (instancetype)resourceListWithTextureDescriptors:(MTLTextureDescriptor *)descriptor, ... NS_REQUIRES_NIL_TERMINATION;
+ (instancetype)resourceListWithBufferSizes:(NSUInteger)firstSize, ... NS_REQUIRES_NIL_TERMINATION;
- (instancetype)init;
- (void)appendTexture:(MTLTextureDescriptor *)descriptor;
- (void)appendBuffer:(NSUInteger)size;
@end

FOUNDATION_EXPORT NSUInteger MPSStateBatchIncrementReadCount(MPSStateBatch * _Nullable batch, NSInteger amount)
    API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
FOUNDATION_EXPORT void MPSStateBatchSynchronize(MPSStateBatch *batch, id<MTLCommandBuffer> cmdBuf)
    API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
FOUNDATION_EXPORT NSUInteger MPSStateBatchResourceSize(MPSStateBatch * _Nullable batch)
    API_AVAILABLE(macos(10.14), ios(12.0), tvos(12.0));

NS_ASSUME_NONNULL_END

#endif
