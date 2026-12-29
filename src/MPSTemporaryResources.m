// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSTemporaryResources.h"
#import <MetalPerformanceShaders/MPSCommandBuffer.h>
#import <objc/runtime.h>
#import <Metal/MTLValidation.h>

NSUInteger MPSCheckedMultiply(NSUInteger left, NSUInteger right) {
    NSUInteger result;
    if (__builtin_mul_overflow(left, right, &result)) {
        [NSException raise:NSInvalidArgumentException format:@"MPS resource size overflows NSUInteger"];
    }
    return result;
}

NSUInteger MPSCheckedAdd(NSUInteger left, NSUInteger right) {
    NSUInteger result;
    if (__builtin_add_overflow(left, right, &result)) {
        [NSException raise:NSInvalidArgumentException format:@"MPS resource offset overflows NSUInteger"];
    }
    return result;
}

#if __OBJC2__

NSUInteger MPSAdjustReadCount(NSUInteger count, NSInteger amount) {
    if (amount < 0) {
        NSUInteger decrement = 0 - (NSUInteger)amount;
        if (decrement > count) {
            [NSException raise:NSInvalidArgumentException format:@"MPS temporary readCount underflow"];
        }
        return count - decrement;
    }
    return MPSCheckedAdd(count, (NSUInteger)amount);
}

id<MTLCommandBuffer> MPSPhysicalCommandBuffer(id<MTLCommandBuffer> commandBuffer) {
    while ([(id)commandBuffer isKindOfClass:[MPSCommandBuffer class]]) {
        commandBuffer = [(MPSCommandBuffer *)commandBuffer commandBuffer];
    }
    return commandBuffer;
}

void MPSSynchronizeResource(id<MTLResource> resource, id<MTLCommandBuffer> commandBuffer) {
    if (!resource || resource.storageMode != MTLStorageModeManaged) {
        return;
    }
    if (resource.device != commandBuffer.device) {
        [NSException raise:NSInvalidArgumentException format:@"The MPS resource and command buffer must use the same device"];
    }
    id<MTLBlitCommandEncoder> encoder = [commandBuffer blitCommandEncoder];
    if (!encoder) {
        [NSException raise:NSGenericException format:@"Couldn't create an MPS blit encoder for synchronization"];
    }
    [encoder synchronizeResource:resource];
    [encoder endEncoding];
}

@interface MPSTemporaryResource (MPSCacheLifetime)
- (void)invalidateStorage;
@end

// on the command buffer, not in the cache: the objects held refer to the cache
static const char keptKey;

@interface MPSTemporaryCache : NSObject {
@public
    NSMutableDictionary *_freeResources;
    NSMutableArray *_heaps;
    NSHashTable *_leases;
    id _current;
    id<MPSHeapProvider> _provider;
    BOOL _finished;
}
- (void)finish;
@end

@implementation MPSTemporaryCache
- (instancetype)init {
    if ((self = [super init])) {
        _freeResources = [[NSMutableDictionary alloc] init];
        _heaps = [[NSMutableArray alloc] init];
        _leases = [[NSHashTable weakObjectsHashTable] retain];
    }
    return self;
}

- (void)finish {
    NSArray *heaps = nil;
    @synchronized (self) {
        if (!_finished) {
            _finished = YES;
            for (MPSTemporaryResource *lease in _leases.allObjects) {
                [lease invalidateStorage];
            }
            heaps = [_heaps copy];
            [_heaps removeAllObjects];
            [_freeResources removeAllObjects];
        }
    }
    id<MTLCommandBuffer> current = objc_loadWeak(&_current);
    if (current) {
        objc_setAssociatedObject(current, &keptKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    @try {
        for (NSArray *entry in heaps) {
            id<MPSHeapProvider> provider = [entry objectAtIndex:1];
            if ([(id)provider respondsToSelector:@selector(retireHeap:cacheDelay:)]) {
                [provider retireHeap:[entry objectAtIndex:0] cacheDelay:0];
            }
        }
    } @finally {
        [heaps release];
    }
}

- (void)dealloc {
    [self finish];
    [_freeResources release];
    [_heaps release];
    [_leases release];
    [_provider release];
    objc_storeWeak(&_current, nil);
    [super dealloc];
}
@end

static const char cacheKey;

static void attachCache(MPSTemporaryCache *cache, id<MTLCommandBuffer> commandBuffer) {
    objc_setAssociatedObject(commandBuffer, &cacheKey, cache, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_storeWeak(&cache->_current, commandBuffer);
    [commandBuffer addCompletedHandler:^(id<MTLCommandBuffer> completed) {
        @synchronized (cache) {
            if (objc_loadWeak(&cache->_current) != completed) {
                return;
            }
        }
        [cache finish];
    }];
}

static MPSTemporaryCache *cacheForCommandBuffer(id<MTLCommandBuffer> commandBuffer) {
    if (!commandBuffer || commandBuffer.status >= MTLCommandBufferStatusCommitted) {
        [NSException raise:NSInvalidArgumentException format:@"MPS temporary allocation needs an uncommitted command buffer"];
    }
    @synchronized (commandBuffer) {
        MPSTemporaryCache *cache = objc_getAssociatedObject(commandBuffer, &cacheKey);
        if (!cache) {
            cache = [[[MPSTemporaryCache alloc] init] autorelease];
            attachCache(cache, commandBuffer);
        }
        return cache;
    }
}

void MPSContinueTemporaryResources(id<MTLCommandBuffer> old, id<MTLCommandBuffer> next) {
    MPSTemporaryCache *cache = cacheForCommandBuffer(old);
    @synchronized (cache) {
        attachCache(cache, next);
    }
    objc_setAssociatedObject(next, &keptKey, objc_getAssociatedObject(old, &keptKey), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(old, &keptKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

id<MTLCommandBuffer> MPSActiveTemporaryCommandBuffer(MPSTemporaryCache *cache) {
    return cache ? objc_loadWeak(&cache->_current) : nil;
}

MPSTemporaryCache *MPSTemporaryCacheForCommandBuffer(id<MTLCommandBuffer> commandBuffer) {
    return cacheForCommandBuffer(MPSPhysicalCommandBuffer(commandBuffer));
}

void MPSKeepUntilCompleted(id<MTLCommandBuffer> commandBuffer, id object) {
    id<MTLCommandBuffer> physical = MPSPhysicalCommandBuffer(commandBuffer);
    // the cache releases the objects when the command buffer completes
    (void)cacheForCommandBuffer(physical);
    @synchronized (physical) {
        NSMutableArray *kept = objc_getAssociatedObject(physical, &keptKey);
        if (!kept) {
            kept = [NSMutableArray array];
            objc_setAssociatedObject(physical, &keptKey, kept, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        [kept addObject:object];
    }
}

id<MPSHeapProvider> MPSGetHeapProvider(id<MTLCommandBuffer> commandBuffer) {
    MPSTemporaryCache *cache = objc_getAssociatedObject(commandBuffer, &cacheKey);
    @synchronized (cache) {
        return cache ? [[cache->_provider retain] autorelease] : nil;
    }
}

void MPSSetHeapProvider(id<MTLCommandBuffer> commandBuffer, id<MPSHeapProvider> provider) {
    MPSTemporaryCache *cache = cacheForCommandBuffer(commandBuffer);
    @synchronized (cache) {
        [provider retain];
        [cache->_provider release];
        cache->_provider = provider;
    }
}

static id<MTLHeap> addHeap(MPSTemporaryCache *cache, id<MPSHeapProvider> provider, id<MTLDevice> device,
                          NSUInteger size, MTLStorageMode storageMode, MTLCPUCacheMode cacheMode) {
    MTLHeapDescriptor *descriptor = [[[MTLHeapDescriptor alloc] init] autorelease];
    descriptor.size = size;
    descriptor.storageMode = storageMode;
    descriptor.cpuCacheMode = cacheMode;
    descriptor.hazardTrackingMode = MTLHazardTrackingModeTracked;
    id<MTLHeap> heap = provider ? [provider newHeapWithDescriptor:descriptor] : [device newHeapWithDescriptor:descriptor];
    if (heap && (heap.device != device || heap.type != MTLHeapTypeAutomatic ||
                 heap.storageMode != storageMode || heap.cpuCacheMode != cacheMode ||
                 heap.hazardTrackingMode != MTLHazardTrackingModeTracked)) {
        if ([(id)provider respondsToSelector:@selector(retireHeap:cacheDelay:)]) {
            [provider retireHeap:heap cacheDelay:0];
        }
        [heap release];
        heap = nil;
    }
    if (!heap && provider) {
        return addHeap(cache, nil, device, size, storageMode, cacheMode);
    }
    if (heap) {
        [cache->_heaps addObject:@[heap, provider ?: (id)[NSNull null]]];
    }
    return [heap autorelease];
}

void MPSPrefetchTemporaryHeap(id<MTLCommandBuffer> commandBuffer, NSUInteger size) {
    if (size == 0) {
        return;
    }
    id<MTLCommandBuffer> physical = MPSPhysicalCommandBuffer(commandBuffer);
    MPSTemporaryCache *cache = cacheForCommandBuffer(physical);
    @synchronized (cache) {
        for (NSArray *entry in cache->_heaps) {
            id<MTLHeap> heap = [entry objectAtIndex:0];
            if (heap.storageMode == MTLStorageModePrivate && [heap maxAvailableSizeWithAlignment:1] >= size) {
                return;
            }
        }
        (void)addHeap(cache, cache->_provider, physical.device, size, MTLStorageModePrivate, MTLCPUCacheModeDefaultCache);
    }
}

@interface MPSTemporaryResource () {
    MPSTemporaryCache *_cache;
    id<MTLResource> _resource;
    NSArray *_key;
    NSUInteger _readCount;
}
- (instancetype)initWithCache:(MPSTemporaryCache *)cache
                           key:(NSArray *)key resource:(id<MTLResource>)resource;
@end

@implementation MPSTemporaryResource
- (instancetype)initWithCache:(MPSTemporaryCache *)cache
                           key:(NSArray *)key resource:(id<MTLResource>)resource {
    if ((self = [super init])) {
        _cache = [cache retain];
        _key = [key copy];
        _resource = [resource retain];
        _readCount = 1;
    }
    return self;
}

- (NSUInteger)readCount {
    @synchronized (_cache) {
        return _readCount;
    }
}

- (void)setReadCount:(NSUInteger)count {
    @synchronized (_cache) {
        if (!_readCount && count) {
            [NSException raise:NSInvalidArgumentException format:@"An MPS temporary with readCount zero cannot be reused"];
        }
        if (_readCount && !count) {
            id<MTLCommandBuffer> current = objc_loadWeak(&_cache->_current);
            if (!_cache->_finished && current && current.status < MTLCommandBufferStatusCommitted) {
                NSMutableArray *resources = [_cache->_freeResources objectForKey:_key];
                if (!resources) {
                    resources = [NSMutableArray array];
                    [_cache->_freeResources setObject:resources forKey:_key];
                }
                [resources addObject:_resource];
            }
            [_resource release];
            _resource = nil;
        }
        _readCount = count;
    }
}

- (id<MTLResource>)resource {
    @synchronized (_cache) {
        id<MTLCommandBuffer> current = objc_loadWeak(&_cache->_current);
        if (!_readCount || _cache->_finished || !current || current.status >= MTLCommandBufferStatusCommitted) {
            [NSException raise:NSInvalidArgumentException format:@"MPS temporary storage has expired"];
        }
        return [[_resource retain] autorelease];
    }
}

- (void)checkCommandBuffer:(id<MTLCommandBuffer>)commandBuffer {
    if (MPSPhysicalCommandBuffer(commandBuffer) != objc_loadWeak(&_cache->_current)) {
        [NSException raise:NSInvalidArgumentException format:@"An MPS temporary belongs to a different command buffer"];
    }
    id<MTLResource> resource = self.resource;
    if (!commandBuffer.retainedReferences) {
        [commandBuffer addCompletedHandler:^(id<MTLCommandBuffer> completed) {
            (void)[resource class];
        }];
    }
}

- (void)invalidateStorage {
    [_resource release];
    _resource = nil;
}

- (void)dealloc {
    if (MTLValidationEnabled()) {
        NSCAssert(!_readCount, @"An MPS temporary was released with outstanding reads");
    }
    self.readCount = 0;
    [_cache release];
    [_key release];
    [super dealloc];
}
@end

static MPSTemporaryResource *acquire(id<MTLCommandBuffer> commandBuffer, NSArray *key,
                                     MTLStorageMode storageMode, MTLCPUCacheMode cacheMode,
                                     MTLSizeAndAlign (^requirements)(id<MTLDevice>),
                                     id<MTLResource> (^allocate)(id)) {
    id<MTLCommandBuffer> physical = MPSPhysicalCommandBuffer(commandBuffer);
    MPSTemporaryCache *cache = cacheForCommandBuffer(physical);
    @synchronized (cache) {
        NSMutableArray *resources = [cache->_freeResources objectForKey:key];
        id<MTLResource> resource = [[resources lastObject] retain];
        if (resource) {
            [resources removeLastObject];
        } else {
            for (NSArray *entry in cache->_heaps) {
                id<MTLHeap> heap = [entry objectAtIndex:0];
                if (heap.storageMode == storageMode && heap.cpuCacheMode == cacheMode) {
                    resource = allocate(heap);
                    if (resource) {
                        break;
                    }
                }
            }
            id<MPSHeapProvider> provider = cache->_provider;
            if (!resource) {
                MTLSizeAndAlign requirement = requirements(physical.device);
                if (requirement.size && requirement.align) {
                    id<MTLHeap> heap = addHeap(cache, provider, physical.device, requirement.size, storageMode, cacheMode);
                    resource = allocate(heap);
                }
            }
            if (!resource) {
                resource = allocate(physical.device);
            }
        }
        if (!resource) {
            [NSException raise:NSGenericException format:@"Couldn't allocate MPS temporary storage"];
        }
        if (!physical.retainedReferences) {
            [physical addCompletedHandler:^(id<MTLCommandBuffer> completed) {
                (void)[resource class];
            }];
        }
        MPSTemporaryResource *lease = [[MPSTemporaryResource alloc] initWithCache:cache
                                                                             key:key resource:resource];
        [cache->_leases addObject:lease];
        [resource release];
        return [lease autorelease];
    }
}

MPSTemporaryResource *MPSAcquireTemporaryTexture(id<MTLCommandBuffer> commandBuffer, MTLTextureDescriptor *descriptor) {
    MTLTextureSwizzleChannels swizzle = descriptor.swizzle;
    NSArray *key = @[@(descriptor.textureType), @(descriptor.pixelFormat), @(descriptor.width), @(descriptor.height),
                     @(descriptor.depth), @(descriptor.mipmapLevelCount), @(descriptor.sampleCount), @(descriptor.arrayLength),
                     @(descriptor.resourceOptions), @(descriptor.usage), @(descriptor.allowGPUOptimizedContents),
                     @(descriptor.compressionType), @(descriptor.placementSparsePageSize),
                     @(swizzle.red), @(swizzle.green), @(swizzle.blue), @(swizzle.alpha)];
    return acquire(commandBuffer, key, descriptor.storageMode, descriptor.cpuCacheMode,
                   ^MTLSizeAndAlign(id<MTLDevice> device) {
                       return [device heapTextureSizeAndAlignWithDescriptor:descriptor];
                   }, ^id<MTLResource>(id allocator) {
                       return [allocator newTextureWithDescriptor:descriptor];
                   });
}

MPSTemporaryResource *MPSAcquireTemporaryBuffer(id<MTLCommandBuffer> commandBuffer, NSUInteger length) {
    MTLResourceOptions options = MTLResourceStorageModePrivate | MTLResourceHazardTrackingModeTracked;
    return acquire(commandBuffer, @[@(length)], MTLStorageModePrivate, MTLCPUCacheModeDefaultCache,
                   ^MTLSizeAndAlign(id<MTLDevice> device) {
                       return [device heapBufferSizeAndAlignWithLength:length options:options];
                   }, ^id<MTLResource>(id allocator) {
                       return [allocator newBufferWithLength:length options:options];
                   });
}

#endif
