// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSNNGraphInternal.h"
#import "MPSNNGraphPlan.h"
#import "MPSCNNImageOperations.h"
#import "MPSCNNLossInternal.h"
#import "MPSCNNConvolutionInternal.h"

// The protocols a client looks up exist only if the framework refers to them.
__attribute__((used)) static void graphProtocols(Protocol **protocols) {
    protocols[0] = @protocol(MPSHandle);
    protocols[1] = @protocol(MPSImageTransformProvider);
    protocols[2] = @protocol(MPSNNGramMatrixCallback);
    protocols[3] = @protocol(MPSNNLossCallback);
    protocols[4] = @protocol(MPSNNTrainableNode);
}

#if __OBJC2__
#pragma clang diagnostic ignored "-Wobjc-designated-initializers"

static NSArray *dependencies(id node, BOOL imagesOnly) {
    MPSNNFilterNode *producer = [node mpsProducer];
    if (!producer)
        return @[];
    if ([node isKindOfClass:[MPSNNStateNode class]])
        return @[producer.resultImage];
    NSMutableArray *inputs = [NSMutableArray array];
    for (id input in producer.mpsInputs)
        if ([inputs indexOfObjectIdenticalTo:input] == NSNotFound)
            [inputs addObject:input];
    if (!imagesOnly && producer.mpsInputStates.count)
        [inputs addObjectsFromArray:producer.mpsInputStates];
    return inputs;
}

NSArray *MPSNNOrderedNodes(NSArray *roots, BOOL imagesOnly, NSMapTable **readCounts) {
    NSMutableArray *all = [NSMutableArray array];
    NSMapTable *indexes = [NSMapTable strongToStrongObjectsMapTable];
    NSMutableArray *links = [NSMutableArray array];
    for (id root in roots) {
        if (![indexes objectForKey:root]) {
            [indexes setObject:@(all.count) forKey:root];
            [all addObject:root];
        }
    }
    for (NSUInteger i = 0; i < all.count; ++i) {
        NSArray *inputs = dependencies(all[i], imagesOnly);
        [links addObject:inputs];
        for (id input in inputs) {
            if (![indexes objectForKey:input]) {
                [indexes setObject:@(all.count) forKey:input];
                [all addObject:input];
            }
        }
    }

    NSUInteger count = all.count;
    NSMutableData *nodeData = [NSMutableData dataWithLength:MPSCheckedMultiply(count, sizeof(MPSNNPlanNode))];
    MPSNNPlanNode *nodes = nodeData.mutableBytes;
    NSMutableArray *edges = [NSMutableArray arrayWithCapacity:count];
    for (NSUInteger i = 0; i < count; ++i) {
        NSArray *inputs = links[i];
        NSMutableData *buffer = [NSMutableData dataWithLength:MPSCheckedMultiply(inputs.count, sizeof(size_t))];
        size_t *values = buffer.mutableBytes;
        for (NSUInteger j = 0; j < inputs.count; ++j)
            values[j] = [[indexes objectForKey:inputs[j]] unsignedIntegerValue];
        nodes[i] = (MPSNNPlanNode){values, inputs.count, 0};
        [edges addObject:buffer];
    }
    NSMutableData *rootData = [NSMutableData dataWithLength:MPSCheckedMultiply(roots.count, sizeof(size_t))];
    size_t *rootIDs = rootData.mutableBytes;
    for (NSUInteger i = 0; i < roots.count; ++i)
        rootIDs[i] = [[indexes objectForKey:roots[i]] unsignedIntegerValue];
    NSMutableData *orderData = [NSMutableData dataWithLength:MPSCheckedMultiply(count, sizeof(size_t))];
    NSMutableData *readData = [NSMutableData dataWithLength:MPSCheckedMultiply(count, sizeof(size_t))];
    NSMutableData *markData = [NSMutableData dataWithLength:count];
    NSMutableData *stackData = [NSMutableData dataWithLength:MPSCheckedMultiply(count, sizeof(MPSNNPlanFrame))];
    size_t *order = orderData.mutableBytes, *reads = readData.mutableBytes, orderedCount = 0;
    CNNRequire(MPSNNBuildPlan(nodes, count, rootIDs, roots.count, order, &orderedCount, reads,
        markData.mutableBytes, stackData.mutableBytes), @"The neural graph contains a cycle");
    NSMutableArray *sorted = [NSMutableArray arrayWithCapacity:orderedCount];
    for (size_t i = 0; i < orderedCount; ++i) {
        id node = all[order[i]];
        [sorted addObject:node];
        if ([node isKindOfClass:[MPSNNStateNode class]] && nodes[order[i]].inputCount)
            --reads[nodes[order[i]].inputs[0]];
    }
    if (readCounts) {
        NSMapTable *mapping = [NSMapTable strongToStrongObjectsMapTable];
        for (size_t i = 0; i < orderedCount; ++i)
            [mapping setObject:@(reads[order[i]]) forKey:all[order[i]]];
        *readCounts = mapping;
    }
    return sorted;
}

__attribute__((visibility("hidden")))
@interface MPSGraphSlot : NSObject {
@public
    MPSNNImageNode *image;
    MPSNNStateNode *state;
    MPSKernel *kernel;
    MPSKernel *auxiliary;
    BOOL sharesForwardWeights;
}
@end

@implementation MPSGraphSlot
- (void)dealloc {
    [image release];
    [state release];
    [kernel release];
    [auxiliary release];
    [super dealloc];
}
@end

__attribute__((visibility("hidden")))
@interface MPSGraphAllocator : NSObject <MPSImageAllocator> {
@public
    id<MPSImageAllocator> allocator;
    MPSImageFeatureChannelFormat format;
}
@end

@implementation MPSGraphAllocator
+ (BOOL)supportsSecureCoding { return NO; }
- (instancetype)initWithCoder:(NSCoder *)coder { [self release]; return nil; }
- (void)encodeWithCoder:(NSCoder *)coder {
    [NSException raise:NSInvalidArgumentException format:@"A graph allocation scope cannot be archived"];
}
- (MPSImage *)imageForCommandBuffer:(id<MTLCommandBuffer>)cb imageDescriptor:(MPSImageDescriptor *)desc kernel:(MPSKernel *)kernel {
    desc.channelFormat = format ?: desc.channelFormat;
    return [allocator imageForCommandBuffer:cb imageDescriptor:desc kernel:kernel];
}
- (MPSImageBatch *)imageBatchForCommandBuffer:(id<MTLCommandBuffer>)cb imageDescriptor:(MPSImageDescriptor *)desc
    kernel:(MPSKernel *)kernel count:(NSUInteger)count {
    desc.channelFormat = format ?: desc.channelFormat;
    if ([allocator respondsToSelector:@selector(imageBatchForCommandBuffer:imageDescriptor:kernel:count:)])
        return [allocator imageBatchForCommandBuffer:cb imageDescriptor:desc kernel:kernel count:count];
    NSMutableArray *images = [NSMutableArray arrayWithCapacity:count];
    for (NSUInteger i = 0; i < count; ++i)
        [images addObject:[allocator imageForCommandBuffer:cb imageDescriptor:desc kernel:kernel]];
    return images;
}
@end

__attribute__((visibility("hidden")))
@interface MPSGraphHandle : NSObject <MPSHandle>
@end
@implementation MPSGraphHandle
+ (BOOL)supportsSecureCoding { return YES; }
- (NSString *)label { return nil; }
- (instancetype)initWithCoder:(NSCoder *)coder { return [super init]; }
- (void)encodeWithCoder:(NSCoder *)coder {}
@end

static NSArray *handles(NSArray *nodes) {
    // A private handle preserves the array position of an unnamed slot.
    NSMutableArray *result = [NSMutableArray arrayWithCapacity:nodes.count];
    for (id node in nodes)
        [result addObject:[node handle] ?: [[[MPSGraphHandle alloc] init] autorelease]];
    return result;
}

static MPSState *resultState(MPSKernel *kernel, id<MTLCommandBuffer> cb, NSArray *sources, NSArray *states,
    MPSImage *dst, BOOL temporary) {
    if ([kernel isKindOfClass:[MPSCNNKernel class]]) {
        MPSCNNKernel *unary = (id)kernel;
            MPSState *result = temporary ?
            [unary temporaryResultStateForCommandBuffer:cb sourceImage:sources[0] sourceStates:states destinationImage:dst] :
            [unary resultStateForSourceImage:sources[0] sourceStates:states destinationImage:dst];
        if (!result && ([unary isKindOfClass:[MPSCNNSoftMax class]] || [unary isKindOfClass:[MPSCNNLogSoftMax class]]))
            result = CNNResultState([MPSNNGradientState class], temporary ? cb : nil, sources[0], dst, unary, nil);
        return result;
    }
    MPSCNNBinaryKernel *binary = (id)kernel;
    return temporary ? [binary temporaryResultStateForCommandBuffer:cb primaryImage:sources[0] secondaryImage:sources[1]
        sourceStates:states destinationImage:dst] :
        [binary resultStateForPrimaryImage:sources[0] secondaryImage:sources[1] sourceStates:states destinationImage:dst];
}

static void setImageReads(NSArray *images, NSUInteger reads) {
    NSHashTable *seen = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    for (MPSImage *image in images) {
        if ([image mpsIsTemporary] && ![seen containsObject:image]) {
            [seen addObject:image];
            [image mpsSetReadCount:reads];
        }
    }
}

static void setStateReads(NSArray *states, NSUInteger reads) {
    for (MPSState *state in states)
        if (state.isTemporary && state.readCount != reads)
            state.readCount = reads;
}

static NSArray *collectRows(NSArray *nodes, NSMapTable *batches) {
    NSMutableArray *rows = [NSMutableArray arrayWithCapacity:nodes.count];
    for (id node in nodes) {
        NSArray *batch = [batches objectForKey:node];
        CNNRequire(batch != nil, @"Graph input has no image or state batch");
        [rows addObject:batch];
    }
    return rows;
}

static NSArray *rowAt(NSArray<NSArray *> *batches, NSUInteger index) {
    NSMutableArray *row = [NSMutableArray arrayWithCapacity:batches.count];
    for (NSArray *batch in batches)
        [row addObject:batch[index]];
    return row;
}

static MPSImage *allocateShape(MPSKernel *kernel, MPSGraphAllocator *allocator, id<MTLCommandBuffer> cb,
    MPSImage *src, NSUInteger width, NSUInteger height, NSUInteger channels) {
    MPSImageDescriptor *descriptor = CNNImageShape(src, width, height, channels, src.numberOfImages);
    MPSImage *image = [allocator imageForCommandBuffer:cb imageDescriptor:descriptor kernel:kernel];
    CNNRequire(image != nil, @"Graph image allocation failed");
    return image;
}

__attribute__((visibility("hidden")))
@interface MPSGraphShapeState : MPSNNGradientState {
@public
    NSArray<NSNumber *> *offsets;
    MTLRegion sourceClip;
}
@end
@implementation MPSGraphShapeState
- (void)dealloc { [offsets release]; [super dealloc]; }
@end

static MPSGraphShapeState *shapeState(id<MTLCommandBuffer> cb, BOOL temporary) {
    return temporary ? [MPSGraphShapeState temporaryStateWithCommandBuffer:cb] :
        [[[MPSGraphShapeState alloc] initWithResource:nil] autorelease];
}

static MPSImage *encodeConcatenation(MPSNNPad *pad, id<MTLCommandBuffer> cb, NSArray<MPSImage *> *images,
    MPSGraphAllocator *allocator, MPSGraphShapeState *record) {
    MPSImage *first = images.firstObject;
    NSUInteger channels = 0;
    NSMutableArray *offsets = [NSMutableArray arrayWithCapacity:images.count];
    for (MPSImage *image in images) {
        CNNRequire(image.width == first.width && image.height == first.height &&
            image.numberOfImages == first.numberOfImages, @"Concatenation requires equal image dimensions");
        [offsets addObject:@(channels)];
        channels = MPSCheckedAdd(channels, MPSCheckedAdd(image.featureChannels, 3) & ~(NSUInteger)3);
    }
    MPSImage *dst = allocateShape(pad, allocator, cb, first, first.width, first.height, channels);
    for (NSUInteger i = 0; i < images.count; ++i) {
        MPSImage *src = images[i];
        pad.paddingSizeAfter = (MPSImageCoordinate){0, 0, (4 - src.featureChannels % 4) % 4};
        pad.destinationFeatureChannelOffset = [offsets[i] unsignedIntegerValue];
        CNNInvoke(pad, cb, @[src], nil, dst);
    }
    if (record)
        record->offsets = [offsets copy];
    return dst;
}

static MPSImage *encodeScale(MPSImageScale *scale, MPSNNImageNode *input, id<MTLCommandBuffer> cb, MPSImage *src,
    MPSGraphAllocator *allocator, NSDictionary *settings) {
    MTLSize size = {0};
    [settings[@"outputSize"] getValue:&size];
    id provider = settings[@"transformProvider"];
    MPSScaleTransform transform = {(double)size.width / src.width, (double)size.height / src.height, 0, 0};
    if (provider && provider != [NSNull null])
        transform = [provider transformForSourceImage:src handle:input.handle];
    // GUESS: A zero output depth inherits the source channel count.
    NSUInteger channels = size.depth ?: src.featureChannels;
    CNNRequire(channels == src.featureChannels, @"Scale requires the same source and destination channel count");
    MPSImage *dst = allocateShape(scale, allocator, cb, src, size.width, size.height, channels);
    NSUInteger reads = src.mpsReadCount;
    if (reads)
        [src mpsSetReadCount:MPSCheckedAdd(reads, 1)];
    scale.scaleTransform = &transform;
    @try {
        [scale encodeToCommandBuffer:cb sourceImage:src destinationImage:dst];
        CNNConsumeImage(src);
    } @finally {
        if (reads && src.mpsReadCount > reads)
            [src mpsSetReadCount:reads];
        scale.scaleTransform = NULL;
    }
    return dst;
}

static MPSNNTrainingStyle trainingStyle(MPSNNFilterNode *node) {
    NSNumber *style = node.mpsSettings[@"trainingStyle"];
    return style ? [style unsignedIntegerValue] : MPSNNTrainingStyleUpdateDeviceGPU;
}

static BOOL needsTrainingUpdate(MPSNNFilterNode *node) {
    MPSNNFilterNode *forward = [node.mpsInputStates.firstObject mpsProducer];
    MPSNNTrainingStyle style = trainingStyle(forward);
    id data = forward.mpsSettings[@"dataSource"] ?: forward.mpsSettings[@"weights"];
    if (!data || style == MPSNNTrainingStyleUpdateDeviceNone)
        return NO;
    BOOL gpu = (style & MPSNNTrainingStyleUpdateDeviceGPU) != 0;
    if ([node isKindOfClass:[MPSCNNConvolutionGradientNode class]])
        return [data respondsToSelector:gpu ? @selector(updateWithCommandBuffer:gradientState:sourceState:) :
            @selector(updateWithGradientState:sourceState:)];
    if ([node isKindOfClass:[MPSCNNBatchNormalizationGradientNode class]])
        return [data respondsToSelector:gpu ? @selector(updateGammaAndBetaWithCommandBuffer:batchNormalizationState:) :
            @selector(updateGammaAndBetaWithBatchNormalizationState:)];
    if ([node isKindOfClass:[MPSCNNGroupNormalizationGradientNode class]])
        return [data respondsToSelector:gpu ? @selector(updateGammaAndBetaWithCommandBuffer:groupNormalizationStateBatch:) :
            @selector(updateGammaAndBetaWithGroupNormalizationStateBatch:)];
    if ([node isKindOfClass:[MPSCNNInstanceNormalizationGradientNode class]])
        return [data respondsToSelector:gpu ? @selector(updateGammaAndBetaWithCommandBuffer:instanceNormalizationStateBatch:) :
            @selector(updateGammaAndBetaWithInstanceNormalizationStateBatch:)];
    return NO;
}

static void updateConvolution(id<MTLCommandBuffer> cb, MPSCNNConvolutionGradientState *gradient, BOOL gpu) {
    MPSCNNConvolutionTranspose *transpose = [gradient isKindOfClass:[MPSCNNConvolutionTransposeGradientState class]] ?
        ((MPSCNNConvolutionTransposeGradientState *)gradient).convolutionTranspose : nil;
    MPSCNNConvolution *convolution = gradient.convolution;
    id forward = transpose ?: (id)convolution;
    id<MPSCNNConvolutionDataSource> data = [forward dataSource];
    if (!data)
        return;
    MPSCNNConvolutionWeightsAndBiasesState *weights = [forward exportWeightsAndBiasesWithCommandBuffer:cb
        resultStateCanBeTemporary:NO];
    if (gpu) {
        MPSCNNConvolutionWeightsAndBiasesState *next = [data updateWithCommandBuffer:cb gradientState:gradient sourceState:weights];
        if (next)
            [forward reloadWeightsAndBiasesWithCommandBuffer:cb state:next];
    } else {
        [gradient synchronizeOnCommandBuffer:cb];
        [weights synchronizeOnCommandBuffer:cb];
        [cb addCompletedHandler:^(id<MTLCommandBuffer> done) {
            if (done.status == MTLCommandBufferStatusCompleted && [data updateWithGradientState:gradient sourceState:weights])
                [forward reloadWeightsAndBiasesFromDataSource];
        }];
    }
}

static void updateBatchNormalization(id<MTLCommandBuffer> cb, MPSCNNBatchNormalizationState *state, BOOL gpu,
    BOOL statistics) {
    MPSCNNBatchNormalization *forward = state.batchNormalization;
    id<MPSCNNBatchNormalizationDataSource> data = forward.dataSource;
    if (gpu) {
        if (statistics) {
            MPSCNNNormalizationMeanAndVarianceState *next = [data updateMeanAndVarianceWithCommandBuffer:cb batchNormalizationState:state];
            if (next)
                [forward reloadMeanAndVarianceWithCommandBuffer:cb meanAndVarianceState:next];
        } else {
            MPSCNNNormalizationGammaAndBetaState *next = [data updateGammaAndBetaWithCommandBuffer:cb batchNormalizationState:state];
            if (next)
                [forward reloadGammaAndBetaWithCommandBuffer:cb gammaAndBetaState:next];
        }
    } else {
        [state synchronizeOnCommandBuffer:cb];
        [cb addCompletedHandler:^(id<MTLCommandBuffer> done) {
            if (done.status != MTLCommandBufferStatusCompleted)
                return;
            if (statistics) {
                if ([data updateMeanAndVarianceWithBatchNormalizationState:state])
                    [forward reloadMeanAndVarianceFromDataSource];
            } else if ([data updateGammaAndBetaWithBatchNormalizationState:state]) {
                [forward reloadGammaAndBetaFromDataSource];
            }
        }];
    }
}

static void updateGraphParameters(MPSNNFilterNode *node, id<MTLCommandBuffer> cb, NSArray *inputStates) {
    if (!needsTrainingUpdate(node))
        return;
    MPSNNFilterNode *producer = [node.mpsInputStates.firstObject mpsProducer];
    BOOL gpu = (trainingStyle(producer) & MPSNNTrainingStyleUpdateDeviceGPU) != 0;
    NSArray *states = inputStates.firstObject;
    id state = states.firstObject;
    if ([state isKindOfClass:[MPSCNNConvolutionGradientState class]]) {
        updateConvolution(cb, state, gpu);
    } else if ([state isKindOfClass:[MPSCNNBatchNormalizationState class]]) {
        updateBatchNormalization(cb, state, gpu, NO);
    } else if ([state isKindOfClass:[MPSCNNGroupNormalizationGradientState class]]) {
        MPSCNNGroupNormalization *forward = [state groupNormalization];
        id<MPSCNNGroupNormalizationDataSource> data = forward.dataSource;
        if (gpu) {
            MPSCNNNormalizationGammaAndBetaState *next = [data updateGammaAndBetaWithCommandBuffer:cb groupNormalizationStateBatch:states];
            if (next)
                [forward reloadGammaAndBetaWithCommandBuffer:cb gammaAndBetaState:next];
        } else {
            MPSStateBatchSynchronize(states, cb);
            [cb addCompletedHandler:^(id<MTLCommandBuffer> done) {
                if (done.status == MTLCommandBufferStatusCompleted && [data updateGammaAndBetaWithGroupNormalizationStateBatch:states])
                    [forward reloadGammaAndBetaFromDataSource];
            }];
        }
    } else if ([state isKindOfClass:[MPSCNNInstanceNormalizationGradientState class]]) {
        MPSCNNInstanceNormalization *forward = [state instanceNormalization];
        id<MPSCNNInstanceNormalizationDataSource> data = forward.dataSource;
        if (gpu) {
            MPSCNNNormalizationGammaAndBetaState *next = [data updateGammaAndBetaWithCommandBuffer:cb instanceNormalizationStateBatch:states];
            if (next)
                [forward reloadGammaAndBetaWithCommandBuffer:cb gammaAndBetaState:next];
        } else {
            MPSStateBatchSynchronize(states, cb);
            [cb addCompletedHandler:^(id<MTLCommandBuffer> done) {
                if (done.status == MTLCommandBufferStatusCompleted && [data updateGammaAndBetaWithInstanceNormalizationStateBatch:states])
                    [forward reloadGammaAndBetaFromDataSource];
            }];
        }
    }
}

static NSArray *encodeSlot(MPSGraphSlot *slot, id<MTLCommandBuffer> cb, NSArray *sources, NSArray *inputStates,
    MPSGraphAllocator *allocator, BOOL stateNeeded, BOOL temporary, NSArray **statesOut, MPSKernelOptions options) {
    MPSNNFilterNode *node = slot->image.mpsProducer;
    MPSKernel<MPSCNNInternal> *kernel = (id)slot->kernel;
    NSDictionary *s = node.mpsSettings;
    BOOL isCNN = [kernel respondsToSelector:@selector(setDestinationImageAllocator:)];
    id<MPSImageAllocator> previousAllocator = isCNN ? [kernel.destinationImageAllocator retain] : nil;
    NSUInteger count = [sources.firstObject count];
    NSMutableArray *images = [NSMutableArray arrayWithCapacity:count];
    NSMutableArray *states = stateNeeded ? [NSMutableArray arrayWithCapacity:count] : nil;
    if (isCNN)
        kernel.destinationImageAllocator = allocator;
    kernel.options = options;
    slot->auxiliary.options = options;
    CNNBeginBatch();
    @try {
        if ([node isKindOfClass:[MPSCNNLossNode class]] || [node isKindOfClass:[MPSCNNYOLOLossNode class]]) {
            return [(MPSCNNLoss *)kernel encodeBatchToCommandBuffer:cb sourceImages:sources[0] labels:inputStates[0]];
        }
        if ([node isKindOfClass:[MPSNNForwardLossNode class]] || [node isKindOfClass:[MPSNNLossGradientNode class]]) {
            id<MPSNNLossCallback> provider = s[@"propertyCallBack"];
            CNNGraphLossWeight callback = nil;
            if (provider) {
                callback = ^float(MPSImage *source, MPSImage *destination) {
                    return [provider scalarWeightForSourceImage:source destinationImage:destination];
                };
            }
            if ([node isKindOfClass:[MPSNNForwardLossNode class]]) {
                MPSStateBatch *batch = nil;
                MPSImageBatch *result = [(MPSNNForwardLoss *)kernel mpsEncodeGraph:cb images:sources[0]
                    labels:sources[1] weights:sources.count == 3 ? sources[2] : nil states:stateNeeded ? &batch : NULL
                    temporary:temporary weightCallback:callback];
                *statesOut = batch;
                return result;
            }
            return [(MPSNNLossGradient *)kernel mpsEncodeGraph:cb gradients:sources[0] images:sources[1]
                labels:sources[2] weights:sources.count == 4 ? sources[3] : nil states:inputStates.firstObject
                weightCallback:callback];
        }
        BOOL batchNorm = [kernel isKindOfClass:[MPSCNNBatchNormalization class]];
        BOOL batchGrad = [kernel isKindOfClass:[MPSCNNBatchNormalizationGradient class]];
        MPSCNNBatchNormalizationState *shared = nil;
        BOOL updateStatistics = NO, statisticsOnGPU = NO;
        if (batchGrad && count) {
            shared = [inputStates.firstObject firstObject];
            MPSImage *first = [sources[1] firstObject];
            MPSImage *firstGradient = [sources[0] firstObject];
            NSArray *stats = first.numberOfImages > 1 ? first.batchRepresentation : sources[1];
            NSArray *gradients = firstGradient.numberOfImages > 1 ? firstGradient.batchRepresentation : sources[0];
            [(MPSCNNBatchNormalizationStatisticsGradient *)slot->auxiliary encodeBatchToCommandBuffer:cb
                sourceGradients:gradients sourceImages:stats batchNormalizationState:shared];
        }
        if (batchNorm && count) {
            NSUInteger flags = [s[@"flags"] unsignedIntegerValue] & MPSCNNBatchNormalizationFlagsCalculateStatisticsMask;
            BOOL statistics = flags == MPSCNNBatchNormalizationFlagsCalculateStatisticsAlways ||
                (flags == MPSCNNBatchNormalizationFlagsCalculateStatisticsAutomatic && stateNeeded);
            MPSNNTrainingStyle style = trainingStyle(node);
            statisticsOnGPU = (style & MPSNNTrainingStyleUpdateDeviceGPU) != 0;
            id data = [(MPSCNNBatchNormalization *)kernel dataSource];
            updateStatistics = statistics && style != MPSNNTrainingStyleUpdateDeviceNone &&
                [data respondsToSelector:statisticsOnGPU ? @selector(updateMeanAndVarianceWithCommandBuffer:batchNormalizationState:) :
                    @selector(updateMeanAndVarianceWithBatchNormalizationState:)];
            if (stateNeeded || statistics) {
                BOOL temporaryStats = (stateNeeded ? temporary : YES) && (!updateStatistics || statisticsOnGPU);
                shared = (id)resultState(kernel, cb, @[[sources[0] firstObject]], nil, nil, temporaryStats);
                if (statistics) {
                    MPSImage *first = [sources[0] firstObject];
                    NSArray *stats = first.numberOfImages > 1 ? first.batchRepresentation : sources[0];
                    [(MPSCNNBatchNormalizationStatistics *)slot->auxiliary encodeBatchToCommandBuffer:cb
                        sourceImages:stats batchNormalizationState:shared];
                }
            }
        }
        MPSState *reused = shared;
        for (NSUInteger i = 0; i < count; ++i) {
            CNNSetBatchIndex(i);
            NSArray<MPSImage *> *row = rowAt(sources, i);
            NSArray<MPSState *> *stateRow = rowAt(inputStates, i);
            MPSState *incoming = stateRow.firstObject;
            MPSImage *dst = nil;
            MPSState *record = nil;

            if ([node isKindOfClass:[MPSNNConcatenationNode class]]) {
                record = stateNeeded ? shapeState(cb, temporary) : nil;
                dst = encodeConcatenation((id)kernel, cb, row, allocator, (id)record);
            } else if ([node isKindOfClass:[MPSNNConcatenationGradientNode class]]) {
                MPSGraphShapeState *position = (id)incoming;
                NSUInteger index = [s[@"sourceIndex"] unsignedIntegerValue];
                CNNRequire([position isKindOfClass:[MPSGraphShapeState class]] && index < position->offsets.count,
                    @"Concatenation gradient needs its forward channel offsets");
                MPSNNSlice *slice = (id)kernel;
                slice.sourceFeatureChannelOffset = [position->offsets[index] unsignedIntegerValue];
                slice.sourceFeatureChannelMaxCount = row[1].featureChannels;
                dst = CNNAllocate(slice, cb, @[row[0]], nil);
                CNNInvoke(slice, cb, @[row[0]], nil, dst);
                CNNConsumeImage(row[1]);
                CNNConsumeState(incoming);
            } else if ([node isKindOfClass:[MPSNNScaleNode class]]) {
                dst = encodeScale((id)kernel, node.mpsInputs[0], cb, row[0], allocator, s);
            } else if ([node isKindOfClass:[MPSNNReductionSpatialMeanNode class]]) {
                MPSNNReduceUnary *reduce = (id)kernel;
                MTLRegion clip = CNNIntersectImage(reduce.clipRectSource, row[0]);
                MPSNNReduceColumnMean *column = (id)slot->auxiliary;
                reduce.destinationImageAllocator = [MPSTemporaryImage defaultAllocator];
                id<MPSImageAllocator> oldColumn = [column.destinationImageAllocator retain];
                column.destinationImageAllocator = allocator;
                @try {
                    MPSImage *partial = [reduce encodeToCommandBuffer:cb sourceImage:row[0]];
                    dst = [column encodeToCommandBuffer:cb sourceImage:partial];
                } @finally {
                    column.destinationImageAllocator = oldColumn;
                    [oldColumn release];
                }
                if (stateNeeded) {
                    MPSGraphShapeState *shape = shapeState(cb, temporary);
                    shape->sourceClip = clip;
                    record = shape;
                }
            } else if ([node isKindOfClass:[MPSNNReductionSpatialMeanGradientNode class]]) {
                MPSGraphShapeState *shape = (id)incoming;
                CNNRequire([shape isKindOfClass:[MPSGraphShapeState class]], @"Spatial mean gradient requires a forward state");
                MTLRegion clip = shape->sourceClip;
                MPSImage *src = row[1];
                dst = allocateShape(kernel, allocator, cb, src, src.width, src.height, src.featureChannels);
                if (clip.size.width != src.width || clip.size.height != src.height || clip.size.depth != src.numberOfImages)
                    CNNFillGradientImage(kernel, cb, dst, 0, MPSRectNoClip);
                MPSCNNAdd *add = (id)kernel;
                add.clipRect = clip;
                add.primaryStrideInPixelsX = add.primaryStrideInPixelsY = 0;
                add.secondaryStrideInPixelsX = add.secondaryStrideInPixelsY = 0;
                add.primaryScale = 1.0 / (double)(clip.size.width * clip.size.height);
                add.secondaryScale = 0;
                CNNInvoke(add, cb, @[row[0], row[0]], nil, dst);
                CNNConsumeImage(src);
                CNNConsumeState(incoming);
            } else if ([node isKindOfClass:[MPSNNReshapeNode class]]) {
                dst = [(MPSNNReshape *)kernel encodeToCommandBuffer:cb sourceImage:row[0]
                    destinationState:stateNeeded ? &record : NULL destinationStateIsTemporary:temporary
                    reshapedWidth:[s[@"resultWidth"] unsignedIntegerValue]
                    reshapedHeight:[s[@"resultHeight"] unsignedIntegerValue]
                    reshapedFeatureChannels:[s[@"resultFeatureChannels"] unsignedIntegerValue]];
            } else {
                dst = CNNAllocate(kernel, cb, row, stateRow);
                id<MPSNNGramMatrixCallback> callback = s[@"propertyCallBack"];
                if (!i && callback && [kernel isKindOfClass:[MPSNNGramMatrixCalculation class]]) {
                    [(MPSNNGramMatrixCalculation *)kernel setAlpha:[callback alphaForSourceImage:row[0] destinationImage:dst]];
                }
                if (stateNeeded) {
                    record = reused ?: resultState(kernel, cb, row, stateRow, dst, temporary);
                    CNNRequire(record != nil, @"Graph kernel could not create its result state");
                    if ([(id)kernel isResultStateReusedAcrossBatch])
                        reused = record;
                }
                if ([kernel isKindOfClass:[MPSCNNConvolutionTranspose class]]) {
                    [(MPSCNNConvolutionTranspose *)kernel encodeToCommandBuffer:cb sourceImage:row[0]
                        convolutionGradientState:(id)incoming destinationImage:dst];
                    if (record) {
                        [(MPSNNGradientState *)record mpsSetSource:row[0] destination:dst kernel:(id)kernel];
                        [(MPSCNNConvolutionTransposeGradientState *)record mpsRecordTransposeKernelOffset:(id)kernel];
                    }
                } else {
                    CNNInvoke(kernel, cb, row, batchNorm ? shared : (incoming ?: record), dst);
                    CNNConsumeState(incoming);
                }
            }
            [images addObject:dst];
            if (record)
                [states addObject:record];
        }
        if (updateStatistics)
            updateBatchNormalization(cb, shared, statisticsOnGPU, YES);
        updateGraphParameters(node, cb, inputStates);
        if (shared && !stateNeeded && !batchGrad)
            CNNConsumeState(shared);
        *statesOut = states;
        return images;
    } @finally {
        if (isCNN)
            kernel.destinationImageAllocator = previousAllocator;
        [previousAllocator release];
        CNNEndBatch();
    }
}

static NSArray *archiveIndexes(NSArray *nodes, NSMapTable *indexes) {
    NSMutableArray *result = [NSMutableArray arrayWithCapacity:nodes.count];
    for (id node in nodes)
        [result addObject:[indexes objectForKey:node]];
    return result;
}

static NSArray *unarchiveIndexes(NSArray<NSNumber *> *indexes, NSArray *nodes, Class expected) {
    NSMutableArray *result = [NSMutableArray arrayWithCapacity:indexes.count];
    for (NSNumber *number in indexes) {
        NSUInteger index = number.unsignedIntegerValue;
        if (![number isKindOfClass:[NSNumber class]] || index >= nodes.count || ![nodes[index] isKindOfClass:expected])
            return nil;
        [result addObject:nodes[index]];
    }
    return result;
}

static BOOL archiveValuesAreSecure(NSDictionary *values) {
    for (id value in values.allValues) {
        if (![value conformsToProtocol:@protocol(NSSecureCoding)] || ![[value class] supportsSecureCoding])
            return NO;
    }
    return YES;
}

static NSArray *graphRecords(NSArray *results, NSArray **resultIndexes) {
    NSArray *ordered = MPSNNOrderedNodes(results, NO, NULL);
    NSMutableArray *records = [NSMutableArray arrayWithCapacity:ordered.count];
    NSMapTable *indexes = [NSMapTable strongToStrongObjectsMapTable];
    for (id node in ordered) {
        [indexes setObject:@(records.count) forKey:node];
        BOOL isImage = [node isKindOfClass:[MPSNNImageNode class]];
        MPSNNFilterNode *producer = [node mpsProducer];
        NSDictionary *properties = [node mpsProperties];
        CNNRequire(archiveValuesAreSecure(properties), @"A graph handle or image allocator does not support secure coding");
        NSMutableDictionary *record = [NSMutableDictionary dictionaryWithDictionary:@{
            @"image": @(isImage), @"properties": properties, @"class": NSStringFromClass([node class])
        }];
        if (isImage && producer) {
            NSDictionary *settings = producer.mpsSettings;
            CNNRequire(archiveValuesAreSecure(settings), @"A graph data source, descriptor or callback does not support secure coding");
            record[@"filter"] = NSStringFromClass(producer.class);
            record[@"settings"] = settings;
            record[@"inputs"] = archiveIndexes(producer.mpsInputs, indexes);
            record[@"states"] = archiveIndexes(producer.mpsInputStates, indexes);
            NSDictionary *resultProperties = producer.resultState.mpsProperties;
            CNNRequire(archiveValuesAreSecure(resultProperties), @"A graph state handle does not support secure coding");
            if (resultProperties) record[@"resultState"] = resultProperties;
            if (producer.label) record[@"label"] = producer.label;
            if (producer.paddingPolicy) record[@"padding"] = producer.paddingPolicy;
        } else if (producer) {
            record[@"producer"] = [indexes objectForKey:producer.resultImage];
        }
        [records addObject:record];
    }
    *resultIndexes = archiveIndexes(results, indexes);
    return records;
}

@interface MPSNNLabelsNode (MPSGraphDecoding)
- (instancetype)initWithHandle:(NSObject<MPSHandle> *)handle;
@end

static NSArray *decodeGraphRecords(NSArray<NSDictionary *> *records) {
    NSMutableArray *nodes = [NSMutableArray arrayWithCapacity:records.count];
    for (NSDictionary *entry in records) {
        if (![entry isKindOfClass:[NSDictionary class]] || ![entry[@"class"] isKindOfClass:[NSString class]] ||
            ![entry[@"properties"] isKindOfClass:[NSDictionary class]])
            return nil;
        id node = nil;
        if ([entry[@"image"] boolValue]) {
            if (entry[@"filter"]) {
                if (![entry[@"filter"] isKindOfClass:[NSString class]])
                    return nil;
                Class filterClass = NSClassFromString(entry[@"filter"]);
                NSArray *inputs = unarchiveIndexes(entry[@"inputs"], nodes, [MPSNNImageNode class]);
                NSArray *states = unarchiveIndexes(entry[@"states"], nodes, [MPSNNStateNode class]);
                if (![filterClass isSubclassOfClass:[MPSNNFilterNode class]] || !inputs || !states)
                    return nil;
                MPSNNFilterNode *filter = [[[filterClass alloc] mpsInitWithImages:inputs states:states
                    settings:entry[@"settings"]] autorelease];
                filter.label = entry[@"label"];
                filter.paddingPolicy = entry[@"padding"];
                if (entry[@"resultState"])
                    [filter.resultState.mpsProperties addEntriesFromDictionary:entry[@"resultState"]];
                node = filter.resultImage;
            } else {
                node = [MPSNNImageNode nodeWithHandle:nil];
            }
        } else if (entry[@"producer"]) {
            NSArray *producer = unarchiveIndexes(@[entry[@"producer"]], nodes, [MPSNNImageNode class]);
            node = ((MPSNNImageNode *)producer.firstObject).mpsProducer.resultState;
        } else if ([entry[@"class"] isEqualToString:NSStringFromClass([MPSNNLabelsNode class])]) {
            node = [[[MPSNNLabelsNode alloc] initWithHandle:nil] autorelease];
        }
        if (!node)
            return nil;
        [[node mpsProperties] addEntriesFromDictionary:entry[@"properties"]];
        [nodes addObject:node];
    }
    return nodes;
}

@implementation MPSNNGraph {
    NSArray<MPSNNImageNode *> *_results, *_imageSources, *_imageExports;
    NSArray<MPSNNStateNode *> *_stateSources, *_stateExports;
    NSArray<MPSGraphSlot *> *_slots;
    NSArray *_sourceImageHandles, *_sourceStateHandles, *_intermediateImageHandles, *_resultStateHandles;
    NSData *_needed;
    NSMapTable *_reads;
    id<MTLCommandQueue> _asyncQueue;
    MPSNNSlice *_copyImage;
}

@synthesize outputStateIsTemporary = _outputStateIsTemporary;
@synthesize destinationImageAllocator = _destinationImageAllocator;
@synthesize format = _format;

- (instancetype)initWithDevice:(id<MTLDevice>)device resultImage:(MPSNNImageNode *)image resultImageIsNeeded:(BOOL)needed {
    return [self initWithDevice:device resultImages:@[image] resultsAreNeeded:&needed];
}

+ (instancetype)graphWithDevice:(id<MTLDevice>)device resultImage:(MPSNNImageNode *)image resultImageIsNeeded:(BOOL)needed {
    return [[[self alloc] initWithDevice:device resultImage:image resultImageIsNeeded:needed] autorelease];
}

- (instancetype)initWithDevice:(id<MTLDevice>)device resultImage:(MPSNNImageNode *)image {
    return [self initWithDevice:device resultImage:image resultImageIsNeeded:YES];
}

+ (instancetype)graphWithDevice:(id<MTLDevice>)device resultImage:(MPSNNImageNode *)image {
    return [self graphWithDevice:device resultImage:image resultImageIsNeeded:YES];
}

+ (instancetype)graphWithDevice:(id<MTLDevice>)device resultImages:(NSArray<MPSNNImageNode *> *)images
    resultsAreNeeded:(BOOL *)needed {
    return [[[self alloc] initWithDevice:device resultImages:images resultsAreNeeded:needed] autorelease];
}

- (instancetype)initWithDevice:(id<MTLDevice>)device resultImages:(NSArray<MPSNNImageNode *> *)images
    resultsAreNeeded:(BOOL *)needed {
    if ((self = [super initWithDevice:device])) {
        NSMutableData *flags = [NSMutableData dataWithLength:images.count * sizeof(BOOL)];
        BOOL *values = flags.mutableBytes;
        // GUESS: A null result mask requests every declared result.
        for (NSUInteger i = 0; i < images.count; ++i)
            values[i] = needed ? needed[i] : YES;
        if (![self mpsCompileResults:images needed:flags]) {
            [self release];
            return nil;
        }
    }
    return self;
}

- (BOOL)mpsCompileResults:(NSArray<MPSNNImageNode *> *)images needed:(NSData *)needed {
    if (!images.count || needed.length != images.count * sizeof(BOOL))
        return NO;
    _results = [images copy];
    _needed = [needed copy];
    _format = MPSImageFeatureChannelFormatFloat16;
    _destinationImageAllocator = [[MPSImage defaultAllocator] retain];

    const BOOL *flags = _needed.bytes;
    NSMutableArray *roots = [NSMutableArray array];
    NSMutableOrderedSet *imageExports = [NSMutableOrderedSet orderedSet];
    NSMutableOrderedSet *stateExports = [NSMutableOrderedSet orderedSet];
    for (NSUInteger i = 0; i < _results.count; ++i) {
        if (flags[i]) {
            [roots addObject:_results[i]];
            if (i)
                [imageExports addObject:_results[i]];
        }
    }
    for (id value in MPSNNOrderedNodes(_results, NO, NULL)) {
        if (![value isKindOfClass:[MPSNNImageNode class]])
            continue;
        MPSNNImageNode *image = value;
        if (image.exportFromGraph) {
            [roots addObject:image];
            [imageExports addObject:image];
        }
        MPSNNFilterNode *producer = image.mpsProducer;
        if (needsTrainingUpdate(producer) || [producer isKindOfClass:[MPSCNNLossNode class]] ||
            [producer isKindOfClass:[MPSCNNYOLOLossNode class]])
            [roots addObject:image];
        MPSNNStateNode *state = producer.resultState;
        if (state.exportFromGraph) {
            [roots addObject:state];
            [stateExports addObject:state];
        }
    }
    NSMapTable *counts = nil;
    // QUIRK: source slots are in the order of a depth-first traversal from the left. Undocumented; observed on macOS
    // 27.3, arm64 (tier 2). Test: mps_graph.
    NSArray *ordered = MPSNNOrderedNodes(roots, NO, &counts);
    NSMutableArray *slots = [NSMutableArray array];
    NSMapTable *kernels = [NSMapTable strongToStrongObjectsMapTable];
    NSMutableArray *imageSources = [NSMutableArray array], *stateSources = [NSMutableArray array];
    for (id value in ordered) {
        if ([value isKindOfClass:[MPSNNStateNode class]]) {
            if (![value mpsProducer])
                [stateSources addObject:value];
            continue;
        }
        MPSNNImageNode *image = value;
        MPSNNFilterNode *node = image.mpsProducer;
        if (!node) {
            [imageSources addObject:image];
            continue;
        }
        MPSGraphSlot *slot = [[[MPSGraphSlot alloc] init] autorelease];
        slot->image = [image retain];
        slot->state = [node.resultState retain];
        if ([node isKindOfClass:[MPSNNConcatenationNode class]]) {
            slot->kernel = [[MPSNNPad alloc] initWithDevice:self.device];
        } else {
            MPSKernel *sharedForward = nil;
            id weights = node.mpsSettings[@"weights"];
            if ([node isKindOfClass:[MPSCNNConvolutionGradientNode class]] && (!weights || weights == [NSNull null])) {
                MPSNNImageNode *forwardImage = [node.mpsInputStates.firstObject mpsProducer].resultImage;
                sharedForward = forwardImage ? [kernels objectForKey:forwardImage] : nil;
            }
            slot->sharesForwardWeights = sharedForward != nil;
            slot->kernel = [MPSNNMakeKernel(node, self.device, sharedForward) retain];
        }
        if (!slot->kernel)
            return NO;
        [kernels setObject:slot->kernel forKey:image];
        if ([slot->kernel isKindOfClass:[MPSCNNBatchNormalization class]])
            slot->auxiliary = [[MPSCNNBatchNormalizationStatistics alloc] initWithDevice:self.device];
        else if ([slot->kernel isKindOfClass:[MPSCNNBatchNormalizationGradient class]])
            slot->auxiliary = [[MPSCNNBatchNormalizationStatisticsGradient alloc] initWithDevice:self.device fusedNeuronDescriptor:nil];
        else if ([node isKindOfClass:[MPSNNReductionSpatialMeanNode class]])
            slot->auxiliary = [[MPSNNReduceColumnMean alloc] initWithDevice:self.device];
        [slots addObject:slot];
    }
    _imageSources = [imageSources copy];
    _stateSources = [stateSources copy];
    _imageExports = [[imageExports array] copy];
    _stateExports = [[stateExports array] copy];
    _slots = [slots copy];
    _reads = [counts retain];
    _sourceImageHandles = [handles(_imageSources) copy];
    _sourceStateHandles = [handles(_stateSources) copy];
    _intermediateImageHandles = [handles(_imageExports) copy];
    _resultStateHandles = [handles(_stateExports) copy];
    _copyImage = [[MPSNNSlice alloc] initWithDevice:self.device];
    return _copyImage != nil;
}

- (NSArray *)sourceImageHandles { return _sourceImageHandles; }
- (NSArray *)sourceStateHandles { return _sourceStateHandles; }
- (NSArray *)intermediateImageHandles { return _intermediateImageHandles; }
- (NSArray *)resultStateHandles { return _resultStateHandles; }
- (id<MPSHandle>)resultHandle { return _results.firstObject.handle; }
- (BOOL)resultImageIsNeeded { return _needed.length && ((const BOOL *)_needed.bytes)[0]; }

- (NSUInteger)readCountForSourceImageAtIndex:(NSUInteger)index {
    MPSNNImageNode *image = _imageSources[index];
    // QUIRK: every use of the image counts, (a + b) + a reads a twice. Observed on macOS 27.3, arm64 (tier 2).
    // Test: mps_graph.
    return [[_reads objectForKey:image] unsignedIntegerValue] +
        [self mpsImageExported:image] + (self.resultImageIsNeeded && image == _results.firstObject);
}

- (NSUInteger)readCountForSourceStateAtIndex:(NSUInteger)index {
    return [[_reads objectForKey:_stateSources[index]] unsignedIntegerValue];
}

- (BOOL)mpsImageExported:(MPSNNImageNode *)image {
    return [_imageExports indexOfObjectIdenticalTo:image] != NSNotFound;
}

- (void)reloadFromDataSources {
    @synchronized (self) {
        for (MPSGraphSlot *slot in _slots) {
            id kernel = slot->kernel;
            if (!slot->sharesForwardWeights && [kernel respondsToSelector:@selector(reloadWeightsAndBiasesFromDataSource)])
                [kernel reloadWeightsAndBiasesFromDataSource];
            if ([kernel respondsToSelector:@selector(reloadGammaAndBetaFromDataSource)])
                [kernel reloadGammaAndBetaFromDataSource];
            if ([kernel respondsToSelector:@selector(reloadMeanAndVarianceFromDataSource)])
                [kernel reloadMeanAndVarianceFromDataSource];
        }
    }
}

- (MPSImageBatch *)mpsEncode:(id<MTLCommandBuffer>)cb images:(NSArray<MPSImageBatch *> *)imageBatches
    states:(NSArray<MPSStateBatch *> *)stateBatches exportedImages:(NSMutableArray *)intermediate
    exportedStates:(NSMutableArray *)outputStates batch:(BOOL)batch {
    CNNRequire(cb.device == self.device && _imageSources.count == imageBatches.count &&
        _stateSources.count == stateBatches.count, @"Graph source counts or command buffer device do not match");
    NSUInteger count = imageBatches.firstObject.count;
    if (batch && count == 0) {
        for (NSArray *images in imageBatches)
            CNNCheckBatch(images, 0);
        for (NSArray *states in stateBatches)
            CNNCheckBatch(states, 0);
        for (NSUInteger i = 0; i < _imageExports.count; ++i)
            [intermediate addObject:@[]];
        for (NSUInteger i = 0; i < _stateExports.count; ++i)
            [outputStates addObject:@[]];
        return self.resultImageIsNeeded ? @[] : nil;
    }
    NSMutableArray<NSNumber *> *sourceReads = [NSMutableArray array];
    NSMapTable *values = [NSMapTable strongToStrongObjectsMapTable];
    for (NSUInteger i = 0; i < imageBatches.count; ++i) {
        MPSImageBatch *images = imageBatches[i];
        if (batch)
            CNNCheckBatch(images, count);
        else
            CNNRequire(images.count == 1, @"A single graph encode requires one image per source");
        for (MPSImage *image in images)
            [image mpsCheckCommandBuffer:cb];
        [sourceReads addObject:@([self readCountForSourceImageAtIndex:i])];
        [values setObject:images forKey:_imageSources[i]];
    }
    for (NSUInteger i = 0; i < stateBatches.count; ++i) {
        CNNCheckBatch(stateBatches[i], count);
        for (MPSState *state in stateBatches[i])
            [state mpsCheckCommandBuffer:cb];
        [values setObject:stateBatches[i] forKey:_stateSources[i]];
    }

    MPSNNImageNode *first = self.resultImageIsNeeded ? _results.firstObject : nil;
    MPSGraphAllocator *allocator = [[[MPSGraphAllocator alloc] init] autorelease];
    @synchronized (self) {
        CNNWithGraphSourceImages(imageBatches, sourceReads, ^{
            for (MPSGraphSlot *slot in _slots) {
                MPSNNImageNode *image = slot->image;
                MPSNNFilterNode *node = image.mpsProducer;
                MPSNNStateNode *state = slot->state;
                BOOL exportImage = intermediate && [self mpsImageExported:image];
                BOOL exportState = outputStates && state && [_stateExports indexOfObjectIdenticalTo:state] != NSNotFound;
                NSUInteger stateReads = state ? [[_reads objectForKey:state] unsignedIntegerValue] : 0;
                NSUInteger imageReads = [[_reads objectForKey:image] unsignedIntegerValue];
                BOOL returned = first == image;
                allocator->allocator = returned ? self.destinationImageAllocator : image.imageAllocator;
                allocator->format = image.format ?: (returned ? MPSImageFeatureChannelFormatNone : self.format);
                NSArray *states = nil;
                BOOL cpuTraining = (trainingStyle(node) & MPSNNTrainingStyleUpdateDeviceCPU) != 0 &&
                    (trainingStyle(node) & MPSNNTrainingStyleUpdateDeviceGPU) == 0;
                NSArray *images = encodeSlot(slot, cb, collectRows(node.mpsInputs, values),
                    collectRows(node.mpsInputStates, values), allocator, stateReads || exportState,
                    (!exportState || self.outputStateIsTemporary) && !cpuTraining, &states, self.options);
                if (returned || exportImage || imageReads)
                    [values setObject:images forKey:image];
                if (states.count)
                    [values setObject:states forKey:state];
                if ((returned || exportImage) && image.synchronizeResource)
                    for (MPSImage *item in images)
                        [item synchronizeOnCommandBuffer:cb];
                if (exportState && state.synchronizeResource)
                    MPSStateBatchSynchronize(states, cb);
                setImageReads(images, imageReads + returned + exportImage);
                setStateReads(states, stateReads + exportState);
            }
            for (MPSNNImageNode *image in _imageSources) {
                BOOL returned = first == image, exported = intermediate && [self mpsImageExported:image];
                if (!returned && !exported)
                    continue;
                allocator->allocator = returned ? self.destinationImageAllocator : image.imageAllocator;
                allocator->format = image.format ?: (returned ? MPSImageFeatureChannelFormatNone : self.format);
                NSMutableArray *outputs = [NSMutableArray arrayWithCapacity:count];
                for (MPSImage *item in [values objectForKey:image]) {
                    MPSImage *output = allocateShape(_copyImage, allocator, cb, item, item.width, item.height, item.featureChannels);
                    CNNInvoke(_copyImage, cb, @[item], nil, output);
                    if (image.synchronizeResource)
                        [output synchronizeOnCommandBuffer:cb];
                    [outputs addObject:output];
                }
                [values setObject:outputs forKey:image];
                setImageReads(outputs, returned + exported);
            }
        });
    }
    for (MPSNNImageNode *image in _imageExports) {
        if (!intermediate)
            break;
        NSArray *items = [values objectForKey:image];
        [intermediate addObject:batch ? items : items.firstObject];
    }
    for (MPSNNStateNode *state in _stateExports) {
        if (!outputStates)
            break;
        NSArray *items = [values objectForKey:state];
        [outputStates addObject:batch ? (items ?: @[]) : items.firstObject];
    }
    return first ? [values objectForKey:first] : nil;
}

static NSArray *singleBatches(NSArray *objects) {
    NSMutableArray *batches = [NSMutableArray arrayWithCapacity:objects.count];
    for (id object in objects)
        [batches addObject:@[object]];
    return batches;
}

- (MPSImage *)encodeToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImages:(NSArray<MPSImage *> *)images
    sourceStates:(NSArray<MPSState *> *)states intermediateImages:(NSMutableArray<MPSImage *> *)intermediate
    destinationStates:(NSMutableArray<MPSState *> *)outputs {
    return [self mpsEncode:cb images:singleBatches(images) states:singleBatches(states) exportedImages:intermediate
        exportedStates:outputs batch:NO].firstObject;
}

- (MPSImage *)encodeToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImages:(NSArray<MPSImage *> *)images {
    return [self encodeToCommandBuffer:cb sourceImages:images sourceStates:nil intermediateImages:nil destinationStates:nil];
}

- (MPSImageBatch *)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImages:(NSArray<MPSImageBatch *> *)images
    sourceStates:(NSArray<MPSStateBatch *> *)states intermediateImages:(NSMutableArray<MPSImageBatch *> *)intermediate
    destinationStates:(NSMutableArray<MPSStateBatch *> *)outputs {
    return [self mpsEncode:cb images:images states:states exportedImages:intermediate exportedStates:outputs batch:YES];
}

- (MPSImageBatch *)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImages:(NSArray<MPSImageBatch *> *)images
    sourceStates:(NSArray<MPSStateBatch *> *)states {
    return [self encodeBatchToCommandBuffer:cb sourceImages:images sourceStates:states intermediateImages:nil destinationStates:nil];
}

- (MPSImage *)executeAsyncWithSourceImages:(NSArray<MPSImage *> *)images completionHandler:(MPSNNGraphCompletionHandler)handler {
    CNNRequire(images.count && handler, @"An asynchronous graph requires a source image and a completion handler");
    id<MTLDevice> device = images.firstObject.device;
    if (device != self.device) {
        MPSNNGraph *copy = [[self copyWithZone:NULL device:device] autorelease];
        CNNRequire(copy != nil, @"The asynchronous source device cannot run this graph");
        return [copy executeAsyncWithSourceImages:images completionHandler:handler];
    }
    id<MTLCommandBuffer> cb;
    @synchronized (self) {
        if (!_asyncQueue)
            _asyncQueue = [self.device newCommandQueue];
        cb = [_asyncQueue commandBuffer];
    }
    CNNRequire(cb != nil, @"Could not create an asynchronous graph command buffer");
    MPSImage *image = [self encodeToCommandBuffer:cb sourceImages:images];
    [cb addCompletedHandler:^(id<MTLCommandBuffer> done) {
        handler(image, done.error);
    }];
    [cb commit];
    return image;
}

- (instancetype)mpsInitCopyWithDevice:(id<MTLDevice>)device {
    return [super initWithDevice:device];
}

- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    @synchronized (self) {
        id<MTLDevice> target = device ?: self.device;
        MPSNNGraph *copy = [[[self class] allocWithZone:zone] mpsInitCopyWithDevice:target];
        if (!copy)
            return nil;
        @try {
            copy->_results = [_results retain];
            copy->_needed = [_needed retain];
            copy->_reads = [_reads retain];
            copy->_imageSources = [_imageSources retain];
            copy->_stateSources = [_stateSources retain];
            copy->_imageExports = [_imageExports retain];
            copy->_stateExports = [_stateExports retain];
            copy->_sourceImageHandles = [_sourceImageHandles retain];
            copy->_sourceStateHandles = [_sourceStateHandles retain];
            copy->_intermediateImageHandles = [_intermediateImageHandles retain];
            copy->_resultStateHandles = [_resultStateHandles retain];
            copy->_copyImage = [_copyImage copyWithZone:zone device:target];
            NSMutableArray *slots = [NSMutableArray arrayWithCapacity:_slots.count];
            NSMapTable *kernels = [NSMapTable strongToStrongObjectsMapTable];
            for (MPSGraphSlot *slot in _slots) {
                MPSGraphSlot *next = [[[MPSGraphSlot alloc] init] autorelease];
                next->image = [slot->image retain];
                next->state = [slot->state retain];
                next->auxiliary = [slot->auxiliary copyWithZone:zone device:target];
                next->sharesForwardWeights = slot->sharesForwardWeights;
                if (slot->sharesForwardWeights) {
                    MPSNNFilterNode *producer = [slot->image.mpsProducer.mpsInputStates.firstObject mpsProducer];
                    MPSKernel *forward = [kernels objectForKey:producer.resultImage];
                    next->kernel = [MPSNNMakeKernel(slot->image.mpsProducer, target, forward) retain];
                } else {
                    next->kernel = [slot->kernel copyWithZone:zone device:target];
                }
                CNNRequire(next->kernel && (!slot->auxiliary || next->auxiliary), @"A graph kernel could not copy to the destination device");
                [kernels setObject:next->kernel forKey:next->image];
                [slots addObject:next];
            }
            copy->_slots = [slots copy];
            copy.options = self.options;
            copy.label = self.label;
            copy.format = self.format;
            copy.outputStateIsTemporary = self.outputStateIsTemporary;
            copy.destinationImageAllocator = self.destinationImageAllocator;
            return copy;
        } @catch (id error) {
            [copy release];
            @throw;
        }
    }
}


- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    // The graph is stored as topologically ordered records with references by index (Darling's format).
    NSArray *outputs = nil;
    NSArray *records = graphRecords(_results, &outputs);
    [coder encodeObject:records forKey:@"graphNodes"];
    [coder encodeObject:outputs forKey:@"graphResults"];
    [coder encodeObject:_needed forKey:@"graphResultMask"];
    [coder encodeInteger:self.format forKey:@"graphFormat"];
    [coder encodeBool:self.outputStateIsTemporary forKey:@"graphTemporaryStates"];
    if (self.destinationImageAllocator != [MPSImage defaultAllocator])
        [coder encodeObject:self.destinationImageAllocator forKey:@"graphAllocator"];
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if (!(self = [super initWithCoder:coder device:device]))
        return nil;
    NSMutableSet *classes = [NSMutableSet setWithArray:@[[NSArray class], [NSDictionary class], [NSData class],
        [NSNumber class], [NSString class], [NSNull class], [NSValue class], [MPSGraphHandle class],
        [MPSNNNeuronDescriptor class], [MPSCNNLossDescriptor class], [MPSCNNYOLOLossDescriptor class],
        [[MPSImage defaultAllocator] class], [[MPSTemporaryImage defaultAllocator] class],
        [[MPSNNDefaultPadding paddingWithMethod:MPSNNPaddingMethodSizeSame] class]]];
    if (coder.allowedClasses)
        [classes unionSet:coder.allowedClasses];
    NSArray *records = [coder decodeObjectOfClasses:classes forKey:@"graphNodes"];
    NSArray *indexes = [coder decodeObjectOfClasses:classes forKey:@"graphResults"];
    NSData *needed = [coder decodeObjectOfClass:[NSData class] forKey:@"graphResultMask"];
    NSArray *nodes = decodeGraphRecords(records);
    NSArray *results = unarchiveIndexes(indexes, nodes, [MPSNNImageNode class]);
    if (![self mpsCompileResults:results needed:needed]) {
        [coder failWithError:[NSError errorWithDomain:NSCocoaErrorDomain code:NSCoderReadCorruptError
            userInfo:@{NSLocalizedDescriptionKey: @"Invalid MPS neural graph archive"}]];
        [self release];
        return nil;
    }
    self.format = [coder decodeIntegerForKey:@"graphFormat"];
    self.outputStateIsTemporary = [coder decodeBoolForKey:@"graphTemporaryStates"];
    id allocator = [coder decodeObjectOfClasses:classes forKey:@"graphAllocator"];
    if (allocator && [allocator conformsToProtocol:@protocol(MPSImageAllocator)])
        self.destinationImageAllocator = allocator;
    return self;
}

- (void)dealloc {
    [_results release];
    [_imageSources release];
    [_stateSources release];
    [_imageExports release];
    [_stateExports release];
    [_sourceImageHandles release];
    [_sourceStateHandles release];
    [_intermediateImageHandles release];
    [_resultStateHandles release];
    [_slots release];
    [_needed release];
    [_reads release];
    [_asyncQueue release];
    [_copyImage release];
    [_destinationImageAllocator release];
    [super dealloc];
}
@end

#else
#pragma clang diagnostic ignored "-Wincomplete-implementation"
#pragma clang diagnostic ignored "-Wobjc-property-implementation"
@implementation MPSNNGraph
@end
#endif
