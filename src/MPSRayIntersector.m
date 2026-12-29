// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Metal/stubs.h>
#import "MPSRayInternal.h"
#import "MPSRayTextureInternal.h"

#if __OBJC2__
static NSString *const QuerySource = @
#include "mps/ray-common.metal.inc"
#include "mps/ray-query.metal.inc"
;

typedef struct {
    NSUInteger size, alignment;
} RayFormat;

#define FORMAT(type) {sizeof(type), _Alignof(type)}
static const RayFormat RayFormats[] = {
    FORMAT(MPSRayOriginDirection),
    FORMAT(MPSRayOriginMinDistanceDirectionMaxDistance),
    FORMAT(MPSRayOriginMaskDirectionMaxDistance),
    FORMAT(MPSRayPackedOriginDirection),
};
static const RayFormat HitFormats[] = {
    FORMAT(MPSIntersectionDistance),
    FORMAT(MPSIntersectionDistancePrimitiveIndex),
    FORMAT(MPSIntersectionDistancePrimitiveIndexCoordinates),
    FORMAT(MPSIntersectionDistancePrimitiveIndexInstanceIndex),
    FORMAT(MPSIntersectionDistancePrimitiveIndexInstanceIndexCoordinates),
    FORMAT(MPSIntersectionDistancePrimitiveIndexBufferIndex),
    FORMAT(MPSIntersectionDistancePrimitiveIndexBufferIndexCoordinates),
    FORMAT(MPSIntersectionDistancePrimitiveIndexBufferIndexInstanceIndex),
    FORMAT(MPSIntersectionDistancePrimitiveIndexBufferIndexInstanceIndexCoordinates),
};
#undef FORMAT

static void RequireQuery(BOOL condition, NSString *message) {
    if (!condition) [NSException raise:NSInvalidArgumentException format:@"%@", message];
}

static NSUInteger BufferCapacity(MPSRayBinding binding, id<MTLDevice> device, NSUInteger stride, NSUInteger size) {
    RequireQuery(binding.buffer.device == device && binding.offset <= binding.buffer.length &&
                 binding.offset % stride == 0, @"Invalid MPS ray intersector buffer or offset");
    NSUInteger available = binding.buffer.length - binding.offset;
    return available < size ? 0 : 1 + (available - size) / stride;
}

static uint32_t TextureChannels(id<MTLTexture> texture) {
    if (texture.textureType != MTLTextureType2DArray) return 0;
    switch (texture.pixelFormat) {
        case MTLPixelFormatR32Float: return 1;
        case MTLPixelFormatRG32Float: return 2;
        case MTLPixelFormatRGBA32Float: return 4;
        default: return 0;
    }
}

#define RAY_SETTINGS(X) X(cullMode) X(frontFacingWinding) X(triangleIntersectionTestType) \
    X(boundingBoxIntersectionTestType) X(rayMaskOptions) X(rayMaskOperator) X(rayStride) X(intersectionStride) \
    X(rayDataType) X(intersectionDataType) X(rayIndexDataType) X(rayMask)
#endif

@implementation MPSRayIntersector
#if __OBJC2__
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    if ((self = [super initWithDevice:device])) {
        _frontFacingWinding = MTLWindingClockwise;
        _intersectionDataType = MPSIntersectionDataTypeDistancePrimitiveIndexCoordinates;
        _rayIndexDataType = MPSDataTypeUInt32;
        _rayMask = UINT32_MAX;
    }
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
#define DECODE(name) _##name = [coder decodeInt64ForKey:@#name];
        RAY_SETTINGS(DECODE)
#undef DECODE
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    // Property names are keys in Darling's keyed archive.
#define ENCODE(name) [coder encodeInt64:_##name forKey:@#name];
    RAY_SETTINGS(ENCODE)
#undef ENCODE
}

- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSRayIntersector *copy = [super copyWithZone:zone device:device];
#define COPY(name) copy.name = self.name;
    RAY_SETTINGS(COPY)
#undef COPY
    return copy;
}

- (NSUInteger)recommendedMinimumRayBatchSizeForRayCount:(NSUInteger)count {
    // QUIRK: the advice is 2097152 rays whatever the ray count.
    // Evidence: black box on macOS 27.3, arm64 (tier 2). Test: guest/mps_measured.m.
    return 2097152;
}

- (MPSRayQuery)mpsQueryForType:(MPSIntersectionType)type snapshot:(MPSRaySnapshot *)s {
    RequireQuery(type <= MPSIntersectionTypeAny && _rayDataType <= MPSRayDataTypePackedOriginDirection &&
                 _intersectionDataType <= MPSIntersectionDataTypeDistancePrimitiveIndexBufferIndexInstanceIndexCoordinates &&
                 _rayMaskOperator <= MPSRayMaskOperatorNotEqual && _rayMaskOptions <= 3 &&
                 _cullMode <= MTLCullModeBack && _frontFacingWinding <= MTLWindingCounterClockwise &&
                 _triangleIntersectionTestType <= MPSTriangleIntersectionTestTypeWatertight &&
                 _boundingBoxIntersectionTestType <= MPSBoundingBoxIntersectionTestTypeFast, @"Invalid MPS ray query settings");
    return (MPSRayQuery){.leaves = s->leaves, .top = s->top, .topCount = s->count,
        .rayType = _rayDataType, .resultType = _intersectionDataType, .any = type == MPSIntersectionTypeAny,
        .mask = _rayMask, .maskOptions = _rayMaskOptions, .maskOperator = _rayMaskOperator,
        .cull = _cullMode, .winding = _frontFacingWinding};
}

- (MPSRaySnapshot *)mpsSnapshot:(MPSAccelerationStructure *)structure commandBuffer:(id<MTLCommandBuffer>)commandBuffer {
    RequireQuery(self.device && structure.device == self.device && commandBuffer.device == self.device,
                 @"MPS ray queries require a command buffer and an acceleration structure on the intersector device");
    return [structure mpsSnapshot];
}

- (void)mpsDispatch:(id<MTLCommandBuffer>)commandBuffer snapshot:(MPSRaySnapshot *)s query:(MPSRayQuery)query
        rayBindings:(const MPSRayBinding *)ray textures:(const id<MTLTexture> *)textures {
    id<MTLBuffer> geometry = s->top ? s->childGeometry : s->geometry;
    id<MTLBuffer> bounds = s->top ? s->childBounds : s->bounds;
    id<MTLBuffer> order = s->top ? s->childOrder : s->order;
    MPSRayBinding bindings[] = {ray[0], ray[1], ray[2], ray[3], {geometry}, {bounds}, {order},
        {s->instances ?: geometry}, {s->bounds}, {s->order}};
    BOOL debugGroup = (self.options & MPSKernelOptionsInsertDebugGroups) != 0;
    if (debugGroup) [commandBuffer pushDebugGroup:self.label ?: NSStringFromClass(self.class)];
    @try {
        MPSRayDispatch(commandBuffer, self.device, QuerySource, textures ? @"mpsRayQueryTexture" : @"mpsRayQuery",
            MTLSizeMake(query.width, query.height, 1), YES, bindings, 10, textures, textures ? 2 : 0, &query, sizeof(query));
    } @finally {
        if (debugGroup) [commandBuffer popDebugGroup];
    }
}

- (void)mpsEncode:(id<MTLCommandBuffer>)commandBuffer type:(MPSIntersectionType)type
            rays:(MPSRayBinding)rays indices:(MPSRayBinding)indices results:(MPSRayBinding)results
           count:(NSUInteger)count countBuffer:(MPSRayBinding)countBuffer structure:(MPSAccelerationStructure *)structure {
    MPSRaySnapshot *snapshot = [self mpsSnapshot:structure commandBuffer:commandBuffer];
    MPSRayQuery query = [self mpsQueryForType:type snapshot:snapshot];
    RayFormat rf = RayFormats[_rayDataType], hf = HitFormats[_intersectionDataType];
    NSUInteger rs = _rayStride ?: rf.size, hs = _intersectionStride ?: hf.size;
    RequireQuery(rs >= rf.size && rs % rf.alignment == 0 && rs <= UINT32_MAX &&
                 hs >= hf.size && hs % hf.alignment == 0 && hs <= UINT32_MAX,
                 @"Invalid MPS ray or intersection stride");
    id<MTLDevice> device = self.device;
    NSUInteger rayCapacity = BufferCapacity(rays, device, rs, rf.size);
    NSUInteger resultCapacity = BufferCapacity(results, device, hs, hf.size);
    NSUInteger capacity = MIN(rayCapacity, resultCapacity);
    if (indices.buffer) {
        RequireQuery(_rayIndexDataType == MPSDataTypeUInt16 || _rayIndexDataType == MPSDataTypeUInt32,
                     @"Invalid MPS ray index type");
        query.indexSize = _rayIndexDataType == MPSDataTypeUInt16 ? 2 : 4;
        capacity = BufferCapacity(indices, device, query.indexSize, query.indexSize);
        RequireQuery(capacity <= UINT32_MAX / query.indexSize, @"MPS ray index range exceeds shader limits");
    }
    if (countBuffer.buffer) {
        RequireQuery(BufferCapacity(countBuffer, device, 4, 4) != 0, @"MPS ray count buffer must contain one uint32");
        query.indirect = 1;
        count = capacity;
    } else {
        RequireQuery(count <= capacity, @"MPS ray or intersection buffer has insufficient space");
    }
    RequireQuery(count <= (1u << 29) && rayCapacity <= UINT32_MAX / (rs / 4) &&
                 resultCapacity <= UINT32_MAX / (hs / 4), @"MPS ray query exceeds shader buffer limits");
    if (!count) return;
    query.count = (uint32_t)count;
    query.width = MPSRayGridWidth(query.count);
    query.height = MPSRayGrid(query.width, query.count).height;
    query.rayCapacity = (uint32_t)rayCapacity;
    query.resultCapacity = (uint32_t)resultCapacity;
    query.rayStride = (uint32_t)(rs / 4);
    query.resultStride = (uint32_t)(hs / 4);
    MPSRayBinding bindings[] = {rays, results, indices.buffer ? indices : rays, countBuffer.buffer ? countBuffer : rays};
    [self mpsDispatch:commandBuffer snapshot:snapshot query:query rayBindings:bindings textures:NULL];
}

- (void)encodeIntersectionToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer intersectionType:(MPSIntersectionType)type
                                rayBuffer:(id<MTLBuffer>)rays rayBufferOffset:(NSUInteger)rayOffset
                       intersectionBuffer:(id<MTLBuffer>)results intersectionBufferOffset:(NSUInteger)resultOffset
                                 rayCount:(NSUInteger)count accelerationStructure:(MPSAccelerationStructure *)structure {
    [self mpsEncode:commandBuffer type:type rays:(MPSRayBinding){rays, rayOffset} indices:(MPSRayBinding){0}
        results:(MPSRayBinding){results, resultOffset} count:count countBuffer:(MPSRayBinding){0} structure:structure];
}

- (void)encodeIntersectionToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer intersectionType:(MPSIntersectionType)type
                                rayBuffer:(id<MTLBuffer>)rays rayBufferOffset:(NSUInteger)rayOffset
                       intersectionBuffer:(id<MTLBuffer>)results intersectionBufferOffset:(NSUInteger)resultOffset
                           rayCountBuffer:(id<MTLBuffer>)count rayCountBufferOffset:(NSUInteger)countOffset
                    accelerationStructure:(MPSAccelerationStructure *)structure {
    RequireQuery(count != nil, @"MPS ray query requires a ray count buffer");
    [self mpsEncode:commandBuffer type:type rays:(MPSRayBinding){rays, rayOffset} indices:(MPSRayBinding){0}
        results:(MPSRayBinding){results, resultOffset} count:0 countBuffer:(MPSRayBinding){count, countOffset} structure:structure];
}

- (void)encodeIntersectionToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer intersectionType:(MPSIntersectionType)type
                                rayBuffer:(id<MTLBuffer>)rays rayBufferOffset:(NSUInteger)rayOffset
                           rayIndexBuffer:(id<MTLBuffer>)indices rayIndexBufferOffset:(NSUInteger)indexOffset
                       intersectionBuffer:(id<MTLBuffer>)results intersectionBufferOffset:(NSUInteger)resultOffset
                            rayIndexCount:(NSUInteger)count accelerationStructure:(MPSAccelerationStructure *)structure {
    RequireQuery(indices != nil, @"MPS indexed ray query requires an index buffer");
    [self mpsEncode:commandBuffer type:type rays:(MPSRayBinding){rays, rayOffset} indices:(MPSRayBinding){indices, indexOffset}
        results:(MPSRayBinding){results, resultOffset} count:count countBuffer:(MPSRayBinding){0} structure:structure];
}

- (void)encodeIntersectionToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer intersectionType:(MPSIntersectionType)type
                                rayBuffer:(id<MTLBuffer>)rays rayBufferOffset:(NSUInteger)rayOffset
                           rayIndexBuffer:(id<MTLBuffer>)indices rayIndexBufferOffset:(NSUInteger)indexOffset
                       intersectionBuffer:(id<MTLBuffer>)results intersectionBufferOffset:(NSUInteger)resultOffset
                      rayIndexCountBuffer:(id<MTLBuffer>)count rayIndexCountBufferOffset:(NSUInteger)countOffset
                    accelerationStructure:(MPSAccelerationStructure *)structure {
    RequireQuery(indices && count, @"MPS indexed ray query requires both index and count buffers");
    [self mpsEncode:commandBuffer type:type rays:(MPSRayBinding){rays, rayOffset} indices:(MPSRayBinding){indices, indexOffset}
        results:(MPSRayBinding){results, resultOffset} count:0 countBuffer:(MPSRayBinding){count, countOffset} structure:structure];
}

- (void)encodeIntersectionToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer intersectionType:(MPSIntersectionType)type
                               rayTexture:(id<MTLTexture>)rays intersectionTexture:(id<MTLTexture>)results
                    accelerationStructure:(MPSAccelerationStructure *)structure {
    MPSRaySnapshot *snapshot = [self mpsSnapshot:structure commandBuffer:commandBuffer];
    MPSRayQuery query = [self mpsQueryForType:type snapshot:snapshot];
    uint32_t rayChannels = TextureChannels(rays), resultChannels = TextureChannels(results);
    RequireQuery(rayChannels && resultChannels && rays != results && rays.device == self.device &&
                 results.device == self.device && rays.width == results.width && rays.height == results.height &&
                 rays.width <= UINT32_MAX && rays.height <= UINT32_MAX,
                 @"MPS ray textures require matching, distinct 32-bit float 2D arrays");
    MPSRayCheckTextureWrite(results);
    NSUInteger rayWords = RayFormats[_rayDataType].size / 4;
    NSUInteger resultWords = HitFormats[_intersectionDataType].size / 4;
    RequireQuery(rays.arrayLength >= (rayWords + rayChannels - 1) / rayChannels &&
                 results.arrayLength >= (resultWords + resultChannels - 1) / resultChannels,
                 @"MPS ray textures have insufficient array slices");
    query.width = (uint32_t)rays.width;
    query.height = (uint32_t)rays.height;
    query.rayTextureChannels = rayChannels;
    query.outputTextureChannels = resultChannels;
    const id<MTLTexture> textures[] = {rays, results};
    const MPSRayBinding bindings[4] = {0};
    [self mpsDispatch:commandBuffer snapshot:snapshot query:query rayBindings:bindings textures:textures];
}
#undef RAY_SETTINGS
#else
MTL_UNSUPPORTED_CLASS
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    return [super initWithDevice:device];
}
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    return [super initWithCoder:coder device:device];
}
#endif
@end
