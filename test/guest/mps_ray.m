// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#import <objc/runtime.h>
#include <dispatch/dispatch.h>
#include <math.h>
#include <stddef.h>
#include <stdio.h>
#include <string.h>

_Static_assert(sizeof(MPSPackedFloat3) == 12 && _Alignof(MPSPackedFloat3) == 4, "packed vector");
_Static_assert(sizeof(MPSAxisAlignedBoundingBox) == 32, "bounds");
_Static_assert(sizeof(MPSRayOriginDirection) == 32 && _Alignof(MPSRayOriginDirection) == 16, "aligned ray");
_Static_assert(sizeof(MPSRayPackedOriginDirection) == 24, "packed ray");
_Static_assert(sizeof(MPSRayOriginMinDistanceDirectionMaxDistance) == 32, "bounded ray");
_Static_assert(offsetof(MPSRayOriginMinDistanceDirectionMaxDistance, minDistance) == 12, "near distance");
_Static_assert(offsetof(MPSRayOriginMinDistanceDirectionMaxDistance, maxDistance) == 28, "far distance");
_Static_assert(sizeof(MPSRayOriginMaskDirectionMaxDistance) == 32, "masked ray");
_Static_assert(offsetof(MPSRayOriginMaskDirectionMaxDistance, mask) == 12, "mask");
_Static_assert(sizeof(MPSIntersectionDistance) == 4, "distance");
_Static_assert(sizeof(MPSIntersectionDistancePrimitiveIndex) == 8, "primitive");
_Static_assert(sizeof(MPSIntersectionDistancePrimitiveIndexCoordinates) == 16, "primitive and coordinates");
_Static_assert(sizeof(MPSIntersectionDistancePrimitiveIndexInstanceIndex) == 12, "primitive and instance");
_Static_assert(sizeof(MPSIntersectionDistancePrimitiveIndexInstanceIndexCoordinates) == 24, "instance and coordinates");
_Static_assert(sizeof(MPSIntersectionDistancePrimitiveIndexBufferIndex) == 12, "primitive and buffer index");
_Static_assert(sizeof(MPSIntersectionDistancePrimitiveIndexBufferIndexCoordinates) == 24, "buffer and coordinates");
_Static_assert(sizeof(MPSIntersectionDistancePrimitiveIndexBufferIndexInstanceIndex) == 16, "buffer and instance");
_Static_assert(sizeof(MPSIntersectionDistancePrimitiveIndexBufferIndexInstanceIndexCoordinates) == 24, "all hit fields");
_Static_assert(offsetof(MPSIntersectionDistancePrimitiveIndexBufferIndexInstanceIndexCoordinates, coordinates) == 16, "coordinates");

// AssertMacros.h, which Foundation brings in, has a macro of this name
#undef check

static int failures;

static void check(const char *name, BOOL passed) {
    printf("%s %s\n", passed ? "PASS" : "FAIL", name);
    failures += !passed;
}

static BOOL equal(float a, float b) {
    return isfinite(a) && fabsf(a - b) < 1e-5f;
}

static void testSurface(void) {
    const struct { const char *name, *parent; const char **selectors; } cases[] = {
#include "mps_ray_api.inc"
    };
    for (NSUInteger i = 0; i < sizeof(cases) / sizeof(*cases); ++i) {
        const char *name = cases[i].name;
        const char *parent = cases[i].parent;
        BOOL protocolCase = strcmp(parent, "protocol") == 0;
        Class cls = protocolCase ? Nil : NSClassFromString([NSString stringWithUTF8String:name]);
        Protocol *protocol = protocolCase ? objc_getProtocol(name) : nil;
        BOOL present = protocolCase ? protocol != nil : cls && class_getSuperclass(cls) == objc_getClass(parent);
        check(name, present);
        if (!present) continue;
#if !__OBJC2__
        // macOS has no 32-bit MetalPerformanceShaders, so only the names exist here
        if (!protocolCase) continue;
#endif
        for (const char **item = cases[i].selectors; *item; ++item) {
            BOOL instance = **item == '-';
            SEL selector = sel_registerName(*item + 1);
            if (protocolCase) {
                present = protocol_getMethodDescription(protocol, selector, YES, instance).name != NULL;
            } else {
                present = instance ? class_getInstanceMethod(cls, selector) != NULL : class_getClassMethod(cls, selector) != NULL;
            }
            char message[300];
            snprintf(message, sizeof(message), "%s %s", name, *item);
            check(message, present);
        }
    }
}

static void finish(id<MTLCommandBuffer> commandBuffer) {
    [commandBuffer commit];
    [commandBuffer waitUntilCompleted];
    check("command buffer completed", commandBuffer.status == MTLCommandBufferStatusCompleted);
}

static id<MTLBuffer> dataBuffer(id<MTLDevice> device, const void *data, NSUInteger bytes) {
    return [[device newBufferWithBytes:data length:bytes options:MTLResourceStorageModeShared] autorelease];
}

static void query(MPSRayIntersector *intersector, id<MTLCommandBuffer> buffer, id<MTLBuffer> rays,
                  id<MTLBuffer> hits, MPSAccelerationStructure *geometry) {
    [intersector encodeIntersectionToCommandBuffer:buffer intersectionType:MPSIntersectionTypeNearest
        rayBuffer:rays rayBufferOffset:0 intersectionBuffer:hits intersectionBufferOffset:0
        rayCount:1 accelerationStructure:geometry];
}

static void testRays(id<MTLDevice> device, id<MTLCommandQueue> queue) {
    MPSRayIntersector *intersector = [[[MPSRayIntersector alloc] initWithDevice:device] autorelease];
    check("intersector defaults", intersector && !intersector.rayStride && !intersector.intersectionStride &&
        intersector.rayMask == UINT32_MAX && intersector.rayIndexDataType == MPSDataTypeUInt32 &&
        intersector.frontFacingWinding == MTLWindingClockwise && intersector.cullMode == MTLCullModeNone &&
        intersector.rayDataType == MPSRayDataTypeOriginDirection &&
        intersector.intersectionDataType == MPSIntersectionDataTypeDistancePrimitiveIndexCoordinates);

    MPSAccelerationStructureGroup *group = [[[MPSAccelerationStructureGroup alloc] initWithDevice:device] autorelease];
    MPSTriangleAccelerationStructure *tri = [[[MPSTriangleAccelerationStructure alloc] initWithGroup:group] autorelease];
    MPSPolygonBuffer *entry = [MPSPolygonBuffer polygonBuffer];
    const vector_float3 vertices[] = {{0, 0, 2}, {2, 0, 2}, {0, 2, 2}, {2, 2, 2}};
    entry.vertexBuffer = dataBuffer(device, vertices, sizeof(vertices));
    tri.polygonBuffers = @[entry];
    tri.triangleCount = 1;
    tri.usage = MPSAccelerationStructureUsagePreferCPUBuild | MPSAccelerationStructureUsageRefit;
    check("unbuilt triangle and single-buffer aliases", tri.status == MPSAccelerationStructureStatusUnbuilt &&
        entry.polygonCount == 1 && tri.vertexBuffer == entry.vertexBuffer && tri.group == group);
    [tri rebuild];
    check("CPU rebuild and bounds", tri.status == MPSAccelerationStructureStatusBuilt &&
        equal(tri.boundingBox.min.z, 2) && equal(tri.boundingBox.max.x, 2));

    const MPSRayOriginDirection ray = {{0.5f, 0.5f, 10}, {0, 0, -2}};
    id<MTLBuffer> rays = dataBuffer(device, &ray, sizeof(ray));
    id<MTLBuffer> hits = [[device newBufferWithLength:64 options:MTLResourceStorageModeShared] autorelease];
    id<MTLCommandBuffer> cmd = [queue commandBuffer];
    query(intersector, cmd, rays, hits, tri);
    finish(cmd);
    const MPSIntersectionDistancePrimitiveIndexCoordinates *hit = hits.contents;
    check("triangle distance and barycentrics", equal(hit->distance, 4) &&
        hit->primitiveIndex == 0 && equal(hit->coordinates.x, 0.5f) && equal(hit->coordinates.y, 0.25f));

    vector_float3 *mapped = entry.vertexBuffer.contents;
    for (unsigned i = 0; i < 4; ++i) mapped[i].z = 4;
    cmd = [queue commandBuffer];
    [tri encodeRefitToCommandBuffer:cmd];
    query(intersector, cmd, rays, hits, tri);
    finish(cmd);
    check("same-command refit and query", equal(hit->distance, 3));

    NSError *error = nil;
    NSData *archive = [NSKeyedArchiver archivedDataWithRootObject:tri requiringSecureCoding:YES error:&error];
    MPSTriangleAccelerationStructure *decoded = archive ?
        [MPSKeyedUnarchiver unarchivedObjectOfClass:[MPSTriangleAccelerationStructure class] fromData:archive device:device error:&error] : nil;
    check("secure acceleration archive restores built data", decoded && !error &&
        decoded.status == MPSAccelerationStructureStatusBuilt && decoded.triangleCount == 1 && !decoded.vertexBuffer);
    MPSTriangleAccelerationStructure *copy = [[tri copyWithZone:NULL group:group] autorelease];
    check("acceleration copy retains settings and built data", copy.status == MPSAccelerationStructureStatusBuilt &&
        copy.triangleCount == 1 && !copy.vertexBuffer && copy.usage == tri.usage && copy.group == group);

    MPSQuadrilateralAccelerationStructure *quad = [[[MPSQuadrilateralAccelerationStructure alloc] initWithGroup:group] autorelease];
    vector_float3 quadVertices[] = {{0, 0, 3}, {2, 0, 3}, {2, 2, 3}, {0, 2, 3}};
    quad.vertexBuffer = dataBuffer(device, quadVertices, sizeof(quadVertices));
    quad.quadrilateralCount = 1;
    quad.usage = MPSAccelerationStructureUsagePreferGPUBuild;
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    __block BOOL built = NO;
    [quad rebuildWithCompletionHandler:^(MPSAccelerationStructure *structure) {
        built = structure == quad && quad.status == MPSAccelerationStructureStatusBuilt;
        dispatch_semaphore_signal(done);
    }];
    check("asynchronous GPU quadrilateral build", dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) == 0 && built);
    dispatch_release(done);
    cmd = [queue commandBuffer];
    query(intersector, cmd, rays, hits, quad);
    finish(cmd);
    check("quadrilateral distance", equal(hit->distance, 3.5f));

    MPSInstanceAccelerationStructure *instance = [[[MPSInstanceAccelerationStructure alloc] initWithGroup:group] autorelease];
    const uint32_t childIndex = 0;
    const float transform[] = {2, 0, 0, 0, 0, 3, 0, 0, 0, 0, 2, 0, 0, 0, 1, 1};
    instance.accelerationStructures = @[quad];
    instance.instanceCount = 1;
    instance.instanceBuffer = dataBuffer(device, &childIndex, sizeof(childIndex));
    instance.transformBuffer = dataBuffer(device, transform, sizeof(transform));
    [instance rebuild];
    intersector.intersectionDataType = MPSIntersectionDataTypeDistancePrimitiveIndexInstanceIndexCoordinates;
    cmd = [queue commandBuffer];
    query(intersector, cmd, rays, hits, instance);
    finish(cmd);
    const MPSIntersectionDistancePrimitiveIndexInstanceIndexCoordinates *instanceHit = hits.contents;
    check("transformed instance query", equal(instanceHit->distance, 1.5f) && instanceHit->instanceIndex == 0);
}

static id<MTLTexture> texture(id<MTLDevice> device, MTLPixelFormat format, const void *data, NSUInteger row) {
    MTLTextureDescriptor *descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:format width:3 height:2 mipmapped:NO];
    descriptor.storageMode = MTLStorageModeShared;
    descriptor.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
    id<MTLTexture> result = [[device newTextureWithDescriptor:descriptor] autorelease];
    if (data) [result replaceRegion:MTLRegionMake2D(0, 0, 3, 2) mipmapLevel:0 withBytes:data bytesPerRow:row];
    return result;
}

static void readPixel(id<MTLTexture> texture, float value[4]) {
    [texture getBytes:value bytesPerRow:4 * sizeof(float) fromRegion:MTLRegionMake2D(1, 1, 1, 1) mipmapLevel:0];
}

static void testImages(id<MTLDevice> device, id<MTLCommandQueue> queue) {
    float a[24], b[24], guide[24], value[4];
    for (unsigned i = 0; i < 6; ++i) {
        for (unsigned c = 0; c < 4; ++c) {
            a[4 * i + c] = c == 3 ? 1 : 0.25f;
            b[4 * i + c] = c == 3 ? 1 : 0.75f;
            guide[4 * i + c] = c == 1 || c == 2 ? 0 : 1;
        }
    }
    id<MTLTexture> source = texture(device, MTLPixelFormatRGBA32Float, a, 48);
    id<MTLTexture> previous = texture(device, MTLPixelFormatRGBA32Float, b, 48);
    id<MTLTexture> depthNormal = texture(device, MTLPixelFormatRGBA32Float, guide, 48);
    id<MTLTexture> taaResult = texture(device, MTLPixelFormatRGBA32Float, NULL, 0);
    MPSTemporalAA *taa = [[[MPSTemporalAA alloc] initWithDevice:device] autorelease];
    check("temporal AA default blend", taa && equal(taa.blendFactor, 0.1f));
    id<MTLCommandBuffer> cmd = [queue commandBuffer];
    [taa encodeToCommandBuffer:cmd sourceTexture:source previousTexture:previous destinationTexture:taaResult
        motionVectorTexture:nil depthTexture:nil];
    finish(cmd);
    readPixel(taaResult, value);
    check("temporal AA blends without clipping the history", equal(value[0], 0.7f) && equal(value[3], 1));

    MPSSVGF *svgf = [[[MPSSVGF alloc] initWithDevice:device] autorelease];
    MPSSVGFDefaultTextureAllocator *allocator = [[[MPSSVGFDefaultTextureAllocator alloc] initWithDevice:device] autorelease];
    id<MTLTexture> t = [allocator textureWithPixelFormat:MTLPixelFormatRGBA32Float width:3 height:2];
    [allocator returnTexture:t];
    check("allocator reuses a matching texture",
        [allocator textureWithPixelFormat:MTLPixelFormatRGBA32Float width:3 height:2] == t && allocator.allocatedTextureCount == 1);
    [allocator returnTexture:t];
    [allocator reset];

    MPSSVGFDenoiser *denoiser = [[[MPSSVGFDenoiser alloc] initWithSVGF:svgf textureAllocator:allocator] autorelease];
    check("SVGF defaults", svgf && equal(svgf.depthWeight, 1) && equal(svgf.normalWeight, 128) &&
        equal(svgf.luminanceWeight, 4) && svgf.temporalWeighting == MPSTemporalWeightingAverage &&
        equal(svgf.temporalReprojectionBlendFactor, 0.2f) && equal(svgf.reprojectionThreshold, 0.01f) &&
        svgf.minimumFramesForVarianceEstimation == 4 && svgf.varianceEstimationRadius == 3 &&
        svgf.variancePrefilterRadius == 1 && svgf.bilateralFilterRadius == 2 &&
        svgf.channelCount == 3 && svgf.channelCount2 == 3 && denoiser.bilateralFilterIterations == 5);
    cmd = [queue commandBuffer];
    id<MTLTexture> denoised = [denoiser encodeToCommandBuffer:cmd sourceTexture:source
        motionVectorTexture:nil depthNormalTexture:depthNormal previousDepthNormalTexture:nil];
    finish(cmd);
    id<MTLBuffer> staging = [[device newBufferWithLength:4 * sizeof(float) options:MTLResourceStorageModeShared] autorelease];
    cmd = [queue commandBuffer];
    id<MTLBlitCommandEncoder> blit = [cmd blitCommandEncoder];
    [blit copyFromTexture:denoised sourceSlice:0 sourceLevel:0 sourceOrigin:MTLOriginMake(1, 1, 0)
        sourceSize:MTLSizeMake(1, 1, 1) toBuffer:staging destinationOffset:0
        destinationBytesPerRow:16 destinationBytesPerImage:16];
    [blit endEncoding];
    finish(cmd);
    const float *denoisedPixel = staging.contents;
    check("SVGF preserves a uniform signal", equal(denoisedPixel[0], 0.25f) && equal(denoisedPixel[1], 0.25f));
    [denoiser clearTemporalHistory];
    [denoiser releaseTemporaryTextures];
}

int main(void) {
    @autoreleasepool {
        testSurface();
        id<MTLDevice> device = [MTLCreateSystemDefaultDevice() autorelease];
        if (!MPSSupportsMTLDevice(device)) {
            check("unsupported device returns nil from kernel construction",
                ![[[MPSRayIntersector alloc] initWithDevice:device] autorelease] &&
                ![[[MPSSVGF alloc] initWithDevice:device] autorelease] &&
                ![[[MPSTemporalAA alloc] initWithDevice:device] autorelease]);
            return failures ? 1 : 77;
        }
        id<MTLCommandQueue> queue = [[device newCommandQueue] autorelease];
        testRays(device, queue);
        testImages(device, queue);
    }
    return failures != 0;
}
