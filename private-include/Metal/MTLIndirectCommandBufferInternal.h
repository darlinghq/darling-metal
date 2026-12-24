// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef _METAL_MTLINDIRECTCOMMANDBUFFERINTERNAL_H_
#define _METAL_MTLINDIRECTCOMMANDBUFFERINTERNAL_H_

#import <Metal/MTLComputeCommandEncoder.h>
#import <Metal/MTLDevice.h>
#import <Metal/MTLIndirectCommandBuffer.h>
#import <Metal/MTLRenderCommandEncoder.h>

#if __LP64__

@interface MTLIndirectCommandBufferInternal : NSObject <MTLIndirectCommandBuffer>

// nil for a command type or count this implementation does not provide
- (instancetype)initWithDescriptor: (MTLIndirectCommandBufferDescriptor*)descriptor
                   maxCommandCount: (NSUInteger)maxCount
                           options: (MTLResourceOptions)options
                            device: (id<MTLDevice>)device;

// Replays the commands of `range` into an encoder; NSInvalidArgumentException for a range outside the buffer.
- (void)executeRange: (NSRange)range withRenderEncoder: (id<MTLRenderCommandEncoder>)encoder;
- (void)executeRange: (NSRange)range withComputeEncoder: (id<MTLComputeCommandEncoder>)encoder;

- (void)copyRange: (NSRange)range to: (MTLIndirectCommandBufferInternal*)destination atIndex: (NSUInteger)index;

@end

#endif // __LP64__

#endif // _METAL_MTLINDIRECTCOMMANDBUFFERINTERNAL_H_
