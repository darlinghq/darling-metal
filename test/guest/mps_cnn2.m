// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

// AssertMacros.h, which Foundation brings in, has a macro of this name
#undef check

static void check(BOOL condition, const char *message) {
    if (!condition) {
        fprintf(stderr, "FAIL %s\n", message);
        exit(1);
    }
}

static void near(float result, float expected, const char *message) {
    check(fabsf(result - expected) < 0.0002f, message);
}

static MPSImage *image(id<MTLDevice> device, NSUInteger width, NSUInteger height, NSUInteger channels, const float *values) {
    MPSImageDescriptor *descriptor = [MPSImageDescriptor imageDescriptorWithChannelFormat:MPSImageFeatureChannelFormatFloat32
        width:width height:height featureChannels:channels];
    descriptor.storageMode = MTLStorageModeShared;
    MPSImage *result = [[[MPSImage alloc] initWithDevice:device imageDescriptor:descriptor] autorelease];
    if (values) [result writeBytes:values dataLayout:MPSDataLayoutHeightxWidthxFeatureChannels imageIndex:0];
    return result;
}

static void finish(id<MTLCommandBuffer> cb) {
    [cb commit];
    [cb waitUntilCompleted];
    check(cb.status == MTLCommandBufferStatusCompleted, "Metal command buffer completed");
}

static void synchronize(NSArray<MPSImage *> *images, id<MTLCommandBuffer> cb) {
    for (MPSImage *image in images) [image synchronizeOnCommandBuffer:cb];
}

static float readPixel(MPSImage *im, NSUInteger index) {
    float *result = calloc(im.width * im.height * im.featureChannels, sizeof(float));
    check(result != NULL, "readback storage");
    [im readBytes:result dataLayout:MPSDataLayoutHeightxWidthxFeatureChannels imageIndex:0];
    float value = result[index];
    free(result);
    return value;
}

static void pixel(MPSImage *im, NSUInteger index, float expected, const char *message) {
    near(readPixel(im, index), expected, message);
}

static void testArithmetic(id<MTLDevice> device, id<MTLCommandQueue> queue) {
    const float a[] = {2, 4, 6}, b[] = {3}, g[] = {1, 1, 1};
    MPSImage *primary = image(device, 3, 1, 1, a), *secondary = image(device, 1, 1, 1, b);
    MPSImage *incoming = image(device, 3, 1, 1, g), *scalar = image(device, 1, 1, 1, NULL);
    MPSCNNMultiply *multiply = [[[MPSCNNMultiply alloc] initWithDevice:device] autorelease];
    multiply.secondaryStrideInPixelsX = 0;
    multiply.maximumValue = 15;
    multiply.destinationImageAllocator = [MPSImage defaultAllocator];
    NSError *error = nil;
    MPSCNNMultiply *copy = [[multiply copyWithZone:NULL device:device] autorelease];
    check(copy.secondaryStrideInPixelsX == 0 && copy.maximumValue == 15, "arithmetic copy retains broadcast and clamp");
    NSData *archive = [NSKeyedArchiver archivedDataWithRootObject:multiply requiringSecureCoding:YES error:&error];
    MPSCNNMultiply *decoded = [MPSKeyedUnarchiver unarchivedObjectOfClass:[MPSCNNMultiply class]
        fromData:archive device:device error:&error];
    check(decoded && !error && decoded.secondaryStrideInPixelsX == 0 && decoded.maximumValue == 15,
        "secure arithmetic archive retains broadcast and clamp");
    check([(id)decoded.destinationImageAllocator isMemberOfClass:[(id)[MPSImage defaultAllocator] class]],
        "secure archive retains the image allocator");
    MPSNNPad *custom = [[[MPSNNPad alloc] initWithDevice:device paddingSizeBefore:(MPSImageCoordinate){1, 0, 0}
        paddingSizeAfter:(MPSImageCoordinate){1, 0, 0}] autorelease];
    custom.padding = [MPSNNDefaultPadding paddingForTensorflowAveragePooling];
    archive = [NSKeyedArchiver archivedDataWithRootObject:custom requiringSecureCoding:YES error:&error];
    MPSNNPad *restored = [MPSKeyedUnarchiver unarchivedObjectOfClass:[MPSNNPad class] fromData:archive device:device error:&error];
    check(restored && [(MPSNNDefaultPadding *)restored.padding paddingMethod] == [custom.padding paddingMethod],
        "secure archive retains a custom default padding");
    MPSCNNMultiplyGradient *backward = [[[MPSCNNMultiplyGradient alloc] initWithDevice:device isSecondarySourceFilter:YES] autorelease];
    id<MTLCommandBuffer> cb = [queue commandBuffer];
    MPSState *state = nil;
    MPSImage *destination = [multiply encodeToCommandBuffer:cb primaryImage:primary secondaryImage:secondary
        destinationState:&state destinationStateIsTemporary:YES];
    [backward encodeToCommandBuffer:cb sourceGradient:incoming sourceImage:primary gradientState:state destinationGradient:scalar];
    check(state.readCount == 0, "arithmetic gradient consumes its temporary state");
    MPSNNCompare *equal = [[[MPSNNCompare alloc] initWithDevice:device] autorelease];
    equal.destinationImageAllocator = [MPSImage defaultAllocator];
    equal.secondaryStrideInPixelsX = 0;
    equal.threshold = 1;
    MPSImage *comparison = [equal encodeToCommandBuffer:cb primaryImage:primary secondaryImage:secondary];
    synchronize(@[destination, comparison], cb);
    finish(cb);
    pixel(destination, 2, 15, "clamped product");
    pixel(scalar, 0, 6, "broadcast multiplication gradient");
    pixel(comparison, 1, 1, "comparison tolerance");
    pixel(comparison, 2, 0, "comparison rejects distant values");
}

static void testSoftMaxAndReduce(id<MTLDevice> device, id<MTLCommandQueue> queue) {
    const float a[] = {1, 2, 4, 5, 6, 7};
    MPSImage *source = image(device, 3, 1, 2, a);
    MPSCNNSoftMax *softmax = [[[MPSCNNSoftMax alloc] initWithDevice:device] autorelease];
    MPSNNReduceRowSum *sum = [[[MPSNNReduceRowSum alloc] initWithDevice:device] autorelease];
    MPSNNReduceFeatureChannelsArgumentMax *index = [[[MPSNNReduceFeatureChannelsArgumentMax alloc] initWithDevice:device] autorelease];
    softmax.destinationImageAllocator = [MPSImage defaultAllocator];
    sum.destinationImageAllocator = [MPSImage defaultAllocator];
    index.destinationImageAllocator = [MPSImage defaultAllocator];
    id<MTLCommandBuffer> cb = [queue commandBuffer];
    MPSImage *normalized = [softmax encodeToCommandBuffer:cb sourceImage:source];
    MPSImage *reduced = [sum encodeToCommandBuffer:cb sourceImage:source];
    MPSImage *maxIndex = [index encodeToCommandBuffer:cb sourceImage:source];
    MPSNNLocalCorrelation *correlation = [[[MPSNNLocalCorrelation alloc] initWithDevice:device
        windowInX:1 windowInY:0 strideInX:1 strideInY:1] autorelease];
    correlation.destinationImageAllocator = [MPSImage defaultAllocator];
    MPSImage *corr = [correlation encodeToCommandBuffer:cb primaryImage:source secondaryImage:source];
    synchronize(@[normalized, reduced, maxIndex, corr], cb);
    finish(cb);
    pixel(normalized, 0, 1.0f / (1.0f + expf(1.0f)), "feature-channel softmax");
    pixel(reduced, 1, 14, "row sum");
    pixel(maxIndex, 0, 1, "maximum channel index");
    pixel(corr, 1, 5, "centered correlation");
}

static void testDropout(id<MTLDevice> device, id<MTLCommandQueue> queue) {
    const float values[] = {2, 3, 5, 7, 11, 13};
    MPSImage *src = image(device, 3, 1, 2, values), *dst = image(device, 3, 1, 2, NULL), *dx = image(device, 3, 1, 2, NULL);
    MPSCNNDropout *forward = [[[MPSCNNDropout alloc] initWithDevice:device keepProbability:0.5 seed:7
        maskStrideInPixels:MTLSizeMake(0, 0, 0)] autorelease];
    MPSCNNDropoutGradient *backward = [[[MPSCNNDropoutGradient alloc] initWithDevice:device keepProbability:0.5 seed:7
        maskStrideInPixels:MTLSizeMake(0, 0, 0)] autorelease];
    id<MTLCommandBuffer> cb = [queue commandBuffer];
    MPSCNNDropoutGradientState *state = [forward temporaryResultStateForCommandBuffer:cb sourceImage:src sourceStates:nil destinationImage:dst];
    [forward encodeToCommandBuffer:cb sourceImage:src destinationState:state destinationImage:dst];
    [state synchronizeOnCommandBuffer:cb];
    [backward encodeToCommandBuffer:cb sourceGradient:src sourceImage:src gradientState:state destinationGradient:dx];
    check(state.readCount == 0, "dropout gradient consumes its temporary mask");
    finish(cb);
    check([state maskData].length > 0, "dropout mask readback");
    float keep = readPixel(dst, 0) / 4;
    check(keep == 0 || keep == 1, "dropout mask range");
    pixel(dst, 5, 26 * keep, "dropout broadcasts mask to all channels and pixels");
    pixel(dx, 5, 26 * keep, "dropout backward reuses the mask");
}

static void testGeometry(id<MTLDevice> device, id<MTLCommandQueue> queue) {
    const float values[] = {1, 2, 3, 4, 5, 6};
    const float coordinates[] = {-1.0f / 3, 0};  // normalised: pixel (0.5, 0.5)
    MPSImage *src = image(device, 3, 2, 1, values), *grid = image(device, 1, 1, 2, coordinates);
    MPSImage *sliceResult = image(device, 3, 2, 1, NULL);
    MPSNNReshape *reshape = [[[MPSNNReshape alloc] initWithDevice:device] autorelease];
    MPSNNReshapeGradient *unshape = [[[MPSNNReshapeGradient alloc] initWithDevice:device] autorelease];
    MPSNNResizeBilinear *resize = [[[MPSNNResizeBilinear alloc] initWithDevice:device resizeWidth:5 resizeHeight:3 alignCorners:YES] autorelease];
    MPSRegion region = {{0, 0, 0}, {1, 1, 1}};
    MPSNNCropAndResizeBilinear *crop = [[[MPSNNCropAndResizeBilinear alloc] initWithDevice:device
        resizeWidth:3 resizeHeight:2 numberOfRegions:1 regions:&region] autorelease];
    MPSNNSlice *slice = [[[MPSNNSlice alloc] initWithDevice:device] autorelease];
    MPSNNGridSample *sample = [[[MPSNNGridSample alloc] initWithDevice:device] autorelease];
    MPSNNPad *pad = [[[MPSNNPad alloc] initWithDevice:device paddingSizeBefore:(MPSImageCoordinate){1, 0, 0}
        paddingSizeAfter:(MPSImageCoordinate){1, 0, 0}] autorelease];
    MPSNNPadGradient *unpad = [[[MPSNNPadGradient alloc] initWithDevice:device] autorelease];
    for (MPSCNNKernel *kernel in @[reshape, resize, crop, pad]) kernel.destinationImageAllocator = [MPSImage defaultAllocator];
    unshape.destinationImageAllocator = [MPSImage defaultAllocator];
    unpad.destinationImageAllocator = [MPSImage defaultAllocator];
    sample.destinationImageAllocator = [MPSImage defaultAllocator];
    pad.edgeMode = MPSImageEdgeModeClamp;
    slice.offset = (MPSOffset){1, 0, 0};
    slice.clipRect = MTLRegionMake2D(1, 0, 2, 2);
    id<MTLCommandBuffer> cb = [queue commandBuffer];
    MPSState *shape = nil, *padding = nil;
    MPSImage *reshaped = [reshape encodeToCommandBuffer:cb sourceImage:src destinationState:&shape destinationStateIsTemporary:NO
        reshapedWidth:1 reshapedHeight:3 reshapedFeatureChannels:2];
    MPSImage *inverse = [unshape encodeToCommandBuffer:cb sourceGradient:reshaped sourceImage:src gradientState:shape];
    MPSImage *resized = [resize encodeToCommandBuffer:cb sourceImage:src];
    MPSImage *cropped = [crop encodeToCommandBuffer:cb sourceImage:src];
    [slice encodeToCommandBuffer:cb sourceImage:src destinationImage:sliceResult];
    MPSImage *sampled = [sample encodeToCommandBuffer:cb primaryImage:src secondaryImage:grid];
    MPSImage *padded = [pad encodeToCommandBuffer:cb sourceImage:src destinationState:&padding destinationStateIsTemporary:NO];
    MPSImage *padGradient = [unpad encodeToCommandBuffer:cb sourceGradient:padded sourceImage:src gradientState:padding];
    synchronize(@[inverse, resized, cropped, sampled, padded, padGradient], cb);
    finish(cb);
    pixel(inverse, 5, 6, "reshape inverse");
    pixel(resized, 14, 6, "resize aligns final corner");
    pixel(cropped, 5, 6, "crop retains box corner");
    pixel(sliceResult, 1, 2, "slice offset maps to clip origin");
    pixel(sampled, 0, 3, "grid bilinear sample");
    pixel(padded, 0, 1, "padding clamps first column");
    pixel(padGradient, 0, 2, "padding gradient sums duplicated columns");
}

@interface CNNTestNormalization : NSObject <MPSCNNBatchNormalizationDataSource,
    MPSCNNGroupNormalizationDataSource, MPSCNNInstanceNormalizationDataSource> {
@public
    float weights[2], bias[2], averages[2], variances[2];
    NSUInteger loads, purges, _groups;
}
@end

@implementation CNNTestNormalization
- (NSUInteger)numberOfGroups { return _groups; }
- (void)setNumberOfGroups:(NSUInteger)groups { _groups = groups; }
- (NSUInteger)numberOfFeatureChannels { return 2; }
- (float *)gamma { return weights; }
- (float *)beta { return bias; }
- (float *)mean { return averages; }
- (float *)variance { return variances; }
- (float)epsilon { return 0.25f; }
- (BOOL)load { ++loads; return YES; }
- (void)purge { ++purges; }
- (NSString *)label { return @"Normalization fixture"; }
- (id)copyWithZone:(NSZone *)zone { return [self retain]; }
@end

@interface CNNTestPadding : NSObject <MPSNNPadding, NSSecureCoding>
@end
@implementation CNNTestPadding
+ (BOOL)supportsSecureCoding { return YES; }
- (instancetype)initWithCoder:(NSCoder *)coder { return [super init]; }
- (void)encodeWithCoder:(NSCoder *)coder { }
- (MPSNNPaddingMethod)paddingMethod { return MPSNNPaddingMethodCustom | MPSNNPaddingMethodSizeValidOnly; }
- (MPSImageDescriptor *)destinationImageDescriptorForSourceImages:(NSArray<MPSImage *> *)images sourceStates:(NSArray<MPSState *> *)states
    forKernel:(MPSKernel *)kernel suggestedDescriptor:(MPSImageDescriptor *)descriptor { return descriptor; }
@end

static void testOwnPaddingArchive(id<MTLDevice> device) {
    MPSNNPad *pad = [[[MPSNNPad alloc] initWithDevice:device paddingSizeBefore:(MPSImageCoordinate){1, 0, 0}
        paddingSizeAfter:(MPSImageCoordinate){1, 0, 0}] autorelease];
    pad.padding = [[[CNNTestPadding alloc] init] autorelease];
    NSError *error = nil;
    NSData *archive = [NSKeyedArchiver archivedDataWithRootObject:pad requiringSecureCoding:YES error:&error];
    MPSNNPad *decoded = [MPSKeyedUnarchiver unarchivedObjectOfClasses:[NSSet setWithObjects:[MPSNNPad class], [CNNTestPadding class], nil]
        fromData:archive device:device error:&error];
    check(decoded && [(id)decoded.padding isMemberOfClass:[CNNTestPadding class]], "secure archive returns an allowed padding class");
    check(![MPSKeyedUnarchiver unarchivedObjectOfClass:[MPSNNPad class] fromData:archive device:device error:&error],
        "secure archive rejects a padding class that was not allowed");
}

static void testTemporaryStateReads(id<MTLDevice> device, id<MTLCommandQueue> queue, CNNTestNormalization *data) {
    const float input[] = {1, 2, 3, 4, 5, 8}, ones[] = {1, 1, 1, 1, 1, 1};
    MPSImage *src = image(device, 3, 1, 2, input), *dst = image(device, 3, 1, 2, NULL);
    MPSImage *grad = image(device, 3, 1, 2, ones), *dx = image(device, 3, 1, 2, NULL);
    MPSCNNBatchNormalization *batch = [[[MPSCNNBatchNormalization alloc] initWithDevice:device dataSource:data] autorelease];
    MPSCNNBatchNormalizationStatisticsGradient *weightGradient = [[[MPSCNNBatchNormalizationStatisticsGradient alloc]
        initWithDevice:device fusedNeuronDescriptor:nil] autorelease];
    MPSCNNBatchNormalizationGradient *batchGradient = [[[MPSCNNBatchNormalizationGradient alloc]
        initWithDevice:device fusedNeuronDescriptor:nil] autorelease];
    id<MTLCommandBuffer> cb = [queue commandBuffer];
    MPSCNNBatchNormalizationState *state = [batch temporaryResultStateForCommandBuffer:cb sourceImage:src sourceStates:nil
        destinationImage:dst];
    state.readCount = 3;
    [batch encodeToCommandBuffer:cb sourceImage:src batchNormalizationState:state destinationImage:dst];
    check(state.readCount == 2, "forward pass reads the temporary state once");
    [weightGradient encodeBatchToCommandBuffer:cb sourceGradients:@[grad] sourceImages:@[src] batchNormalizationState:state];
    check(state.readCount == 1, "statistics gradient reads the temporary state once");
    [batchGradient encodeToCommandBuffer:cb sourceGradient:grad sourceImage:src batchNormalizationState:state destinationGradient:dx];
    check(state.readCount == 0, "gradient reads the temporary state once");
    finish(cb);
}

static void testNormalization(id<MTLDevice> device, id<MTLCommandQueue> queue) {
    const float input[] = {1, 2, 3, 4, 5, 8}, ones[] = {1, 1, 1, 1, 1, 1};
    MPSImage *src = image(device, 3, 1, 2, input), *dst = image(device, 3, 1, 2, NULL);
    MPSImage *grad = image(device, 3, 1, 2, ones), *dx = image(device, 3, 1, 2, NULL);
    CNNTestNormalization *data = [[[CNNTestNormalization alloc] init] autorelease];
    data->weights[0] = 2;
    data->weights[1] = 1;
    data->bias[0] = 0.25f;
    data->variances[0] = data->variances[1] = 1;
    data.numberOfGroups = 1;
    MPSCNNBatchNormalization *batch = [[[MPSCNNBatchNormalization alloc] initWithDevice:device dataSource:data] autorelease];
    MPSCNNBatchNormalizationStatistics *stats = [[[MPSCNNBatchNormalizationStatistics alloc] initWithDevice:device] autorelease];
    MPSCNNBatchNormalizationStatisticsGradient *weightGradient = [[[MPSCNNBatchNormalizationStatisticsGradient alloc]
        initWithDevice:device fusedNeuronDescriptor:nil] autorelease];
    MPSCNNBatchNormalizationGradient *batchGradient = [[[MPSCNNBatchNormalizationGradient alloc]
        initWithDevice:device fusedNeuronDescriptor:nil] autorelease];
    check(data->loads == 1 && data->purges == 1 && [batch.label isEqualToString:data.label], "batch normalization loads its data source");
    testTemporaryStateReads(device, queue, data);
    testOwnPaddingArchive(device);
    id<MTLCommandBuffer> cb = [queue commandBuffer];
    MPSCNNBatchNormalizationState *batchState = [batch resultStateForSourceImage:src sourceStates:nil destinationImage:dst];
    // QUIRK under test: the second statistics encode replaces the first one's statistics.
    const float earlier[] = {90, 10, 70, 20, 50, 30};
    [stats encodeBatchToCommandBuffer:cb sourceImages:@[image(device, 3, 1, 2, earlier)] batchNormalizationState:batchState];
    [stats encodeBatchToCommandBuffer:cb sourceImages:@[src] batchNormalizationState:batchState];
    [batch encodeToCommandBuffer:cb sourceImage:src batchNormalizationState:batchState destinationImage:dst];
    [weightGradient encodeBatchToCommandBuffer:cb sourceGradients:@[grad] sourceImages:@[src] batchNormalizationState:batchState];
    [batchGradient encodeToCommandBuffer:cb sourceGradient:grad sourceImage:src batchNormalizationState:batchState destinationGradient:dx];
    [batchState synchronizeOnCommandBuffer:cb];

    MPSCNNGroupNormalization *group = [[[MPSCNNGroupNormalization alloc] initWithDevice:device dataSource:data] autorelease];
    MPSCNNInstanceNormalization *instance = [[[MPSCNNInstanceNormalization alloc] initWithDevice:device dataSource:data] autorelease];
    MPSCNNGroupNormalizationGradient *groupGradient = [[[MPSCNNGroupNormalizationGradient alloc] initWithDevice:device] autorelease];
    MPSCNNInstanceNormalizationGradient *instanceGradient = [[[MPSCNNInstanceNormalizationGradient alloc] initWithDevice:device] autorelease];
    group.destinationImageAllocator = [MPSImage defaultAllocator];
    instance.destinationImageAllocator = [MPSImage defaultAllocator];
    groupGradient.destinationImageAllocator = [MPSImage defaultAllocator];
    instanceGradient.destinationImageAllocator = [MPSImage defaultAllocator];
    MPSState *groupState = nil, *instanceState = nil;
    MPSImage *groupOut = [group encodeToCommandBuffer:cb sourceImage:src destinationState:&groupState destinationStateIsTemporary:NO];
    MPSImage *instanceOut = [instance encodeToCommandBuffer:cb sourceImage:src destinationState:&instanceState destinationStateIsTemporary:NO];
    MPSImage *groupDX = [groupGradient encodeToCommandBuffer:cb sourceGradient:grad sourceImage:src gradientState:groupState];
    MPSImage *instanceDX = [instanceGradient encodeToCommandBuffer:cb sourceGradient:grad sourceImage:src gradientState:instanceState];

    MPSCNNCrossChannelNormalization *channel = [[[MPSCNNCrossChannelNormalization alloc] initWithDevice:device kernelSize:3] autorelease];
    MPSCNNSpatialNormalization *spatial = [[[MPSCNNSpatialNormalization alloc] initWithDevice:device kernelWidth:1 kernelHeight:1] autorelease];
    MPSCNNLocalContrastNormalization *contrast = [[[MPSCNNLocalContrastNormalization alloc] initWithDevice:device kernelWidth:1 kernelHeight:1] autorelease];
    for (MPSCNNKernel *kernel in @[channel, spatial, contrast]) kernel.destinationImageAllocator = [MPSImage defaultAllocator];
    channel.beta = 1;
    spatial.beta = 1;
    MPSImage *channelOut = [channel encodeToCommandBuffer:cb sourceImage:src];
    MPSImage *spatialOut = [spatial encodeToCommandBuffer:cb sourceImage:src];
    MPSImage *contrastOut = [contrast encodeToCommandBuffer:cb sourceImage:src];
    synchronize(@[groupOut, groupDX, instanceOut, instanceDX, channelOut, spatialOut, contrastOut], cb);
    finish(cb);
    near(((const float *)batchState.mean.contents)[0], 3, "batch mean");
    near(((const float *)batchState.gradientForBeta.contents)[0], 3, "batch bias gradient");
    pixel(dst, 0, 0.25f - 4.0f / sqrtf(8.0f / 3.0f + 0.25f), "batch normalization formula");
    pixel(dx, 0, 0, "batch normalization gradient");
    pixel(instanceOut, 0, 0.25f - 4.0f / sqrtf(8.0f / 3.0f + 0.25f), "instance statistics use one channel");
    pixel(instanceDX, 0, 0, "instance normalization gradient");
    float mean = (1 + 2 + 3 + 4 + 5 + 8) / 6.0f;
    float variance = (1 + 4 + 9 + 16 + 25 + 64) / 6.0f - mean * mean;
    pixel(groupOut, 0, 0.25f + 2.0f * (1.0f - mean) / sqrtf(variance + 0.25f), "group statistics include both channels");
    check(isfinite(((const float *)((MPSCNNGroupNormalizationGradientState *)groupState).gradientForGamma.contents)[0]),
        "group gradient state");
    check(groupDX.width == src.width && groupDX.featureChannels == src.featureChannels, "group gradient shape");
    pixel(channelOut, 0, 1.0f / (1 + 5.0f / 3), "cross-channel edge divisor");
    pixel(spatialOut, 0, 0.5f, "spatial normalization");
    pixel(contrastOut, 0, 0, "local contrast subtraction");
}

int main(void) {
    @autoreleasepool {
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (!MPSSupportsMTLDevice(device)) {
            puts("SKIP CNN2 encodes require an MPS device");
            return 77;
        }
        id<MTLCommandQueue> queue = [device newCommandQueue];
        testArithmetic(device, queue);
        testSoftMaxAndReduce(device, queue);
        testDropout(device, queue);
        testGeometry(device, queue);
        testNormalization(device, queue);
        [queue release];
        puts("PASS CNN2 public encodes and gradient states");
        return 0;
    }
}
