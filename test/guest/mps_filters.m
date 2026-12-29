// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#include <math.h>
#include <float.h>
#include <objc/runtime.h>
#include <stdio.h>
#include <stdlib.h>

// AssertMacros.h, which Foundation brings in, has a macro of this name
#undef check

static unsigned failures;

static void check(const char *test, BOOL passed) {
    printf("%s %s\n", passed ? "PASS" : "FAIL", test);
    failures += !passed;
}

static id<MTLTexture> texture(id<MTLDevice> device, NSUInteger width, NSUInteger height, BOOL mipmapped) {
    MTLTextureDescriptor *descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatR32Float
                                      width:width height:height mipmapped:mipmapped];
    descriptor.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite | MTLTextureUsagePixelFormatView;
    descriptor.storageMode = MTLStorageModeShared;
    return [[device newTextureWithDescriptor:descriptor] autorelease];
}

static id<MTLTexture> unormTexture(id<MTLDevice> device, NSUInteger width, NSUInteger height, const uint8_t *pixels) {
    MTLTextureDescriptor *descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatR8Unorm
                                      width:width height:height mipmapped:NO];
    descriptor.usage = MTLTextureUsageShaderRead;
    descriptor.storageMode = MTLStorageModeShared;
    id<MTLTexture> texture = [[device newTextureWithDescriptor:descriptor] autorelease];
    [texture replaceRegion:MTLRegionMake2D(0, 0, width, height) mipmapLevel:0 withBytes:pixels bytesPerRow:width];
    return texture;
}

static void writeImage(id<MTLTexture> texture, const float *pixels) {
    [texture replaceRegion:MTLRegionMake2D(0, 0, texture.width, texture.height) mipmapLevel:0
                   withBytes:pixels bytesPerRow:texture.width * sizeof(float)];
}

static float readPixel(id<MTLTexture> texture, NSUInteger x, NSUInteger y, NSUInteger level) {
    float pixel = -INFINITY;
    [texture getBytes:&pixel bytesPerRow:sizeof(pixel) fromRegion:MTLRegionMake2D(x, y, 1, 1) mipmapLevel:level];
    return pixel;
}

static void complete(id<MTLCommandBuffer> commandBuffer) {
    [commandBuffer commit];
    [commandBuffer waitUntilCompleted];
    check("command buffer completed", commandBuffer.status == MTLCommandBufferStatusCompleted);
}

static void testUnary(id<MTLDevice> device, id<MTLCommandQueue> queue) {
    id<MTLTexture> source = texture(device, 3, 3, NO);
    const float pixels[] = {1, 2, 3, 4, 5, 6, 7, 8, 9};
    writeImage(source, pixels);
    const float taps[] = {0, 0, 0, 0, 2, 0, 0, 0, 0};
    MPSImageConvolution *convolution = [[[MPSImageConvolution alloc] initWithDevice:device kernelWidth:3
                                                                     kernelHeight:3 weights:taps] autorelease];
    convolution.bias = 1;
    MPSImageLaplacian *laplacian = [[[MPSImageLaplacian alloc] initWithDevice:device] autorelease];
    MPSImageAreaMin *minimum = [[[MPSImageAreaMin alloc] initWithDevice:device kernelWidth:3 kernelHeight:3] autorelease];
    const float flat[] = {0, 0, 0};
    MPSImageDilate *dilate = [[[MPSImageDilate alloc] initWithDevice:device kernelWidth:3 kernelHeight:1 values:flat] autorelease];
    MPSImageErode *erode = [[[MPSImageErode alloc] initWithDevice:device kernelWidth:3 kernelHeight:1 values:flat] autorelease];
    MPSImageMedian *median = [[[MPSImageMedian alloc] initWithDevice:device kernelDiameter:3] autorelease];
    MPSImageThresholdBinary *threshold = [[[MPSImageThresholdBinary alloc] initWithDevice:device thresholdValue:4
                                                 maximumValue:2 linearGrayColorTransform:NULL] autorelease];
    MPSImageIntegral *integral = [[[MPSImageIntegral alloc] initWithDevice:device] autorelease];
    MPSImageIntegralOfSquares *squared = [[[MPSImageIntegralOfSquares alloc] initWithDevice:device] autorelease];
    MPSImageTranspose *transpose = [[[MPSImageTranspose alloc] initWithDevice:device] autorelease];
    MPSImageSobel *sobel = [[[MPSImageSobel alloc] initWithDevice:device] autorelease];
    MPSImageCanny *canny = [[[MPSImageCanny alloc] initWithDevice:device] autorelease];
    MPSUnaryImageKernel *filters[] = {convolution, laplacian, minimum, dilate, erode, median, threshold, integral, squared,
                                      transpose, sobel, canny};
    const char *names[] = {"convolution bias", "Laplacian of a ramp", "area minimum", "dilation", "erosion", "median",
                           "binary threshold", "integral", "squared integral", "transpose", "Sobel", "Canny"};
    const float expected[] = {11, 0, 1, 6, 4, 5.0f / 255.0f, 2, 1, 1, 2, sqrtf(640), 0};
    const NSUInteger x[] = {1, 1, 1, 1, 1, 1, 1, 1, 1, 0, 1, 1};
    const NSUInteger y[] = {1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1};
    for (NSUInteger i = 0; i < sizeof(filters) / sizeof(*filters); i++) {
        id<MTLTexture> destination = texture(device, 3, 3, NO);
        id<MTLCommandBuffer> command = [queue commandBuffer];
        id<MTLTexture> input = source;
        if (filters[i] == median) {
            const uint8_t values[] = {1, 2, 3, 4, 5, 6, 7, 8, 9};
            input = unormTexture(device, 3, 3, values);
        }
        if (filters[i] == canny) {
            input = texture(device, 3, 3, NO);
            const float empty[9] = {0};
            writeImage(input, empty);
        }
        [filters[i] encodeToCommandBuffer:command sourceTexture:input destinationTexture:destination];
        complete(command);
        check(names[i], fabsf(readPixel(destination, x[i], y[i], 0) - expected[i]) < 0.0001f);
    }

    MPSImageEuclideanDistanceTransform *distance = [[[MPSImageEuclideanDistanceTransform alloc] initWithDevice:device] autorelease];
    const float mask[] = {0, 0, 0, 0, 1, 0, 0, 0, 0};
    writeImage(source, mask);
    id<MTLTexture> destination = texture(device, 3, 3, NO);
    id<MTLCommandBuffer> command = [queue commandBuffer];
    [distance encodeToCommandBuffer:command sourceTexture:source destinationTexture:destination];
    complete(command);
    check("distance from the corner to a feature", fabsf(readPixel(destination, 0, 0, 0) - sqrtf(2)) < 0.0001f);

    check("Canny documented defaults", fabsf(canny.sigma - sqrtf(2.0f)) < 0.0001f &&
          canny.lowThreshold == 0.2f && canny.highThreshold == 0.4f && !canny.useFastMode);
    const float *gray = threshold.transform;
    check("threshold BT.601 defaults", gray[0] == 0.299f && gray[1] == 0.587f && gray[2] == 0.114f);
    check("distance default radius", distance.searchLimitRadius == FLT_MAX);
    // Measured on macOS 27.3, arm64.
    check("guided filter epsilon starts at 0",
          [[[MPSImageGuidedFilter alloc] initWithDevice:device kernelDiameter:5] autorelease].epsilon == 0);
    check("Gaussian pyramid edge mode starts as Zero",
          [[[MPSImageGaussianPyramid alloc] initWithDevice:device] autorelease].edgeMode == MPSImageEdgeModeZero);
    distance.searchLimitRadius = 1.0f;
    command = [queue commandBuffer];
    [distance encodeToCommandBuffer:command sourceTexture:source destinationTexture:destination];
    complete(command);
    check("distance beyond radius", readPixel(destination, 0, 0, 0) > 1.0f);

    id<MTLTexture> original = [source retain];
    convolution.clipRect = MTLRegionMake2D(1, 1, 1, 1);
    convolution.offset = (MPSOffset){1, 1, 0};
    convolution.options = MPSKernelOptionsAllowReducedPrecision;
    convolution.label = @"clipped convolution";
    MPSImageConvolution *copy = [[convolution copyWithZone:NULL device:device] autorelease];
    check("copy preserves convolution parameters and metadata", copy.bias == 1 && copy.options == convolution.options &&
          copy.offset.x == 1 && copy.clipRect.origin.x == 1 && [copy.label isEqualToString:convolution.label]);
    command = [queue commandBuffer];
    BOOL succeeded = [copy encodeToCommandBuffer:command inPlaceTexture:&original
                          fallbackCopyAllocator:^id<MTLTexture>(MPSKernel *kernel, id<MTLCommandBuffer> buffer, id<MTLTexture> input) {
        return [texture(device, input.width, input.height, NO) retain];
    }];
    complete(command);
    check("in-place fallback replaces the texture and uses the offset", succeeded && original != source &&
          readPixel(original, 1, 1, 0) == 3);
    [original release];

    NSError *error = nil;
    NSData *archive = [NSKeyedArchiver archivedDataWithRootObject:convolution requiringSecureCoding:YES error:&error];
    MPSImageConvolution *decoded = archive ? [NSKeyedUnarchiver unarchivedObjectOfClass:[MPSImageConvolution class]
                                                                             fromData:archive error:&error] : nil;
    check("secure coding preserves the kernel dimensions, bias and label", decoded && decoded.kernelWidth == 3 &&
          decoded.kernelHeight == 3 && decoded.bias == 1 && [decoded.label isEqualToString:convolution.label]);
}

static void testBinaryAndStatistics(id<MTLDevice> device, id<MTLCommandQueue> queue) {
    id<MTLTexture> source = texture(device, 3, 3, NO), secondary = texture(device, 3, 3, NO);
    id<MTLTexture> output = texture(device, 3, 3, NO);
    const float ramp[] = {1, 2, 3, 4, 5, 6, 7, 8, 9};
    const float twos[] = {2, 2, 2, 2, 2, 2, 2, 2, 2};
    writeImage(source, ramp);
    writeImage(secondary, twos);
    Class arithmetic[] = {[MPSImageAdd class], [MPSImageSubtract class], [MPSImageMultiply class], [MPSImageDivide class]};
    const float answers[] = {8, 6, 7, 7};
    for (NSUInteger i = 0; i < sizeof(arithmetic) / sizeof(*arithmetic); i++) {
        MPSImageArithmetic *kernel = [[[arithmetic[i] alloc] initWithDevice:device] autorelease];
        kernel.primaryScale = 1.2f;
        kernel.secondaryScale = 0.5f;
        kernel.bias = 1;
        id<MTLCommandBuffer> command = [queue commandBuffer];
        [kernel encodeToCommandBuffer:command primaryTexture:source secondaryTexture:secondary destinationTexture:output];
        complete(command);
        check(class_getName(arithmetic[i]), fabsf(readPixel(output, 1, 1, 0) - answers[i]) < 0.0001f);
    }

    MPSImageReduceColumnSum *columns = [[[MPSImageReduceColumnSum alloc] initWithDevice:device] autorelease];
    MPSImageReduceRowMean *rows = [[[MPSImageReduceRowMean alloc] initWithDevice:device] autorelease];
    MPSImageStatisticsMeanAndVariance *statistics = [[[MPSImageStatisticsMeanAndVariance alloc] initWithDevice:device] autorelease];
    id<MTLTexture> column = texture(device, 3, 1, NO), row = texture(device, 1, 3, NO), stats = texture(device, 2, 1, NO);
    id<MTLCommandBuffer> command = [queue commandBuffer];
    [columns encodeToCommandBuffer:command sourceTexture:source destinationTexture:column];
    [rows encodeToCommandBuffer:command sourceTexture:source destinationTexture:row];
    [statistics encodeToCommandBuffer:command sourceTexture:source destinationTexture:stats];
    complete(command);
    check("column sum", readPixel(column, 1, 0, 0) == 15);
    check("row mean", readPixel(row, 0, 2, 0) == 8);
    check("mean and population variance", readPixel(stats, 0, 0, 0) == 5 && fabsf(readPixel(stats, 1, 0, 0) - 60.0f / 9) < 0.0001f);
}

// The edge pictures that macOS 27.3 (arm64) gives for a 12 x 12 image with clamped edges.
static void testCannyMeasured(id<MTLDevice> device, id<MTLCommandQueue> queue) {
    static const char *const names[] = {"Canny step without blur", "Canny square without blur", "Canny square with blur"};
    static const char *const expected[3][12] = {
        {"............", "............", "............", "............", "............", "############",
         "############", "............", "............", "............", "............", "............"},
        {"............", "............", "....####....", "...######...", "..##....##..", "..##....##..",
         "..##....##..", "..##....##..", "...######...", "....####....", "............", "............"},
        {"............", "............", "............", "...######...", "...#....#...", "...#....#...",
         "...#....#...", "...#....#...", "...######...", "............", "............", "............"}};
    const float transform[3] = {0.299f, 0.587f, 0.114f};
    for (int i = 0; i < 3; ++i) {
        float pixels[144], found[144];
        for (int y = 0; y < 12; ++y)
            for (int x = 0; x < 12; ++x)
                pixels[y * 12 + x] = i == 0 ? y >= 6 : (x >= 3 && x < 9 && y >= 3 && y < 9);
        id<MTLTexture> source = texture(device, 12, 12, NO), destination = texture(device, 12, 12, NO);
        writeImage(source, pixels);
        MPSImageCanny *canny = i < 2 ?
            [[[MPSImageCanny alloc] initWithDevice:device linearToGrayScaleTransform:transform sigma:0] autorelease] :
            [[[MPSImageCanny alloc] initWithDevice:device] autorelease];
        canny.edgeMode = MPSImageEdgeModeClamp;
        id<MTLCommandBuffer> command = [queue commandBuffer];
        [canny encodeToCommandBuffer:command sourceTexture:source destinationTexture:destination];
        complete(command);
        [destination getBytes:found bytesPerRow:48 fromRegion:MTLRegionMake2D(0, 0, 12, 12) mipmapLevel:0];
        BOOL same = YES;
        for (int y = 0; y < 12; ++y)
            for (int x = 0; x < 12; ++x)
                same &= found[y * 12 + x] == (expected[i][y][x] == '#');
        check(names[i], same);
    }
}

static void testArrayCopy(id<MTLDevice> device, id<MTLCommandQueue> queue) {
    MPSImageDescriptor *descriptor = [MPSImageDescriptor imageDescriptorWithChannelFormat:MPSImageFeatureChannelFormatFloat32
        width:3 height:3 featureChannels:5 numberOfImages:2 usage:MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite];
    MPSImage *image = [[[MPSImage alloc] initWithDevice:device imageDescriptor:descriptor] autorelease];
    MPSImage *result = [[[MPSImage alloc] initWithDevice:device imageDescriptor:descriptor] autorelease];
    float imageBits[45];
    for (NSUInteger i = 0; i < 45; i++) imageBits[i] = (float)i;
    [image writeBytes:imageBits dataLayout:MPSDataLayoutHeightxWidthxFeatureChannels imageIndex:0];
    for (NSUInteger i = 0; i < 45; i++) imageBits[i] = (float)i + 100;
    [image writeBytes:imageBits dataLayout:MPSDataLayoutHeightxWidthxFeatureChannels imageIndex:1];
    MPSImageTranspose *transpose = [[[MPSImageTranspose alloc] initWithDevice:device] autorelease];
    MPSImageCopyToMatrix *toMatrix = [[[MPSImageCopyToMatrix alloc] initWithDevice:device
                                                                  dataLayout:MPSDataLayoutHeightxWidthxFeatureChannels] autorelease];
    MPSMatrixCopyToImage *toImage = [[[MPSMatrixCopyToImage alloc] initWithDevice:device
                                                                 dataLayout:MPSDataLayoutHeightxWidthxFeatureChannels] autorelease];
    MPSMatrixDescriptor *matrixDescriptor = [MPSMatrixDescriptor matrixDescriptorWithRows:3 columns:48 rowBytes:192
                                                                                 dataType:MPSDataTypeFloat32];
    MPSMatrix *matrix = [[[MPSMatrix alloc] initWithDevice:device descriptor:matrixDescriptor] autorelease];
    MPSImage *restored = [[[MPSImage alloc] initWithDevice:device imageDescriptor:descriptor] autorelease];
    toMatrix.destinationMatrixOrigin = MTLOriginMake(1, 2, 0);
    toImage.sourceMatrixOrigin = toMatrix.destinationMatrixOrigin;
    float *matrixPixels = matrix.data.contents;
    for (NSUInteger i = 0; i < 3 * 48; i++) matrixPixels[i] = -1;
    id<MTLCommandBuffer> command = [queue commandBuffer];
    [transpose encodeToCommandBuffer:command sourceImage:image destinationImage:result];
    [toMatrix encodeBatchToCommandBuffer:command sourceImages:result.batchRepresentation destinationMatrix:matrix];
    [toImage encodeBatchToCommandBuffer:command sourceMatrix:matrix destinationImages:restored.batchRepresentation];
    complete(command);
    [restored readBytes:imageBits dataLayout:MPSDataLayoutHeightxWidthxFeatureChannels imageIndex:1];
    check("MPSImage array planes and matrix copies", imageBits[(2 * 3 + 1) * 5 + 4] == 129);
    check("matrix copy x selects the starting row", matrixPixels[2] == -1 && matrixPixels[48 + 2] == 0 &&
          matrixPixels[2 * 48 + 2] == 100);
}

static void testBufferFiltersAndPyramids(id<MTLDevice> device, id<MTLCommandQueue> queue) {
    id<MTLTexture> source = texture(device, 3, 3, YES), dest = texture(device, 3, 3, NO);
    const float pixels[] = {0.0f, 0.125f, 0.25f, 0.375f, 0.5f, 0.625f, 0.75f, 0.875f, 1.0f};
    writeImage(source, pixels);
    const MPSImageHistogramInfo info = {4, NO, {0, 0, 0, 0}, {1, 1, 1, 1}};
    MPSImageHistogram *histogram = [[[MPSImageHistogram alloc] initWithDevice:device histogramInfo:&info] autorelease];
    MPSImageHistogramEqualization *equalize = [[[MPSImageHistogramEqualization alloc] initWithDevice:device histogramInfo:&info] autorelease];
    id<MTLBuffer> bins = [[device newBufferWithLength:16 options:MTLResourceStorageModeShared] autorelease];

    const MPSImageKeypointRangeInfo infoKeypoints = {2, 0.5f};
    MPSImageFindKeypoints *keypoints = [[[MPSImageFindKeypoints alloc] initWithDevice:device info:&infoKeypoints] autorelease];
    id<MTLBuffer> count = [[device newBufferWithLength:4 options:MTLResourceStorageModeShared] autorelease];
    id<MTLBuffer> data = [[device newBufferWithLength:2 * sizeof(MPSImageKeypointData) options:MTLResourceStorageModeShared] autorelease];
    const uint8_t keypointPixels[] = {0, 32, 64, 96, 128, 159, 191, 223, 255};
    id<MTLTexture> keypointSource = unormTexture(device, 3, 3, keypointPixels);
    const MTLRegion clip = MTLRegionMake2D(0, 0, 3, 3);
    id<MTLCommandBuffer> command = [queue commandBuffer];
    [histogram encodeToCommandBuffer:command sourceTexture:source histogram:bins histogramOffset:0];
    [equalize encodeTransformToCommandBuffer:command sourceTexture:source histogram:bins histogramOffset:0];
    [equalize encodeToCommandBuffer:command sourceTexture:source destinationTexture:dest];
    [keypoints encodeToCommandBuffer:command sourceTexture:keypointSource regions:&clip numberOfRegions:1
                  keypointCountBuffer:count keypointCountBufferOffset:0 keypointDataBuffer:data keypointDataBufferOffset:0];
    complete(command);
    const uint32_t *frequency = bins.contents;
    check("histogram counts", frequency[0] == 2 && frequency[1] == 2 && frequency[2] == 2 && frequency[3] == 3);
    check("histogram equalization", fabsf(readPixel(dest, 1, 1, 0) - 6.0f / 9) < 0.0001f);
    const uint32_t *found = count.contents;
    const MPSImageKeypointData *points = data.contents;
    // Measured on macOS 27.3, arm64: the first ones in scan order, with values from 0 to 255.
    check("keypoints in scan order with 8-bit values", *found == 2 &&
          points[0].keypointCoordinate.x == 1 && points[0].keypointCoordinate.y == 1 && points[0].keypointColorValue == 128 &&
          points[1].keypointCoordinate.x == 2 && points[1].keypointCoordinate.y == 1 && points[1].keypointColorValue == 159);

    id<MTLTexture> minmax = texture(device, 2, 1, NO);
    const float range[] = {0.25f, 0.75f};
    writeImage(minmax, range);
    MPSImageNormalizedHistogram *normalized = [[[MPSImageNormalizedHistogram alloc] initWithDevice:device histogramInfo:&info] autorelease];
    MPSImageHistogramSpecification *specify = [[[MPSImageHistogramSpecification alloc] initWithDevice:device histogramInfo:&info] autorelease];
    id<MTLBuffer> desired = [[device newBufferWithLength:16 options:MTLResourceStorageModeShared] autorelease];
    uint32_t *target = desired.contents;
    target[0] = 9;
    target[1] = target[2] = target[3] = 0;
    command = [queue commandBuffer];
    [normalized encodeToCommandBuffer:command sourceTexture:source minmaxTexture:minmax histogram:bins histogramOffset:0];
    [specify encodeTransformToCommandBuffer:command sourceTexture:source sourceHistogram:bins sourceHistogramOffset:0
                            desiredHistogram:desired desiredHistogramOffset:0];
    [specify encodeToCommandBuffer:command sourceTexture:source destinationTexture:dest];
    complete(command);
    check("normalized histogram writes its range", readPixel(minmax, 0, 0, 0) == 0 && readPixel(minmax, 1, 0, 0) == 1);
    check("normalized histogram counts", frequency[0] == 2 && frequency[1] == 2 &&
          frequency[2] == 2 && frequency[3] == 3);
    vector_float4 threshold = histogram.minPixelThresholdValue;
    check("histogram threshold defaults to zero", threshold[0] == 0 && threshold[1] == 0 && threshold[2] == 0 && threshold[3] == 0);
    check("histogram specification maps to the requested range of bins", readPixel(dest, 1, 1, 0) == 0);

    MPSImageGaussianPyramid *gaussian = [[[MPSImageGaussianPyramid alloc] initWithDevice:device] autorelease];
    MPSImageLaplacianPyramidSubtract *subtract = [[[MPSImageLaplacianPyramidSubtract alloc] initWithDevice:device] autorelease];
    MPSImageLaplacianPyramidAdd *add = [[[MPSImageLaplacianPyramidAdd alloc] initWithDevice:device] autorelease];
    id<MTLTexture> pyramid = texture(device, 3, 3, YES), reconstruction = texture(device, 3, 3, YES);
    float marker = 0.125f;
    [pyramid replaceRegion:MTLRegionMake2D(0, 0, 1, 1) mipmapLevel:1 withBytes:&marker bytesPerRow:sizeof(marker)];
    command = [queue commandBuffer];
    BOOL generated = [gaussian encodeToCommandBuffer:command inPlaceTexture:&source fallbackCopyAllocator:nil];
    BOOL inPlaceSubtract = [subtract encodeToCommandBuffer:command inPlaceTexture:&source fallbackCopyAllocator:nil];
    [subtract encodeToCommandBuffer:command sourceTexture:source destinationTexture:pyramid];
    complete(command);
    check("Laplacian subtraction leaves the coarsest mip alone", generated && !inPlaceSubtract && readPixel(pyramid, 0, 0, 1) == marker);
    float top = readPixel(source, 0, 0, 1);
    [pyramid replaceRegion:MTLRegionMake2D(0, 0, 1, 1) mipmapLevel:1 withBytes:&top bytesPerRow:sizeof(top)];
    command = [queue commandBuffer];
    [add encodeToCommandBuffer:command sourceTexture:pyramid destinationTexture:reconstruction];
    complete(command);
    check("Laplacian reconstruction", fabsf(readPixel(reconstruction, 2, 2, 0) - 1) < 0.0001f);

    MPSImageEDLines *defaults = [[[MPSImageEDLines alloc] initWithDevice:device] autorelease];
    check("EDLines documented defaults", defaults.gaussianSigma == 2.0f && defaults.minLineLength == 32 &&
          defaults.maxLines == 256 && defaults.detailRatio == 32 && defaults.gradientThreshold == 0.2f &&
          defaults.lineErrorThreshold == 0.05f && defaults.mergeLocalityThreshold == 0.0025f);
    MPSImageEDLines *lines = [[[MPSImageEDLines alloc] initWithDevice:device gaussianSigma:1.0f minLineLength:14
                                       maxLines:10 detailRatio:2 gradientThreshold:0.18f lineErrorThreshold:0.9f
                       mergeLocalityThreshold:0.05f] autorelease];
    MPSImageEDLines *copy = [[lines copy] autorelease];
    check("EDLines copy", copy.gaussianSigma == 1.0f && copy.minLineLength == 14 && copy.maxLines == 10);
    enum { side = 96 };
    float step[side * side];
    for (NSUInteger y = 0; y < side; y++) {
        for (NSUInteger x = 0; x < side; x++) step[y * side + x] = x >= 48;
    }
    id<MTLTexture> lineImage = texture(device, side, side, NO), map = texture(device, side, side, NO);
    writeImage(lineImage, step);
    id<MTLBuffer> endpoints = [[device newBufferWithLength:32 + 4 + 8 * lines.maxLines options:MTLResourceStorageModeShared] autorelease];
    uint32_t *words = endpoints.contents;
    words[7] = UINT32_MAX;
    command = [queue commandBuffer];
    [lines encodeToCommandBuffer:command sourceTexture:lineImage destinationTexture:map endpointBuffer:endpoints endpointOffset:32];
    complete(command);
    const uint16_t *coordinates = (const uint16_t *)(words + 9);
    check("EDLines count and endpoint components", words[7] == UINT32_MAX && words[8] == 1 &&
          abs((int)coordinates[0] - 48) <= 2 && abs((int)coordinates[2] - 48) <= 2 &&
          abs((int)coordinates[1] - (int)coordinates[3]) >= side - 4);
    check("EDLines optional edge-drawing map", readPixel(map, 47, 35, 0) == 1 || readPixel(map, 48, 35, 0) == 1);
}

int main(void) {
    @autoreleasepool {
        id<MTLDevice> device = [MTLCreateSystemDefaultDevice() autorelease];
        if (!device || !MPSSupportsMTLDevice(device)) {
            fprintf(stderr, "SKIP: MPS requires a supported Metal device\n");
            return 77;
        }
        id<MTLCommandQueue> queue = [[device newCommandQueue] autorelease];
        testUnary(device, queue);
        testBinaryAndStatistics(device, queue);
        testArrayCopy(device, queue);
        testCannyMeasured(device, queue);
        testBufferFiltersAndPyramids(device, queue);
    }
    return failures != 0;
}
