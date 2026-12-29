// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <MetalPerformanceShaders/MPSState.h>
#import "MPSTemporaryResources.h"
#import <Metal/MTLValidation.h>

#if __OBJC2__
#include <stdarg.h>

@interface MPSStateResourceList ()
- (NSArray *)mpsDescriptors;
@end

@implementation MPSStateResourceList {
    NSMutableArray *_descriptors;
}

+ (instancetype)resourceList {
    return [[[self alloc] init] autorelease];
}

+ (instancetype)resourceListWithTextureDescriptors:(MTLTextureDescriptor *)descriptor, ... {
    MPSStateResourceList *list = [self resourceList];
    va_list args;
    va_start(args, descriptor);
    for (; descriptor; descriptor = va_arg(args, MTLTextureDescriptor *)) {
        [list appendTexture:descriptor];
    }
    va_end(args);
    return list;
}

+ (instancetype)resourceListWithBufferSizes:(NSUInteger)size, ... {
    MPSStateResourceList *list = [self resourceList];
    va_list args;
    va_start(args, size);
    for (; size; size = va_arg(args, NSUInteger)) {
        [list appendBuffer:size];
    }
    va_end(args);
    return list;
}

- (instancetype)init {
    if ((self = [super init])) {
        _descriptors = [[NSMutableArray alloc] init];
    }
    return self;
}

- (void)appendTexture:(MTLTextureDescriptor *)descriptor {
    @synchronized (self) {
        [_descriptors addObject:[[descriptor copy] autorelease]];
    }
}

- (void)appendBuffer:(NSUInteger)size {
    @synchronized (self) {
        [_descriptors addObject:@(size)];
    }
}

- (NSArray *)mpsDescriptors {
    @synchronized (self) {
        return [[_descriptors copy] autorelease];
    }
}

- (void)dealloc {
    [_descriptors release];
    [super dealloc];
}
@end

@interface MPSState () {
    id<MTLDevice> _device;
    // nil for a persistent state. The command buffer holds a temporary state, so the state does not
    // retain the command buffer.
    MPSTemporaryCache *_cache;
    NSArray *_descriptors;
    NSMutableArray *_storage;
    NSUInteger _readCount;
}
- (instancetype)initWithDevice:(id<MTLDevice>)device commandBuffer:(id<MTLCommandBuffer>)commandBuffer
                   descriptors:(NSArray *)descriptors resources:(NSArray *)resources;
@end

@implementation MPSState
+ (instancetype)temporaryStateWithCommandBuffer:(id<MTLCommandBuffer>)cmdBuf {
    return [self temporaryStateWithCommandBuffer:cmdBuf resourceList:[MPSStateResourceList resourceList]];
}

+ (instancetype)temporaryStateWithCommandBuffer:(id<MTLCommandBuffer>)cmdBuf bufferSize:(size_t)bufferSize {
    MPSStateResourceList *list = [MPSStateResourceList resourceList];
    [list appendBuffer:bufferSize];
    return [self temporaryStateWithCommandBuffer:cmdBuf resourceList:list];
}

+ (instancetype)temporaryStateWithCommandBuffer:(id<MTLCommandBuffer>)cmdBuf textureDescriptor:(MTLTextureDescriptor *)descriptor {
    MPSStateResourceList *list = [MPSStateResourceList resourceList];
    [list appendTexture:descriptor];
    return [self temporaryStateWithCommandBuffer:cmdBuf resourceList:list];
}

+ (instancetype)temporaryStateWithCommandBuffer:(id<MTLCommandBuffer>)cmdBuf resourceList:(MPSStateResourceList *)resourceList {
    if (!cmdBuf || cmdBuf.status >= MTLCommandBufferStatusCommitted) {
        [NSException raise:NSInvalidArgumentException format:@"A temporary MPS state requires an uncommitted command buffer"];
    }
    NSArray *descriptors = [resourceList mpsDescriptors];
    NSMutableArray *ordered = [NSMutableArray arrayWithCapacity:descriptors.count];
    for (id descriptor in descriptors) {
        if ([descriptor isKindOfClass:[MTLTextureDescriptor class]]) {
            [ordered addObject:descriptor];
        }
    }
    for (id descriptor in descriptors) {
        if ([descriptor isKindOfClass:[NSNumber class]]) {
            [ordered addObject:descriptor];
        }
    }
    MPSState *state = [[[self alloc] initWithDevice:cmdBuf.device commandBuffer:ordered.count ? cmdBuf : nil
                                        descriptors:ordered resources:nil] autorelease];
    if (state.isTemporary) {
        MPSKeepUntilCompleted(cmdBuf, state);
    }
    return state;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device bufferSize:(size_t)bufferSize {
    return [self initWithDevice:device commandBuffer:nil descriptors:@[@(bufferSize)] resources:nil];
}

- (instancetype)initWithDevice:(id<MTLDevice>)device textureDescriptor:(MTLTextureDescriptor *)descriptor {
    return [self initWithDevice:device commandBuffer:nil descriptors:@[[[descriptor copy] autorelease]] resources:nil];
}

- (instancetype)initWithDevice:(id<MTLDevice>)device resourceList:(MPSStateResourceList *)resourceList {
    return [self initWithDevice:device commandBuffer:nil descriptors:[resourceList mpsDescriptors] resources:nil];
}

- (instancetype)initWithResource:(id<MTLResource>)resource {
    return [self initWithResources:resource ? @[resource] : nil];
}

- (instancetype)initWithResources:(NSArray<id<MTLResource>> *)resources {
    id<MTLDevice> device = resources.firstObject.device;
    for (id<MTLResource> resource in resources) {
        if (resource.device != device) {
            [self release];
            [NSException raise:NSInvalidArgumentException format:@"MPS state resources must use the same device"];
        }
    }
    return [self initWithDevice:device commandBuffer:nil descriptors:nil resources:resources];
}

- (instancetype)initWithDevice:(id<MTLDevice>)device commandBuffer:(id<MTLCommandBuffer>)commandBuffer
                   descriptors:(NSArray *)descriptors resources:(NSArray *)resources {
    if ((self = [super init])) {
        _device = [device retain];
        _cache = commandBuffer ? [MPSTemporaryCacheForCommandBuffer(commandBuffer) retain] : nil;
        _descriptors = [descriptors copy];
        _storage = [[NSMutableArray alloc] initWithArray:resources ?: @[]];
        for (NSUInteger index = 0; index < _descriptors.count; index++) {
            [_storage addObject:[NSNull null]];
        }
        _readCount = _cache ? 1 : 0;
    }
    return self;
}

- (NSUInteger)resourceCount {
    return _descriptors ? _descriptors.count : _storage.count;
}

- (BOOL)isTemporary {
    return _cache != nil;
}

- (NSUInteger)readCount {
    @synchronized (self) {
        return _readCount;
    }
}

- (void)setReadCount:(NSUInteger)count {
    // GUESS: The documentation is silent on writes to a persistent state read count.
    if (!_cache) {
        return;
    }
    @synchronized (self) {
        if (!_readCount && count) {
            [NSException raise:NSInvalidArgumentException format:@"An MPS state with readCount zero cannot be reused"];
        }
        if (_readCount && !count) {
            for (id entry in _storage) {
                if ([entry isKindOfClass:[MPSTemporaryResource class]]) {
                    [(MPSTemporaryResource *)entry setReadCount:0];
                }
            }
        }
        _readCount = count;
    }
}

- (void)mpsCheckCommandBuffer:(id<MTLCommandBuffer>)commandBuffer {
    id<MTLCommandBuffer> active = MPSActiveTemporaryCommandBuffer(_cache);
    if (_cache && (!active || MPSPhysicalCommandBuffer(commandBuffer) != active ||
                      active.status >= MTLCommandBufferStatusCommitted)) {
        [NSException raise:NSInvalidArgumentException format:@"The temporary MPS state belongs to another or completed command buffer"];
    }
}

- (id<MTLResource>)resourceAtIndex:(NSUInteger)index allocateMemory:(BOOL)allocate {
    @synchronized (self) {
        if (index >= _storage.count) {
            return nil;
        }
        id<MTLCommandBuffer> active = MPSActiveTemporaryCommandBuffer(_cache);
        [self mpsCheckCommandBuffer:active];
        if (_cache && !_readCount) {
            [NSException raise:NSInvalidArgumentException format:@"MPS state storage has expired"];
        }
        id entry = [_storage objectAtIndex:index];
        if (entry == [NSNull null] && allocate) {
            id descriptor = [_descriptors objectAtIndex:index];
            if ([descriptor isKindOfClass:[NSNumber class]]) {
                NSUInteger length = [descriptor unsignedIntegerValue];
                entry = _cache ? MPSAcquireTemporaryBuffer(active, length) :
                    [[_device newBufferWithLength:length options:MTLResourceStorageModePrivate] autorelease];
            } else if (_cache) {
                MTLTextureDescriptor *texture = [[descriptor copy] autorelease];
                texture.storageMode = MTLStorageModePrivate;
                texture.hazardTrackingMode = MTLHazardTrackingModeTracked;
                entry = MPSAcquireTemporaryTexture(active, texture);
            } else {
                entry = [[_device newTextureWithDescriptor:descriptor] autorelease];
            }
            if (!entry) {
                [NSException raise:NSGenericException format:@"Couldn't allocate MPS state resource %lu", (unsigned long)index];
            }
            [_storage replaceObjectAtIndex:index withObject:entry];
        }
        if ([entry isKindOfClass:[MPSTemporaryResource class]]) {
            return [(MPSTemporaryResource *)entry resource];
        }
        return entry == [NSNull null] ? nil : entry;
    }
}

- (id<MTLResource>)resource {
    return [self resourceAtIndex:0 allocateMemory:YES];
}

- (id)mpsResourceInfoAtIndex:(NSUInteger)index {
    @synchronized (self) {
        if (index >= self.resourceCount) {
            return nil;
        }
        return _descriptors ? [_descriptors objectAtIndex:index] : [_storage objectAtIndex:index];
    }
}

- (MPSStateResourceType)resourceTypeAtIndex:(NSUInteger)index {
    id info = [self mpsResourceInfoAtIndex:index];
    if ([info isKindOfClass:[NSNumber class]] || [info conformsToProtocol:@protocol(MTLBuffer)]) {
        return MPSStateResourceTypeBuffer;
    }
    if ([info isKindOfClass:[MTLTextureDescriptor class]] || [info conformsToProtocol:@protocol(MTLTexture)]) {
        return MPSStateResourceTypeTexture;
    }
    return MPSStateResourceTypeNone;
}

- (NSUInteger)bufferSizeAtIndex:(NSUInteger)index {
    id info = [self mpsResourceInfoAtIndex:index];
    if ([info isKindOfClass:[NSNumber class]]) {
        return [info unsignedIntegerValue];
    }
    return [info conformsToProtocol:@protocol(MTLBuffer)] ? [(id<MTLBuffer>)info length] : 0;
}

- (MPSStateTextureInfo)textureInfoAtIndex:(NSUInteger)index {
    id info = [self mpsResourceInfoAtIndex:index];
    if ([self resourceTypeAtIndex:index] != MPSStateResourceTypeTexture) {
        return (MPSStateTextureInfo){0};
    }
    if ([info isKindOfClass:[MTLTextureDescriptor class]]) {
        MTLTextureDescriptor *descriptor = info;
        return (MPSStateTextureInfo){
            .width = descriptor.width, .height = descriptor.height, .depth = descriptor.depth,
            .arrayLength = descriptor.arrayLength, .pixelFormat = descriptor.pixelFormat,
            .textureType = descriptor.textureType, .usage = descriptor.usage,
        };
    }
    id<MTLTexture> texture = info;
    return (MPSStateTextureInfo){
        .width = texture.width, .height = texture.height, .depth = texture.depth,
        .arrayLength = texture.arrayLength, .pixelFormat = texture.pixelFormat,
        .textureType = texture.textureType, .usage = texture.usage,
    };
}

- (void)synchronizeOnCommandBuffer:(id<MTLCommandBuffer>)commandBuffer {
    [self mpsCheckCommandBuffer:commandBuffer];
    for (NSUInteger index = 0; index < self.resourceCount; index++) {
        id<MTLResource> resource = [self resourceAtIndex:index allocateMemory:NO];
        if (resource) {
            MPSSynchronizeResource(resource, commandBuffer);
        }
    }
}

- (NSUInteger)resourceSize {
    NSUInteger size = 0;
    for (NSUInteger index = 0; index < self.resourceCount; index++) {
        id<MTLResource> resource = [self resourceAtIndex:index allocateMemory:NO];
        if (resource) {
            size = MPSCheckedAdd(size, resource.allocatedSize);
        } else if ([self resourceTypeAtIndex:index] == MPSStateResourceTypeBuffer) {
            MTLSizeAndAlign info = [_device heapBufferSizeAndAlignWithLength:[self bufferSizeAtIndex:index]
                                                                    options:MTLResourceStorageModePrivate];
            size = MPSCheckedAdd(size, info.size);
        } else if ([self resourceTypeAtIndex:index] == MPSStateResourceTypeTexture) {
            MTLSizeAndAlign info = [_device heapTextureSizeAndAlignWithDescriptor:[self mpsResourceInfoAtIndex:index]];
            size = MPSCheckedAdd(size, info.size);
        }
    }
    return size;
}

- (MPSImageDescriptor *)destinationImageDescriptorForSourceImages:(NSArray<MPSImage *> *)sourceImages
    sourceStates:(NSArray<MPSState *> *)sourceStates forKernel:(MPSKernel *)kernel suggestedDescriptor:(MPSImageDescriptor *)descriptor {
    return descriptor;
}

- (void)dealloc {
    if (_cache) {
        if (MTLValidationEnabled()) {
            NSCAssert(!_readCount, @"A temporary MPS state was released with outstanding reads");
        }
        self.readCount = 0;
    }
    [_storage release];
    [_descriptors release];
    [_cache release];
    [_device release];
    [_label release];
    [super dealloc];
}
@end

NSUInteger MPSStateBatchIncrementReadCount(MPSStateBatch *batch, NSInteger amount) {
    NSHashTable *seen = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    for (MPSState *state in batch) {
        if (![seen containsObject:state]) {
            [seen addObject:state];
            if (state.isTemporary && state.readCount) {
                state.readCount = MPSAdjustReadCount(state.readCount, amount);
            }
        }
    }
    return seen.count;
}

NSUInteger MPSStateBatchResourceSize(MPSStateBatch *batch) {
    NSUInteger size = 0;
    NSHashTable *seen = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    for (MPSState *state in batch) {
        if (![seen containsObject:state]) {
            [seen addObject:state];
            size = MPSCheckedAdd(size, state.resourceSize);
        }
    }
    return size;
}

#else
#import <Metal/stubs.h>
@implementation MPSStateResourceList
MTL_UNSUPPORTED_CLASS
@end
@implementation MPSState
MTL_UNSUPPORTED_CLASS
@end

NSUInteger MPSStateBatchIncrementReadCount(MPSStateBatch *batch, NSInteger amount) {
    if (batch.count) {
        [NSException raise:NSGenericException format:@"MPS state resources require a 64-bit Metal device"];
    }
    return 0;
}

NSUInteger MPSStateBatchResourceSize(MPSStateBatch *batch) {
    if (batch.count) {
        [NSException raise:NSGenericException format:@"MPS state resources require a 64-bit Metal device"];
    }
    return 0;
}
#endif

void MPSStateBatchSynchronize(MPSStateBatch *batch, id<MTLCommandBuffer> cmdBuf) {
    for (MPSState *state in batch) {
        [state synchronizeOnCommandBuffer:cmdBuf];
    }
}
