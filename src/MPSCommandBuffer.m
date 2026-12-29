// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
//
// MPSCommandBuffer stands for the Metal command buffer it currently wraps: any MTLCommandBuffer
// message it does not implement itself is forwarded there. commitAndContinue commits that command
// buffer and wraps a new one from the same queue, so later work goes on in order after it.

#import <Foundation/Foundation.h>
#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#import "MPSTemporaryResources.h"

#if defined(__clang__)
#pragma clang diagnostic push
// The MTLCommandBuffer methods and properties are forwarded to the wrapped command buffer at run
// time.
#pragma clang diagnostic ignored "-Wprotocol"
#pragma clang diagnostic ignored "-Wobjc-protocol-property-synthesis"
#pragma clang diagnostic ignored "-Wobjc-property-implementation"
#endif

@implementation MPSCommandBuffer

@synthesize predicate = _predicate;
#if !__OBJC2__
@synthesize heapProvider = _heapProvider;
#endif

+ (instancetype)commandBufferWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
{
    return [[[self alloc] initWithCommandBuffer:commandBuffer] autorelease];
}

+ (instancetype)commandBufferFromCommandQueue:(id<MTLCommandQueue>)commandQueue
{
    id<MTLCommandBuffer> commandBuffer = [commandQueue commandBuffer];
    if (commandBuffer == nil)
        return nil;
    return [self commandBufferWithCommandBuffer:commandBuffer];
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
    return self;
}

- (void)dealloc
{
    [_commandBuffer release];
    [_predicate release];
#if !__OBJC2__
    [_heapProvider release];
#endif
    [super dealloc];
}

- (id<MTLCommandBuffer>)commandBuffer
{
    return [[_commandBuffer retain] autorelease];
}

- (id<MTLCommandBuffer>)rootCommandBuffer
{
    if ([(id)_commandBuffer isKindOfClass:[MPSCommandBuffer class]])
        return [(MPSCommandBuffer *)_commandBuffer rootCommandBuffer];
    return [[_commandBuffer retain] autorelease];
}

#if __OBJC2__
- (id<MPSHeapProvider>)heapProvider
{
    return MPSGetHeapProvider(MPSPhysicalCommandBuffer(self));
}

- (void)setHeapProvider:(id<MPSHeapProvider>)provider
{
    MPSSetHeapProvider(MPSPhysicalCommandBuffer(self), provider);
}
#endif

- (void)commitAndContinue
{
    if ([_commandBuffer respondsToSelector:_cmd]) {
        [(id)_commandBuffer commitAndContinue];
        return;
    }
    id<MTLCommandQueue> queue = [_commandBuffer commandQueue];
    id<MTLCommandBuffer> next = _commandBuffer.retainedReferences ?
        [queue commandBuffer] : [queue commandBufferWithUnretainedReferences];
    if (!next) {
        [NSException raise:NSGenericException format:@"Couldn't continue the MPS command buffer"];
    }
#if __OBJC2__
    MPSContinueTemporaryResources(_commandBuffer, next);
#endif
    [_commandBuffer commit];
    [_commandBuffer release];
    _commandBuffer = [next retain];
}

- (void)prefetchHeapForWorkloadSize:(size_t)size
{
#if __OBJC2__
    MPSPrefetchTemporaryHeap(self, size);
#else
    [NSException raise:NSGenericException format:@"MPS temporary heaps require a 64-bit Metal device"];
#endif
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

@implementation MPSPredicate
@synthesize predicateBuffer = _predicateBuffer;
@synthesize predicateOffset = _predicateOffset;

+ (instancetype)predicateWithBuffer:(id<MTLBuffer>)buffer offset:(NSUInteger)offset
{
    return [[[self alloc] initWithBuffer:buffer offset:offset] autorelease];
}

- (instancetype)init
{
    // GUESS: The documentation is silent on plain init. Use the system default device.
    return [self initWithDevice:[(id)MTLCreateSystemDefaultDevice() autorelease]];
}

- (instancetype)initWithBuffer:(id<MTLBuffer>)buffer offset:(NSUInteger)offset
{
    if (!buffer || offset % sizeof(uint32_t) || offset > buffer.length || buffer.length - offset < sizeof(uint32_t)) {
        [self release];
        [NSException raise:NSInvalidArgumentException format:@"An MPS predicate requires an aligned 32-bit buffer value"];
    }
    if ((self = [super init])) {
        _predicateBuffer = [buffer retain];
        _predicateOffset = offset;
    }
    return self;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device
{
    if ((self = [super init])) {
        // QUIRK: a new predicate's value is 0, so work encoded under it is skipped until the
        // value is set. Evidence: black box on macOS 27.3, arm64 (tier 2).
        // Test: guest/mps_measured.m.
        uint32_t enabled = 0;
        _predicateBuffer = [device newBufferWithBytes:&enabled length:sizeof(enabled) options:MTLResourceStorageModeShared];
        if (!_predicateBuffer) {
            [self release];
            [NSException raise:NSGenericException format:@"Couldn't allocate an MPS predicate"];
        }
    }
    return self;
}

- (void)dealloc
{
    [_predicateBuffer release];
    [super dealloc];
}
@end
