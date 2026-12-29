// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSImage_h
#define MPSImage_h

#import <Metal/Metal.h>
#import <MetalPerformanceShaders/MPSCoreTypes.h>

NS_ASSUME_NONNULL_BEGIN

@class MPSImageDescriptor;
@class MPSKernel;

typedef NS_ENUM(NSUInteger, MPSDataLayout) {
    MPSDataLayoutHeightxWidthxFeatureChannels = 0,
    MPSDataLayoutFeatureChannelsxHeightxWidth = 1,
};

typedef NS_ENUM(NSUInteger, MPSPurgeableState) {
    MPSPurgeableStateAllocationDeferred = 0,
    MPSPurgeableStateKeepCurrent = MTLPurgeableStateKeepCurrent,
    MPSPurgeableStateNonVolatile = MTLPurgeableStateNonVolatile,
    MPSPurgeableStateVolatile = MTLPurgeableStateVolatile,
    MPSPurgeableStateEmpty = MTLPurgeableStateEmpty,
};

typedef struct {
    NSUInteger featureChannelOffset;
    NSUInteger numberOfFeatureChannelsToReadWrite;
} MPSImageReadWriteParams;

@protocol MPSImageAllocator <NSObject, NSSecureCoding>
- (MPSImage *)imageForCommandBuffer:(id<MTLCommandBuffer>)cmdBuf
                   imageDescriptor:(MPSImageDescriptor *)descriptor
                            kernel:(MPSKernel *)kernel;
@optional
- (MPSImageBatch *)imageBatchForCommandBuffer:(id<MTLCommandBuffer>)cmdBuf
                             imageDescriptor:(MPSImageDescriptor *)descriptor
                                      kernel:(MPSKernel *)kernel
                                       count:(NSUInteger)count;
@end

API_AVAILABLE(macos(10.13), ios(10.0), tvos(10.0))
@interface MPSImageDescriptor : NSObject <NSCopying> {
#if !__OBJC2__
@private
    void *_private;
#endif
}
@property (nonatomic) NSUInteger width;
@property (nonatomic) NSUInteger height;
@property (nonatomic) NSUInteger featureChannels;
@property (nonatomic) NSUInteger numberOfImages;
@property (nonatomic, readonly) MTLPixelFormat pixelFormat;
@property (nonatomic) MPSImageFeatureChannelFormat channelFormat;
@property (nonatomic) MTLCPUCacheMode cpuCacheMode;
@property (nonatomic) MTLStorageMode storageMode;
@property (nonatomic) MTLTextureUsage usage;

+ (instancetype)imageDescriptorWithChannelFormat:(MPSImageFeatureChannelFormat)channelFormat
                                           width:(NSUInteger)width
                                          height:(NSUInteger)height
                                 featureChannels:(NSUInteger)featureChannels;
+ (instancetype)imageDescriptorWithChannelFormat:(MPSImageFeatureChannelFormat)channelFormat
                                           width:(NSUInteger)width
                                          height:(NSUInteger)height
                                 featureChannels:(NSUInteger)featureChannels
                                  numberOfImages:(NSUInteger)numberOfImages
                                           usage:(MTLTextureUsage)usage;
- (instancetype)copyWithZone:(nullable NSZone *)zone API_AVAILABLE(macos(10.14), ios(12.0), tvos(12.0));
@end

API_AVAILABLE(macos(10.13), ios(10.0), tvos(10.0))
@interface MPSImage : NSObject {
#if !__OBJC2__
@private
    void *_private;
#endif
}
+ (id<MPSImageAllocator>)defaultAllocator;
@property (nonatomic, readonly, retain) id<MTLDevice> device;
@property (nonatomic, readonly) NSUInteger width;
@property (nonatomic, readonly) NSUInteger height;
@property (nonatomic, readonly) NSUInteger featureChannels;
@property (nonatomic, readonly) NSUInteger numberOfImages;
@property (nonatomic, readonly) MTLTextureType textureType;
@property (nonatomic, readonly) MTLPixelFormat pixelFormat;
@property (nonatomic, readonly) NSUInteger precision;
@property (nonatomic, readonly) MTLTextureUsage usage;
@property (nonatomic, readonly) MPSImageFeatureChannelFormat featureChannelFormat;
@property (nonatomic, readonly) size_t pixelSize;
@property (nonatomic, readonly) id<MTLTexture> texture;
@property (atomic, copy, nullable) NSString *label;
@property (nonatomic, readonly, retain, nullable) MPSImage *parent;

- (instancetype)init NS_UNAVAILABLE;
- (instancetype)initWithDevice:(id<MTLDevice>)device imageDescriptor:(const MPSImageDescriptor *)descriptor;
- (instancetype)initWithParentImage:(MPSImage *)parent sliceRange:(NSRange)sliceRange
                    featureChannels:(NSUInteger)featureChannels NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithTexture:(id<MTLTexture>)texture featureChannels:(NSUInteger)featureChannels;
- (MPSImageBatch *)batchRepresentationWithSubRange:(NSRange)subRange;
- (MPSImageBatch *)batchRepresentation;
- (MPSImage *)subImageWithFeatureChannelRange:(NSRange)range;
- (NSUInteger)resourceSize API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));
- (MPSPurgeableState)setPurgeableState:(MPSPurgeableState)state;
- (void)readBytes:(void *)bytes dataLayout:(MPSDataLayout)layout imageIndex:(NSUInteger)imageIndex
    API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));
- (void)writeBytes:(const void *)bytes dataLayout:(MPSDataLayout)layout imageIndex:(NSUInteger)imageIndex
    API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));
- (void)readBytes:(void *)bytes dataLayout:(MPSDataLayout)layout bytesPerRow:(NSUInteger)rowBytes
           region:(MTLRegion)region featureChannelInfo:(MPSImageReadWriteParams)channels imageIndex:(NSUInteger)imageIndex
    API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));
- (void)writeBytes:(const void *)bytes dataLayout:(MPSDataLayout)layout bytesPerRow:(NSUInteger)rowBytes
            region:(MTLRegion)region featureChannelInfo:(MPSImageReadWriteParams)channels imageIndex:(NSUInteger)imageIndex
    API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));
- (void)readBytes:(void *)bytes dataLayout:(MPSDataLayout)layout bytesPerRow:(NSUInteger)rowBytes
    bytesPerImage:(NSUInteger)imageBytes region:(MTLRegion)region
    featureChannelInfo:(MPSImageReadWriteParams)channels imageIndex:(NSUInteger)imageIndex
    API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));
- (void)writeBytes:(const void *)bytes dataLayout:(MPSDataLayout)layout bytesPerRow:(NSUInteger)rowBytes
     bytesPerImage:(NSUInteger)imageBytes region:(MTLRegion)region
     featureChannelInfo:(MPSImageReadWriteParams)channels imageIndex:(NSUInteger)imageIndex
    API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (void)writeBytes:(const void *)bytes dataLayout:(MPSDataLayout)layout bytesPerColumn:(NSUInteger)columnBytes
       bytesPerRow:(NSUInteger)rowBytes bytesPerImage:(NSUInteger)imageBytes region:(MTLRegion)region
       featureChannelInfo:(MPSImageReadWriteParams)channels imageIndex:(NSUInteger)imageIndex
    API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0));
- (void)synchronizeOnCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
@end

API_AVAILABLE(macos(10.13), ios(10.0), tvos(10.0))
@interface MPSTemporaryImage : MPSImage
+ (id<MPSImageAllocator>)defaultAllocator;
+ (instancetype)temporaryImageWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                                 imageDescriptor:(const MPSImageDescriptor *)imageDescriptor;
+ (instancetype)temporaryImageWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                               textureDescriptor:(const MTLTextureDescriptor *)textureDescriptor;
+ (instancetype)temporaryImageWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                               textureDescriptor:(const MTLTextureDescriptor *)textureDescriptor
                                 featureChannels:(NSUInteger)featureChannels
    API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
+ (void)prefetchStorageWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                    imageDescriptorList:(NSArray<MPSImageDescriptor *> *)descriptorList;
- (instancetype)initWithTexture:(id<MTLTexture>)texture featureChannels:(NSUInteger)featureChannels NS_UNAVAILABLE;
- (instancetype)initWithDevice:(id<MTLDevice>)device imageDescriptor:(const MPSImageDescriptor *)descriptor NS_UNAVAILABLE;
@property (nonatomic) NSUInteger readCount;
@end

FOUNDATION_EXPORT NSUInteger MPSImageBatchIncrementReadCount(MPSImageBatch *batch, NSInteger amount)
    API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
FOUNDATION_EXPORT void MPSImageBatchSynchronize(MPSImageBatch *batch, id<MTLCommandBuffer> cmdBuf)
    API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
FOUNDATION_EXPORT NSUInteger MPSImageBatchResourceSize(MPSImageBatch *batch)
    API_AVAILABLE(macos(10.14), ios(12.0), tvos(12.0));
FOUNDATION_EXPORT NSInteger MPSImageBatchIterate(MPSImageBatch *batch, NSInteger (^iteratorBlock)(MPSImage *, NSUInteger))
    API_AVAILABLE(macos(10.15), ios(13.0), tvos(13.0));

NS_ASSUME_NONNULL_END

#endif
