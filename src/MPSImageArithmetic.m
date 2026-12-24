// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#import <Metal/stubs.h>
#import "MPSImageInternal.h"

#if __OBJC2__

@implementation MPSBinaryImageKernel

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    if ((self = [super initWithDevice:device])) {
        _clipRect = MPSRectNoClip;
    }
    return self;
}

- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSBinaryImageKernel *copy = [super copyWithZone:zone device:device];
    copy.primaryOffset = _primaryOffset;
    copy.secondaryOffset = _secondaryOffset;
    copy.primaryEdgeMode = _primaryEdgeMode;
    copy.secondaryEdgeMode = _secondaryEdgeMode;
    copy.clipRect = _clipRect;
    return copy;
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
               primaryTexture:(id<MTLTexture>)primaryTexture
             secondaryTexture:(id<MTLTexture>)secondaryTexture
           destinationTexture:(id<MTLTexture>)destinationTexture {
    [self doesNotRecognizeSelector:_cmd];
}

// The kernels do not work within one texture, so they are in place only through the copy allocator,
// which hands over a retained texture that replaces the original one.
- (BOOL)encodeInPlace:(id<MTLTexture> *)texture other:(id<MTLTexture>)other primary:(BOOL)primary
        commandBuffer:(id<MTLCommandBuffer>)commandBuffer allocator:(MPSCopyAllocator)copyAllocator {
    if (!texture || !*texture || !copyAllocator) {
        return NO;
    }
    id<MTLTexture> original = *texture;
    id<MTLTexture> result = copyAllocator(self, commandBuffer, original);
    if (!result) {
        return NO;
    }
    [self encodeToCommandBuffer:commandBuffer primaryTexture:primary ? original : other
               secondaryTexture:primary ? other : original destinationTexture:result];
    MPSImageKeepAlive(commandBuffer, @[original]);
    [original release];
    *texture = result;
    return YES;
}

- (BOOL)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
        inPlacePrimaryTexture:(id<MTLTexture> *)primaryTexture
             secondaryTexture:(id<MTLTexture>)secondaryTexture
        fallbackCopyAllocator:(MPSCopyAllocator)copyAllocator {
    return [self encodeInPlace:primaryTexture other:secondaryTexture primary:YES
                 commandBuffer:commandBuffer allocator:copyAllocator];
}

- (BOOL)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
               primaryTexture:(id<MTLTexture>)primaryTexture
      inPlaceSecondaryTexture:(id<MTLTexture> *)secondaryTexture
        fallbackCopyAllocator:(MPSCopyAllocator)copyAllocator {
    return [self encodeInPlace:secondaryTexture other:primaryTexture primary:NO
                 commandBuffer:commandBuffer allocator:copyAllocator];
}

@end

#else

@implementation MPSBinaryImageKernel
MTL_UNSUPPORTED_CLASS
@dynamic primaryOffset, secondaryOffset, primaryEdgeMode, secondaryEdgeMode, clipRect;
@end

#endif
