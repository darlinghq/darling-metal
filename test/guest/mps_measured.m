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

static MPSImage *image(id<MTLDevice> device, MPSImageFeatureChannelFormat format, NSUInteger size, const float *values) {
    MPSImageDescriptor *descriptor = [MPSImageDescriptor imageDescriptorWithChannelFormat:format width:size height:size
        featureChannels:1];
    descriptor.storageMode = MTLStorageModeShared;
    MPSImage *result = [[[MPSImage alloc] initWithDevice:device imageDescriptor:descriptor] autorelease];
    if (values)
        [result writeBytes:values dataLayout:MPSDataLayoutHeightxWidthxFeatureChannels imageIndex:0];
    return result;
}

static BOOL reads(MPSImage *found, const float *expected) {
    float values[16];
    [found readBytes:values dataLayout:MPSDataLayoutHeightxWidthxFeatureChannels imageIndex:0];
    BOOL same = YES;
    for (NSUInteger i = 0; i < found.width * found.height; ++i)
        same &= fabsf(values[i] - expected[i]) < 0.001f;
    return same;
}

static void testKernelDefaults(id<MTLDevice> device) {
    MPSPredicate *predicate = [[[MPSPredicate alloc] initWithDevice:device] autorelease];
    check("a new predicate is false", *(uint32_t *)predicate.predicateBuffer.contents == 0);
    MPSRayIntersector *intersector = [[[MPSRayIntersector alloc] initWithDevice:device] autorelease];
    check("ray batch advice", [intersector recommendedMinimumRayBatchSizeForRayCount:64] == 2097152);
    check("median diameters", [MPSImageMedian minKernelDiameter] == 3 && [MPSImageMedian maxKernelDiameter] == 127);
}

static void testSampling(id<MTLDevice> device, id<MTLCommandQueue> queue) {
    const float square[4] = {1, 2, 3, 4};
    const float doubled[16] = {1, 1.5f, 2, 1, 2, 2.5f, 3, 1.5f, 3, 3.5f, 4, 2, 1.5f, 1.75f, 2, 1};
    const float ramp[16] = {1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16};
    const float back[4] = {14, 18.8125f, 33.25f, 38.0625f};
    MPSImage *source = image(device, MPSImageFeatureChannelFormatFloat32, 2, square);
    MPSImage *upsampled = image(device, MPSImageFeatureChannelFormatFloat32, 4, NULL);
    MPSImage *resized = image(device, MPSImageFeatureChannelFormatFloat32, 4, NULL);
    MPSImage *single = image(device, MPSImageFeatureChannelFormatFloat32, 1, NULL);
    MPSImage *gradient = image(device, MPSImageFeatureChannelFormatFloat32, 4, ramp);
    MPSImage *smaller = image(device, MPSImageFeatureChannelFormatFloat32, 2, NULL);
    MPSCNNUpsamplingBilinear *upsample = [[[MPSCNNUpsamplingBilinear alloc] initWithDevice:device integerScaleFactorX:2
        integerScaleFactorY:2] autorelease];
    MPSCNNUpsamplingBilinearGradient *reverse = [[[MPSCNNUpsamplingBilinearGradient alloc] initWithDevice:device
        integerScaleFactorX:2 integerScaleFactorY:2] autorelease];
    MPSNNResizeBilinear *resize = [[[MPSNNResizeBilinear alloc] initWithDevice:device resizeWidth:4 resizeHeight:4
        alignCorners:NO] autorelease];
    MPSNNResizeBilinear *aligned = [[[MPSNNResizeBilinear alloc] initWithDevice:device resizeWidth:1 resizeHeight:1
        alignCorners:YES] autorelease];
    id<MTLCommandBuffer> command = [queue commandBuffer];
    [upsample encodeToCommandBuffer:command sourceImage:source destinationImage:upsampled];
    [resize encodeToCommandBuffer:command sourceImage:source destinationImage:resized];
    [aligned encodeToCommandBuffer:command sourceImage:source destinationImage:single];
    [reverse encodeToCommandBuffer:command sourceGradient:gradient sourceImage:source gradientState:nil
        destinationGradient:smaller];
    [command commit];
    [command waitUntilCompleted];
    const float zero = 0;
    check("bilinear upsampling samples x / scale with zero outside", reads(upsampled, doubled));
    check("bilinear resize samples x * source / destination", reads(resized, doubled));
    check("aligned resize to one pixel", reads(single, &zero));
    check("bilinear upsampling gradient at half pixels", reads(smaller, back));
}

static void testArithmeticDetails(id<MTLDevice> device, id<MTLCommandQueue> queue) {
    const float values[4] = {-1, 0, 1, 2};
    const float half[4] = {0.5f, 0.5f, 0.5f, 0.5f}, slopes[4] = {0.5f, 0.5f, 1, 1};
    MPSImage *source = image(device, MPSImageFeatureChannelFormatFloat32, 2, values);
    const uint16_t halfOnes[4] = {0x3c00, 0x3c00, 0x3c00, 0x3c00}; // writeBytes takes the image's own type
    MPSImage *unit = image(device, MPSImageFeatureChannelFormatFloat16, 2, (const float *)halfOnes);
    MPSImage *compared = image(device, MPSImageFeatureChannelFormatFloat32, 2, NULL);
    MPSImage *derivative = image(device, MPSImageFeatureChannelFormatFloat32, 2, NULL);
    MPSNNCompare *compare = [[[MPSNNCompare alloc] initWithDevice:device] autorelease];
    compare.comparisonType = MPSNNComparisonTypeGreaterOrEqual;
    compare.maximumValue = 0.5f;
    MPSNNNeuronDescriptor *relu = [MPSNNNeuronDescriptor cnnNeuronDescriptorWithType:MPSCNNNeuronTypeReLU a:0.5f];
    MPSCNNNeuronGradient *gradient = [[[MPSCNNNeuronGradient alloc] initWithDevice:device neuronDescriptor:relu] autorelease];
    MPSCNNAdd *add = [[[MPSCNNAdd alloc] initWithDevice:device] autorelease];
    id<MTLCommandBuffer> command = [queue commandBuffer];
    [compare encodeToCommandBuffer:command primaryImage:unit secondaryImage:unit destinationImage:compared];
    [gradient encodeToCommandBuffer:command sourceGradient:unit sourceImage:source gradientState:nil
        destinationGradient:derivative];
    MPSImage *sum = [add encodeToCommandBuffer:command primaryImage:source secondaryImage:unit];
    [command commit];
    [command waitUntilCompleted];
    check("comparison results are clamped", reads(compared, half));
    check("rectifier gradient at zero is the negative slope", reads(derivative, slopes));
    check("result takes the lowest source format", sum.featureChannelFormat == MPSImageFeatureChannelFormatFloat16);
}

static void testGuidedReconstruction(id<MTLDevice> device, id<MTLCommandQueue> queue) {
    float zero[64] = {0}, b[16], found[64];
    for (int i = 0; i < 16; ++i)
        b[i] = i;
    const float expected[8] = {2.5f, 2.75f, 3, 3.5f, 4, 4.25f, 4.5f, 4.5f};
    MTLTextureDescriptor *descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA32Float
        width:4 height:4 mipmapped:NO];
    descriptor.storageMode = MTLStorageModeShared;
    descriptor.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
    id<MTLTexture> a = [[device newTextureWithDescriptor:descriptor] autorelease];
    [a replaceRegion:MTLRegionMake2D(0, 0, 4, 4) mipmapLevel:0 withBytes:zero bytesPerRow:64];
    descriptor.pixelFormat = MTLPixelFormatR32Float;
    id<MTLTexture> offsets = [[device newTextureWithDescriptor:descriptor] autorelease];
    [offsets replaceRegion:MTLRegionMake2D(0, 0, 4, 4) mipmapLevel:0 withBytes:b bytesPerRow:16];
    descriptor.width = descriptor.height = 8;
    id<MTLTexture> guide = [[device newTextureWithDescriptor:descriptor] autorelease];
    id<MTLTexture> result = [[device newTextureWithDescriptor:descriptor] autorelease];
    [guide replaceRegion:MTLRegionMake2D(0, 0, 8, 8) mipmapLevel:0 withBytes:zero bytesPerRow:32];
    MPSImageGuidedFilter *filter = [[[MPSImageGuidedFilter alloc] initWithDevice:device kernelDiameter:3] autorelease];
    id<MTLCommandBuffer> command = [queue commandBuffer];
    [filter encodeReconstructionToCommandBuffer:command guidanceTexture:guide coefficientsTextureA:a
        coefficientsTextureB:offsets destinationTexture:result];
    [command commit];
    [command waitUntilCompleted];
    [result getBytes:found bytesPerRow:32 fromRegion:MTLRegionMake2D(0, 0, 8, 8) mipmapLevel:0];
    BOOL same = YES;
    for (int i = 0; i < 8; ++i)
        same &= fabsf(found[i] - expected[i]) < 0.001f;
    check("guided reconstruction averages and samples the coefficients", same);
}

static void testRayEnds(id<MTLDevice> device, id<MTLCommandQueue> queue) {
    const vector_float3 vertices[] = {{0, 0, 2}, {2, 0, 2}, {0, 2, 2}};
    MPSTriangleAccelerationStructure *triangle = [[[MPSTriangleAccelerationStructure alloc] initWithDevice:device] autorelease];
    triangle.vertexBuffer = [[device newBufferWithBytes:vertices length:sizeof(vertices)
        options:MTLResourceStorageModeShared] autorelease];
    triangle.triangleCount = 1;
    [triangle rebuild];
    MPSRayIntersector *intersector = [[[MPSRayIntersector alloc] initWithDevice:device] autorelease];
    intersector.rayDataType = MPSRayDataTypeOriginMinDistanceDirectionMaxDistance;
    intersector.intersectionDataType = MPSIntersectionDataTypeDistance;
    const MPSRayOriginMinDistanceDirectionMaxDistance rays[2] = {
        {{0.5f, 0.5f, 3}, 1, {0, 0, -1}, 10}, {{0.5f, 0.5f, 3}, 0, {0, 0, -1}, 1}};
    id<MTLBuffer> in = [[device newBufferWithBytes:rays length:sizeof(rays) options:MTLResourceStorageModeShared] autorelease];
    id<MTLBuffer> out = [[device newBufferWithLength:8 options:MTLResourceStorageModeShared] autorelease];
    id<MTLCommandBuffer> command = [queue commandBuffer];
    [intersector encodeIntersectionToCommandBuffer:command intersectionType:MPSIntersectionTypeNearest rayBuffer:in
        rayBufferOffset:0 intersectionBuffer:out intersectionBufferOffset:0 rayCount:2 accelerationStructure:triangle];
    [command commit];
    [command waitUntilCompleted];
    const float *distance = out.contents;
    check("a hit at the minimum distance counts, one at the maximum does not", distance[0] == 1 && distance[1] < 0);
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
        testKernelDefaults(device);
        testSampling(device, queue);
        testArithmeticDetails(device, queue);
        testRayEnds(device, queue);
        testGuidedReconstruction(device, queue);
        [queue release];
        [device release];
    }
    return failures != 0;
}
#endif
