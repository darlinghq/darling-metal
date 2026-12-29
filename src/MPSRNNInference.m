// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSRNNInternal.h"

#if __OBJC2__
#define RNN_INFERENCE_PROPERTIES \
- (NSUInteger)inputFeatureChannels { return _models.firstObject->config.input; } \
- (NSUInteger)outputFeatureChannels { return _models.lastObject->config.output; } \
- (NSUInteger)numberOfLayers { return _models.count; } \
- (BOOL)recurrentOutputIsTemporary { return _output.temporary; } \
- (void)setRecurrentOutputIsTemporary:(BOOL)value { _output.temporary = value; } \
- (BOOL)storeAllIntermediateStates { return _output.all; } \
- (void)setStoreAllIntermediateStates:(BOOL)value { _output.all = value; } \
- (MPSRNNBidirectionalCombineMode)bidirectionalCombineMode { return _output.combination; } \
- (void)setBidirectionalCombineMode:(MPSRNNBidirectionalCombineMode)value { \
    CNNRequire(value <= MPSRNNBidirectionalCombineModeConcatenate, @"Invalid RNN combination mode"); \
    _output.combination = value; \
}

#define RNN_INFERENCE_DESCRIPTOR_INIT(selector, argument, image) \
- (instancetype)initWithDevice:(id<MTLDevice>)device selector { \
    if ((self = [super initWithDevice:device])) { \
        @try { \
            _models = [RNNModels(device, argument, image) copy]; \
            if (!_models) { [self release]; return nil; } \
            self.label = _models.firstObject->sourceLabel; \
        } @catch (id exception) { [self release]; @throw; } \
    } \
    return self; \
}

#define RNN_INFERENCE_INIT(image) \
RNN_INFERENCE_DESCRIPTOR_INIT(rnnDescriptor:(const MPSRNNDescriptor *)descriptor, (descriptor ? @[descriptor] : nil), image) \
RNN_INFERENCE_DESCRIPTOR_INIT(rnnDescriptors:(NSArray<const MPSRNNDescriptor *> *)descriptors, descriptors, image) \
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device { \
    if ((self = [super initWithCoder:coder device:device])) { \
        @try { \
            _models = [RNNDecodeModels(device, coder) copy]; \
            _output = RNNDecodeOptions(coder); \
        } @catch (id exception) { [self release]; @throw; } \
    } \
    return self; \
} \
- (void)encodeWithCoder:(NSCoder *)coder { \
    [super encodeWithCoder:coder]; \
    RNNEncodeModels(coder, _models); \
    RNNEncodeOptions(coder, _output); \
} \
- (instancetype)mpsInitWithDevice:(id<MTLDevice>)device models:(NSArray<MPSRNNModel *> *)models { \
    if ((self = [super initWithDevice:device])) { \
        @try { _models = [RNNCopyModels(device, models) copy]; } \
        @catch (id exception) { [self release]; @throw; } \
    } \
    return self; \
} \
- (void)dealloc { [_models release]; [super dealloc]; }

#else
#define RNN_INFERENCE_PROPERTIES \
MPS_MATRIX_UNAVAILABLE_GETTER(NSUInteger, inputFeatureChannels) \
MPS_MATRIX_UNAVAILABLE_GETTER(NSUInteger, outputFeatureChannels) \
MPS_MATRIX_UNAVAILABLE_GETTER(NSUInteger, numberOfLayers) \
MPS_MATRIX_UNAVAILABLE_PROPERTY(BOOL, recurrentOutputIsTemporary, setRecurrentOutputIsTemporary) \
MPS_MATRIX_UNAVAILABLE_PROPERTY(BOOL, storeAllIntermediateStates, setStoreAllIntermediateStates) \
MPS_MATRIX_UNAVAILABLE_PROPERTY(MPSRNNBidirectionalCombineMode, bidirectionalCombineMode, setBidirectionalCombineMode)

#define RNN_INFERENCE_INIT(image) \
- (instancetype)initWithDevice:(id<MTLDevice>)device rnnDescriptor:(const MPSRNNDescriptor *)descriptor { \
    [self release]; return nil; \
} \
- (instancetype)initWithDevice:(id<MTLDevice>)device rnnDescriptors:(NSArray<const MPSRNNDescriptor *> *)descriptors { \
    [self release]; return nil; \
} \
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device { \
    [self release]; return nil; \
}
#endif

@implementation MPSRNNMatrixInferenceLayer {
#if __OBJC2__
    NSArray<MPSRNNModel *> *_models;
    RNNOutputOptions _output;
#endif
}
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    [self release];
    return nil;
}

RNN_INFERENCE_PROPERTIES
RNN_INFERENCE_INIT(NO)

- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
#if __OBJC2__
    MPSRNNMatrixInferenceLayer *copy = [[[self class] allocWithZone:zone] mpsInitWithDevice:device ?: self.device models:_models];
    if (copy) {
        copy->_output = _output;
        copy.label = self.label;
        copy.options = self.options;
    }
    return copy;
#else
    return nil;
#endif
}

- (void)encodeSequenceToCommandBuffer:(id<MTLCommandBuffer>)command sourceMatrices:(NSArray<MPSMatrix *> *)sources
    sourceOffsets:(NSUInteger *)sourceOffsets destinationMatrices:(NSArray<MPSMatrix *> *)destinations
    destinationOffsets:(NSUInteger *)destinationOffsets recurrentInputState:(MPSRNNRecurrentMatrixState *)initial
    recurrentOutputStates:(NSMutableArray<MPSRNNRecurrentMatrixState *> *)outputs {
#if __OBJC2__
    RNNEncodeMatrices(self, command, _models, sources, sourceOffsets, destinations, destinationOffsets,
        initial, outputs, _output, nil, nil, NO);
#else
    RNNRequiresDevice();
#endif
}

- (void)encodeSequenceToCommandBuffer:(id<MTLCommandBuffer>)command sourceMatrices:(NSArray<MPSMatrix *> *)sources
    destinationMatrices:(NSArray<MPSMatrix *> *)destinations recurrentInputState:(MPSRNNRecurrentMatrixState *)initial
    recurrentOutputStates:(NSMutableArray<MPSRNNRecurrentMatrixState *> *)outputs {
    [self encodeSequenceToCommandBuffer:command sourceMatrices:sources sourceOffsets:NULL destinationMatrices:destinations
        destinationOffsets:NULL recurrentInputState:initial recurrentOutputStates:outputs];
}

- (void)encodeBidirectionalSequenceToCommandBuffer:(id<MTLCommandBuffer>)command sourceSequence:(NSArray<MPSMatrix *> *)sources
    destinationForwardMatrices:(NSArray<MPSMatrix *> *)forward destinationBackwardMatrices:(NSArray<MPSMatrix *> *)backward {
#if __OBJC2__
    RNNEncodeBidirectional(self, command, _models, sources, forward, backward, _output.combination, NO);
#else
    RNNRequiresDevice();
#endif
}
@end

@implementation MPSRNNImageInferenceLayer {
#if __OBJC2__
    NSArray<MPSRNNModel *> *_models;
    RNNOutputOptions _output;
#endif
}
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    [self release];
    return nil;
}

RNN_INFERENCE_PROPERTIES
RNN_INFERENCE_INIT(YES)

- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
#if __OBJC2__
    return [super copyWithZone:zone device:device];
#else
    return nil;
#endif
}

#if __OBJC2__
- (instancetype)mpsNewCopyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSRNNImageInferenceLayer *copy = [[[self class] allocWithZone:zone] mpsInitWithDevice:device models:_models];
    if (copy) copy->_output = _output;
    return copy;
}

- (NSUInteger)mpsOutputChannels:(NSArray<MPSImage *> *)sources { return self.outputFeatureChannels; }

- (MPSImageDescriptor *)destinationImageDescriptorForSourceImages:(NSArray<MPSImage *> *)sources
    sourceStates:(NSArray<MPSState *> *)states {
    MPSImage *source = sources.firstObject;
    NSUInteger features = MPSCheckedAdd(self.outputFeatureChannels, self.destinationFeatureChannelOffset);
    return [MPSImageDescriptor imageDescriptorWithChannelFormat:source.featureChannelFormat
        width:source.width height:source.height featureChannels:features numberOfImages:source.numberOfImages
        usage:MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite | MTLTextureUsagePixelFormatView];
}

- (void)mpsEncode:(id<MTLCommandBuffer>)command images:(NSArray<MPSImage *> *)sources
    state:(MPSState *)result destination:(MPSImage *)destination {
    RNNEncodeImages(self, command, _models, sources, @[destination], nil, nil, _output, (id)result, NO);
}

- (MPSState *)resultStateForSourceImage:(MPSImage *)source sourceStates:(NSArray<MPSState *> *)states
    destinationImage:(MPSImage *)destination {
    RNNGeometry g = {source.width, source.height, source.numberOfImages};
    return RNNState(self, nil, _models, g, YES, NO);
}

- (MPSState *)temporaryResultStateForCommandBuffer:(id<MTLCommandBuffer>)command sourceImage:(MPSImage *)source
    sourceStates:(NSArray<MPSState *> *)states destinationImage:(MPSImage *)destination {
    RNNGeometry g = {source.width, source.height, source.numberOfImages};
    return RNNState(self, command, _models, g, YES, YES);
}
#endif

- (void)encodeSequenceToCommandBuffer:(id<MTLCommandBuffer>)command sourceImages:(NSArray<MPSImage *> *)sources
    destinationImages:(NSArray<MPSImage *> *)destinations recurrentInputState:(MPSRNNRecurrentImageState *)initial
    recurrentOutputStates:(NSMutableArray<MPSRNNRecurrentImageState *> *)outputs {
#if __OBJC2__
    RNNEncodeImages(self, command, _models, sources, destinations, initial, outputs, _output, nil, YES);
#else
    RNNRequiresDevice();
#endif
}

- (void)encodeBidirectionalSequenceToCommandBuffer:(id<MTLCommandBuffer>)command sourceSequence:(NSArray<MPSImage *> *)sources
    destinationForwardImages:(NSArray<MPSImage *> *)forward destinationBackwardImages:(NSArray<MPSImage *> *)backward {
#if __OBJC2__
    RNNEncodeBidirectional(self, command, _models, sources, forward, backward, _output.combination, YES);
#else
    RNNRequiresDevice();
#endif
}
@end
