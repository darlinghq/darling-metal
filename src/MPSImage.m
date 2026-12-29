// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSImageInternal.h"
#import "MPSTemporaryResources.h"
#import <TargetConditionals.h>

#if __OBJC2__

typedef struct {
    MPSImageFeatureChannelFormat format;
    NSUInteger components;
    NSUInteger componentBytes;
    BOOL bgra;
} MPSPixelLayout;

static const MTLPixelFormat imageFormats[][3] = {
    [MPSImageFeatureChannelFormatUnorm8] = {MTLPixelFormatR8Unorm, MTLPixelFormatRG8Unorm, MTLPixelFormatRGBA8Unorm},
    [MPSImageFeatureChannelFormatUnorm16] = {MTLPixelFormatR16Unorm, MTLPixelFormatRG16Unorm, MTLPixelFormatRGBA16Unorm},
    [MPSImageFeatureChannelFormatFloat16] = {MTLPixelFormatR16Float, MTLPixelFormatRG16Float, MTLPixelFormatRGBA16Float},
    [MPSImageFeatureChannelFormatFloat32] = {MTLPixelFormatR32Float, MTLPixelFormatRG32Float, MTLPixelFormatRGBA32Float},
};

static MPSPixelLayout pixelLayout(MTLPixelFormat pixelFormat) {
    for (NSUInteger format = MPSImageFeatureChannelFormatUnorm8; format <= MPSImageFeatureChannelFormatFloat32; format++) {
        for (NSUInteger index = 0; index < 3; index++) {
            if (pixelFormat == imageFormats[format][index]) {
                NSUInteger bytes = format == MPSImageFeatureChannelFormatUnorm8 ? 1 :
                                   format == MPSImageFeatureChannelFormatFloat32 ? 4 : 2;
                return (MPSPixelLayout){format, 1UL << index, bytes, NO};
            }
        }
    }
    if (pixelFormat == MTLPixelFormatRGBA8Unorm_sRGB || pixelFormat == MTLPixelFormatBGRA8Unorm ||
        pixelFormat == MTLPixelFormatBGRA8Unorm_sRGB) {
        return (MPSPixelLayout){MPSImageFeatureChannelFormatUnorm8, 4, 1, pixelFormat != MTLPixelFormatRGBA8Unorm_sRGB};
    }
    switch (pixelFormat) {
    case MTLPixelFormatR8Snorm: return (MPSPixelLayout){MPSImageFeatureChannelFormatUnorm8, 1, 1, NO};
    case MTLPixelFormatRG8Snorm: return (MPSPixelLayout){MPSImageFeatureChannelFormatUnorm8, 2, 1, NO};
    case MTLPixelFormatRGBA8Snorm: return (MPSPixelLayout){MPSImageFeatureChannelFormatUnorm8, 4, 1, NO};
    case MTLPixelFormatR16Snorm: return (MPSPixelLayout){MPSImageFeatureChannelFormatUnorm16, 1, 2, NO};
    case MTLPixelFormatRG16Snorm: return (MPSPixelLayout){MPSImageFeatureChannelFormatUnorm16, 2, 2, NO};
    case MTLPixelFormatRGBA16Snorm: return (MPSPixelLayout){MPSImageFeatureChannelFormatUnorm16, 4, 2, NO};
    case MTLPixelFormatBC1_RGBA: case MTLPixelFormatBC1_RGBA_sRGB:
    case MTLPixelFormatBC2_RGBA: case MTLPixelFormatBC2_RGBA_sRGB:
    case MTLPixelFormatBC3_RGBA: case MTLPixelFormatBC3_RGBA_sRGB:
    case MTLPixelFormatBC7_RGBAUnorm: case MTLPixelFormatBC7_RGBAUnorm_sRGB:
        return (MPSPixelLayout){MPSImageFeatureChannelFormatUnorm8, 4, 0, NO};
    case MTLPixelFormatBC4_RUnorm: case MTLPixelFormatBC4_RSnorm:
        return (MPSPixelLayout){MPSImageFeatureChannelFormatUnorm8, 1, 0, NO};
    case MTLPixelFormatBC5_RGUnorm: case MTLPixelFormatBC5_RGSnorm:
        return (MPSPixelLayout){MPSImageFeatureChannelFormatUnorm8, 2, 0, NO};
    case MTLPixelFormatBC6H_RGBFloat: case MTLPixelFormatBC6H_RGBUfloat:
        return (MPSPixelLayout){MPSImageFeatureChannelFormatFloat16, 3, 0, NO};
    default: return (MPSPixelLayout){0};
    }
}

static NSUInteger imageSlices(NSUInteger channels) {
    return channels / 4 + (channels % 4 != 0);
}

@implementation MPSImageDescriptor
- (instancetype)init {
    if ((self = [super init])) {
        _width = _height = _featureChannels = _numberOfImages = 1;
        _cpuCacheMode = MTLCPUCacheModeDefaultCache;
#if TARGET_OS_OSX
        _storageMode = MTLStorageModeManaged;
#else
        _storageMode = MTLStorageModeShared;
#endif
        _usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
    }
    return self;
}

+ (instancetype)imageDescriptorWithChannelFormat:(MPSImageFeatureChannelFormat)channelFormat
                                           width:(NSUInteger)width
                                          height:(NSUInteger)height
                                 featureChannels:(NSUInteger)featureChannels {
    return [self imageDescriptorWithChannelFormat:channelFormat width:width height:height featureChannels:featureChannels
                                  numberOfImages:1 usage:MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite];
}

+ (instancetype)imageDescriptorWithChannelFormat:(MPSImageFeatureChannelFormat)channelFormat
                                           width:(NSUInteger)width
                                          height:(NSUInteger)height
                                 featureChannels:(NSUInteger)featureChannels
                                  numberOfImages:(NSUInteger)numberOfImages
                                           usage:(MTLTextureUsage)usage {
    MPSImageDescriptor *descriptor = [[[self alloc] init] autorelease];
    descriptor.width = width;
    descriptor.height = height;
    descriptor.featureChannels = featureChannels;
    descriptor.numberOfImages = numberOfImages;
    descriptor.channelFormat = channelFormat;
    descriptor.usage = usage;
    return descriptor;
}

- (MTLPixelFormat)pixelFormat {
    if (!_featureChannels || _channelFormat < MPSImageFeatureChannelFormatUnorm8 ||
        _channelFormat > MPSImageFeatureChannelFormatFloat32) {
        return MTLPixelFormatInvalid;
    }
    return imageFormats[_channelFormat][MIN(_featureChannels - 1, 2)];
}

- (instancetype)copyWithZone:(NSZone *)zone {
    MPSImageDescriptor *copy = [[[self class] allocWithZone:zone] init];
    copy.width = _width;
    copy.height = _height;
    copy.featureChannels = _featureChannels;
    copy.numberOfImages = _numberOfImages;
    copy.channelFormat = _channelFormat;
    copy.cpuCacheMode = _cpuCacheMode;
    copy.storageMode = _storageMode;
    copy.usage = _usage;
    return copy;
}
@end

MTLTextureDescriptor *MPSImageTextureDescriptor(const MPSImageDescriptor *image) {
    if (!image.width || !image.height || !image.numberOfImages || image.pixelFormat == MTLPixelFormatInvalid) {
        [NSException raise:NSInvalidArgumentException format:@"Invalid MPS image size or channel format"];
    }
    NSUInteger slices = MPSCheckedMultiply(imageSlices(image.featureChannels), image.numberOfImages);
    MTLTextureDescriptor *descriptor = [[[MTLTextureDescriptor alloc] init] autorelease];
    descriptor.textureType = slices > 1 ? MTLTextureType2DArray : MTLTextureType2D;
    descriptor.arrayLength = slices;
    descriptor.width = image.width;
    descriptor.height = image.height;
    descriptor.pixelFormat = image.pixelFormat;
    descriptor.storageMode = image.storageMode;
    descriptor.cpuCacheMode = image.cpuCacheMode;
    descriptor.usage = image.usage;
    return descriptor;
}

@interface MPSImageBatchRead : NSObject {
    MPSImage *_parent;
    NSUInteger _remainingViews;
}
- (instancetype)initWithParent:(MPSImage *)parent count:(NSUInteger)count;
- (void)completeView;
@end

@interface MPSImage () {
    id<MTLTexture> _backingTexture;
    id<MTLTexture> _viewTexture;
    MTLTextureDescriptor *_allocationDescriptor;
    id<MTLDevice> _device;
    NSUInteger _firstSlice;
    NSUInteger _sliceStride;
    NSUInteger _firstComponent;
    NSUInteger _width, _height;
    MTLPixelFormat _pixelFormat;
    MTLTextureType _backingType;
    MTLTextureUsage _usage;
    MPSImageBatchRead *_batchRead;
    NSUInteger _batchViewReadCount;
}
- (instancetype)initWithDevice:(id<MTLDevice>)device textureDescriptor:(MTLTextureDescriptor *)descriptor
                         texture:(id<MTLTexture>)texture channels:(NSUInteger)channels NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithParent:(MPSImage *)parent firstSlice:(NSUInteger)firstSlice
                     component:(NSUInteger)component channels:(NSUInteger)channels images:(NSUInteger)images NS_DESIGNATED_INITIALIZER;
- (void)mpsSetParent:(MPSImage *)parent firstSlice:(NSUInteger)firstSlice component:(NSUInteger)component
           channels:(NSUInteger)channels images:(NSUInteger)images stride:(NSUInteger)stride;
- (id<MTLTexture>)mpsBackingTexture;
- (void)mpsRelinquishBackingTexture;
- (NSUInteger)mpsReadCount;
- (void)mpsSetReadCount:(NSUInteger)count;
@end

@implementation MPSImageBatchRead
- (instancetype)initWithParent:(MPSImage *)parent count:(NSUInteger)count {
    if ((self = [super init])) {
        NSUInteger reads = [parent mpsReadCount];
        if (!reads) {
            [self release];
            [NSException raise:NSInvalidArgumentException format:@"Cannot split an expired temporary MPS image"];
        }
        [parent mpsSetReadCount:MPSAdjustReadCount(reads, 1)];
        _parent = [parent retain];
        _remainingViews = count;
    }
    return self;
}

- (void)completeView {
    @synchronized (self) {
        if (!--_remainingViews) {
            [_parent mpsConsumeRead];
        }
    }
}

- (void)dealloc {
    if (_remainingViews) {
        [_parent mpsConsumeRead];
    }
    [_parent release];
    [super dealloc];
}
@end

@interface MPSTemporaryImage () {
    MPSTemporaryResource *_lease;
}
- (instancetype)initWithLease:(MPSTemporaryResource *)lease channels:(NSUInteger)channels;
@end

@interface MPSDefaultImageAllocator : NSObject <MPSImageAllocator> {
    BOOL _temporary;
}
- (instancetype)initWithTemporary:(BOOL)temporary;
@end

@implementation MPSDefaultImageAllocator
+ (BOOL)supportsSecureCoding {
    return YES;
}

- (instancetype)initWithCoder:(NSCoder *)coder {
    return [self initWithTemporary:[coder decodeBoolForKey:@"temporary"]];
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeBool:_temporary forKey:@"temporary"];
}

- (instancetype)initWithTemporary:(BOOL)temporary {
    if ((self = [super init])) {
        _temporary = temporary;
    }
    return self;
}

- (MPSImage *)imageForCommandBuffer:(id<MTLCommandBuffer>)cmdBuf
                   imageDescriptor:(MPSImageDescriptor *)descriptor kernel:(MPSKernel *)kernel {
    MPSImage *image = _temporary ? [MPSTemporaryImage temporaryImageWithCommandBuffer:cmdBuf imageDescriptor:descriptor] :
        [[[MPSImage alloc] initWithDevice:cmdBuf.device imageDescriptor:descriptor] autorelease];
    // temporary images are held by the command buffer from their creation
    if (image && !_temporary) {
        MPSKeepUntilCompleted(cmdBuf, image);
    }
    return image;
}

- (MPSImageBatch *)imageBatchForCommandBuffer:(id<MTLCommandBuffer>)cmdBuf
                             imageDescriptor:(MPSImageDescriptor *)descriptor kernel:(MPSKernel *)kernel
                                       count:(NSUInteger)count {
    NSMutableArray *batch = [NSMutableArray arrayWithCapacity:count];
    for (NSUInteger index = 0; index < count; index++) {
        [batch addObject:[self imageForCommandBuffer:cmdBuf imageDescriptor:descriptor kernel:kernel]];
    }
    return batch;
}
@end

static id<MPSImageAllocator> defaultImageAllocator(BOOL temporary) {
    static MPSDefaultImageAllocator *allocators[2];
    @synchronized ([MPSDefaultImageAllocator class]) {
        if (!allocators[temporary]) {
            allocators[temporary] = [[MPSDefaultImageAllocator alloc] initWithTemporary:temporary];
        }
        return allocators[temporary];
    }
}

@implementation MPSImage
+ (id<MPSImageAllocator>)defaultAllocator {
    return defaultImageAllocator(NO);
}

- (instancetype)initWithDevice:(id<MTLDevice>)device imageDescriptor:(const MPSImageDescriptor *)descriptor {
    return [self initWithDevice:device textureDescriptor:MPSImageTextureDescriptor(descriptor) texture:nil
                        channels:descriptor.featureChannels];
}

- (instancetype)initWithTexture:(id<MTLTexture>)texture featureChannels:(NSUInteger)featureChannels {
    return [self initWithDevice:texture.device textureDescriptor:nil texture:texture channels:featureChannels];
}

- (instancetype)initWithDevice:(id<MTLDevice>)device textureDescriptor:(MTLTextureDescriptor *)descriptor
                       texture:(id<MTLTexture>)texture channels:(NSUInteger)channels {
    MTLTextureType type = texture ? texture.textureType : descriptor.textureType;
    NSUInteger slices = texture ? texture.arrayLength : descriptor.arrayLength;
    MTLPixelFormat format = texture ? texture.pixelFormat : descriptor.pixelFormat;
    NSUInteger components = pixelLayout(format).components;
    NSUInteger stride = imageSlices(channels);
    if (!device || !channels || !components || (type != MTLTextureType2D && type != MTLTextureType2DArray) ||
        (channels < 4 ? channels : 4) > components || !slices || slices % stride ||
        (type == MTLTextureType2D && slices != 1) || (texture ? texture.sampleCount : descriptor.sampleCount) != 1) {
        [self release];
        [NSException raise:NSInvalidArgumentException format:@"The texture cannot represent the requested MPS feature channels"];
    }
    if ((self = [super init])) {
        _backingTexture = [texture retain];
        _allocationDescriptor = [descriptor copy];
        _device = [device retain];
        _featureChannels = channels;
        _width = texture ? texture.width : descriptor.width;
        _height = texture ? texture.height : descriptor.height;
        _pixelFormat = format;
        _backingType = type;
        _usage = texture ? texture.usage : descriptor.usage;
        _numberOfImages = slices / stride;
        _sliceStride = stride;
    }
    return self;
}

- (instancetype)initWithParentImage:(MPSImage *)parent sliceRange:(NSRange)sliceRange featureChannels:(NSUInteger)channels {
    if (!parent || !channels || !sliceRange.length) {
        [self release];
        [NSException raise:NSInvalidArgumentException format:@"An MPS subimage requires a parent, slices and feature channels"];
    }
    NSUInteger parentSlices = (parent.numberOfImages - 1) * parent->_sliceStride +
        imageSlices(parent.featureChannels + parent->_firstComponent);
    NSUInteger stride = imageSlices(channels);
    if (sliceRange.location >= parentSlices || sliceRange.length > parentSlices - sliceRange.location ||
        sliceRange.length % stride || MIN(channels, 4) > pixelLayout(parent.pixelFormat).components) {
        [self release];
        [NSException raise:NSInvalidArgumentException format:@"The MPS subimage is outside its parent texture"];
    }
    if ((self = [super init])) {
        [self mpsSetParent:parent firstSlice:parent->_firstSlice + sliceRange.location component:0
                  channels:channels images:sliceRange.length / stride stride:stride];
    }
    return self;
}

- (instancetype)initWithParent:(MPSImage *)parent firstSlice:(NSUInteger)firstSlice
                     component:(NSUInteger)component channels:(NSUInteger)channels images:(NSUInteger)images {
    if ((self = [super init])) {
        [self mpsSetParent:parent firstSlice:firstSlice component:component channels:channels
                    images:images stride:parent->_sliceStride];
    }
    return self;
}

- (void)mpsSetParent:(MPSImage *)parent firstSlice:(NSUInteger)firstSlice component:(NSUInteger)component
           channels:(NSUInteger)channels images:(NSUInteger)images stride:(NSUInteger)stride {
    _parent = [parent retain];
    _device = [parent.device retain];
    _featureChannels = channels;
    _numberOfImages = images;
    _firstSlice = firstSlice;
    _firstComponent = component;
    _sliceStride = stride;
}

- (MPSImage *)subImageWithFeatureChannelRange:(NSRange)range {
    if (!range.length || range.location % 4 || range.length % 4 || range.location >= _featureChannels) {
        [NSException raise:NSInvalidArgumentException format:@"The MPS feature channel range is outside the image"];
    }
    NSUInteger first = MPSCheckedAdd(_firstComponent, range.location);
    return [[[MPSImage alloc] initWithParent:self firstSlice:_firstSlice + first / 4 component:first % 4
                                    channels:MIN(range.length, _featureChannels - range.location) images:_numberOfImages] autorelease];
}

- (MPSImageBatch *)batchRepresentationWithSubRange:(NSRange)range {
    if (range.location > _numberOfImages || range.length > _numberOfImages - range.location) {
        [NSException raise:NSInvalidArgumentException format:@"The MPS image batch range is outside the image"];
    }
    BOOL temporary = [self mpsIsTemporary];
    if (!temporary && range.length == 1 && _numberOfImages == 1) {
        return @[self];
    }
    NSMutableArray *batch = [NSMutableArray arrayWithCapacity:range.length];
    MPSImageBatchRead *hold = temporary && range.length ?
        [[[MPSImageBatchRead alloc] initWithParent:self count:range.length] autorelease] : nil;
    for (NSUInteger index = 0; index < range.length; index++) {
        NSUInteger firstSlice = _firstSlice + (range.location + index) * _sliceStride;
        MPSImage *image = [[MPSImage alloc] initWithParent:self firstSlice:firstSlice component:_firstComponent
                                                 channels:_featureChannels images:1];
        image->_batchRead = [hold retain];
        image->_batchViewReadCount = hold ? 1 : 0;
        [batch addObject:image];
        [image release];
    }
    return batch;
}

- (MPSImageBatch *)batchRepresentation {
    return [self batchRepresentationWithSubRange:NSMakeRange(0, _numberOfImages)];
}

- (id<MTLTexture>)mpsBackingTexture {
    if (_parent) {
        [self mpsCheckBatchRead];
        return [_parent mpsBackingTexture];
    }
    @synchronized (self) {
        if (!_backingTexture) {
            _backingTexture = [_device newTextureWithDescriptor:_allocationDescriptor];
            if (!_backingTexture) {
                [NSException raise:NSGenericException format:@"Couldn't allocate an MPS image texture"];
            }
        }
        return _backingTexture;
    }
}

- (id<MTLTexture>)texture {
    id<MTLTexture> backing = [self mpsBackingTexture];
    if (!_parent || backing.textureType == MTLTextureType2D) {
        return backing;
    }
    NSUInteger slices = imageSlices(_firstComponent + _featureChannels);
    NSRange range = NSMakeRange(_firstSlice, (_numberOfImages - 1) * _sliceStride + slices);
    @synchronized (self) {
        if (!_viewTexture) {
            _viewTexture = [backing newTextureViewWithPixelFormat:backing.pixelFormat textureType:self.textureType
                                                          levels:NSMakeRange(0, backing.mipmapLevelCount) slices:range];
            if (!_viewTexture) {
                [NSException raise:NSGenericException format:@"Couldn't create an MPS image texture view"];
            }
        }
        return _viewTexture;
    }
}

- (NSUInteger)width {
    return _parent ? _parent.width : _width;
}

- (NSUInteger)height {
    return _parent ? _parent.height : _height;
}

- (MTLPixelFormat)pixelFormat {
    return _parent ? _parent.pixelFormat : _pixelFormat;
}

- (MTLTextureUsage)usage {
    return _parent ? _parent.usage : _usage;
}

- (MTLTextureType)textureType {
    if (!_parent) {
        return _backingType;
    }
    return _numberOfImages == 1 && imageSlices(_featureChannels + _firstComponent) == 1 ?
        MTLTextureType2D : MTLTextureType2DArray;
}

- (MPSImageFeatureChannelFormat)featureChannelFormat {
    return pixelLayout(self.pixelFormat).format;
}

- (NSUInteger)precision {
    MTLPixelFormat format = self.pixelFormat;
    switch (format) {
    case MTLPixelFormatR32Float: case MTLPixelFormatRG32Float: case MTLPixelFormatRGBA32Float: return 24;
    case MTLPixelFormatR16Float: case MTLPixelFormatRG16Float: case MTLPixelFormatRGBA16Float: return 11;
    case MTLPixelFormatR8Snorm: case MTLPixelFormatRG8Snorm: case MTLPixelFormatRGBA8Snorm: return 7;
    case MTLPixelFormatR16Snorm: case MTLPixelFormatRG16Snorm: case MTLPixelFormatRGBA16Snorm: return 15;
    default: return pixelLayout(format).componentBytes * 8;
    }
}

- (size_t)pixelSize {
    // GUESS: The documentation is silent on byte size for compressed pixels. They have no fixed byte width.
    MPSPixelLayout layout = pixelLayout(self.pixelFormat);
    return layout.componentBytes * layout.components;
}

- (NSUInteger)resourceSize {
    if (_parent || !_allocationDescriptor) {
        return 0;
    }
    @synchronized (self) {
        if (_allocationDescriptor && !_backingTexture) {
            return [_device heapTextureSizeAndAlignWithDescriptor:_allocationDescriptor].size;
        }
        return self.mpsBackingTexture.allocatedSize;
    }
}

- (MPSPurgeableState)setPurgeableState:(MPSPurgeableState)state {
    if (_parent) {
        return [_parent setPurgeableState:state];
    }
    @synchronized (self) {
        if (!_backingTexture) {
            return MPSPurgeableStateAllocationDeferred;
        }
        return (MPSPurgeableState)[self.mpsBackingTexture setPurgeableState:(MTLPurgeableState)state];
    }
}

- (void)synchronizeOnCommandBuffer:(id<MTLCommandBuffer>)commandBuffer {
    if (_parent) {
        [_parent synchronizeOnCommandBuffer:commandBuffer];
        return;
    }
    id<MTLTexture> texture;
    @synchronized (self) {
        texture = [[_backingTexture retain] autorelease];
    }
    if (texture.storageMode == MTLStorageModeManaged) {
        MPSSynchronizeResource(texture, commandBuffer);
    }
}

- (void)mpsCheckCommandBuffer:(id<MTLCommandBuffer>)commandBuffer {
    [self mpsCheckBatchRead];
    if (_parent) {
        [_parent mpsCheckCommandBuffer:commandBuffer];
    }
    if (_device != commandBuffer.device) {
        [NSException raise:NSInvalidArgumentException format:@"The MPS image and command buffer must use the same device"];
    }
}

- (NSUInteger)mpsFeatureChannelOffset {
    return _firstComponent;
}

- (NSUInteger)mpsFirstSlice {
    return _firstSlice;
}

- (NSUInteger)mpsSliceStride {
    return _sliceStride;
}

- (BOOL)mpsIsTemporary {
    return [_parent mpsIsTemporary];
}

- (void)mpsCheckBatchRead {
    if (_batchRead && !_batchViewReadCount) {
        [NSException raise:NSInvalidArgumentException format:@"The temporary MPS image view has expired"];
    }
}

- (NSUInteger)mpsReadCount {
    return _batchRead ? _batchViewReadCount : [_parent mpsReadCount];
}

- (void)mpsSetReadCount:(NSUInteger)count {
    if (!_batchRead) {
        [_parent mpsSetReadCount:count];
        return;
    }
    [self mpsCheckBatchRead];
    _batchViewReadCount = count;
    if (!count) {
        [_batchRead completeView];
    }
}

- (void)mpsConsumeRead {
    if (_batchRead) {
        [self mpsSetReadCount:MPSAdjustReadCount(_batchViewReadCount, -1)];
    } else {
        [_parent mpsConsumeRead];
    }
}

- (void)mpsRelinquishBackingTexture {
    [_backingTexture release];
    _backingTexture = nil;
}

- (void)dealloc {
    [_viewTexture release];
    [_backingTexture release];
    [_allocationDescriptor release];
    [_device release];
    if (_batchViewReadCount) {
        [_batchRead completeView];
    }
    [_batchRead release];
    [_parent release];
    [_label release];
    [super dealloc];
}

static void copyTextureRegion(id<MTLTexture> texture, id<MTLCommandQueue> queue, id<MTLBuffer> staging,
                              MTLRegion region, NSUInteger firstSlice, NSUInteger slices,
                              NSUInteger rowBytes, NSUInteger sliceBytes, BOOL upload) {
    id<MTLCommandBuffer> commandBuffer = [queue commandBuffer];
    id<MTLBlitCommandEncoder> encoder = [commandBuffer blitCommandEncoder];
    if (!encoder) {
        [NSException raise:NSGenericException format:@"Couldn't create the MPS image transfer encoder"];
    }
    for (NSUInteger slice = 0; slice < slices; slice++) {
        if (upload) {
            [encoder copyFromBuffer:staging sourceOffset:slice * sliceBytes sourceBytesPerRow:rowBytes
                 sourceBytesPerImage:sliceBytes sourceSize:region.size toTexture:texture
                    destinationSlice:firstSlice + slice destinationLevel:0 destinationOrigin:region.origin];
        } else {
            [encoder copyFromTexture:texture sourceSlice:firstSlice + slice sourceLevel:0 sourceOrigin:region.origin
                          sourceSize:region.size toBuffer:staging destinationOffset:slice * sliceBytes
              destinationBytesPerRow:rowBytes destinationBytesPerImage:sliceBytes];
        }
    }
    [encoder endEncoding];
    [commandBuffer commit];
    [commandBuffer waitUntilCompleted];
    if (commandBuffer.status != MTLCommandBufferStatusCompleted) {
        [NSException raise:NSGenericException format:@"MPS image transfer failed: %@", commandBuffer.error];
    }
}

static NSUInteger strideOf(NSUInteger count, NSUInteger stride, NSUInteger itemSize) {
    return MPSCheckedAdd(MPSCheckedMultiply(count - 1, stride), itemSize);
}

- (void)transferBytes:(void *)bytes write:(BOOL)write layout:(MPSDataLayout)layout columnBytes:(NSUInteger)columnBytes
              rowBytes:(NSUInteger)rowBytes imageBytes:(NSUInteger)imageBytes region:(MTLRegion)region
              channels:(MPSImageReadWriteParams)channels imageIndex:(NSUInteger)imageIndex {
    // GUESS: The documentation is silent on combining imageIndex and region.z. Use imageIndex as the base.
    // Wider than macOS 27.3, which refuses both being non-zero; kept.
    imageIndex = MPSCheckedAdd(imageIndex, region.origin.z);
    if (!bytes || imageIndex > _numberOfImages || region.size.depth > _numberOfImages - imageIndex ||
        region.origin.x > self.width || region.size.width > self.width - region.origin.x ||
        region.origin.y > self.height || region.size.height > self.height - region.origin.y ||
        !channels.numberOfFeatureChannelsToReadWrite || channels.featureChannelOffset % 4 ||
        (channels.featureChannelOffset && channels.numberOfFeatureChannelsToReadWrite % 4) ||
        channels.featureChannelOffset > _featureChannels ||
        channels.numberOfFeatureChannelsToReadWrite > _featureChannels - channels.featureChannelOffset ||
        (layout != MPSDataLayoutHeightxWidthxFeatureChannels && layout != MPSDataLayoutFeatureChannelsxHeightxWidth)) {
        [NSException raise:NSInvalidArgumentException format:@"Invalid MPS image transfer region, channels or layout"];
    }
    if (!region.size.width || !region.size.height || !region.size.depth) {
        return;
    }
    if ([self mpsIsTemporary]) {
        [NSException raise:NSInvalidArgumentException format:@"MPSTemporaryImage does not support CPU byte transfers"];
    }
    id<MTLTexture> texture = [self mpsBackingTexture];
    MPSPixelLayout pixel = pixelLayout(texture.pixelFormat);
    if (!pixel.componentBytes) {
        [NSException raise:NSGenericException format:@"MPS image CPU transfers require uncompressed pixel storage"];
    }
    BOOL planar = layout == MPSDataLayoutFeatureChannelsxHeightxWidth;
    NSUInteger pixelBytes = pixel.componentBytes * pixel.components;
    NSUInteger userPixelBytes = planar ? pixel.componentBytes :
        MPSCheckedMultiply(pixel.componentBytes, channels.numberOfFeatureChannelsToReadWrite);
    columnBytes = columnBytes ?: userPixelBytes;
    NSUInteger minRowBytes = strideOf(region.size.width, columnBytes, userPixelBytes);
    rowBytes = rowBytes ?: minRowBytes;
    NSUInteger minImageBytes = strideOf(region.size.height, rowBytes, minRowBytes);
    imageBytes = imageBytes ?: MPSCheckedMultiply(rowBytes, region.size.height);
    if (columnBytes < userPixelBytes || rowBytes < minRowBytes || (planar && imageBytes < minImageBytes)) {
        [NSException raise:NSInvalidArgumentException format:@"The MPS image transfer strides overlap"];
    }
    NSUInteger frameBytes = planar ? MPSCheckedMultiply(channels.numberOfFeatureChannelsToReadWrite, imageBytes) :
        imageBytes;
    if (region.size.depth > 1) {
        if (imageBytes < minImageBytes) {
            [NSException raise:NSInvalidArgumentException format:@"The MPS image transfer strides overlap"];
        }
        (void)MPSCheckedMultiply(region.size.depth, frameBytes);
        NSUInteger count = region.size.depth;
        region.origin.z = 0;
        region.size.depth = 1;
        for (NSUInteger index = 0; index < count; index++) {
            [self transferBytes:(unsigned char *)bytes + index * frameBytes write:write layout:layout
                    columnBytes:columnBytes rowBytes:rowBytes imageBytes:imageBytes region:region
                       channels:channels imageIndex:imageIndex + index];
        }
        return;
    }
    region.origin.z = 0;

    NSUInteger first = MPSCheckedAdd(_firstComponent, channels.featureChannelOffset);
    NSUInteger firstSlice = _firstSlice + imageIndex * _sliceStride + first / 4;
    NSUInteger firstComponent = first % 4;
    NSUInteger last = MPSCheckedAdd(firstComponent, channels.numberOfFeatureChannelsToReadWrite);
    NSUInteger sliceCount = imageSlices(last);
    NSUInteger textureRow = MPSCheckedAdd(MPSCheckedMultiply(region.size.width, pixelBytes), 255) & ~(NSUInteger)255;
    NSUInteger texturePlane = MPSCheckedMultiply(textureRow, region.size.height);
    NSUInteger stagingSize = MPSCheckedMultiply(texturePlane, sliceCount);
    MPSImage *root = self;
    while (root.parent) {
        root = root.parent;
    }
    NSUInteger lastSlice = (firstSlice + sliceCount - 1) % root->_sliceStride;
    NSUInteger liveComponents = MIN(pixel.components, root.featureChannels - lastSlice * 4);
    NSUInteger lastComponent = last - 4 * (sliceCount - 1);
    BOOL readTexture = !write || firstComponent || lastComponent < liveComponents;
    BOOL privateTexture = texture.storageMode == MTLStorageModePrivate;
    id<MTLCommandQueue> queue = privateTexture ? [[texture.device newCommandQueue] autorelease] : nil;
    id<MTLBuffer> staging = privateTexture ?
        [[texture.device newBufferWithLength:stagingSize options:MTLResourceStorageModeShared] autorelease] : nil;
    if (privateTexture && (!staging.contents || !queue)) {
        [NSException raise:NSGenericException format:@"Couldn't allocate MPS image staging storage"];
    }
    NSMutableData *data = privateTexture ? nil : [NSMutableData dataWithLength:stagingSize];
    unsigned char *texels = privateTexture ? staging.contents : data.mutableBytes;
    unsigned char *user = bytes;
    if (readTexture) {
        if (privateTexture) {
            copyTextureRegion(texture, queue, staging, region, firstSlice, sliceCount, textureRow, texturePlane, NO);
        } else {
            for (NSUInteger slice = 0; slice < sliceCount; slice++) {
                [texture getBytes:texels + slice * texturePlane bytesPerRow:textureRow bytesPerImage:texturePlane
                       fromRegion:region mipmapLevel:0 slice:firstSlice + slice];
            }
        }
    }
    for (NSUInteger channel = 0; channel < channels.numberOfFeatureChannelsToReadWrite; channel++) {
        NSUInteger component = (firstComponent + channel) % 4;
        if (pixel.bgra && (component == 0 || component == 2)) {
            component = 2 - component;
        }
        NSUInteger plane = (firstComponent + channel) / 4;
        NSUInteger userChannel = channel * (planar ? imageBytes : pixel.componentBytes);
        for (NSUInteger y = 0; y < region.size.height; y++) {
            for (NSUInteger x = 0; x < region.size.width; x++) {
                unsigned char *source = user + userChannel + y * rowBytes + x * columnBytes;
                unsigned char *target = texels + plane * texturePlane + y * textureRow + x * pixelBytes +
                    component * pixel.componentBytes;
                if (write) {
                    memcpy(target, source, pixel.componentBytes);
                } else {
                    memcpy(source, target, pixel.componentBytes);
                }
            }
        }
    }
    if (write) {
        for (NSUInteger component = liveComponents; component < pixel.components; component++) {
            NSUInteger lane = pixel.bgra && component == 2 ? 0 : component;
            for (NSUInteger y = 0; y < region.size.height; y++) {
                for (NSUInteger x = 0; x < region.size.width; x++) {
                    memset(texels + (sliceCount - 1) * texturePlane + y * textureRow + x * pixelBytes +
                           lane * pixel.componentBytes, 0, pixel.componentBytes);
                }
            }
        }
        if (privateTexture) {
            copyTextureRegion(texture, queue, staging, region, firstSlice, sliceCount, textureRow, texturePlane, YES);
        } else {
            for (NSUInteger slice = 0; slice < sliceCount; slice++) {
                [texture replaceRegion:region mipmapLevel:0 slice:firstSlice + slice
                             withBytes:texels + slice * texturePlane bytesPerRow:textureRow bytesPerImage:texturePlane];
            }
        }
    }
}

- (void)readBytes:(void *)bytes dataLayout:(MPSDataLayout)layout imageIndex:(NSUInteger)imageIndex {
    [self readBytes:bytes dataLayout:layout bytesPerRow:0 region:MTLRegionMake2D(0, 0, self.width, self.height)
        featureChannelInfo:(MPSImageReadWriteParams){0, _featureChannels} imageIndex:imageIndex];
}

- (void)writeBytes:(const void *)bytes dataLayout:(MPSDataLayout)layout imageIndex:(NSUInteger)imageIndex {
    [self writeBytes:bytes dataLayout:layout bytesPerRow:0 region:MTLRegionMake2D(0, 0, self.width, self.height)
         featureChannelInfo:(MPSImageReadWriteParams){0, _featureChannels} imageIndex:imageIndex];
}

- (void)readBytes:(void *)bytes dataLayout:(MPSDataLayout)layout bytesPerRow:(NSUInteger)rowBytes region:(MTLRegion)region
    featureChannelInfo:(MPSImageReadWriteParams)channels imageIndex:(NSUInteger)imageIndex {
    [self readBytes:bytes dataLayout:layout bytesPerRow:rowBytes bytesPerImage:0 region:region
        featureChannelInfo:channels imageIndex:imageIndex];
}

- (void)writeBytes:(const void *)bytes dataLayout:(MPSDataLayout)layout bytesPerRow:(NSUInteger)rowBytes
            region:(MTLRegion)region featureChannelInfo:(MPSImageReadWriteParams)channels imageIndex:(NSUInteger)imageIndex {
    [self writeBytes:bytes dataLayout:layout bytesPerRow:rowBytes bytesPerImage:0 region:region
         featureChannelInfo:channels imageIndex:imageIndex];
}

- (void)readBytes:(void *)bytes dataLayout:(MPSDataLayout)layout bytesPerRow:(NSUInteger)rowBytes
    bytesPerImage:(NSUInteger)imageBytes region:(MTLRegion)region
    featureChannelInfo:(MPSImageReadWriteParams)channels imageIndex:(NSUInteger)imageIndex {
    [self transferBytes:bytes write:NO layout:layout columnBytes:0 rowBytes:rowBytes imageBytes:imageBytes
                 region:region channels:channels imageIndex:imageIndex];
}

- (void)writeBytes:(const void *)bytes dataLayout:(MPSDataLayout)layout bytesPerRow:(NSUInteger)rowBytes
     bytesPerImage:(NSUInteger)imageBytes region:(MTLRegion)region
     featureChannelInfo:(MPSImageReadWriteParams)channels imageIndex:(NSUInteger)imageIndex {
    [self writeBytes:bytes dataLayout:layout bytesPerColumn:0 bytesPerRow:rowBytes bytesPerImage:imageBytes
              region:region featureChannelInfo:channels imageIndex:imageIndex];
}

- (void)writeBytes:(const void *)bytes dataLayout:(MPSDataLayout)layout bytesPerColumn:(NSUInteger)columnBytes
       bytesPerRow:(NSUInteger)rowBytes bytesPerImage:(NSUInteger)imageBytes region:(MTLRegion)region
       featureChannelInfo:(MPSImageReadWriteParams)channels imageIndex:(NSUInteger)imageIndex {
    [self transferBytes:(void *)bytes write:YES layout:layout columnBytes:columnBytes rowBytes:rowBytes
              imageBytes:imageBytes region:region channels:channels imageIndex:imageIndex];
}
@end

@implementation MPSTemporaryImage
+ (id<MPSImageAllocator>)defaultAllocator {
    return defaultImageAllocator(YES);
}

+ (instancetype)temporaryImageWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                                 imageDescriptor:(const MPSImageDescriptor *)descriptor {
    MTLTextureDescriptor *temporary = MPSImageTextureDescriptor(descriptor);
    temporary.storageMode = MTLStorageModePrivate;
    return [self temporaryImageWithCommandBuffer:commandBuffer textureDescriptor:temporary
                                 featureChannels:descriptor.featureChannels];
}

+ (instancetype)temporaryImageWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                               textureDescriptor:(const MTLTextureDescriptor *)descriptor {
    return [self temporaryImageWithCommandBuffer:commandBuffer textureDescriptor:descriptor
                                 featureChannels:pixelLayout(descriptor.pixelFormat).components];
}

+ (instancetype)temporaryImageWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                               textureDescriptor:(const MTLTextureDescriptor *)descriptor featureChannels:(NSUInteger)channels {
    if ((descriptor.textureType != MTLTextureType2D && descriptor.textureType != MTLTextureType2DArray) ||
        descriptor.depth != 1 || descriptor.storageMode != MTLStorageModePrivate ||
        !(descriptor.usage & (MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite))) {
        [NSException raise:NSInvalidArgumentException format:@"A temporary MPS image needs a private 2D shader texture"];
    }
    MTLTextureDescriptor *temporary = [[(MTLTextureDescriptor *)descriptor copy] autorelease];
    temporary.hazardTrackingMode = MTLHazardTrackingModeTracked;
    MPSTemporaryResource *lease = MPSAcquireTemporaryTexture(commandBuffer, temporary);
    @try {
        MPSTemporaryImage *image = [[[self alloc] initWithLease:lease channels:channels] autorelease];
        MPSKeepUntilCompleted(commandBuffer, image);
        return image;
    } @catch (id exception) {
        lease.readCount = 0;
        @throw;
    }
}

+ (void)prefetchStorageWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                    imageDescriptorList:(NSArray<MPSImageDescriptor *> *)descriptorList {
    NSMutableArray *leases = [NSMutableArray arrayWithCapacity:descriptorList.count];
    @try {
        for (MPSImageDescriptor *descriptor in descriptorList) {
            MTLTextureDescriptor *texture = MPSImageTextureDescriptor(descriptor);
            texture.storageMode = MTLStorageModePrivate;
            texture.hazardTrackingMode = MTLHazardTrackingModeTracked;
            [leases addObject:MPSAcquireTemporaryTexture(commandBuffer, texture)];
        }
    } @catch (NSException *exception) {
        if (![exception.name isEqualToString:NSGenericException]) {
            @throw;
        }
    } @finally {
        for (MPSTemporaryResource *lease in leases) {
            lease.readCount = 0;
        }
    }
}

- (instancetype)initWithTexture:(id<MTLTexture>)texture featureChannels:(NSUInteger)featureChannels {
    [self release];
    [NSException raise:NSInvalidArgumentException format:@"An MPSTemporaryImage requires a command buffer"];
    return nil;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device imageDescriptor:(const MPSImageDescriptor *)descriptor {
    [self release];
    [NSException raise:NSInvalidArgumentException format:@"An MPSTemporaryImage requires a command buffer"];
    return nil;
}

- (instancetype)initWithParentImage:(MPSImage *)parent sliceRange:(NSRange)range featureChannels:(NSUInteger)channels {
    [self release];
    [NSException raise:NSInvalidArgumentException format:@"Create a view from an existing temporary MPS image"];
    return nil;
}

- (instancetype)initWithLease:(MPSTemporaryResource *)lease channels:(NSUInteger)channels {
    if ((self = [super initWithTexture:(id<MTLTexture>)lease.resource featureChannels:channels])) {
        _lease = [lease retain];
        [self mpsRelinquishBackingTexture];
    }
    return self;
}

- (id<MTLTexture>)mpsBackingTexture {
    return (id<MTLTexture>)_lease.resource;
}

- (NSUInteger)resourceSize {
    return _lease.resource.allocatedSize;
}

- (NSUInteger)readCount {
    return _lease.readCount;
}

- (void)setReadCount:(NSUInteger)readCount {
    _lease.readCount = readCount;
}

- (MPSPurgeableState)setPurgeableState:(MPSPurgeableState)state {
    [NSException raise:NSInvalidArgumentException format:@"An MPSTemporaryImage cannot be made purgeable"];
    __builtin_unreachable();
}

- (void)mpsCheckCommandBuffer:(id<MTLCommandBuffer>)commandBuffer {
    [_lease checkCommandBuffer:commandBuffer];
}

- (NSUInteger)mpsReadCount {
    return self.readCount;
}

- (void)mpsSetReadCount:(NSUInteger)count {
    self.readCount = count;
}

- (void)mpsConsumeRead {
    self.readCount = MPSAdjustReadCount(self.readCount, -1);
}

- (BOOL)mpsIsTemporary {
    return YES;
}

- (void)dealloc {
    [_lease release];
    [super dealloc];
}
@end

NSUInteger MPSImageBatchIncrementReadCount(MPSImageBatch *batch, NSInteger amount) {
    NSHashTable *seen = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    for (MPSImage *image in batch) {
        if (![seen containsObject:image]) {
            [seen addObject:image];
            NSUInteger reads = [image mpsReadCount];
            if (reads) {
                [image mpsSetReadCount:MPSAdjustReadCount(reads, amount)];
            }
        }
    }
    return seen.count;
}

void MPSImageBatchSynchronize(MPSImageBatch *batch, id<MTLCommandBuffer> cmdBuf) {
    MPSImageBatchIterate(batch, ^NSInteger(MPSImage *image, NSUInteger index) {
        [image synchronizeOnCommandBuffer:cmdBuf];
        return NSIntegerMin;
    });
}

NSUInteger MPSImageBatchResourceSize(MPSImageBatch *batch) {
    __block NSUInteger size = 0;
    MPSImageBatchIterate(batch, ^NSInteger(MPSImage *image, NSUInteger index) {
        size = MPSCheckedAdd(size, image.resourceSize);
        return NSIntegerMin;
    });
    return size;
}

#else
#import <Metal/stubs.h>
// code that only asks for the protocol needs no device
__attribute__((used)) static Protocol *mpsAllocatorProtocol(void) {
    return @protocol(MPSImageAllocator);
}
@implementation MPSImageDescriptor
MTL_UNSUPPORTED_CLASS
@end
@implementation MPSImage
MTL_UNSUPPORTED_CLASS
@end
@implementation MPSTemporaryImage
MTL_UNSUPPORTED_CLASS
@end

NSUInteger MPSImageBatchIncrementReadCount(MPSImageBatch *batch, NSInteger amount) {
    if (batch.count) {
        [NSException raise:NSGenericException format:@"MPS images require a 64-bit Metal device"];
    }
    return 0;
}

void MPSImageBatchSynchronize(MPSImageBatch *batch, id<MTLCommandBuffer> cmdBuf) {
    if (batch.count) {
        [NSException raise:NSGenericException format:@"MPS images require a 64-bit Metal device"];
    }
}

NSUInteger MPSImageBatchResourceSize(MPSImageBatch *batch) {
    if (batch.count) {
        [NSException raise:NSGenericException format:@"MPS images require a 64-bit Metal device"];
    }
    return 0;
}
#endif

NSInteger MPSImageBatchIterate(MPSImageBatch *batch, NSInteger (^iteratorBlock)(MPSImage *, NSUInteger)) {
    NSHashTable *seen = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    // GUESS: The documentation is silent on empty batches. Return the continuation value.
    NSInteger result = NSIntegerMin;
    NSUInteger index = 0;
    for (MPSImage *image in batch) {
        if (![seen containsObject:image]) {
            [seen addObject:image];
            result = iteratorBlock(image, index);
            if (result > NSIntegerMin) {
                break;
            }
        }
        index++;
    }
    return result;
}
