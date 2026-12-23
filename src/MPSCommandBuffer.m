// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
//
// MPSCommandBuffer stands for the Metal command buffer it currently wraps: any MTLCommandBuffer
// message it does not implement itself is forwarded there. commitAndContinue commits that command
// buffer and wraps a new one from the same queue, so later work goes on in order after it.

#import <Foundation/Foundation.h>
#import <MetalPerformanceShaders/MetalPerformanceShaders.h>

#if defined(__clang__)
#pragma clang diagnostic push
// The MTLCommandBuffer methods and properties are forwarded to the wrapped command buffer at run
// time.
#pragma clang diagnostic ignored "-Wprotocol"
#pragma clang diagnostic ignored "-Wobjc-protocol-property-synthesis"
#pragma clang diagnostic ignored "-Wobjc-property-implementation"
#endif

@implementation MPSCommandBuffer

+ (instancetype)commandBufferFromCommandQueue:(id<MTLCommandQueue>)commandQueue
{
    id<MTLCommandBuffer> commandBuffer = [commandQueue commandBuffer];
    if (commandBuffer == nil)
        return nil;
    return [[[self alloc] initWithCommandBuffer:commandBuffer] autorelease];
}

- (instancetype)initWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
{
    self = [super init];
    if (self == nil)
        return nil;
    if (commandBuffer == nil) {
        [self release];
        return nil;
    }
    _commandBuffer = [commandBuffer retain];
    _rootCommandBuffer = [commandBuffer retain];
    return self;
}

- (void)dealloc
{
    [_commandBuffer release];
    [_rootCommandBuffer release];
    [super dealloc];
}

- (id<MTLCommandBuffer>)commandBuffer
{
    return [[_commandBuffer retain] autorelease];
}

- (id<MTLCommandBuffer>)rootCommandBuffer
{
    return [[_rootCommandBuffer retain] autorelease];
}

- (void)commitAndContinue
{
    id<MTLCommandBuffer> next = [[_commandBuffer commandQueue] commandBuffer];
    [_commandBuffer commit];
    if (next != nil) {
        [_commandBuffer release];
        _commandBuffer = [next retain];
    }
}

// There is no heap to prefetch: MPS work here allocates its temporaries as ordinary buffers.
- (void)prefetchHeapForWorkloadSize:(size_t)size
{
    (void)size;
}

- (id)forwardingTargetForSelector:(SEL)selector
{
    if ([_commandBuffer respondsToSelector:selector])
        return _commandBuffer;
    return [super forwardingTargetForSelector:selector];
}

- (BOOL)respondsToSelector:(SEL)selector
{
    return [super respondsToSelector:selector] || [_commandBuffer respondsToSelector:selector];
}

- (BOOL)conformsToProtocol:(Protocol *)protocol
{
    return [super conformsToProtocol:protocol] || [_commandBuffer conformsToProtocol:protocol];
}

@end

#if defined(__clang__)
#pragma clang diagnostic pop
#endif
