// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSRNNInternal.h"

#if __OBJC2__
typedef struct {
    MPSKernel *kernel;
    id<MTLCommandBuffer> command;
    NSArray<MPSRNNModel *> *models;
    RNNGeometry geometry;
    BOOL image, reversed;
} RNNSequence;

static NSUInteger inputSize(NSArray<MPSRNNModel *> *models) { return models.firstObject->config.input; }
static NSUInteger outputSize(NSArray<MPSRNNModel *> *models) { return models.lastObject->config.output; }

static void validateStack(NSArray<MPSRNNModel *> *models, NSUInteger inputs) {
    CNNRequire(models.count > 0, @"An RNN direction needs at least one layer");
    for (MPSRNNModel *model in models) {
        CNNRequire(inputs == model->config.input, @"Adjacent RNN layers have incompatible feature channels");
        inputs = model->config.output;
    }
}

static NSUInteger rowsAt(RNNSequence s, NSArray *sources, NSUInteger index) {
    return s.image ? RNNSites(s.geometry) : [(MPSMatrix *)sources[index] rows];
}

NSUInteger RNNMatrixCapacity(NSArray<MPSMatrix *> *sources, MPSRNNRecurrentMatrixState *state) {
    NSUInteger rows = sources.firstObject.rows;
    for (MPSMatrix *source in sources) {
        // GUESS: Reject increasing row counts to preserve sequence identity.
        CNNRequire(source.rows <= rows, @"An RNN matrix batch may only shrink along the sequence");
        rows = source.rows;
    }
    NSUInteger capacity = state ? [state getRecurrentOutputMatrixForLayerIndex:0].rows : sources.firstObject.rows;
    CNNRequire(capacity >= sources.firstObject.rows, @"RNN state has fewer rows than the incoming matrix batch");
    return capacity;
}

static RNNGeometry imageGeometry(MPSImage *image) {
    return (RNNGeometry){image.width, image.height, image.numberOfImages};
}

static void validateImage(RNNSequence s, MPSImage *image) {
    RNNGeometry g = s.geometry;
    CNNRequire(image.device == s.kernel.device && image.width == g.width && image.height == g.height &&
        image.numberOfImages == g.images, @"RNN sequence images must share a device and spatial shape");
    [image mpsCheckCommandBuffer:s.command];
}

static void checkSources(RNNSequence s, NSArray *sources, const NSUInteger *sourceOffsets,
                         NSArray *forward, const NSUInteger *destinationOffsets, NSUInteger forwardChannels,
                         NSArray *backward, NSUInteger backwardChannels) {
    CNNRequire(s.kernel.device == s.command.device && forward.count == sources.count &&
        (!backward || backward.count == sources.count), @"Inconsistent RNN sequence arrays or command buffer");
    NSUInteger count = sources.count;
    NSMutableSet *sourceTextures = s.image ? [NSMutableSet set] : nil;
    NSMutableSet *forwardTextures = s.image && backward ? [NSMutableSet set] : nil;
    NSUInteger bytes = MPSCheckedMultiply(count, sizeof(MPSMatrixBinding));
    NSMutableData *sourceData = s.image ? nil : [NSMutableData dataWithLength:bytes];
    NSMutableData *forwardData = s.image || !backward ? nil : [NSMutableData dataWithLength:bytes];
    MPSMatrixBinding *sourceBindings = sourceData.mutableBytes, *forwardBindings = forwardData.mutableBytes;
    for (NSUInteger t = 0; t < count; ++t) {
        if (s.image) {
            MPSImage *source = sources[t];
            validateImage(s, source);
            CNNSource *geometry = [(MPSRNNImageInferenceLayer *)s.kernel mpsSourceAtIndex:0];
            CNNRequire(CNNChannels(source, geometry) >= inputSize(s.models), @"RNN image has too few input channels");
            [sourceTextures addObject:source.mpsBackingTexture];
        } else {
            sourceBindings[t] = RNNBind(s.kernel, s.command, sources[t], MTLOriginMake(0, 0, 0),
                rowsAt(s, sources, t), inputSize(s.models), sourceOffsets ? sourceOffsets[t] : 0);
        }
    }
    for (NSUInteger pass = 0; pass < (backward ? 2 : 1); ++pass) {
        NSArray *destinations = pass ? backward : forward;
        NSUInteger channels = pass ? backwardChannels : forwardChannels;
        for (NSUInteger t = 0; t < destinations.count; ++t) {
            if (s.image) {
                MPSImage *destination = destinations[t];
                validateImage(s, destination);
                CNNOutput((id)s.kernel, destination, channels);
                id<MTLTexture> texture = destination.mpsBackingTexture;
                CNNRequire(![sourceTextures containsObject:texture] && (!pass || ![forwardTextures containsObject:texture]),
                    @"An RNN destination image overlaps a source or another direction's destination");
                if (!pass) [forwardTextures addObject:texture];
            } else {
                MPSMatrixBinding dst = RNNBind(s.kernel, s.command, destinations[t], MTLOriginMake(0, 0, 0),
                    rowsAt(s, sources, t), channels, destinationOffsets ? destinationOffsets[t] : 0);
                RNNRequireDisjoint(dst, sourceBindings, count);
                if (pass) RNNRequireDisjoint(dst, forwardBindings, count);
                else if (forwardBindings) forwardBindings[t] = dst;
            }
        }
    }
}

static id<MTLBuffer> sourceBuffer(RNNSequence s, NSArray *sources, NSUInteger t, NSUInteger bytes) {
    NSUInteger channels = inputSize(s.models), rows = rowsAt(s, sources, t);
    id<MTLBuffer> input = RNNBuffer(s.kernel.device, MPSCheckedMultiply(rows, channels));
    if (s.image) RNNImageLoad((id)s.kernel, s.command, sources[t], input, channels, 0, YES);
    else {
        MPSMatrixBinding src = RNNBind(s.kernel, s.command, sources[t], MTLOriginMake(0, 0, 0), rows, channels, bytes);
        RNNTransfer(s.kernel, s.command, src, input, rows, channels, 0, channels, RNNLoadMatrix);
    }
    return input;
}

static void storeDestination(RNNSequence s, id destination, id<MTLBuffer> output,
                             NSUInteger rows, NSUInteger channels, NSUInteger bytes) {
    if (s.image) RNNImageStore((id)s.kernel, s.command, destination, output, channels, 0, YES);
    else {
        MPSMatrixBinding dst = RNNBind(s.kernel, s.command, destination, MTLOriginMake(0, 0, 0), rows, channels, bytes);
        RNNTransfer(s.kernel, s.command, dst, output, rows, channels, 0, channels, RNNStoreMatrix);
    }
}

static id<MTLBuffer> newTape(RNNSequence s, NSUInteger elements, BOOL save, BOOL temporary,
                            MPSRNNMatrixTrainingState **state) {
    if (!save) return RNNBuffer(s.kernel.device, elements);
    NSUInteger bytes = MPSCheckedMultiply(elements, sizeof(float));
    CNNSize(bytes);
    *state = temporary ? [MPSRNNMatrixTrainingState temporaryStateWithCommandBuffer:s.command bufferSize:bytes] :
        [[[MPSRNNMatrixTrainingState alloc] initWithDevice:s.kernel.device bufferSize:bytes] autorelease];
    (*state).label = s.kernel.label;
    return (id<MTLBuffer>)[*state resourceAtIndex:0 allocateMemory:YES];
}

static NSArray<id<MTLBuffer>> *encodeChain(RNNSequence s, NSArray *sources, const NSUInteger *sourceOffsets,
    NSArray *destinations, const NSUInteger *destinationOffsets, MPSState *initial, NSMutableArray *outputs,
    RNNOutputOptions options, id<MTLBuffer> weights, NSMutableArray *training, BOOL temporaryTraining, MPSState *result) {
    NSUInteger count = sources.count;
    NSMutableArray *previous = [NSMutableArray arrayWithCapacity:s.models.count];
    NSMutableArray *staged = destinations ? nil : [NSMutableArray arrayWithCapacity:count];
    NSUInteger sites = RNNSites(s.geometry);
    BOOL recycle = destinations && !training;
    NSMutableArray *spares = recycle ? [NSMutableArray arrayWithCapacity:s.models.count] : nil;
    for (NSUInteger layer = 0; layer < s.models.count; ++layer) {
        id<MTLBuffer> packed = RNNLoadState(s.kernel, s.command, initial, layer, s.models[layer], s.geometry, s.image);
        // Keep a valid descriptor for the first step, which reads no previous values.
        [previous addObject:packed ?: (id)[NSNull null]];
        if (recycle) [spares addObject:[NSNull null]];
    }
    for (NSUInteger i = 0; i < count; ++i) {
        NSUInteger t = s.reversed ? count - 1 - i : i;
        NSUInteger rows = rowsAt(s, sources, t);
        id<MTLBuffer> input = sourceBuffer(s, sources, t, sourceOffsets ? sourceOffsets[t] : 0);
        BOOL last = i + 1 == count;
        MPSState *state = last && result ? result : outputs && (options.all || last)
            ? RNNState(s.kernel, s.command, s.models, s.geometry, s.image, options.temporary) : nil;
        for (NSUInteger layer = 0; layer < s.models.count; ++layer) {
            MPSRNNModel *model = s.models[layer];
            NSUInteger plane = MPSCheckedMultiply(sites, model->config.output);
            MPSRNNMatrixTrainingState *record = nil;
            id<MTLBuffer> tape = recycle && spares[layer] != [NSNull null] ? spares[layer] :
                newTape(s, MPSCheckedMultiply(plane, RNNTapePlanes), training != nil, temporaryTraining, &record);
            id<MTLBuffer> old = previous[layer];
            BOOL hasPrevious = (id)old != [NSNull null];
            if (!hasPrevious) old = tape;
            MPSRNNImageInferenceLayer *imageKernel = (id)s.kernel;
            RNNStep p = {CNNSize(s.geometry.width), CNNSize(s.geometry.height), CNNSize(sites), CNNSize(rows),
                hasPrevious ? CNNSize(sites) : 0, s.image ? (uint32_t)imageKernel.edgeMode : 0, 0};
            NSArray *buffers = @[model->parameters, weights ?: model->data, input, old, tape];
            RNNDispatch(s.kernel, s.command, @"rnnForward", &p, sizeof(p), buffers, plane);
            if (model->config.cell != RNNSingleGate) {
                RNNDispatch(s.kernel, s.command, @"rnnFinish", &p, sizeof(p), buffers, rows * model->config.output);
            }
            if (record) {
                [record mpsSetStep:p model:model previous:hasPrevious ? old : nil];
                [training addObject:record];
            }
            RNNStoreState(s.kernel, s.command, state, layer, model, s.geometry, s.image, tape);
            // The first recurrent input may only have hidden and cell planes.
            if (recycle && i > 0) spares[layer] = old;
            previous[layer] = tape;
            input = tape;
        }
        if (state && outputs) [outputs addObject:state];
        if (destinations) {
            storeDestination(s, destinations[t], input, rows, outputSize(s.models),
                destinationOffsets ? destinationOffsets[t] : 0);
        } else {
            [staged addObject:input];
        }
    }
    if (s.reversed && staged) return [[staged reverseObjectEnumerator] allObjects];
    return staged;
}

static void consumeSources(NSArray *sources, BOOL image) {
    NSHashTable *seen = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    for (id source in sources) {
        if ([seen containsObject:source]) continue;
        if (image) [(MPSImage *)source mpsConsumeRead];
        else [(MPSMatrix *)source mpsConsumeRead];
        [seen addObject:source];
    }
}

static void validateCommand(MPSKernel *kernel, id<MTLCommandBuffer> command) {
    CNNRequire(kernel.device && kernel.device == command.device && command.status < MTLCommandBufferStatusCommitted,
        @"RNN encoding requires an uncommitted command buffer on the layer device");
}

void RNNEncodeMatrices(MPSKernel *kernel, id<MTLCommandBuffer> command, NSArray<MPSRNNModel *> *models,
    NSArray<MPSMatrix *> *sources, const NSUInteger *sourceOffsets, NSArray<MPSMatrix *> *destinations,
    const NSUInteger *destinationOffsets, MPSRNNRecurrentMatrixState *initial, NSMutableArray *outputs,
    RNNOutputOptions options, id<MTLBuffer> weights, NSMutableArray *training, BOOL temporaryTraining) {
    validateCommand(kernel, command);
    [initial mpsCheckCommandBuffer:command];
    RNNSequence s = {kernel, command, models, {1, 1, RNNMatrixCapacity(sources, initial)}, NO, NO};
    validateStack(models, inputSize(models));
    checkSources(s, sources, sourceOffsets, destinations, destinationOffsets, outputSize(models), nil, 0);
    if (!sources.count) return;
    encodeChain(s, sources, sourceOffsets, destinations, destinationOffsets, initial, outputs,
        options, weights, training, temporaryTraining, nil);
    consumeSources(sources, NO);
    CNNConsumeState(initial);
}

void RNNEncodeImages(MPSRNNImageInferenceLayer *kernel, id<MTLCommandBuffer> command, NSArray<MPSRNNModel *> *models,
    NSArray<MPSImage *> *sources, NSArray<MPSImage *> *destinations, MPSRNNRecurrentImageState *initial,
    NSMutableArray *outputs, RNNOutputOptions options, MPSRNNRecurrentImageState *result, BOOL consume) {
    validateCommand(kernel, command);
    RNNSequence s = {kernel, command, models, imageGeometry(sources.firstObject), YES, NO};
    validateStack(models, inputSize(models));
    checkSources(s, sources, NULL, destinations, NULL, outputSize(models), nil, 0);
    if (!sources.count) return;
    encodeChain(s, sources, NULL, destinations, NULL, initial, outputs, options, nil, nil, NO, result);
    if (consume) consumeSources(sources, YES);
    CNNConsumeState(initial);
}

void RNNEncodeBidirectional(MPSKernel *kernel, id<MTLCommandBuffer> command, NSArray<MPSRNNModel *> *models,
    NSArray *sources, NSArray *forward, NSArray *backward, MPSRNNBidirectionalCombineMode mode, BOOL image) {
    validateCommand(kernel, command);
    CNNRequire(mode <= MPSRNNBidirectionalCombineModeConcatenate, @"Invalid RNN bidirectional combination");
    NSMutableArray<MPSRNNModel *> *f = [NSMutableArray array], *b = [NSMutableArray array];
    for (MPSRNNModel *model in models) {
        [(model->direction == MPSRNNSequenceDirectionForward ? f : b) addObject:model];
    }
    validateStack(f, inputSize(models));
    validateStack(b, inputSize(models));
    NSUInteger fc = outputSize(f), bc = outputSize(b);
    BOOL separate = mode == MPSRNNBidirectionalCombineModeNone;
    CNNRequire(separate ? backward != nil : mode != MPSRNNBidirectionalCombineModeAdd || fc == bc,
        @"RNN bidirectional outputs do not match the combination mode");
    NSUInteger channels = mode == MPSRNNBidirectionalCombineModeConcatenate ? MPSCheckedAdd(fc, bc) : fc;
    RNNGeometry geo = image ? imageGeometry(sources.firstObject) : (RNNGeometry){1, 1, RNNMatrixCapacity(sources, nil)};
    RNNSequence s = {kernel, command, f, geo, image, NO};
    checkSources(s, sources, NULL, forward, NULL, channels, separate ? backward : nil, bc);
    if (!sources.count) return;
    RNNOutputOptions options = {0};
    NSArray *fr = encodeChain(s, sources, NULL, separate ? forward : nil, NULL, nil, nil, options, nil, nil, NO, nil);
    s.models = b;
    s.reversed = YES;
    NSArray *br = encodeChain(s, sources, NULL, separate ? backward : nil, NULL, nil, nil, options, nil, nil, NO, nil);
    if (!separate) {
        for (NSUInteger t = 0; t < sources.count; ++t) {
            NSUInteger rows = rowsAt(s, sources, t), elements = MPSCheckedMultiply(rows, channels);
            id<MTLBuffer> result = RNNBuffer(kernel.device, elements);
            RNNCombine p = {CNNSize(rows), CNNSize(fc), CNNSize(bc), (uint32_t)mode};
            RNNDispatch(kernel, command, @"rnnCombine", &p, sizeof(p), @[fr[t], br[t], result], elements);
            storeDestination(s, forward[t], result, rows, channels, 0);
        }
    }
    consumeSources(sources, image);
}
#endif
