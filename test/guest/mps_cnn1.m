// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

// AssertMacros.h, which Foundation brings in, has a macro of this name
#undef check

static void check(BOOL condition, const char *what) {
    if (!condition) {
        fprintf(stderr, "FAIL %s\n", what);
        exit(1);
    }
}

static void near(float result, float expected, const char *what) {
    check(fabsf(result - expected) < 0.0001f, what);
}

static MPSImageDescriptor *descriptor(NSUInteger width, NSUInteger height) {
    MPSImageDescriptor *d = [MPSImageDescriptor imageDescriptorWithChannelFormat:MPSImageFeatureChannelFormatFloat32
        width:width height:height featureChannels:1];
    d.storageMode = MTLStorageModeShared;
    return d;
}

static MPSImage *image(id<MTLDevice> device, NSUInteger width, NSUInteger height, const float *values) {
    MPSImage *result = [[[MPSImage alloc] initWithDevice:device imageDescriptor:descriptor(width, height)] autorelease];
    if (values) [result writeBytes:values dataLayout:MPSDataLayoutHeightxWidthxFeatureChannels imageIndex:0];
    return result;
}

static void finish(id<MTLCommandBuffer> cb) {
    [cb commit];
    [cb waitUntilCompleted];
    check(cb.status == MTLCommandBufferStatusCompleted, "Metal command buffer completed");
}

static void pixel(MPSImage *picture, NSUInteger index, float expected, const char *what) {
    float *result = calloc(picture.width * picture.height, sizeof(float));
    check(result != NULL, "readback storage");
    [picture readBytes:result dataLayout:MPSDataLayoutHeightxWidthxFeatureChannels imageIndex:0];
    near(result[index], expected, what);
    free(result);
}

@interface CNNTestWeights : NSObject <MPSCNNConvolutionDataSource> {
@public
    MPSCNNConvolutionDescriptor *desc;
    union { float numeric; uint32_t bits; } weight;
    float bias;
    NSUInteger loads, purges;
    BOOL binary;
}
@end

@implementation CNNTestWeights
- (MPSDataType)dataType { return binary ? MPSDataTypeUInt32 : MPSDataTypeFloat32; }
- (MPSDataType)kernelWeightsDataType { return MPSDataTypeFloat32; }
- (MPSCNNConvolutionDescriptor *)descriptor { return desc; }
- (void *)weights { return &weight; }
- (float *)biasTerms { return &bias; }
- (BOOL)load { ++loads; return YES; }
- (void)purge { ++purges; }
- (NSString *)label { return @"CNN test weights"; }
- (id)copyWithZone:(NSZone *)zone { return [self retain]; }
@end

static CNNTestWeights *testWeights(void) {
    CNNTestWeights *data = [[[CNNTestWeights alloc] init] autorelease];
    data->desc = [MPSCNNConvolutionDescriptor cnnConvolutionDescriptorWithKernelWidth:1 kernelHeight:1
        inputFeatureChannels:1 outputFeatureChannels:1];
    data->weight.numeric = 2;
    data->bias = 0.25f;
    return data;
}

@interface CNNQuantizedWeights : CNNTestWeights {
@public
    MPSCNNWeightsQuantizationType quantization;
    vector_float2 range;
    float table[256];
    uint8_t sample;
}
@end

@implementation CNNQuantizedWeights
- (MPSDataType)dataType { return MPSDataTypeUInt8; }
- (MPSDataType)kernelWeightsDataType { return MPSDataTypeFloat16; }
- (void *)weights { return &sample; }
- (MPSCNNWeightsQuantizationType)weightsQuantizationType { return quantization; }
- (vector_float2 *)rangesForUInt8Kernel { return &range; }
- (float *)lookupTableForUInt8Kernel { return table; }
@end

static void testBase(id<MTLDevice> device) {
    MPSCNNKernel *unary = [[[MPSCNNKernel alloc] initWithDevice:device] autorelease];
    MPSCNNBinaryKernel *binary = [[[MPSCNNBinaryKernel alloc] initWithDevice:device] autorelease];
    MPSCNNMultiaryKernel *multi = [[[MPSCNNMultiaryKernel alloc] initWithDevice:device sourceCount:3] autorelease];
    check(unary.offset.x == 0 && unary.clipRect.size.width == MPSRectNoClip.size.width &&
        unary.destinationImageAllocator != nil && unary.sourceFeatureChannelMaxCount == NSUIntegerMax, "unary defaults");
    check(binary.primaryStrideInPixelsX == 1 && binary.secondaryStrideInPixelsY == 1 &&
        binary.padding.paddingMethod == MPSNNPaddingMethodSizeSame, "binary defaults");
    [multi setKernelWidth:3 atIndex:1];
    [multi setDilationRateX:2 atIndex:1];
    [multi setOffset:(MPSOffset){4, 5, 0} atIndex:2];
    MPSCNNMultiaryKernel *copy = [[multi copyWithZone:NULL device:device] autorelease];
    check(copy.sourceCount == 3 && [copy kernelWidthAtIndex:1] == 3 &&
        [copy dilationRateXatIndex:1] == 2 && [copy offsetAtIndex:2].y == 5, "multiary copy");
}

static void testNeuronAndPooling(id<MTLDevice> device, id<MTLCommandQueue> queue) {
    float input[] = {-4, 1, 3, 5, 2, -2, 1, 2, 3};
    float errors[] = {2, 2, 2, 2, 2, 2, 2, 2, 2};
    MPSImage *source = image(device, 3, 3, input);
    MPSImage *incoming = image(device, 3, 3, errors);
    MPSImage *destination = image(device, 3, 3, NULL);
    MPSImage *gradient = image(device, 3, 3, NULL);
    MPSNNNeuronDescriptor *relu = [MPSNNNeuronDescriptor cnnNeuronDescriptorWithType:MPSCNNNeuronTypeReLU a:0.25f];
    MPSCNNNeuron *neuron = [[[MPSCNNNeuron alloc] initWithDevice:device neuronDescriptor:relu] autorelease];
    MPSCNNNeuronGradient *backward = [[[MPSCNNNeuronGradient alloc] initWithDevice:device neuronDescriptor:relu] autorelease];
    MPSState *state = [neuron resultStateForSourceImage:source sourceStates:nil destinationImage:destination];
    id<MTLCommandBuffer> cb = [queue commandBuffer];
    [neuron encodeToCommandBuffer:cb sourceImage:source destinationImage:destination];
    [backward encodeToCommandBuffer:cb sourceGradient:incoming sourceImage:source gradientState:state destinationGradient:gradient];
    finish(cb);
    pixel(destination, 0, -1, "leaky ReLU");
    pixel(gradient, 0, 0.5f, "leaky ReLU derivative");

    MPSCNNPoolingAverage *average = [[[MPSCNNPoolingAverage alloc] initWithDevice:device kernelWidth:2 kernelHeight:2
        strideInPixelsX:1 strideInPixelsY:1] autorelease];
    MPSCNNPoolingAverageGradient *averageGradient = [[[MPSCNNPoolingAverageGradient alloc] initWithDevice:device kernelWidth:2
        kernelHeight:2 strideInPixelsX:1 strideInPixelsY:1] autorelease];
    MPSCNNPoolingL2Norm *l2 = [[[MPSCNNPoolingL2Norm alloc] initWithDevice:device kernelWidth:2 kernelHeight:2
        strideInPixelsX:1 strideInPixelsY:1] autorelease];
    MPSCNNDilatedPoolingMax *dilated = [[[MPSCNNDilatedPoolingMax alloc] initWithDevice:device kernelWidth:2 kernelHeight:1
        dilationRateX:2 dilationRateY:1 strideInPixelsX:1 strideInPixelsY:1] autorelease];
    MPSImage *a = image(device, 3, 3, NULL), *b = image(device, 3, 3, NULL), *c = image(device, 3, 3, NULL);
    average.clipRect = MTLRegionMake2D(0, 0, 3, 3);
    cb = [queue commandBuffer];
    [average encodeToCommandBuffer:cb sourceImage:source destinationImage:a];
    [l2 encodeToCommandBuffer:cb sourceImage:source destinationImage:b];
    [dilated encodeToCommandBuffer:cb sourceImage:source destinationImage:c];
    averageGradient.sourceSize = MTLSizeMake(3, 3, 1);
    state = [average resultStateForSourceImage:source sourceStates:nil destinationImage:a];
    [averageGradient encodeToCommandBuffer:cb sourceGradient:incoming sourceImage:source gradientState:state destinationGradient:gradient];
    finish(cb);
    pixel(a, 0, -1, "zero-edge average pooling");
    pixel(b, 0, 4, "L2 pooling");
    pixel(c, 0, 1, "dilated max pooling");
    pixel(gradient, 0, 2, "average pooling gradient");

    cb = [queue commandBuffer];
    MPSTemporaryImage *temporary = [MPSTemporaryImage temporaryImageWithCommandBuffer:cb imageDescriptor:descriptor(3, 3)];
    [neuron encodeToCommandBuffer:cb sourceImage:source destinationImage:temporary];
    check(temporary.readCount == 1, "temporary result read count");
    [neuron encodeBatchToCommandBuffer:cb sourceImages:@[temporary, temporary] destinationImages:@[a, b]];
    check(temporary.readCount == 0, "batch consumes a shared temporary image once");
    finish(cb);
}

static void testUpsamplingAndGram(id<MTLDevice> device, id<MTLCommandQueue> queue) {
    float values[] = {1, 3};
    float errors[] = {1, 2, 3, 4};
    MPSImage *source = image(device, 2, 1, values);
    MPSImage *incoming = image(device, 4, 1, errors);
    MPSImage *linear = image(device, 4, 1, NULL), *nearest = image(device, 4, 1, NULL);
    MPSImage *gradient = image(device, 2, 1, NULL), *gram = image(device, 1, 1, NULL);
    MPSCNNUpsamplingNearest *replicate = [[[MPSCNNUpsamplingNearest alloc] initWithDevice:device integerScaleFactorX:2
        integerScaleFactorY:1] autorelease];
    MPSCNNUpsamplingBilinear *interpolate = [[[MPSCNNUpsamplingBilinear alloc] initWithDevice:device integerScaleFactorX:2
        integerScaleFactorY:1 alignCorners:YES] autorelease];
    MPSCNNUpsamplingNearestGradient *reduce = [[[MPSCNNUpsamplingNearestGradient alloc] initWithDevice:device integerScaleFactorX:2
        integerScaleFactorY:1] autorelease];
    MPSNNGramMatrixCalculation *gramKernel = [[[MPSNNGramMatrixCalculation alloc] initWithDevice:device alpha:0.5f] autorelease];
    id<MTLCommandBuffer> cb = [queue commandBuffer];
    [replicate encodeToCommandBuffer:cb sourceImage:source destinationImage:nearest];
    [interpolate encodeToCommandBuffer:cb sourceImage:source destinationImage:linear];
    MPSState *state = [replicate resultStateForSourceImage:source sourceStates:nil destinationImage:nearest];
    [reduce encodeToCommandBuffer:cb sourceGradient:incoming sourceImage:source gradientState:state destinationGradient:gradient];
    [gramKernel encodeToCommandBuffer:cb sourceImage:source destinationImage:gram];
    finish(cb);
    pixel(nearest, 1, 1, "nearest upsampling");
    pixel(linear, 1, 5.0f / 3.0f, "corner-aligned bilinear upsampling");
    pixel(gradient, 1, 7, "nearest upsampling gradient");
    pixel(gram, 0, 5, "Gram matrix");
}

static void testConvolution(id<MTLDevice> device, id<MTLCommandQueue> queue) {
    CNNTestWeights *data = testWeights();
    MPSCNNConvolution *convolution = [[[MPSCNNConvolution alloc] initWithDevice:device weights:data] autorelease];
    MPSCNNConvolutionGradient *backward = [[[MPSCNNConvolutionGradient alloc] initWithDevice:device weights:data] autorelease];
    MPSCNNConvolutionTranspose *transpose = [[[MPSCNNConvolutionTranspose alloc] initWithDevice:device weights:data] autorelease];
    MPSCNNFullyConnected *connected = [[[MPSCNNFullyConnected alloc] initWithDevice:device weights:data] autorelease];
    check(data->loads == data->purges && data->loads >= 4, "balanced data source callbacks");
    check([convolution.label isEqualToString:[data label]], "data source label");
    check([[MPSNNDefaultPadding paddingWithMethod:MPSNNPaddingMethodSizeValidOnly].label
        isEqualToString:@"AlignCentered, AddRemainderToTopLeft, SizeValidOnly, "], "valid-only padding label");
    check([[MPSNNDefaultPadding paddingWithMethod:MPSNNPaddingMethodExcludeEdges].label isEqualToString:
        @"AlignCentered, AddRemainderToTopLeft, SizeValidOnly, MPSNNPaddingMethod.Custom (inhibits node fusion)"],
        "label of padding that excludes edges");
    check([MPSNNDefaultPadding paddingWithMethod:MPSNNPaddingMethodAlign_reserved] == nil, "the reserved alignment");
    float x = 3, e = 4;
    MPSImage *source = image(device, 1, 1, &x), *incoming = image(device, 1, 1, &e);
    MPSImage *result = image(device, 1, 1, NULL), *gradient = image(device, 1, 1, NULL);
    MPSImage *transposed = image(device, 1, 1, NULL), *fullyConnected = image(device, 1, 1, NULL);
    MPSCNNConvolutionGradientState *state = [convolution resultStateForSourceImage:source sourceStates:nil destinationImage:result];
    id<MTLCommandBuffer> cb = [queue commandBuffer];
    [convolution encodeToCommandBuffer:cb sourceImage:source destinationState:state destinationImage:result];
    [backward encodeToCommandBuffer:cb sourceGradient:incoming sourceImage:source gradientState:state destinationGradient:gradient];
    [transpose encodeToCommandBuffer:cb sourceImage:source convolutionGradientState:nil destinationImage:transposed];
    [connected encodeToCommandBuffer:cb sourceImage:source destinationImage:fullyConnected];
    [state synchronizeOnCommandBuffer:cb];
    MPSCNNConvolutionWeightsAndBiasesState *exported = [convolution exportWeightsAndBiasesWithCommandBuffer:cb resultStateCanBeTemporary:NO];
    [exported synchronizeOnCommandBuffer:cb];
    finish(cb);
    pixel(result, 0, 6.25f, "convolution");
    pixel(gradient, 0, 8, "convolution source gradient");
    pixel(transposed, 0, 6.25f, "transpose convolution");
    pixel(fullyConnected, 0, 6.25f, "fully connected");
    check(state.gradientForWeights.contents && state.gradientForBiases.contents, "CPU-readable gradient state");
    near(*(const float *)state.gradientForWeights.contents, 12, "convolution weight gradient");
    near(*(const float *)state.gradientForBiases.contents, 4, "convolution bias gradient");
    check(exported.weights.contents != NULL, "CPU-readable exported weights");
    near(*(const float *)exported.weights.contents, 2, "exported convolution weight");

    *(float *)exported.weights.contents = 4;
    cb = [queue commandBuffer];
    [convolution reloadWeightsAndBiasesWithCommandBuffer:cb state:exported];
    [convolution encodeToCommandBuffer:cb sourceImage:source destinationImage:result];
    finish(cb);
    pixel(result, 0, 12.25f, "convolution GPU weight reload");

    CNNQuantizedWeights *quantized = [[[CNNQuantizedWeights alloc] init] autorelease];
    quantized->desc = data->desc;
    quantized->sample = 255;
    quantized->range = (vector_float2){-2, 1.5f};
    quantized->quantization = MPSCNNWeightsQuantizationTypeLinear;
    MPSCNNConvolution *dequantized = [[[MPSCNNConvolution alloc] initWithDevice:device weights:quantized] autorelease];
    cb = [queue commandBuffer];
    [dequantized encodeToCommandBuffer:cb sourceImage:source destinationImage:result];
    finish(cb);
    pixel(result, 0, 4.5f, "linear UInt8 weight conversion");
    quantized->quantization = MPSCNNWeightsQuantizationTypeLookupTable;
    quantized->table[255] = -0.5f;
    [dequantized reloadWeightsAndBiasesFromDataSource];
    cb = [queue commandBuffer];
    [dequantized encodeToCommandBuffer:cb sourceImage:source destinationImage:result];
    finish(cb);
    pixel(result, 0, -1.5f, "lookup UInt8 weight conversion");

    data->weight.bits = 1;
    data->binary = YES;
    MPSCNNBinaryConvolution *binary = [[[MPSCNNBinaryConvolution alloc] initWithDevice:device convolutionData:data
        scaleValue:2 type:MPSCNNBinaryConvolutionTypeXNOR flags:MPSCNNBinaryConvolutionFlagsNone] autorelease];
    cb = [queue commandBuffer];
    [binary encodeToCommandBuffer:cb sourceImage:source destinationImage:result];
    finish(cb);
    pixel(result, 0, 2.25f, "XNOR convolution");
}

int main(void) {
    @autoreleasepool {
        id<MTLDevice> device = [MTLCreateSystemDefaultDevice() autorelease];
        if (!MPSSupportsMTLDevice(device)) {
            puts("SKIP CNN tests require an MPS device");
            return 77;
        }
        id<MTLCommandQueue> queue = [[device newCommandQueue] autorelease];
        testBase(device);
        testNeuronAndPooling(device, queue);
        testUpsamplingAndGram(device, queue);
        testConvolution(device, queue);
        puts("PASS CNN public API");
    }
    return 0;
}
