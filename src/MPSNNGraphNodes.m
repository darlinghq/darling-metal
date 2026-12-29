// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSNNGraphInternal.h"
#import "MPSNNGraphPlan.h"

#if __OBJC2__
@interface MPSNNImageNode ()
- (instancetype)mpsInitWithProducer:(MPSNNFilterNode *)producer properties:(NSMutableDictionary *)properties;
@end

@interface MPSNNStateNode ()
- (instancetype)mpsInitWithProducer:(MPSNNFilterNode *)producer properties:(NSMutableDictionary *)properties;
@end

#define NODE_OBJECT(type, getter, setter, key) \
- (type)getter { return self.mpsProperties[key]; } \
- (void)setter:(type)value { \
    if (value) self.mpsProperties[key] = value; \
    else [self.mpsProperties removeObjectForKey:key]; \
}
#define NODE_BOOL(getter, setter) \
- (BOOL)getter { return [self.mpsProperties[@#getter] boolValue]; } \
- (void)setter:(BOOL)value { self.mpsProperties[@#getter] = @(value); }

@implementation MPSNNImageNode {
    MPSNNFilterNode *_producer;
    NSMutableDictionary *_properties;
}

- (instancetype)mpsInitWithProducer:(MPSNNFilterNode *)producer properties:(NSMutableDictionary *)properties {
    if ((self = [super init])) {
        _producer = [producer retain];
        _properties = [properties retain];
    }
    return self;
}

- (instancetype)initWithHandle:(NSObject<MPSHandle> *)handle {
    if ((self = [self mpsInitWithProducer:nil properties:[NSMutableDictionary dictionary]]))
        self.handle = handle;
    return self;
}

+ (instancetype)nodeWithHandle:(NSObject<MPSHandle> *)handle {
    return [[[self alloc] initWithHandle:handle] autorelease];
}

+ (instancetype)exportedNodeWithHandle:(NSObject<MPSHandle> *)handle {
    MPSNNImageNode *node = [self nodeWithHandle:handle];
    node.exportFromGraph = YES;
    return node;
}

- (MPSNNFilterNode *)mpsProducer { return _producer; }
- (NSMutableDictionary *)mpsProperties { return _properties; }
NODE_OBJECT(id<MPSHandle>, handle, setHandle, @"handle")
NODE_BOOL(exportFromGraph, setExportFromGraph)
NODE_BOOL(synchronizeResource, setSynchronizeResource)
NODE_BOOL(stopGradient, setStopGradient)

- (MPSImageFeatureChannelFormat)format { return [_properties[@"format"] unsignedIntegerValue]; }
- (void)setFormat:(MPSImageFeatureChannelFormat)value { _properties[@"format"] = @(value); }
- (id<MPSImageAllocator>)imageAllocator { return _properties[@"allocator"] ?: [MPSTemporaryImage defaultAllocator]; }
- (void)setImageAllocator:(id<MPSImageAllocator>)allocator {
    if (allocator) _properties[@"allocator"] = allocator;
    else [_properties removeObjectForKey:@"allocator"];
}

- (void)dealloc {
    [_producer mpsRemoveImage:self];
    [_producer release];
    [_properties release];
    [super dealloc];
}
@end

@implementation MPSNNStateNode {
    MPSNNFilterNode *_producer;
    NSMutableDictionary *_properties;
}

- (instancetype)mpsInitWithProducer:(MPSNNFilterNode *)producer properties:(NSMutableDictionary *)properties {
    if ((self = [super init])) {
        _producer = [producer retain];
        _properties = [properties retain];
    }
    return self;
}

- (MPSNNFilterNode *)mpsProducer { return _producer; }
- (NSMutableDictionary *)mpsProperties { return _properties; }
NODE_OBJECT(id<MPSHandle>, handle, setHandle, @"handle")
NODE_BOOL(exportFromGraph, setExportFromGraph)
NODE_BOOL(synchronizeResource, setSynchronizeResource)

- (void)dealloc {
    [_producer mpsRemoveState:self];
    [_producer release];
    [_properties release];
    [super dealloc];
}
@end

#undef NODE_OBJECT
#undef NODE_BOOL

static NSArray<MPSNNImageNode *> *trainingOrder(MPSNNImageNode *root) {
    NSArray<MPSNNImageNode *> *forward = MPSNNOrderedNodes(@[root], YES, NULL);
    NSUInteger count = forward.count;
    NSMutableData *nodeData = [NSMutableData dataWithLength:MPSCheckedMultiply(count, sizeof(MPSNNPlanNode))];
    MPSNNPlanNode *nodes = nodeData.mutableBytes;
    NSMapTable *indexes = [NSMapTable strongToStrongObjectsMapTable];
    NSMutableArray *edges = [NSMutableArray arrayWithCapacity:count];
    for (NSUInteger i = 0; i < count; ++i) {
        MPSNNImageNode *image = forward[i];
        MPSNNFilterNode *producer = image.mpsProducer;
        [indexes setObject:@(i) forKey:image];
        if (image.stopGradient || !MPSNNGradientClass(producer.class))
            continue;
        NSUInteger inputs = producer.mpsInputs.count;
        if ([producer isKindOfClass:[MPSNNForwardLossNode class]])
            inputs = MIN(inputs, 2);
        NSMutableData *buffer = [NSMutableData dataWithLength:MPSCheckedMultiply(inputs, sizeof(size_t))];
        size_t *positions = buffer.mutableBytes;
        for (NSUInteger j = 0; j < inputs; ++j) {
            MPSNNImageNode *source = producer.mpsInputs[j];
            if (!source.stopGradient)
                positions[nodes[i].inputCount++] = [[indexes objectForKey:source] unsignedIntegerValue];
        }
        nodes[i].inputs = positions;
        [edges addObject:buffer];
    }
    NSMutableData *orderData = [NSMutableData dataWithLength:MPSCheckedMultiply(count, sizeof(size_t))];
    NSMutableData *counts = [NSMutableData dataWithLength:MPSCheckedMultiply(count, sizeof(size_t))];
    size_t *order = orderData.mutableBytes, length = 0;
    CNNRequire(MPSNNBuildGradientPlan(nodes, count, count - 1, order, &length, counts.mutableBytes),
        @"Invalid training graph order");
    NSMutableArray *result = [NSMutableArray arrayWithCapacity:length];
    for (size_t i = 0; i < length; ++i)
        [result addObject:forward[order[i]]];
    return result;
}

@implementation MPSNNFilterNode {
    NSArray *_inputs, *_inputStates;
    NSMutableDictionary *_settings;
    NSMutableDictionary *_imageProperties, *_stateProperties;
    MPSNNImageNode *_image;
    MPSNNStateNode *_state;
    id<MPSNNPadding> _paddingPolicy;
    NSString *_label;
}

- (instancetype)mpsInitWithImages:(NSArray *)images states:(NSArray *)states settings:(NSDictionary *)settings {
    if ((self = [super init])) {
        _inputs = [images copy];
        _inputStates = [states copy];
        _settings = settings ? [settings mutableCopy] : [[NSMutableDictionary alloc] init];
        _imageProperties = [[NSMutableDictionary alloc] init];
        _stateProperties = [[NSMutableDictionary alloc] init];
    }
    return self;
}

@synthesize label = _label, paddingPolicy = _paddingPolicy;

- (NSArray *)mpsInputs { return _inputs; }
- (NSArray *)mpsInputStates { return _inputStates; }
- (NSMutableDictionary *)mpsSettings { return _settings; }

- (MPSNNImageNode *)resultImage {
    // The placeholder owns its producer, so a graph can be built from its result image alone.
    if (!_image)
        _image = [[[MPSNNImageNode alloc] mpsInitWithProducer:self properties:_imageProperties] autorelease];
    return _image;
}

- (MPSNNStateNode *)resultState {
    Class cls = MPSNNResultStateClass(self.class);
    if (!_state && cls)
        _state = [[[cls alloc] mpsInitWithProducer:self properties:_stateProperties] autorelease];
    return _state;
}

- (NSArray *)resultStates { return self.resultState ? @[self.resultState] : nil; }
- (void)mpsRemoveImage:(MPSNNImageNode *)image { if (_image == image) _image = nil; }
- (void)mpsRemoveState:(MPSNNStateNode *)state { if (_state == state) _state = nil; }

- (MPSNNGradientFilterNode *)gradientFilterWithSource:(MPSNNImageNode *)gradient {
    return [self gradientFilterWithSources:@[gradient]];
}

- (MPSNNGradientFilterNode *)gradientFilterWithSources:(NSArray<MPSNNImageNode *> *)gradients {
    NSArray *result = [self gradientFiltersWithSources:gradients];
    CNNRequire(result.count <= 1, @"The filter has more than one gradient");
    return result.firstObject;
}

- (NSArray<MPSNNGradientFilterNode *> *)gradientFiltersWithSource:(MPSNNImageNode *)gradient {
    return [self gradientFiltersWithSources:@[gradient]];
}

- (NSArray<MPSNNGradientFilterNode *> *)gradientFiltersWithSources:(NSArray<MPSNNImageNode *> *)gradients {
    CNNRequire(gradients.count == 1, @"A filter needs one output gradient");
    return MPSNNMakeGradients(self, gradients.firstObject);
}

- (NSArray<MPSNNFilterNode *> *)trainingGraphWithSourceGradient:(MPSNNImageNode *)gradient
    nodeHandler:(MPSGradientNodeBlock)handler {
    MPSNNImageNode *output = self.resultImage;
    BOOL isSeed = [self isKindOfClass:[MPSCNNLossNode class]] || [self isKindOfClass:[MPSCNNYOLOLossNode class]] ||
        [self isKindOfClass:[MPSNNInitialGradientNode class]];
    MPSNNImageNode *root = isSeed ? self.mpsInputs.firstObject : output;
    NSArray *order = trainingOrder(root);
    NSMapTable *contributions = [NSMapTable strongToStrongObjectsMapTable];
    NSMutableArray *terminals = [NSMutableArray array];
    [contributions setObject:[NSMutableArray arrayWithObject:gradient ?: output] forKey:root];
    for (MPSNNImageNode *image in order) {
        NSArray *incoming = [contributions objectForKey:image];
        if (!incoming.count || image.stopGradient)
            continue;
        MPSNNImageNode *combined = incoming.firstObject;
        for (NSUInteger i = 1; i < incoming.count; ++i) {
            MPSNNAdditionNode *sum = [MPSNNAdditionNode nodeWithLeftSource:combined rightSource:incoming[i]];
            if (handler) handler(sum, nil, image, combined);
            else sum.resultImage.handle = image.handle;
            combined = sum.resultImage;
        }
        MPSNNFilterNode *forward = image.mpsProducer;
        if (!forward) {
            if (combined.mpsProducer)
                [terminals addObject:combined.mpsProducer];
            continue;
        }
        NSArray *backward = [forward gradientFiltersWithSource:combined];
        if (!backward.count) {
            if (combined.mpsProducer && combined != image)
                [terminals addObject:combined.mpsProducer];
            continue;
        }
        for (NSUInteger i = 0; i < backward.count; ++i) {
            id entry = backward[i];
            MPSNNImageNode *input = forward.mpsInputs[i];
            if (entry == [NSNull null] || input.stopGradient)
                continue;
            MPSNNFilterNode *filter = entry;
            if (handler) handler(filter, forward, input, combined);
            else filter.resultImage.handle = input.handle;
            NSMutableArray *parts = [contributions objectForKey:input];
            if (!parts) {
                parts = [NSMutableArray array];
                [contributions setObject:parts forKey:input];
            }
            [parts addObject:filter.resultImage];
        }
    }
    return terminals.count ? terminals : nil;
}

- (void)dealloc {
    [_inputs release];
    [_inputStates release];
    [_settings release];
    [_imageProperties release];
    [_stateProperties release];
    [_paddingPolicy release];
    [_label release];
    [super dealloc];
}
@end

@implementation MPSNNLabelsNode
- (instancetype)initWithHandle:(NSObject<MPSHandle> *)handle {
    if ((self = [self mpsInitWithProducer:nil properties:[NSMutableDictionary dictionary]]))
        self.handle = handle;
    return self;
}
@end

#else
#pragma clang diagnostic ignored "-Wincomplete-implementation"
#pragma clang diagnostic ignored "-Wobjc-property-implementation"
@implementation MPSNNImageNode
@end
@implementation MPSNNStateNode
@end
@implementation MPSNNFilterNode
@end
@implementation MPSNNLabelsNode
@end
#endif

@implementation MPSNNGradientFilterNode
@end
@implementation MPSNNGradientStateNode
@end
@implementation MPSNNBinaryGradientStateNode
@end
@implementation MPSNNMultiaryGradientStateNode
@end
@implementation MPSCNNConvolutionGradientStateNode
@end
@implementation MPSCNNConvolutionTransposeGradientStateNode
@end
@implementation MPSNNArithmeticGradientStateNode
@end
