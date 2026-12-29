// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

#undef check

static void check(BOOL condition, const char *what) {
    if (!condition) {
        fprintf(stderr, "%s\n", what);
        exit(1);
    }
}

static void near(double actual, double expected, double tolerance, const char *what) {
    if (!(fabs(actual - expected) <= tolerance)) {
        fprintf(stderr, "%s: got %.9f, expected %.9f\n", what, actual, expected);
        exit(1);
    }
}

@interface TestGraphHandle : NSObject <MPSHandle> {
    NSString *_label;
}
- (instancetype)initWithLabel:(NSString *)label;
@end

@implementation TestGraphHandle
+ (BOOL)supportsSecureCoding { return YES; }
- (instancetype)initWithLabel:(NSString *)label {
    if ((self = [super init]))
        _label = [label copy];
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    return [self initWithLabel:[coder decodeObjectOfClass:[NSString class] forKey:@"label"]];
}
- (void)encodeWithCoder:(NSCoder *)coder { [coder encodeObject:_label forKey:@"label"]; }
- (NSString *)label { return _label; }
- (void)dealloc {
    [_label release];
    [super dealloc];
}
@end

static NSUInteger liveImages;

@interface CountedGraphImage : MPSImage
@end
@implementation CountedGraphImage
- (instancetype)initWithDevice:(id<MTLDevice>)device imageDescriptor:(MPSImageDescriptor *)descriptor {
    if ((self = [super initWithDevice:device imageDescriptor:descriptor]))
        ++liveImages;
    return self;
}
- (void)dealloc {
    --liveImages;
    [super dealloc];
}
@end

@interface CountingGraphAllocator : NSObject <MPSImageAllocator>
@end
@implementation CountingGraphAllocator
+ (BOOL)supportsSecureCoding { return YES; }
- (instancetype)initWithCoder:(NSCoder *)coder { return [super init]; }
- (void)encodeWithCoder:(NSCoder *)coder {}
- (MPSImage *)imageForCommandBuffer:(id<MTLCommandBuffer>)cb imageDescriptor:(MPSImageDescriptor *)desc kernel:(MPSKernel *)kernel {
    return [[[CountedGraphImage alloc] initWithDevice:cb.device imageDescriptor:desc] autorelease];
}
@end

static TestGraphHandle *handle(NSString *label) {
    return [[[TestGraphHandle alloc] initWithLabel:label] autorelease];
}

static MPSImage *imageWithValues(id<MTLDevice> device, const float *values) {
    MPSImageDescriptor *descriptor = [MPSImageDescriptor imageDescriptorWithChannelFormat:MPSImageFeatureChannelFormatFloat32
        width:3 height:2 featureChannels:3];
    MPSImage *image = [[[MPSImage alloc] initWithDevice:device imageDescriptor:descriptor] autorelease];
    check(image != nil, "image allocation");
    [image writeBytes:values dataLayout:MPSDataLayoutHeightxWidthxFeatureChannels imageIndex:0];
    return image;
}

static double prediction(double x) {
    double first = 1.25 * x + 0.25;
    double second = 0.75 * tanh(1.125 * first);
    return 0.625 * second - 0.125;
}

static double lossAt(double x, double target) {
    return pow(prediction(x) - target, 2);
}

static MPSNNGraph *trainingGraph(id<MTLDevice> device) {
    MPSNNImageNode *input = [MPSNNImageNode nodeWithHandle:handle(@"features")];
    MPSNNImageNode *labels = [MPSNNImageNode nodeWithHandle:handle(@"targets")];
    labels.stopGradient = YES;
    MPSCNNNeuronLinearNode *first = [MPSCNNNeuronLinearNode nodeWithSource:input a:1.25f b:0.25f];
    MPSCNNNeuronTanHNode *second = [MPSCNNNeuronTanHNode nodeWithSource:first.resultImage a:0.75f b:1.125f];
    MPSCNNNeuronLinearNode *third = [MPSCNNNeuronLinearNode nodeWithSource:second.resultImage a:0.625f b:-0.125f];
    MPSCNNLossDescriptor *descriptor = [MPSCNNLossDescriptor cnnLossDescriptorWithType:MPSCNNLossTypeMeanSquaredError
        reductionType:MPSCNNReductionTypeMean];
    MPSNNForwardLossNode *loss = [MPSNNForwardLossNode nodeWithSource:third.resultImage labels:labels lossDescriptor:descriptor];
    MPSNNInitialGradientNode *initial = [MPSNNInitialGradientNode nodeWithSource:loss.resultImage];
    NSMutableArray *visited = [NSMutableArray array];
    NSArray *termini = [initial trainingGraphWithSourceGradient:nil nodeHandler:
        ^(MPSNNFilterNode *gradient, MPSNNFilterNode *forward, MPSNNImageNode *source, MPSNNImageNode *upstream) {
            gradient.resultImage.handle = source.handle;
            [visited addObject:NSStringFromClass(forward.class)];
        }];
    check(termini.count == 1, "training graph terminus");
    check([visited isEqual:@[@"MPSNNForwardLossNode", @"MPSCNNNeuronLinearNode",
        @"MPSCNNNeuronTanHNode", @"MPSCNNNeuronLinearNode"]], "training callback order");
    MPSNNFilterNode *backward = termini.firstObject;
    third.resultImage.imageAllocator = [MPSImage defaultAllocator];
    backward.resultImage.imageAllocator = [MPSImage defaultAllocator];
    third.resultImage.synchronizeResource = YES;
    backward.resultImage.synchronizeResource = YES;
    MPSNNGraph *graph = [MPSNNGraph graphWithDevice:device
        resultImages:@[loss.resultImage, third.resultImage, backward.resultImage] resultsAreNeeded:NULL];
    graph.format = MPSImageFeatureChannelFormatFloat32;
    check(graph.sourceImageHandles.count == 2 && graph.intermediateImageHandles.count == 2, "graph handle counts");
    for (NSUInteger i = 0; i < graph.sourceImageHandles.count; ++i)
        // the loss uses the features and the targets twice
        check([graph readCountForSourceImageAtIndex:i] == 2, "graph source read count");
    return graph;
}

static NSArray *orderSources(MPSNNGraph *graph, id features, id targets) {
    NSMutableArray *inputs = [NSMutableArray array];
    for (id<MPSHandle> entry in graph.sourceImageHandles) {
        if ([entry.label isEqualToString:@"features"])
            [inputs addObject:features];
        else if ([entry.label isEqualToString:@"targets"])
            [inputs addObject:targets];
        else
            check(NO, "unexpected graph input handle");
    }
    return inputs;
}

static void runNetwork(MPSNNGraph *graph, id<MTLCommandQueue> queue, NSUInteger count) {
    float x[4][18], targets[4][18];
    NSMutableArray *features = [NSMutableArray array], *labels = [NSMutableArray array];
    for (NSUInteger n = 0; n < count; ++n) {
        for (NSUInteger k = 0; k < 18; ++k) {
            x[n][k] = ((int)k - 7 + (int)n) * 0.125f;
            targets[n][k] = ((int)(k % 5) - 2) * 0.0625f;
        }
        [features addObject:imageWithValues(queue.device, x[n])];
        [labels addObject:imageWithValues(queue.device, targets[n])];
    }
    NSArray *inputs = orderSources(graph, features, labels);
    id<MTLCommandBuffer> cb = [queue commandBuffer];
    NSMutableArray *firstExtras = [NSMutableArray array], *secondExtras = [NSMutableArray array];
    MPSImageBatch *firstResults = [graph encodeBatchToCommandBuffer:cb sourceImages:inputs sourceStates:nil
        intermediateImages:firstExtras destinationStates:nil];
    MPSImageBatch *secondResults = [graph encodeBatchToCommandBuffer:cb sourceImages:inputs sourceStates:nil
        intermediateImages:secondExtras destinationStates:nil];
    check(firstResults.count == count && secondResults.count == count, "batch result count");
    check(firstExtras.count == 2 && secondExtras.count == 2, "intermediate result count");
    for (MPSImage *image in firstResults) [image synchronizeOnCommandBuffer:cb];
    for (MPSImage *image in secondResults) [image synchronizeOnCommandBuffer:cb];
    [cb commit];
    [cb waitUntilCompleted];
    check(cb.status == MTLCommandBufferStatusCompleted, "network command buffer");
    for (NSUInteger n = 0; n < count; ++n) {
        double expectedLoss = 0;
        for (NSUInteger k = 0; k < 18; ++k)
            expectedLoss += lossAt(x[n][k], targets[n][k]) / 18;
        for (MPSImage *result in @[firstResults[n], secondResults[n]]) {
            float value = 0;
            [result readBytes:&value dataLayout:MPSDataLayoutHeightxWidthxFeatureChannels imageIndex:0];
            near(value, expectedLoss, 0.00003, "network mean squared loss");
        }
        for (NSArray *extras in @[firstExtras, secondExtras]) {
            float predictions[18], gradients[18];
            [extras[0][n] readBytes:predictions dataLayout:MPSDataLayoutHeightxWidthxFeatureChannels imageIndex:0];
            [extras[1][n] readBytes:gradients dataLayout:MPSDataLayoutHeightxWidthxFeatureChannels imageIndex:0];
            for (NSUInteger k = 0; k < 18; ++k) {
                double step = 1e-5, input = x[n][k], target = targets[n][k];
                double difference = (lossAt(input + step, target) - lossAt(input - step, target)) / (36 * step);
                near(predictions[k], prediction(input), 0.00003, "network prediction");
                near(gradients[k], difference, 0.00003, "network finite difference");
            }
        }
    }
}

static void runLifetime(MPSNNGraph *graph, id<MTLCommandQueue> queue) {
    float values[18] = {};
    MPSImage *features = imageWithValues(queue.device, values);
    MPSImage *targets = imageWithValues(queue.device, values);
    NSArray *inputs = orderSources(graph, features, targets);
    graph.destinationImageAllocator = [[[CountingGraphAllocator alloc] init] autorelease];
    NSUInteger initial = liveImages;
    for (NSUInteger i = 0; i < 1000; ++i) {
        @autoreleasepool {
            id<MTLCommandBuffer> cb = [queue commandBuffer];
            check([graph encodeToCommandBuffer:cb sourceImages:inputs] != nil, "single network result");
            [cb commit];
            [cb waitUntilCompleted];
            check(cb.status == MTLCommandBufferStatusCompleted, "network lifetime command buffer");
        }
        check(liveImages == initial, "graph kept a result image after completion");
    }
    graph.destinationImageAllocator = [MPSImage defaultAllocator];
}

static void runCombinedLoss(id<MTLCommandQueue> queue) {
    float x[18], targets[2][12], importance[18];
    for (NSUInteger k = 0; k < 18; ++k) {
        x[k] = (int)(k % 11) * 0.125f;
        targets[k / 9][k % 9] = (int)(k % 7) * 0.0625f;
        importance[k] = k % 5 == 0 ? 0 : 0.25f;
    }
    NSData *targetData = [NSData dataWithBytes:targets length:sizeof(targets)];
    NSData *weightData = [NSData dataWithBytes:importance length:sizeof(importance)];
    MTLSize size = MTLSizeMake(3, 2, 3);
    MPSCNNLossDataDescriptor *targetDescriptor = [MPSCNNLossDataDescriptor cnnLossDataDescriptorWithData:targetData
        layout:MPSDataLayoutHeightxWidthxFeatureChannels size:size];
    targetDescriptor.bytesPerRow = sizeof(targets[0]);
    targetDescriptor.bytesPerImage = sizeof(targets);
    MPSCNNLossDataDescriptor *weightDescriptor = [MPSCNNLossDataDescriptor cnnLossDataDescriptorWithData:weightData
        layout:MPSDataLayoutHeightxWidthxFeatureChannels size:size];
    MPSCNNLossLabels *labels = [[[MPSCNNLossLabels alloc] initWithDevice:queue.device lossImageSize:MTLSizeMake(1, 1, 1)
        labelsDescriptor:targetDescriptor weightsDescriptor:weightDescriptor] autorelease];
    MPSCNNLossDescriptor *descriptor = [MPSCNNLossDescriptor cnnLossDescriptorWithType:MPSCNNLossTypeHuber
        reductionType:MPSCNNReductionTypeMean];
    descriptor.delta = 0.5f;
    MPSCNNLoss *loss = [[[MPSCNNLoss alloc] initWithDevice:queue.device lossDescriptor:descriptor] autorelease];
    loss.destinationImageAllocator = [MPSImage defaultAllocator];
    id<MTLCommandBuffer> cb = [queue commandBuffer];
    MPSImage *gradient = [loss encodeToCommandBuffer:cb sourceImage:imageWithValues(queue.device, x) labels:labels];
    [labels synchronizeOnCommandBuffer:cb];
    [gradient synchronizeOnCommandBuffer:cb];
    [cb commit];
    [cb waitUntilCompleted];
    check(cb.status == MTLCommandBufferStatusCompleted, "combined loss command buffer");
    float scalar, values[18];
    [labels.lossImage readBytes:&scalar dataLayout:MPSDataLayoutHeightxWidthxFeatureChannels imageIndex:0];
    [gradient readBytes:values dataLayout:MPSDataLayoutHeightxWidthxFeatureChannels imageIndex:0];
    double average = 0;
    for (NSUInteger k = 0; k < 18; ++k) {
        double residual = (double)x[k] - targets[k / 9][k % 9];
        double clipped = fmax(-0.5, fmin(0.5, residual));
        near(values[k], importance[k] * clipped, 0.00001, "weighted Huber gradient");
        average += importance[k] * (0.5 * clipped * clipped + 0.5 * fabs(residual - clipped)) / 18;
    }
    near(scalar, average, 0.00001, "weighted Huber mean");
}

static void runGraphRoundTrip(MPSNNGraph *graph, id<MTLCommandQueue> queue) {
    NSError *error = nil;
    NSData *archive = [NSKeyedArchiver archivedDataWithRootObject:graph requiringSecureCoding:YES error:&error];
    check(archive != nil && error == nil, "secure graph archive");
    NSSet *classes = [NSSet setWithArray:@[[MPSNNGraph class], [TestGraphHandle class]]];
    MPSNNGraph *decoded = [NSKeyedUnarchiver unarchivedObjectOfClasses:classes fromData:archive error:&error];
    check(decoded != nil && error == nil, "secure graph decode");
    MPSNNGraph *copy = [[decoded copyWithZone:NULL device:queue.device] autorelease];
    runNetwork(copy, queue, 1);
}

static void runYOLOArchive(id<MTLDevice> device) {
    const float anchors[] = {1, 1, 2, 2};
    MPSCNNYOLOLossDescriptor *descriptor = [MPSCNNYOLOLossDescriptor cnnLossDescriptorWithXYLossType:MPSCNNLossTypeMeanSquaredError
        WHLossType:MPSCNNLossTypeMeanSquaredError confidenceLossType:MPSCNNLossTypeSigmoidCrossEntropy
        classesLossType:MPSCNNLossTypeSoftMaxCrossEntropy reductionType:MPSCNNReductionTypeSum
        anchorBoxes:[NSData dataWithBytes:anchors length:sizeof(anchors)] numberOfAnchorBoxes:2];
    MPSCNNYOLOLossNode *node = [MPSCNNYOLOLossNode nodeWithSource:[MPSNNImageNode nodeWithHandle:handle(@"features")]
        lossDescriptor:descriptor];
    MPSNNGraph *graph = [MPSNNGraph graphWithDevice:device resultImage:node.resultImage resultImageIsNeeded:YES];
    NSError *error = nil;
    NSData *archive = [NSKeyedArchiver archivedDataWithRootObject:graph requiringSecureCoding:YES error:&error];
    check(archive != nil, "secure archive of a graph with a YOLO loss");
    check([NSKeyedUnarchiver unarchivedObjectOfClasses:[NSSet setWithObjects:[MPSNNGraph class], [TestGraphHandle class], nil]
        fromData:archive error:&error] != nil, "secure decode of a graph with a YOLO loss");
}

// Measured on macOS 27.3, arm64.
static void runMeasured(id<MTLDevice> device) {
    MPSNNImageNode *a = [MPSNNImageNode nodeWithHandle:handle(@"a")], *b = [MPSNNImageNode nodeWithHandle:handle(@"b")];
    MPSNNAdditionNode *first = [MPSNNAdditionNode nodeWithLeftSource:a rightSource:b];
    MPSNNAdditionNode *second = [MPSNNAdditionNode nodeWithLeftSource:first.resultImage rightSource:a];
    MPSNNGraph *graph = [MPSNNGraph graphWithDevice:device resultImage:second.resultImage resultImageIsNeeded:YES];
    check([graph readCountForSourceImageAtIndex:0] == 2 && [graph readCountForSourceImageAtIndex:1] == 1,
        "every use of a source image is a read");
    check([[[graph.sourceImageHandles[0] label] description] isEqualToString:@"a"] &&
        [[[graph.sourceImageHandles[1] label] description] isEqualToString:@"b"], "source images in the order of first use");
    MPSNNOptimizerDescriptor *descriptor = [MPSNNOptimizerDescriptor optimizerDescriptorWithLearningRate:0.1f
        gradientRescale:1 regularizationType:MPSNNRegularizationTypeNone regularizationScale:0];
    check([[MPSCNNDropoutNode nodeWithSource:a] seed] != [[MPSCNNDropoutNode nodeWithSource:a] seed],
        "every dropout node has its own seed");
    check(!descriptor.applyGradientClipping && descriptor.gradientClipMax == 1 && descriptor.gradientClipMin == -1,
        "optimizer clipping defaults");
}

static void runOptimizer(id<MTLCommandQueue> queue) {
    MPSVectorDescriptor *descriptor = [MPSVectorDescriptor vectorDescriptorWithLength:3 dataType:MPSDataTypeFloat32];
    MPSVector *values = [[[MPSVector alloc] initWithDevice:queue.device descriptor:descriptor] autorelease];
    MPSVector *gradients = [[[MPSVector alloc] initWithDevice:queue.device descriptor:descriptor] autorelease];
    MPSVector *output = [[[MPSVector alloc] initWithDevice:queue.device descriptor:descriptor] autorelease];
    float *x = values.data.contents, *g = gradients.data.contents;
    for (NSUInteger i = 0; i < 3; ++i) {
        x[i] = 0.25f + i;
        g[i] = 0.5f * i - 0.25f;
    }
    [values.data didModifyRange:NSMakeRange(0, 3 * sizeof(float))];
    [gradients.data didModifyRange:NSMakeRange(0, 3 * sizeof(float))];
    MPSNNOptimizerStochasticGradientDescent *optimizer = [[[MPSNNOptimizerStochasticGradientDescent alloc]
        initWithDevice:queue.device learningRate:0.125f] autorelease];
    id<MTLCommandBuffer> cb = [queue commandBuffer];
    [optimizer encodeToCommandBuffer:cb inputGradientVector:gradients inputValuesVector:values inputMomentumVector:nil
        resultValuesVector:output];
    [output synchronizeOnCommandBuffer:cb];
    [cb commit];
    [cb waitUntilCompleted];
    check(cb.status == MTLCommandBufferStatusCompleted, "optimizer command buffer");
    for (NSUInteger i = 0; i < 3; ++i)
        near(((const float *)output.data.contents)[i], (double)x[i] - 0.125 * g[i], 0.00001, "SGD result");
}

static void runAdaptiveOptimizers(id<MTLCommandQueue> queue) {
    MPSMatrixDescriptor *descriptor = [MPSMatrixDescriptor matrixDescriptorWithRows:1 columns:3
        rowBytes:16 dataType:MPSDataTypeFloat32];
    NSMutableArray *matrices = [NSMutableArray array];
    for (NSUInteger i = 0; i < 7; ++i) {
        MPSMatrix *matrix = [[[MPSMatrix alloc] initWithDevice:queue.device descriptor:descriptor] autorelease];
        [matrices addObject:matrix];
    }
    MPSMatrix *values = matrices[0], *gradients = matrices[1], *momentum = matrices[2], *velocity = matrices[3];
    MPSMatrix *maximum = matrices[4], *rmsResult = matrices[5], *adamResult = matrices[6];
    for (NSUInteger i = 0; i < 3; ++i) {
        ((float *)values.data.contents)[i] = 0.125f * i;
        ((float *)gradients.data.contents)[i] = 0.25f * (int)(i + 1);
        ((float *)momentum.data.contents)[i] = 0;
        ((float *)velocity.data.contents)[i] = 0;
        ((float *)maximum.data.contents)[i] = 0.25f;
    }
    for (MPSMatrix *matrix in matrices)
        [matrix.data didModifyRange:NSMakeRange(0, 3 * sizeof(float))];
    MPSNNOptimizerRMSProp *rms = [[[MPSNNOptimizerRMSProp alloc] initWithDevice:queue.device learningRate:0.125f] autorelease];
    MPSNNOptimizerAdam *adam = [[[MPSNNOptimizerAdam alloc] initWithDevice:queue.device learningRate:0.125f] autorelease];
    id<MTLCommandBuffer> cb = [queue commandBuffer];
    [rms encodeToCommandBuffer:cb inputGradientMatrix:gradients inputValuesMatrix:values
        inputSumOfSquaresMatrix:velocity resultValuesMatrix:rmsResult];
    [rmsResult synchronizeOnCommandBuffer:cb];
    [cb commit];
    [cb waitUntilCompleted];
    check(cb.status == MTLCommandBufferStatusCompleted, "RMSProp command buffer");
    for (NSUInteger i = 0; i < 3; ++i) {
        double g = 0.25 * (i + 1), value = 0.125 * i;
        double expected = value - 0.125 * g / (sqrt(0.1 * g * g) + 1e-8);
        near(((const float *)rmsResult.data.contents)[i], expected, 0.00001, "RMSProp result");
        ((float *)velocity.data.contents)[i] = 0;
    }
    [velocity.data didModifyRange:NSMakeRange(0, 3 * sizeof(float))];
    cb = [queue commandBuffer];
    [adam encodeToCommandBuffer:cb inputGradientMatrix:gradients inputValuesMatrix:values
        inputMomentumMatrix:momentum inputVelocityMatrix:velocity maximumVelocityMatrix:maximum resultValuesMatrix:adamResult];
    [adamResult synchronizeOnCommandBuffer:cb];
    [cb commit];
    [cb waitUntilCompleted];
    check(cb.status == MTLCommandBufferStatusCompleted && adam.timeStep == 1, "Adam time step");
    for (NSUInteger i = 0; i < 3; ++i) {
        double g = 0.25 * (i + 1), value = 0.125 * i;
        double expected = value - 0.125 * sqrt(0.001) * g / (0.5 + 1e-8);
        near(((const float *)adamResult.data.contents)[i], expected, 0.00001, "AMSGrad result");
    }
}

int main(void) {
    @autoreleasepool {
        id<MTLDevice> device = (id)[MTLCreateSystemDefaultDevice() autorelease];
        if (!MPSSupportsMTLDevice(device))
            return 77;
        id<MTLCommandQueue> queue = [[device newCommandQueue] autorelease];
        MPSNNGraph *graph = trainingGraph(device);
        runNetwork(graph, queue, 1);
        runNetwork(graph, queue, 4);
        runGraphRoundTrip(graph, queue);
        runCombinedLoss(queue);
        runYOLOArchive(device);
        runMeasured(device);
        runLifetime(graph, queue);
        runOptimizer(queue);
        runAdaptiveOptimizers(queue);
        puts("PASS graph forward and training, repeated encodes, losses and optimizers");
    }
    return 0;
}
