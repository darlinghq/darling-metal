// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Metal/stubs.h>
#import "MPSRayInternal.h"
#include <dispatch/dispatch.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>

#if __OBJC2__
static NSString *const BuildSource = @
#include "mps/ray-common.metal.inc"
#include "mps/ray-build.metal.inc"
;

@interface MPSAccelerationStructureGroup ()
@property (nonatomic, readonly) id<MTLCommandQueue> mpsQueue;
- (id<MTLBuffer>)mpsNewBufferWithLength:(NSUInteger)length;
@end

static void Require(BOOL valid, NSString *message) {
    if (!valid) [NSException raise:NSInvalidArgumentException format:@"%@", message];
}

static id<MTLBuffer> NewBuffer(MPSAccelerationStructureGroup *group, NSUInteger count, NSUInteger stride) {
    id<MTLDevice> device = group.device;
    if (!device || count > device.maxBufferLength / stride || count > UINT32_MAX) {
        [NSException raise:NSRangeException format:@"MPS acceleration structure exceeds Metal buffer limits"];
    }
    id<MTLBuffer> buffer = [group mpsNewBufferWithLength:MAX(count, 1) * stride];
    if (!buffer) [NSException raise:NSMallocException format:@"Couldn't allocate an MPS acceleration structure buffer"];
    return buffer;
}

static uint32_t LeafCapacity(NSUInteger count) {
    // All node indices fit in a uint and grid products stay within the same range.
    Require(count <= (1u << 29), @"MPS acceleration structure has too many leaves");
    uint32_t leaves = 1;
    while (leaves < count) leaves *= 2;
    return leaves;
}

@implementation MPSRaySnapshot
- (void)dealloc {
    [geometry release];
    [bounds release];
    [order release];
    [instances release];
    [instanceBounds release];
    [childGeometry release];
    [childBounds release];
    [childOrder release];
    [super dealloc];
}
@end

static MPSRaySnapshot *NewSnapshot(MPSAccelerationStructureGroup *group, NSUInteger count, BOOL top) {
    MPSRaySnapshot *s = [[MPSRaySnapshot alloc] init];
    @try {
        s->count = (uint32_t)count;
        s->leaves = LeafCapacity(count);
        s->top = top;
        s->bounds = NewBuffer(group, 2u * s->leaves, sizeof(MPSRayBounds));
        s->order = NewBuffer(group, s->leaves, sizeof(MPSRayOrder));
        if (top) {
            s->instances = NewBuffer(group, s->leaves, sizeof(MPSRayInstance));
            s->instanceBounds = NewBuffer(group, s->leaves, sizeof(MPSRayBounds));
        } else {
            s->geometry = NewBuffer(group, s->leaves, sizeof(MPSRayPrimitive));
        }
    } @catch (id exception) {
        [s release];
        @throw;
    }
    return s;
}

static MPSRayBounds EmptyBounds(void) {
    return (MPSRayBounds){{INFINITY, INFINITY, INFINITY, INFINITY}, {-INFINITY, -INFINITY, -INFINITY, -INFINITY}};
}

static MPSRayBounds Join(MPSRayBounds a, MPSRayBounds b) {
    for (unsigned i = 0; i < 4; ++i) {
        a.lo[i] = fminf(a.lo[i], b.lo[i]);
        a.hi[i] = fmaxf(a.hi[i], b.hi[i]);
    }
    return a;
}

static MPSRayBounds BoundsAt(MPSRaySnapshot *s, uint32_t index) {
    if (index >= s->count) return EmptyBounds();
    if (s->top) return ((const MPSRayBounds *)s->instanceBounds.contents)[index];
    const MPSRayPrimitive *g = (const MPSRayPrimitive *)s->geometry.contents + index;
    if (!g->vertices) return EmptyBounds();
    MPSRayBounds box;
    for (unsigned i = 0; i < 4; ++i) {
        box.lo[i] = fminf(fminf(g->a[i], g->b[i]), fminf(g->c[i], g->d[i]));
        box.hi[i] = fmaxf(fmaxf(g->a[i], g->b[i]), fmaxf(g->c[i], g->d[i]));
    }
    return box;
}

static uint32_t MortonKey(MPSRayBounds scene, MPSRayBounds box) {
    uint32_t key = 0;
    for (unsigned axis = 0; axis < 3; ++axis) {
        if (box.lo[axis] > box.hi[axis]) return UINT32_MAX;
        float center = box.lo[axis] * 0.5f + box.hi[axis] * 0.5f;
        float length = fmaxf(scene.hi[axis] - scene.lo[axis], 1.0e-20f);
        uint32_t coordinate = (uint32_t)(fminf(fmaxf((center - scene.lo[axis]) / length, 0), 1) * 1023);
        for (unsigned bit = 0; bit < 10; ++bit) {
            key |= ((coordinate >> bit) & 1u) << (3 * bit + axis);
        }
    }
    return key;
}

static int CompareKeys(const void *left, const void *right) {
    const MPSRayOrder *a = left, *b = right;
    if (a->key != b->key) return a->key < b->key ? -1 : 1;
    return (a->index > b->index) - (a->index < b->index);
}

static void BuildOnCPU(MPSRaySnapshot *s) {
    MPSRayBounds scene = EmptyBounds();
    for (uint32_t i = 0; i < s->count; ++i) scene = Join(scene, BoundsAt(s, i));
    MPSRayOrder *order = s->order.contents;
    MPSRayBounds *bounds = s->bounds.contents;
    for (uint32_t i = 0; i < s->leaves; ++i) order[i] = (MPSRayOrder){MortonKey(scene, BoundsAt(s, i)), i};
    qsort(order, s->leaves, sizeof(*order), CompareKeys);
    for (uint32_t i = 0; i < s->leaves; ++i) bounds[s->leaves + i] = BoundsAt(s, order[i].index);
    for (uint32_t i = s->leaves - 1; i; --i) bounds[i] = Join(bounds[2 * i], bounds[2 * i + 1]);
}

static void BuildPass(id<MTLCommandBuffer> commandBuffer, MPSRaySnapshot *s, NSString *entry,
                      MPSRayBuild params, uint32_t count) {
    MPSRayBinding bindings[] = {{s->geometry ?: s->instanceBounds}, {s->instanceBounds ?: s->geometry},
                                {s->order}, {s->bounds}};
    params.gridWidth = MPSRayGridWidth(count);
    MPSRayDispatch(commandBuffer, commandBuffer.device, BuildSource, entry, MPSRayGrid(params.gridWidth, count),
                   NO, bindings, 4, NULL, 0, &params, sizeof(params));
}

static void EncodeBounds(id<MTLCommandBuffer> commandBuffer, MPSRaySnapshot *s, BOOL sorted) {
    MPSRayBuild p = {.count = s->count, .leaves = s->leaves, .top = s->top, .sorted = sorted};
    BuildPass(commandBuffer, s, @"mpsRayLeaves", p, s->leaves);
    for (p.base = s->leaves / 2; p.base; p.base /= 2) {
        BuildPass(commandBuffer, s, @"mpsRayLevel", p, p.base);
    }
}

static void EncodeBuild(id<MTLCommandBuffer> commandBuffer, MPSRaySnapshot *s) {
    EncodeBounds(commandBuffer, s, NO);
    MPSRayBuild p = {.count = s->count, .leaves = s->leaves};
    BuildPass(commandBuffer, s, @"mpsRayMorton", p, s->leaves);
    for (p.span = 2; p.span <= s->leaves; p.span *= 2) {
        for (p.distance = p.span / 2; p.distance; p.distance /= 2) {
            BuildPass(commandBuffer, s, @"mpsRaySort", p, s->leaves);
        }
    }
    EncodeBounds(commandBuffer, s, YES);
}

// These keys and buffer records define Darling's keyed archive format.
static NSData *EncodeBuffer(id<MTLBuffer> buffer) {
    return buffer ? [NSData dataWithBytes:buffer.contents length:buffer.length] : nil;
}

static id<MTLBuffer> CopyBuffer(MPSAccelerationStructureGroup *group, const void *bytes, NSUInteger length) {
    id<MTLBuffer> buffer = NewBuffer(group, length, 1);
    memcpy(buffer.contents, bytes, length);
    return buffer;
}

static id<MTLBuffer> DecodeBuffer(NSCoder *coder, MPSAccelerationStructureGroup *group, NSString *key, NSUInteger length, NSUInteger stride) {
    NSData *data = [coder decodeObjectOfClass:[NSData class] forKey:key];
    Require(data.length && data.length % stride == 0 && (!length || data.length == length),
            @"Invalid MPS acceleration structure archive buffer");
    return CopyBuffer(group, data.bytes, data.length);
}

static void ValidateSnapshot(MPSRaySnapshot *s) {
    const MPSRayOrder *order = s->order.contents;
    for (uint32_t i = 0; i < s->leaves; ++i) {
        Require(order[i].index < s->leaves, @"Invalid MPS acceleration structure archive order");
    }
    if (!s->top) return;
    const MPSRayInstance *instances = s->instances.contents;
    NSUInteger nOrder = s->childOrder.length / sizeof(MPSRayOrder);
    NSUInteger nBounds = s->childBounds.length / sizeof(MPSRayBounds);
    NSUInteger nGeometry = s->childGeometry.length / sizeof(MPSRayPrimitive);
    for (uint32_t i = 0; i < s->count; ++i) {
        MPSRayChild c = instances[i].child;
        if (!c.leaves) continue;
        Require(!(c.leaves & (c.leaves - 1)) && c.leaves <= (1u << 29) &&
                c.orderBase <= nOrder && c.leaves <= nOrder - c.orderBase &&
                c.boundsBase <= nBounds && 2u * c.leaves <= nBounds - c.boundsBase &&
                c.primitiveBase <= nGeometry && c.leaves <= nGeometry - c.primitiveBase,
                @"Invalid MPS acceleration structure archive child");
        Require(c.orderBase == c.primitiveBase && c.boundsBase == 2u * c.orderBase,
                @"Invalid MPS acceleration structure archive child offsets");
    }
}

static void WaitForBuild(id<MTLCommandBuffer> buffer) {
    [buffer commit];
    [buffer waitUntilCompleted];
    if (buffer.status != MTLCommandBufferStatusCompleted) {
        [NSException raise:NSGenericException format:@"MPS acceleration structure build failed: %@", buffer.error];
    }
}

@interface MPSAccelerationStructure ()
- (NSUInteger)mpsBuildCount;
- (void)mpsGather:(MPSRaySnapshot *)snapshot commandBuffer:(id<MTLCommandBuffer>)commandBuffer;
- (void)mpsCopySettingsTo:(MPSAccelerationStructure *)copy;
- (void)mpsInitialize:(MPSAccelerationStructureGroup *)group;
- (instancetype)mpsDecode:(NSCoder *)coder group:(MPSAccelerationStructureGroup *)group;
@end

static BOOL IsInstance(MPSAccelerationStructure *s) {
    return [s isKindOfClass:[MPSInstanceAccelerationStructure class]];
}
#endif

@implementation MPSAccelerationStructureGroup
#if __OBJC2__
{
    id<MTLHeap> _heap;
    BOOL _triedHeap;
}
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    if (!MPSSupportsMTLDevice(device)) {
        [self release];
        return nil;
    }
    if ((self = [super init])) {
        _device = [device retain];
        _mpsQueue = [device newCommandQueue];
        if (!_mpsQueue) {
            [self release];
            return nil;
        }
    }
    return self;
}

- (id<MTLBuffer>)mpsNewBufferWithLength:(NSUInteger)length {
    // Share a bounded heap among small trees and leave large trees to the device allocator.
    const NSUInteger heapSize = 4 * 1024 * 1024;
    id<MTLBuffer> buffer = nil;
    if (length <= heapSize) {
        @synchronized (self) {
            if (!_triedHeap) {
                MTLHeapDescriptor *descriptor = [[[MTLHeapDescriptor alloc] init] autorelease];
                descriptor.size = heapSize;
                descriptor.storageMode = MTLStorageModeShared;
                descriptor.hazardTrackingMode = MTLHazardTrackingModeTracked;
                _heap = [_device newHeapWithDescriptor:descriptor];
                _triedHeap = YES;
            }
            buffer = [_heap newBufferWithLength:length options:MTLResourceStorageModeShared | MTLResourceHazardTrackingModeTracked];
        }
    }
    return buffer ?: [_device newBufferWithLength:length options:MTLResourceStorageModeShared];
}

- (void)dealloc {
    [_heap release];
    [_mpsQueue release];
    [_device release];
    [super dealloc];
}
#else
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    [self release];
    return nil;
}
#endif
@end

@implementation MPSAccelerationStructure
#if __OBJC2__
{
    MPSRaySnapshot *_snapshot;
    MPSRaySnapshot *_pendingSnapshot;
    id<MTLCommandBuffer> _refitBuffer;
    MPSAxisAlignedBoundingBox _boundingBox;
    MPSAccelerationStructureUsage _builtUsage;
    BOOL _busy;
}

- (void)mpsInitialize:(MPSAccelerationStructureGroup *)group {
    _group = [group retain];
    // QUIRK: the box of a structure not yet built is empty, +infinity to -infinity. Undocumented; observed on macOS
    // 27.3, arm64 (tier 2). Test: mps_measured.
    _boundingBox = (MPSAxisAlignedBoundingBox){{INFINITY, INFINITY, INFINITY}, {-INFINITY, -INFINITY, -INFINITY}};
}

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    if ((self = [super initWithDevice:device])) {
        MPSAccelerationStructureGroup *group = [[[MPSAccelerationStructureGroup alloc] initWithDevice:device] autorelease];
        if (!group) {
            [self release];
            return nil;
        }
        [self mpsInitialize:group];
    }
    return self;
}

- (instancetype)initWithGroup:(MPSAccelerationStructureGroup *)group {
    if ((self = [super initWithDevice:group.device])) [self mpsInitialize:group];
    return self;
}

- (void)mpsCompleteRefitIfReady {
    if (!_refitBuffer || _refitBuffer.status < MTLCommandBufferStatusCompleted) return;
    if (_refitBuffer.status == MTLCommandBufferStatusCompleted) [self mpsPublish:_pendingSnapshot];
    [_pendingSnapshot release];
    _pendingSnapshot = nil;
    [_refitBuffer release];
    _refitBuffer = nil;
    _busy = NO;
}

- (void)mpsPublish:(MPSRaySnapshot *)s {
    [s retain];
    [_snapshot release];
    _snapshot = s;
    _builtUsage = _usage;
    const MPSRayBounds *root = (const MPSRayBounds *)s->bounds.contents + 1;
    _boundingBox = (MPSAxisAlignedBoundingBox){
        {root->lo[0], root->lo[1], root->lo[2]}, {root->hi[0], root->hi[1], root->hi[2]}
    };
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        MPSAccelerationStructureGroup *group = [[[MPSAccelerationStructureGroup alloc] initWithDevice:device] autorelease];
        if (!group) {
            [self release];
            [coder failWithError:[NSError errorWithDomain:NSCocoaErrorDomain code:NSCoderValueNotFoundError
                userInfo:@{NSLocalizedDescriptionKey:@"MPS decoding requires a Metal build queue"}]];
            return nil;
        }
        self = [self mpsDecode:coder group:group];
    }
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder group:(MPSAccelerationStructureGroup *)group {
    if ((self = [super initWithCoder:coder device:group.device])) self = [self mpsDecode:coder group:group];
    return self;
}

- (instancetype)mpsDecode:(NSCoder *)coder group:(MPSAccelerationStructureGroup *)group {
    [self mpsInitialize:group];
    _usage = [coder decodeInt64ForKey:@"usage"];
    MPSRaySnapshot *s = nil;
    @try {
        if ([coder decodeBoolForKey:@"built"]) {
            s = [[MPSRaySnapshot alloc] init];
            int64_t count = [coder decodeInt64ForKey:@"count"];
            Require(count >= 0 && count <= (1u << 29), @"Invalid MPS acceleration structure archive count");
            s->count = (uint32_t)count;
            s->leaves = LeafCapacity(s->count);
            s->top = IsInstance(self);
            s->bounds = DecodeBuffer(coder, group, @"bounds", 2u * s->leaves * sizeof(MPSRayBounds), sizeof(MPSRayBounds));
            s->order = DecodeBuffer(coder, group, @"order", s->leaves * sizeof(MPSRayOrder), sizeof(MPSRayOrder));
            if (s->top) {
                s->instances = DecodeBuffer(coder, group, @"instances", s->leaves * sizeof(MPSRayInstance), sizeof(MPSRayInstance));
                s->childGeometry = DecodeBuffer(coder, group, @"childGeometry", 0, sizeof(MPSRayPrimitive));
                s->childBounds = DecodeBuffer(coder, group, @"childBounds", 0, sizeof(MPSRayBounds));
                s->childOrder = DecodeBuffer(coder, group, @"childOrder", 0, sizeof(MPSRayOrder));
            } else {
                s->geometry = DecodeBuffer(coder, group, @"geometry", s->leaves * sizeof(MPSRayPrimitive), sizeof(MPSRayPrimitive));
            }
            ValidateSnapshot(s);
            [self mpsPublish:s];
        }
    } @catch (NSException *exception) {
        [s release];
        [self release];
        [coder failWithError:[NSError errorWithDomain:NSCocoaErrorDomain code:NSCoderReadCorruptError
            userInfo:@{NSLocalizedDescriptionKey:exception.reason}]];
        return nil;
    }
    [s release];
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    @synchronized (self) {
        [self mpsCompleteRefitIfReady];
        Require(!_busy, @"Cannot archive an MPS acceleration structure during build or refit");
        [super encodeWithCoder:coder];
        [coder encodeInt64:_usage forKey:@"usage"];
        [coder encodeBool:_snapshot != nil forKey:@"built"];
        if (_snapshot) {
            MPSRaySnapshot *s = _snapshot;
            [coder encodeInt64:s->count forKey:@"count"];
            [coder encodeObject:EncodeBuffer(s->bounds) forKey:@"bounds"];
            [coder encodeObject:EncodeBuffer(s->order) forKey:@"order"];
            if (s->top) {
                [coder encodeObject:EncodeBuffer(s->instances) forKey:@"instances"];
                [coder encodeObject:EncodeBuffer(s->childGeometry) forKey:@"childGeometry"];
                [coder encodeObject:EncodeBuffer(s->childBounds) forKey:@"childBounds"];
                [coder encodeObject:EncodeBuffer(s->childOrder) forKey:@"childOrder"];
            } else {
                [coder encodeObject:EncodeBuffer(s->geometry) forKey:@"geometry"];
            }
        }
    }
}

- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    device = device ?: self.device;
    MPSAccelerationStructureGroup *group = device == self.device ? _group :
        [[[MPSAccelerationStructureGroup alloc] initWithDevice:device] autorelease];
    return [self copyWithZone:zone group:group];
}

- (instancetype)copyWithZone:(NSZone *)zone group:(MPSAccelerationStructureGroup *)group {
    @synchronized (self) {
        [self mpsCompleteRefitIfReady];
        Require(!_busy, @"Cannot copy an MPS acceleration structure during build or refit");
        MPSAccelerationStructure *copy = [[[self class] alloc] initWithGroup:group];
        if (!copy) return nil;
        MPSRaySnapshot *s = nil;
        @try {
            copy.label = self.label;
            copy.options = self.options;
            copy.usage = self.usage;
            [self mpsCopySettingsTo:copy];
            if (_snapshot) {
                s = [[MPSRaySnapshot alloc] init];
                s->count = _snapshot->count;
                s->leaves = _snapshot->leaves;
                s->top = _snapshot->top;
#define COPY_BUFFER(name) if (_snapshot->name) s->name = CopyBuffer(group, _snapshot->name.contents, _snapshot->name.length)
                COPY_BUFFER(geometry);
                COPY_BUFFER(bounds);
                COPY_BUFFER(order);
                COPY_BUFFER(instances);
                COPY_BUFFER(childGeometry);
                COPY_BUFFER(childBounds);
                COPY_BUFFER(childOrder);
#undef COPY_BUFFER
                [copy mpsPublish:s];
            }
        } @catch (id exception) {
            [copy release];
            @throw;
        } @finally {
            [s release];
        }
        return copy;
    }
}

- (MPSAxisAlignedBoundingBox)boundingBox {
    @synchronized (self) {
        [self mpsCompleteRefitIfReady];
        return _boundingBox;
    }
}

- (MPSAccelerationStructureStatus)status {
    @synchronized (self) {
        [self mpsCompleteRefitIfReady];
        return _snapshot ? MPSAccelerationStructureStatusBuilt : MPSAccelerationStructureStatusUnbuilt;
    }
}

- (MPSRaySnapshot *)mpsSnapshot {
    @synchronized (self) {
        [self mpsCompleteRefitIfReady];
        // The caller orders this use after the refit, including across queues.
        MPSRaySnapshot *s = _pendingSnapshot ?: (!_busy ? _snapshot : nil);
        Require(s != nil, @"The MPS acceleration structure must be built and ready before intersection");
        return [[s retain] autorelease];
    }
}

- (void)mpsBeginBuild {
    @synchronized (self) {
        [self mpsCompleteRefitIfReady];
        Require(!_busy, @"An MPS acceleration structure build or refit is already pending");
        _busy = YES;
    }
}

- (void)mpsRebuild {
    MPSRaySnapshot *s = nil;
    @try {
        id<MTLCommandBuffer> buffer = [_group.mpsQueue commandBuffer];
        if (!buffer) [NSException raise:NSGenericException format:@"Couldn't create an MPS build command buffer"];
        buffer.label = self.label;
        s = NewSnapshot(_group, [self mpsBuildCount], IsInstance(self));
        [self mpsGather:s commandBuffer:buffer];
        BOOL cpu = (_usage & MPSAccelerationStructureUsagePreferCPUBuild) &&
                   !(_usage & MPSAccelerationStructureUsagePreferGPUBuild);
        if (!cpu) EncodeBuild(buffer, s);
        WaitForBuild(buffer);
        if (cpu) BuildOnCPU(s);
        @synchronized (self) {
            [self mpsPublish:s];
        }
    } @finally {
        [s release];
        @synchronized (self) {
            _busy = NO;
        }
    }
}

- (void)rebuild {
    [self mpsBeginBuild];
    [self mpsRebuild];
}

- (void)rebuildWithCompletionHandler:(MPSAccelerationStructureCompletionHandler)completionHandler {
    [self mpsBeginBuild];
    // GUESS: Complete on a worker queue and pass nil if its build fails.
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            MPSAccelerationStructure *result = self;
            @try {
                [self mpsRebuild];
            } @catch (NSException *exception) {
                result = nil;
            }
            if (completionHandler) completionHandler(result);
        }
    });
}

- (void)encodeRefitToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer {
    Require(commandBuffer.device == self.device, @"MPS refit requires a command buffer on the structure's device");
    [self mpsBeginBuild];
    MPSRaySnapshot *s = nil;
    @try {
        // QUIRK: a refit without the refit usage flag is invalid. Evidence: black box on macOS
        // 27.3, arm64 (tier 2). Test: guest/mps_ray.m.
        Require(_snapshot && _usage == _builtUsage && (_builtUsage & MPSAccelerationStructureUsageRefit), @"MPS refit requires an earlier build with Refit usage");
        Require(_snapshot->count == [self mpsBuildCount], @"MPS refit cannot change the leaf count");
        s = NewSnapshot(_group, _snapshot->count, _snapshot->top);
        memcpy(s->order.contents, _snapshot->order.contents, s->order.length);
        [self mpsGather:s commandBuffer:commandBuffer];
        EncodeBounds(commandBuffer, s, YES);
        id<MTLCommandBuffer> physical = [(id)commandBuffer isKindOfClass:[MPSCommandBuffer class]] ?
            [(MPSCommandBuffer *)commandBuffer commandBuffer] : commandBuffer;
        @synchronized (self) {
            _pendingSnapshot = [s retain];
            _refitBuffer = [physical retain];
        }
        [physical addCompletedHandler:^(id<MTLCommandBuffer> completed) {
            @synchronized (self) {
                if (_refitBuffer == completed) [self mpsCompleteRefitIfReady];
            }
        }];
    } @catch (id exception) {
        @synchronized (self) {
            [_pendingSnapshot release];
            _pendingSnapshot = nil;
            [_refitBuffer release];
            _refitBuffer = nil;
            _busy = NO;
        }
        @throw;
    } @finally {
        [s release];
    }
}

- (NSUInteger)mpsBuildCount {
    [NSException raise:NSInvalidArgumentException format:@"MPSAccelerationStructure requires a concrete geometry subclass"];
    return 0;
}
- (void)mpsGather:(MPSRaySnapshot *)snapshot commandBuffer:(id<MTLCommandBuffer>)commandBuffer {
    [NSException raise:NSInvalidArgumentException format:@"MPSAccelerationStructure requires a concrete geometry subclass"];
}
- (void)mpsCopySettingsTo:(MPSAccelerationStructure *)copy {
}

- (void)dealloc {
    [_group release];
    [_snapshot release];
    [_pendingSnapshot release];
    [_refitBuffer release];
    [super dealloc];
}
#else
MTL_UNSUPPORTED_CLASS
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    return [super initWithDevice:device];
}
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    return [super initWithCoder:coder device:device];
}
- (instancetype)initWithGroup:(MPSAccelerationStructureGroup *)group {
    return [self initWithDevice:group.device];
}
- (instancetype)initWithCoder:(NSCoder *)coder group:(MPSAccelerationStructureGroup *)group {
    return [self initWithCoder:coder device:group.device];
}
#endif
@end

#if !__OBJC2__
typedef struct {
    id<MTLBuffer> vertexBuffer, indexBuffer, maskBuffer;
    NSUInteger vertexBufferOffset, indexBufferOffset, maskBufferOffset, polygonCount;
} MPSPolygonBufferStorage;
#endif

@implementation MPSPolygonBuffer
+ (BOOL)supportsSecureCoding { return YES; }
+ (instancetype)polygonBuffer { return [[[self alloc] init] autorelease]; }

- (BOOL)mpsAllocateStorage {
#if !__OBJC2__
    _private = calloc(1, sizeof(MPSPolygonBufferStorage));
    return _private != NULL;
#else
    return YES;
#endif
}

- (instancetype)init {
    if ((self = [super init]) && ![self mpsAllocateStorage]) {
        [self release];
        return nil;
    }
    return self;
}

#define BUFFER_SETTINGS(X) X(vertexBufferOffset) X(indexBufferOffset) X(maskBufferOffset) X(polygonCount)
- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super init])) {
        if (![self mpsAllocateStorage]) {
            [self release];
            return nil;
        }
        // Offsets are kept in copies and Darling keyed archives.
#define DECODE(name) self.name = [coder decodeInt64ForKey:@#name];
        BUFFER_SETTINGS(DECODE)
#undef DECODE
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
#define ENCODE(name) [coder encodeInt64:self.name forKey:@#name];
    BUFFER_SETTINGS(ENCODE)
#undef ENCODE
}

- (instancetype)copyWithZone:(NSZone *)zone {
    MPSPolygonBuffer *copy = [[[self class] allocWithZone:zone] init];
#define COPY(name) copy.name = self.name;
    BUFFER_SETTINGS(COPY)
#undef COPY
    return copy;
}
#undef BUFFER_SETTINGS

#if !__OBJC2__
#define BUFFER_ACCESSORS(name, setter) \
    - (id<MTLBuffer>)name { return ((MPSPolygonBufferStorage *)_private)->name; } \
    - (void)setter:(id<MTLBuffer>)value { \
        MPSPolygonBufferStorage *storage = _private; \
        [value retain]; \
        [storage->name release]; \
        storage->name = value; \
    }
BUFFER_ACCESSORS(vertexBuffer, setVertexBuffer)
BUFFER_ACCESSORS(indexBuffer, setIndexBuffer)
BUFFER_ACCESSORS(maskBuffer, setMaskBuffer)
#undef BUFFER_ACCESSORS
#define OFFSET_ACCESSORS(name, setter) \
    - (NSUInteger)name { return ((MPSPolygonBufferStorage *)_private)->name; } \
    - (void)setter:(NSUInteger)value { ((MPSPolygonBufferStorage *)_private)->name = value; }
OFFSET_ACCESSORS(vertexBufferOffset, setVertexBufferOffset)
OFFSET_ACCESSORS(indexBufferOffset, setIndexBufferOffset)
OFFSET_ACCESSORS(maskBufferOffset, setMaskBufferOffset)
OFFSET_ACCESSORS(polygonCount, setPolygonCount)
#undef OFFSET_ACCESSORS
#endif

- (void)dealloc {
#if __OBJC2__
    [_vertexBuffer release];
    [_indexBuffer release];
    [_maskBuffer release];
#else
    if (_private) {
        MPSPolygonBufferStorage *storage = _private;
        [storage->vertexBuffer release];
        [storage->indexBuffer release];
        [storage->maskBuffer release];
        free(storage);
    }
#endif
    [super dealloc];
}
@end

#if __OBJC2__
static void CheckBuffer(id<MTLBuffer> buffer, id<MTLDevice> device, NSUInteger offset, NSUInteger alignment,
                        NSUInteger count, NSUInteger stride, NSString *name) {
    // GUESS: Report missing required input or an invalid range before dispatch.
    if (!buffer || buffer.device != device || offset % alignment || offset > buffer.length ||
        count > (buffer.length - offset) / stride || count > UINT32_MAX / stride) {
        [NSException raise:NSInvalidArgumentException format:@"Invalid MPS acceleration structure %@ buffer range", name];
    }
}
#endif

@implementation MPSPolygonAccelerationStructure
#if __OBJC2__
- (void)mpsInitialize:(MPSAccelerationStructureGroup *)group {
    [super mpsInitialize:group];
    _indexType = MPSDataTypeUInt32;
    // GUESS: The quadrilateral subclass starts with quadrilateral geometry.
    _polygonType = [self isKindOfClass:[MPSQuadrilateralAccelerationStructure class]] ?
        MPSPolygonTypeQuadrilateral : MPSPolygonTypeTriangle;
}

- (instancetype)mpsDecode:(NSCoder *)coder group:(MPSAccelerationStructureGroup *)group {
    if ((self = [super mpsDecode:coder group:group])) {
        _indexType = [coder decodeInt64ForKey:@"indexType"];
        _polygonType = [coder decodeInt64ForKey:@"polygonType"];
        _vertexStride = [coder decodeInt64ForKey:@"vertexStride"];
        NSSet *classes = [NSSet setWithObjects:[NSArray class], [MPSPolygonBuffer class], nil];
        _polygonBuffers = [[coder decodeObjectOfClasses:classes forKey:@"polygonBuffers"] retain];
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [coder encodeInt64:_indexType forKey:@"indexType"];
    [coder encodeInt64:_polygonType forKey:@"polygonType"];
    [coder encodeInt64:_vertexStride forKey:@"vertexStride"];
    [coder encodeObject:_polygonBuffers forKey:@"polygonBuffers"];
}

- (void)mpsCopySettingsTo:(MPSAccelerationStructure *)structure {
    MPSPolygonAccelerationStructure *copy = (MPSPolygonAccelerationStructure *)structure;
    copy.indexType = _indexType;
    copy.polygonType = _polygonType;
    copy.vertexStride = _vertexStride;
    if (_polygonBuffers) {
        copy.polygonBuffers = [[[NSArray alloc] initWithArray:_polygonBuffers copyItems:YES] autorelease];
    }
}

- (MPSPolygonBuffer *)mpsSinglePolygonBuffer {
    if (!_polygonBuffers) self.polygonBuffers = @[[MPSPolygonBuffer polygonBuffer]];
    // GUESS: Reject single-buffer accessors on multi-buffer structures.
    Require(_polygonBuffers.count == 1, @"MPS single-buffer accessor requires exactly one polygon buffer");
    return [_polygonBuffers objectAtIndex:0];
}

#define ACCESSORS(type, name, setter) \
    - (type)name { return [self mpsSinglePolygonBuffer].name; } \
    - (void)setter:(type)value { [self mpsSinglePolygonBuffer].name = value; }
ACCESSORS(id<MTLBuffer>, vertexBuffer, setVertexBuffer)
ACCESSORS(NSUInteger, vertexBufferOffset, setVertexBufferOffset)
ACCESSORS(id<MTLBuffer>, indexBuffer, setIndexBuffer)
ACCESSORS(NSUInteger, indexBufferOffset, setIndexBufferOffset)
ACCESSORS(id<MTLBuffer>, maskBuffer, setMaskBuffer)
ACCESSORS(NSUInteger, maskBufferOffset, setMaskBufferOffset)
ACCESSORS(NSUInteger, polygonCount, setPolygonCount)
#undef ACCESSORS

- (NSUInteger)mpsBuildCount {
    NSArray *polygons = _polygonBuffers ?: @[[self mpsSinglePolygonBuffer]];
    Require(polygons.count && (polygons.count == 1 || self.device.argumentBuffersSupport == MTLArgumentBuffersTier2),
            @"Multiple polygon buffers require Metal argument buffer tier 2");
    NSUInteger count = 0;
    for (MPSPolygonBuffer *polygon in polygons) {
        Require(polygon.polygonCount <= (1u << 29) - count, @"MPS acceleration structure has too many polygons");
        count += polygon.polygonCount;
    }
    return count;
}

- (void)mpsGather:(MPSRaySnapshot *)s commandBuffer:(id<MTLCommandBuffer>)commandBuffer {
    const NSUInteger stride = _vertexStride ?: 16;
    Require(stride >= 12 && stride <= UINT32_MAX && stride % 4 == 0, @"Invalid MPS polygon vertex stride");
    Require(_polygonType <= MPSPolygonTypeQuadrilateral, @"Invalid MPS polygon type");
    Require(_indexType == MPSDataTypeUInt16 || _indexType == MPSDataTypeUInt32, @"Invalid MPS polygon index type");
    const NSUInteger vertices = _polygonType == MPSPolygonTypeTriangle ? 3 : 4;
    const NSUInteger indexSize = _indexType == MPSDataTypeUInt16 ? 2 : 4;
    uint32_t base = 0, slot = 0;
    id<MTLDevice> device = self.device;
    for (MPSPolygonBuffer *polygon in _polygonBuffers) {
        NSUInteger count = polygon.polygonCount;
        uint32_t bufferIndex = slot++;
        if (!count) continue;
        CheckBuffer(polygon.vertexBuffer, device, polygon.vertexBufferOffset, 4, 1, 12, @"vertex");
        NSUInteger vertexBytes = polygon.vertexBuffer.length - polygon.vertexBufferOffset;
        NSUInteger vertexCount = 1 + (vertexBytes - 12) / stride;
        Require(vertexBytes <= UINT32_MAX, @"MPS vertex buffer exceeds shader limits");
        if (polygon.indexBuffer) {
            CheckBuffer(polygon.indexBuffer, device, polygon.indexBufferOffset, indexSize, count, vertices * indexSize, @"index");
        } else {
            Require(count * vertices <= vertexCount, @"MPS vertex buffer has too few vertices");
        }
        if (polygon.maskBuffer) CheckBuffer(polygon.maskBuffer, device, polygon.maskBufferOffset, 4, count, 4, @"mask");
        MPSRayGather p = {MPSRayGridWidth((uint32_t)count), (uint32_t)count, base, bufferIndex, (uint32_t)vertexCount,
            (uint32_t)(stride / 4), (uint32_t)vertices, polygon.indexBuffer ? (uint32_t)indexSize : 0, polygon.maskBuffer != nil};
        MPSRayBinding bindings[] = {{polygon.vertexBuffer, polygon.vertexBufferOffset},
            {polygon.indexBuffer ?: polygon.vertexBuffer, polygon.indexBuffer ? polygon.indexBufferOffset : 0},
            {polygon.maskBuffer ?: polygon.vertexBuffer, polygon.maskBuffer ? polygon.maskBufferOffset : 0}, {s->geometry}};
        MPSRayDispatch(commandBuffer, device, BuildSource, @"mpsRayGather", MPSRayGrid(p.gridWidth, p.count),
                       NO, bindings, 4, NULL, 0, &p, sizeof(p));
        base += count;
    }
}

- (void)dealloc {
    [_polygonBuffers release];
    [super dealloc];
}
#endif
@end

@implementation MPSTriangleAccelerationStructure
#if __OBJC2__
- (NSUInteger)triangleCount { return self.polygonCount; }
- (void)setTriangleCount:(NSUInteger)count { self.polygonCount = count; }
#endif
@end

@implementation MPSQuadrilateralAccelerationStructure
#if __OBJC2__
- (NSUInteger)quadrilateralCount { return self.polygonCount; }
- (void)setQuadrilateralCount:(NSUInteger)count { self.polygonCount = count; }
#endif
@end

@implementation MPSInstanceAccelerationStructure
#if __OBJC2__
#define INSTANCE_SETTINGS(X) X(instanceBufferOffset) X(transformBufferOffset) X(transformType) X(maskBufferOffset) X(instanceCount)
- (instancetype)mpsDecode:(NSCoder *)coder group:(MPSAccelerationStructureGroup *)group {
    if ((self = [super mpsDecode:coder group:group])) {
#define DECODE(name) _##name = [coder decodeInt64ForKey:@#name];
        INSTANCE_SETTINGS(DECODE)
#undef DECODE
    }
    return self;
}
- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
#define ENCODE(name) [coder encodeInt64:_##name forKey:@#name];
    INSTANCE_SETTINGS(ENCODE)
#undef ENCODE
}
- (void)mpsCopySettingsTo:(MPSAccelerationStructure *)structure {
    MPSInstanceAccelerationStructure *copy = (MPSInstanceAccelerationStructure *)structure;
#define COPY(name) copy.name = self.name;
    INSTANCE_SETTINGS(COPY)
#undef COPY
}
#undef INSTANCE_SETTINGS

- (NSUInteger)mpsBuildCount { return _instanceCount; }

- (void)mpsGather:(MPSRaySnapshot *)s commandBuffer:(id<MTLCommandBuffer>)commandBuffer {
    id<MTLDevice> device = self.device;
    MPSAccelerationStructureGroup *group = self.group;
    NSArray *children = _accelerationStructures;
    Require(!s->count || children.count, @"MPS instances require polygon acceleration structures");
    Require(_transformType <= MPSTransformTypeIdentity, @"Invalid MPS instance transform type");
    BOOL identity = _transformType == MPSTransformTypeIdentity;
    if (s->count) {
        CheckBuffer(_instanceBuffer, device, _instanceBufferOffset, 4, s->count, 4, @"instance");
        if (!identity) CheckBuffer(_transformBuffer, device, _transformBufferOffset, 64, s->count, 64, @"transform");
        if (_maskBuffer) CheckBuffer(_maskBuffer, device, _maskBufferOffset, 4, s->count, 4, @"instance mask");
    }

    MPSPolygonAccelerationStructure *first = [children firstObject];
    NSMutableArray *snapshots = [NSMutableArray arrayWithCapacity:children.count];
    NSUInteger leaves = 0;
    for (MPSPolygonAccelerationStructure *polygon in children) {
        Require([polygon isKindOfClass:[MPSPolygonAccelerationStructure class]] && polygon.group == self.group,
                @"All MPS instance children must be polygon structures in the same group");
        Require(polygon.polygonBuffers.count == 1 && first.polygonBuffers.count == 1 &&
                polygon.vertexBuffer == first.vertexBuffer && polygon.indexBuffer == first.indexBuffer &&
                polygon.maskBuffer == first.maskBuffer, @"MPS instance children must share their source buffers");
        MPSRaySnapshot *child = [polygon mpsSnapshot];
        Require(child->leaves <= (1u << 29) - leaves, @"MPS instance child trees exceed Metal buffer limits");
        leaves += child->leaves;
        [snapshots addObject:child];
    }

    s->childGeometry = NewBuffer(group, leaves, sizeof(MPSRayPrimitive));
    s->childBounds = NewBuffer(group, 2 * leaves, sizeof(MPSRayBounds));
    s->childOrder = NewBuffer(group, leaves, sizeof(MPSRayOrder));
    if (!s->count) return;
    id<MTLBuffer> table = [NewBuffer(group, snapshots.count, sizeof(MPSRayChild)) autorelease];
    MPSRayChild *entries = table.contents;
    NSUInteger base = 0, slot = 0;
    id<MTLBlitCommandEncoder> blit = [commandBuffer blitCommandEncoder];
    if (!blit) [NSException raise:NSGenericException format:@"Couldn't create an MPS instance copy encoder"];
    MPSImageKeepAlive(commandBuffer, @[snapshots, s]);
    for (MPSRaySnapshot *child in snapshots) {
        entries[slot++] = (MPSRayChild){(uint32_t)base, (uint32_t)(2 * base), (uint32_t)base, child->leaves};
        NSUInteger geometryBytes = child->leaves * sizeof(MPSRayPrimitive);
        [blit copyFromBuffer:child->geometry sourceOffset:0 toBuffer:s->childGeometry
           destinationOffset:base * sizeof(MPSRayPrimitive) size:geometryBytes];
        [blit copyFromBuffer:child->bounds sourceOffset:0 toBuffer:s->childBounds
           destinationOffset:2 * base * sizeof(MPSRayBounds) size:child->bounds.length];
        [blit copyFromBuffer:child->order sourceOffset:0 toBuffer:s->childOrder
           destinationOffset:base * sizeof(MPSRayOrder) size:child->order.length];
        base += child->leaves;
    }
    [blit endEncoding];
    MPSRayGatherInstances p = {MPSRayGridWidth(s->count), s->count, (uint32_t)snapshots.count, identity, _maskBuffer != nil};
    MPSRayBinding bindings[] = {{_instanceBuffer, _instanceBufferOffset},
        {identity ? _instanceBuffer : _transformBuffer, identity ? 0 : _transformBufferOffset},
        {_maskBuffer ?: _instanceBuffer, _maskBuffer ? _maskBufferOffset : 0},
        {table}, {s->childBounds}, {s->instances}, {s->instanceBounds}};
    MPSRayDispatch(commandBuffer, device, BuildSource, @"mpsRayGatherInstances", MPSRayGrid(p.gridWidth, p.count),
                   NO, bindings, 7, NULL, 0, &p, sizeof(p));
}

- (void)dealloc {
    [_accelerationStructures release];
    [_instanceBuffer release];
    [_transformBuffer release];
    [_maskBuffer release];
    [super dealloc];
}
#endif
@end
