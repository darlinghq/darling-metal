// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <Foundation/Foundation.h>
#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#import <Metal/stubs.h>
#import "MPSImageInternal.h"

@implementation MPSKernel

#if __OBJC2__
- (instancetype)initWithDevice: (id<MTLDevice>)device {
    if ((self = [super init])) {
        _device = [device retain];
    }
    return self;
}

- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSKernel *copy = [[[self class] allocWithZone:zone] initWithDevice:device ?: self.device];
    if (copy) {
        copy.label = self.label;
    }
    return copy;
}

- (id)copyWithZone:(NSZone *)zone {
    return [self copyWithZone:zone device:self.device];
}

- (void)dealloc {
    [_device release];
    [_label release];
    [super dealloc];
}
#else
MTL_UNSUPPORTED_CLASS

- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    return [self retain];
}

- (id)copyWithZone:(NSZone *)zone {
    return [self retain];
}
#endif
@end

@implementation MPSUnaryImageKernel
MTL_UNSUPPORTED_CLASS

#if __OBJC2__
- (instancetype)initWithDevice: (id<MTLDevice>)device {
    if ((self = [super initWithDevice:device])) {
        _clipRect = MPSRectNoClip;
    }
    return self;
}

- (instancetype)newKernelWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    return [[[self class] allocWithZone:zone] initWithDevice:device];
}

- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSUnaryImageKernel *copy = [self newKernelWithZone:zone device:device ?: self.device];
    copy.clipRect = self.clipRect;
    copy.offset = self.offset;
    copy.edgeMode = self.edgeMode;
    copy.label = self.label;
    return copy;
}

// In place only through the copy allocator, which hands over a retained replacement texture.
- (BOOL)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
               inPlaceTexture:(id<MTLTexture> *)texture
        fallbackCopyAllocator:(MPSCopyAllocator)copyAllocator {
    if (!texture || !*texture || !copyAllocator) {
        return NO;
    }
    id<MTLTexture> original = *texture;
    id<MTLTexture> result = copyAllocator(self, commandBuffer, original);
    if (!result) {
        return NO;
    }
    @try {
        [self encodeToCommandBuffer:commandBuffer sourceTexture:original destinationTexture:result];
    } @catch (id exception) {
        [result release];
        @throw;
    }
    MPSImageKeepAlive(commandBuffer, @[original]);
    [original release];
    *texture = result;
    return YES;
}
#endif
@end

// MPSImageHistogram is public API (initWithDevice:histogramInfo:, histogramSizeForSourceFormat:,
// encodeToCommandBuffer:sourceTexture:histogram:histogramOffset:). Applications such as GoPro Player
// link it without necessarily calling it, so the class has to exist; there is no histogram kernel behind
// it, and returning an all-zero histogram would pass for a dark image. Every entry point raises, and the
// selectors that are not declared here fall through to MTL_UNSUPPORTED_CLASS.
@interface MPSImageHistogram : MPSKernel
- (instancetype)initWithDevice:(id)device histogramInfo:(const void*)histogramInfo;
- (size_t)histogramSizeForSourceFormat:(NSUInteger)sourceFormat;
- (void)encodeToCommandBuffer:(id)commandBuffer sourceTexture:(id)source histogram:(id)histogram histogramOffset:(NSUInteger)histogramOffset;
@end

static void MPSImageHistogramUnsupported(const char* selector) {
    [NSException raise: NSGenericException
                format: @"MPSImageHistogram -%s is not implemented in Darling (no histogram kernel); "
                         "refusing to return an empty histogram", selector];
}

@implementation MPSImageHistogram
MTL_UNSUPPORTED_CLASS

- (instancetype)initWithDevice:(id)device histogramInfo:(const void*)histogramInfo {
    MPSImageHistogramUnsupported("initWithDevice:histogramInfo:");
    return nil;
}

- (size_t)histogramSizeForSourceFormat:(NSUInteger)sourceFormat {
    MPSImageHistogramUnsupported("histogramSizeForSourceFormat:");
    return 0;
}

- (void)encodeToCommandBuffer:(id)commandBuffer sourceTexture:(id)source histogram:(id)histogram histogramOffset:(NSUInteger)histogramOffset {
    MPSImageHistogramUnsupported("encodeToCommandBuffer:sourceTexture:histogram:histogramOffset:");
}
@end

@interface MPSImage : NSObject
@end

@implementation MPSImage
@end
