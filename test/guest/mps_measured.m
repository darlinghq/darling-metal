// Copyright (C) 2026 Lubos Dolezel
//
// Undocumented behaviour, each as macOS 27.3 (arm64) shows it through the public API.

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

// Foundation brings an assertion macro of this name.
#undef check

// there is no 32-bit MPS
#if !__OBJC2__
int main(void) {
    printf("SKIP: no 32-bit MPS\n");
    return 77;
}
#else
static unsigned failures;

static void check(const char *name, BOOL passed) {
    printf("%s %s\n", passed ? "PASS" : "FAIL", name);
    failures += !passed;
}

static MPSMatrix *matrix(id<MTLDevice> device, NSUInteger rows, NSUInteger columns, MPSDataType type, const void *values) {
    MPSMatrixDescriptor *descriptor = [MPSMatrixDescriptor matrixDescriptorWithRows:rows columns:columns
        rowBytes:columns * 4 dataType:type];
    MPSMatrix *result = [[[MPSMatrix alloc] initWithDevice:device descriptor:descriptor] autorelease];
    if (values)
        memcpy(result.data.contents, values, rows * columns * 4);
    return result;
}

static BOOL holds(MPSMatrix *m, const float *values) {
    const float *found = m.data.contents;
    BOOL same = YES;
    for (NSUInteger i = 0; i < m.rows * m.columns; ++i)
        same &= fabsf(found[i] - values[i]) < 0.00001f;
    return same;
}

static void testFactorizations(id<MTLDevice> device, id<MTLCommandQueue> queue) {
    const float singular[9] = {0, 2, 3, 0, 5, 6, 0, 8, 10};
    const float factored[9] = {0, 2, 3, 0, 8, 10, 0, 0.625f, -0.25f};
    const uint32_t expected[3] = {0, 2, 2};
    const float indefinite[4] = {1, 2, 2, 1};
    const float partial[4] = {1, 2, 2, -3};
    MPSMatrix *source = matrix(device, 3, 3, MPSDataTypeFloat32, singular), *result = matrix(device, 3, 3, MPSDataTypeFloat32, NULL);
    MPSMatrix *pivots = matrix(device, 1, 3, MPSDataTypeUInt32, NULL);
    MPSMatrix *square = matrix(device, 2, 2, MPSDataTypeFloat32, indefinite), *lower = matrix(device, 2, 2, MPSDataTypeFloat32, NULL);
    id<MTLBuffer> status = [device newBufferWithLength:8 options:MTLResourceStorageModeShared];
    MPSMatrixDecompositionLU *lu = [[[MPSMatrixDecompositionLU alloc] initWithDevice:device rows:3 columns:3] autorelease];
    MPSMatrixDecompositionCholesky *cholesky =
        [[[MPSMatrixDecompositionCholesky alloc] initWithDevice:device lower:YES order:2] autorelease];
    id<MTLBuffer> other = [device newBufferWithLength:8 options:MTLResourceStorageModeShared];
    id<MTLCommandBuffer> command = [queue commandBuffer];
    [lu encodeToCommandBuffer:command sourceMatrix:source resultMatrix:result pivotIndices:pivots status:status];
    [cholesky encodeToCommandBuffer:command sourceMatrix:square resultMatrix:lower status:other];
    [command commit];
    [command waitUntilCompleted];
    check("LU goes on after a zero column, with zero-based pivots", *(int32_t *)status.contents == -2 &&
        holds(result, factored) && memcmp(pivots.data.contents, expected, sizeof(expected)) == 0);
    check("Cholesky of an indefinite matrix", *(int32_t *)other.contents == -3 && holds(lower, partial));
    [status release];
    [other release];
}

static void testDefaults(id<MTLDevice> device) {
    MPSCNNPoolingMax *pooling = [[[MPSCNNPoolingMax alloc] initWithDevice:device kernelWidth:2 kernelHeight:2] autorelease];
    check("pooling stride of the short initializer", pooling.strideInPixelsX == 1 && pooling.strideInPixelsY == 1);

    id<MTLBuffer> buffer = [device newBufferWithLength:65536 options:MTLResourceStorageModeShared];
    MPSMatrix *wrapped = [[[MPSMatrix alloc] initWithBuffer:buffer descriptor:[MPSMatrixDescriptor matrixDescriptorWithRows:4
        columns:4 rowBytes:16 dataType:MPSDataTypeFloat32]] autorelease];
    check("resource size of a wrapped buffer", [wrapped resourceSize] == buffer.allocatedSize);
    [buffer release];

    MPSTriangleAccelerationStructure *unbuilt = [[[MPSTriangleAccelerationStructure alloc] initWithDevice:device] autorelease];
    MPSAxisAlignedBoundingBox box = unbuilt.boundingBox;
    check("box of a structure not built", box.min.x == INFINITY && box.min.z == INFINITY && box.max.x == -INFINITY &&
        box.max.z == -INFINITY);

    MPSNDArrayIdentity *identity = [[[MPSNDArrayIdentity alloc] initWithDevice:device] autorelease];
    MPSNDArrayGather *gather = [[[MPSNDArrayGather alloc] initWithDevice:device] autorelease];
    check("temporary arrays by default", identity != nil &&
        gather.destinationArrayAllocator == [MPSTemporaryNDArray defaultAllocator]);
}

static void testGather(id<MTLDevice> device, id<MTLCommandQueue> queue) {
    float values[12];
    for (int i = 0; i < 12; ++i)
        values[i] = i + 1;
    const int32_t rows[3] = {2, 0, 7};
    MPSNDArray *source = [[[MPSNDArray alloc] initWithDevice:device
        descriptor:[MPSNDArrayDescriptor descriptorWithDataType:MPSDataTypeFloat32 shape:@[@3, @4]]] autorelease];
    MPSNDArray *indices = [[[MPSNDArray alloc] initWithDevice:device
        descriptor:[MPSNDArrayDescriptor descriptorWithDataType:MPSDataTypeInt32 shape:@[@3]]] autorelease];
    [source writeBytes:values strideBytes:NULL];
    [indices writeBytes:(void *)rows strideBytes:NULL];
    MPSNDArrayGather *gather = [[[MPSNDArrayGather alloc] initWithDevice:device] autorelease];
    gather.axis = 1;
    gather.destinationArrayAllocator = [MPSNDArray defaultAllocator];
    id<MTLCommandBuffer> command = [queue commandBuffer];
    MPSNDArray *result = [gather encodeToCommandBuffer:command primarySourceArray:source secondarySourceArray:indices];
    [command commit];
    [command waitUntilCompleted];
    float found[12];
    [result readBytes:found strideBytes:NULL];
    const float expected[12] = {9, 10, 11, 12, 1, 2, 3, 4, 0, 0, 0, 0};
    check("gather with an index outside the axis", memcmp(found, expected, sizeof(expected)) == 0);
}

static void testMinAndMax(id<MTLDevice> device, id<MTLCommandQueue> queue) {
    uint8_t pixels[16];
    for (int i = 0; i < 16; ++i)
        pixels[i] = (uint8_t)(40 + i * 10);
    MTLTextureDescriptor *descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatR8Unorm
        width:4 height:4 mipmapped:NO];
    id<MTLTexture> source = [device newTextureWithDescriptor:descriptor];
    [source replaceRegion:MTLRegionMake2D(0, 0, 4, 4) mipmapLevel:0 withBytes:pixels bytesPerRow:4];
    descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatR32Float width:2 height:1 mipmapped:NO];
    descriptor.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
    descriptor.storageMode = MTLStorageModeShared;
    id<MTLTexture> destination = [device newTextureWithDescriptor:descriptor];
    MPSImageStatisticsMinAndMax *filter = [[[MPSImageStatisticsMinAndMax alloc] initWithDevice:device] autorelease];
    id<MTLCommandBuffer> command = [queue commandBuffer];
    [filter encodeToCommandBuffer:command sourceTexture:source destinationTexture:destination];
    [command commit];
    [command waitUntilCompleted];
    float found[2] = {0, 0};
    [destination getBytes:found bytesPerRow:8 fromRegion:MTLRegionMake2D(0, 0, 2, 1) mipmapLevel:0];
    check("minimum, then maximum", fabsf(found[0] - 40 / 255.0f) < 0.0001f && fabsf(found[1] - 190 / 255.0f) < 0.0001f);
    [source release];
    [destination release];
}

int main(void) {
    @autoreleasepool {
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (!device) {
            printf("SKIP: no Metal device\n");
            return 77;
        }
        id<MTLCommandQueue> queue = [device newCommandQueue];
        testFactorizations(device, queue);
        testDefaults(device);
        testGather(device, queue);
        testMinAndMax(device, queue);
        [queue release];
        [device release];
    }
    return failures != 0;
}
#endif
