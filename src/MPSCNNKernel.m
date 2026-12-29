// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSCNNInternal.h"
#import <Metal/stubs.h>

#if __OBJC2__
#import <stdlib.h>

static const CNNSource defaultSource = {
    .channelLimit = NSUIntegerMax, .width = 1, .height = 1,
    .strideX = 1, .strideY = 1, .dilationX = 1, .dilationY = 1,
};

@interface MPSCNNConfiguration : NSObject {
@public
    MTLRegion clip;
    NSUInteger channelOffset, count;
    id<MPSNNPadding> padding;
    id<MPSImageAllocator> allocator;
    CNNSource *sources;
}
- (instancetype)initWithCount:(NSUInteger)count;
- (void)decode:(NSCoder *)coder;
- (void)encode:(NSCoder *)coder;
- (void)copyTo:(MPSCNNConfiguration *)copy;
@end

// Our own class, and under secure coding whatever the caller allowed for a class of its own.
static id decodeAllowed(NSCoder *coder, Class own, NSString *key) {
    if (!coder.requiresSecureCoding) {
        return [coder decodeObjectForKey:key];
    }
    NSMutableSet *classes = [NSMutableSet setWithObject:own];
    if (coder.allowedClasses) {
        [classes unionSet:coder.allowedClasses];
    }
    return [coder decodeObjectOfClasses:classes forKey:key];
}

@implementation MPSCNNConfiguration
- (instancetype)initWithCount:(NSUInteger)size {
    CNNRequire(size > 0, @"A CNN kernel needs a source image");
    if ((self = [super init])) {
        count = size;
        NSUInteger bytes = MPSCheckedMultiply(size, sizeof(*sources));
        sources = malloc(bytes);
        if (!sources) {
            [self release];
            [NSException raise:NSMallocException format:@"Could not allocate CNN source geometry"];
        }
        for (NSUInteger i = 0; i < size; ++i) {
            sources[i] = defaultSource;
        }
        clip = MPSRectNoClip;
        padding = [[MPSNNDefaultPadding paddingWithMethod:MPSNNPaddingMethodSizeSame] retain];
        allocator = [[MPSTemporaryImage defaultAllocator] retain];
    }
    return self;
}

// Darling's keyed archive holds named properties.
- (void)decode:(NSCoder *)coder {
    clip = MPSImageDecodeClip(coder);
    channelOffset = (NSUInteger)[coder decodeInt64ForKey:@"destinationFeatureChannelOffset"];
    if ([coder containsValueForKey:@"paddingMethod"]) {
        [padding release];
        padding = [[MPSNNDefaultPadding paddingWithMethod:(NSUInteger)[coder decodeInt64ForKey:@"paddingMethod"]] retain];
    } else {
        id decoded = decodeAllowed(coder, [MPSNNDefaultPadding class], @"padding");
        CNNRequire([decoded conformsToProtocol:@protocol(MPSNNPadding)], @"The archive needs a CNN padding policy");
        [padding release];
        padding = [decoded retain];
    }
    if ([coder containsValueForKey:@"allocator"]) {
        id decoded = decodeAllowed(coder, [(id)[MPSImage defaultAllocator] class], @"allocator");
        CNNRequire([decoded conformsToProtocol:@protocol(MPSImageAllocator)], @"The archive needs a CNN image allocator");
        [allocator release];
        allocator = [decoded retain];
    }
    for (NSUInteger i = 0; i < count; ++i) {
        NSString *key = [NSString stringWithFormat:@"source.%lu", (unsigned long)i];
        CNNSource *source = &sources[i];
        source->offset = MPSImageDecodeOffset(coder, key);
        NSArray *values = [coder decodeObjectOfClasses:[NSSet setWithObjects:[NSArray class], [NSNumber class], nil]
                                                  forKey:[key stringByAppendingString:@".geometry"]];
        CNNRequire(values.count == 9, @"Invalid CNN source geometry in archive");
        NSUInteger strideX = [values[5] unsignedIntegerValue], strideY = [values[6] unsignedIntegerValue];
        if (!strideX || !strideY) {
            // Validate the window independently of an arithmetic broadcast axis.
            NSMutableArray *window = [[values mutableCopy] autorelease];
            window[5] = @(MAX(strideX, 1));
            window[6] = @(MAX(strideY, 1));
            values = window;
        }
        CNNSetWindow(source, [values[3] unsignedIntegerValue], [values[4] unsignedIntegerValue],
            [values[5] unsignedIntegerValue], [values[6] unsignedIntegerValue],
            [values[7] unsignedIntegerValue], [values[8] unsignedIntegerValue]);
        source->strideX = strideX;
        source->strideY = strideY;
        source->channelOffset = [values[0] unsignedIntegerValue];
        source->channelLimit = [values[1] unsignedIntegerValue];
        source->edge = [values[2] unsignedIntegerValue];
    }
}

- (void)encode:(NSCoder *)coder {
    MPSImageEncodeClip(coder, clip);
    [coder encodeInt64:channelOffset forKey:@"destinationFeatureChannelOffset"];
    // A default policy without a custom step is its method alone; secure decoding has no class for it otherwise.
    if ([padding isMemberOfClass:[MPSNNDefaultPadding class]] && !(padding.paddingMethod & MPSNNPaddingMethodCustom)) {
        [coder encodeInt64:padding.paddingMethod forKey:@"paddingMethod"];
    } else {
        [coder encodeObject:padding forKey:@"padding"];
    }
    if (allocator != [MPSTemporaryImage defaultAllocator]) {
        [coder encodeObject:allocator forKey:@"allocator"];
    }
    for (NSUInteger i = 0; i < count; ++i) {
        NSString *key = [NSString stringWithFormat:@"source.%lu", (unsigned long)i];
        CNNSource s = sources[i];
        MPSImageEncodeOffset(coder, s.offset, key);
        [coder encodeObject:@[@(s.channelOffset), @(s.channelLimit), @(s.edge), @(s.width), @(s.height),
            @(s.strideX), @(s.strideY), @(s.dilationX), @(s.dilationY)] forKey:[key stringByAppendingString:@".geometry"]];
    }
}

- (void)copyTo:(MPSCNNConfiguration *)copy {
    copy->clip = clip;
    copy->channelOffset = channelOffset;
    [copy->padding release];
    copy->padding = [padding retain];
    [copy->allocator release];
    copy->allocator = [allocator retain];
    memcpy(copy->sources, sources, count * sizeof(*sources));
}

- (void)dealloc {
    [padding release];
    [allocator release];
    free(sources);
    [super dealloc];
}
@end

typedef struct CNNBatchReads {
    struct CNNBatchReads *parent;
    NSHashTable *objects;
    NSUInteger index;
} CNNBatchReads;

static __thread CNNBatchReads *batchReads;

typedef struct CNNGraphReads {
    struct CNNGraphReads *parent;
    NSHashTable *sources;
    NSHashTable *used;
} CNNGraphReads;

static __thread CNNGraphReads *graphReads;

// The kernels of a graph leave its source images alone; afterwards each is read as often as the graph says it is used.
void CNNWithGraphSourceImages(NSArray<NSArray *> *sources, NSArray<NSNumber *> *reads, void (^encode)(void)) {
    const NSPointerFunctionsOptions options = NSPointerFunctionsObjectPointerPersonality;
    CNNGraphReads scope = {graphReads, [NSHashTable hashTableWithOptions:options],
        [NSHashTable hashTableWithOptions:options]};
    for (NSArray *images in sources)
        for (MPSImage *image in images)
            [scope.sources addObject:image];
    graphReads = &scope;
    @try {
        encode();
    } @finally {
        graphReads = scope.parent;
        NSUInteger index = 0;
        for (NSArray *images in sources) {
            const NSUInteger count = [reads[index++] unsignedIntegerValue];
            NSHashTable *seen = [NSHashTable hashTableWithOptions:options];
            for (MPSImage *image in images) {
                if ([scope.used containsObject:image] && ![seen containsObject:image]) {
                    [seen addObject:image];
                    for (NSUInteger i = 0; i < count; ++i)
                        CNNConsumeImage(image);
                }
            }
        }
    }
}


static void consumeNow(id object) {
    if ([object isKindOfClass:[MPSImage class]]) {
        if (graphReads && [graphReads->sources containsObject:object]) {
            [graphReads->used addObject:object];
            return;
        }
        [object mpsConsumeRead];
    } else if ([(MPSState *)object isTemporary]) {
        MPSState *state = object;
        CNNRequire(state.readCount != 0, @"The CNN source state has expired");
        state.readCount--;
    }
}

void CNNBeginBatch(void) {
    CNNBatchReads *scope = malloc(sizeof(*scope));
    if (!scope) {
        [NSException raise:NSMallocException format:@"Could not allocate CNN batch state"];
    }
    scope->parent = batchReads;
    scope->index = 0;
    scope->objects = [[NSHashTable alloc] initWithOptions:NSPointerFunctionsObjectPointerPersonality capacity:0];
    batchReads = scope;
}

void CNNSetBatchIndex(NSUInteger index) {
    if (batchReads) batchReads->index = index;
}

NSUInteger CNNBatchIndex(void) {
    return batchReads ? batchReads->index : 0;
}

void CNNEndBatch(void) {
    CNNBatchReads *scope = batchReads;
    batchReads = scope->parent;
    @try {
        if (batchReads) {
            for (id object in scope->objects) {
                [batchReads->objects addObject:object];
            }
        } else {
            for (id object in scope->objects) {
                consumeNow(object);
            }
        }
    } @finally {
        [scope->objects release];
        free(scope);
    }
}

static void consume(id object) {
    if (batchReads) {
        [batchReads->objects addObject:object];
    } else {
        consumeNow(object);
    }
}

void CNNConsumeImage(MPSImage *image) {
    consume(image);
}

void CNNConsumeState(MPSState *state) {
    if (state.isTemporary) {
        consume(state);
    }
}

void CNNCheckBatch(NSArray *batch, NSUInteger count) {
    CNNRequire(batch.count == count, @"CNN batch counts must match");
    for (id item in batch) {
        if ([item isKindOfClass:[MPSImage class]]) {
            CNNRequire([(MPSImage *)item numberOfImages] == 1, @"CNN batch members must be single images");
        }
    }
}

NSArray *CNNStateRow(NSArray<MPSStateBatch *> *batches, NSUInteger index, NSUInteger count) {
    if (!batches.count) {
        return nil;
    }
    NSMutableArray *states = [NSMutableArray arrayWithCapacity:batches.count];
    for (MPSStateBatch *batch in batches) {
        CNNCheckBatch(batch, count);
        [states addObject:batch[index]];
    }
    return states;
}

static NSUInteger paddedDimension(NSUInteger length, NSUInteger window, NSUInteger stride,
                                 BOOL reverse, MPSNNPaddingMethod method, BOOL vertical, NSInteger *offset) {
    NSInteger style;
    switch (method & MPSNNPaddingMethodSizeMask) {
    case MPSNNPaddingMethodSizeValidOnly: style = -1; break;
    case MPSNNPaddingMethodSizeFull: style = 1; break;
    default: style = 0; break;
    }
    int64_t k = (int64_t)window, s = (int64_t)stride, l = (int64_t)length;
    int64_t size = reverse ? (l - 1) * s + 1 + style * (k - 1) :
                             (l + style * (k - 1) + s - 1) / s;
    size = MAX(size, 0);
    uint32_t result = CNNSize((NSUInteger)size);
    int64_t extra = (size - 1) * s + k - l;
    int64_t before = 0;
    switch (method & MPSNNPaddingMethodAlignMask) {
    case MPSNNPaddingMethodAlignTopLeft: before = extra; break;
    case MPSNNPaddingMethodAlignBottomRight: break;
    default: {
        BOOL remainderBefore = !(method & (vertical ? 8 : 4));
        before = (extra + remainderBefore) / 2;
        break;
    }
    }
    *offset = (NSInteger)(k / 2 - before);
    return result;
}

static MPSImageDescriptor *suggestedDescriptor(id<MPSCNNInternal> kernel, NSArray<MPSImage *> *images) {
    CNNRequire(images.count == kernel.mpsSourceCount, @"Wrong number of CNN source images");
    BOOL backwards = kernel.isBackwards;
    MPSNNPaddingMethod method = kernel.padding.paddingMethod;
    NSUInteger width = NSUIntegerMax, height = NSUIntegerMax, count = NSUIntegerMax;
    MPSImageFeatureChannelFormat format = images[0].featureChannelFormat;
    for (NSUInteger i = 0; i < images.count; ++i) {
        MPSImage *image = images[i];
        format = MIN(format, image.featureChannelFormat);
        CNNSource *s = [kernel mpsSourceAtIndex:i];
        NSUInteger windowX = (s->width - 1) * s->dilationX + 1;
        NSUInteger windowY = (s->height - 1) * s->dilationY + 1;
        width = MIN(width, paddedDimension(image.width, windowX, s->strideX, backwards, method, NO, &s->offset.x));
        height = MIN(height, paddedDimension(image.height, windowY, s->strideY, backwards, method, YES, &s->offset.y));
        count = MIN(count, image.numberOfImages);
        s->offset.z = 0;
    }
    // QUIRK: an allocated result takes the lowest MPSImageFeatureChannelFormat value among
    // the sources. Evidence: black box on macOS 27.3, arm64 (tier 2), forward kernels.
    // Test: guest/mps_measured.m.
    return [MPSImageDescriptor imageDescriptorWithChannelFormat:format width:width height:height
        featureChannels:MPSCheckedAdd(kernel.destinationFeatureChannelOffset, [kernel mpsOutputChannels:images])
        numberOfImages:count usage:MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite];
}

MPSImage *CNNAllocate(id<MPSCNNInternal> kernel, id<MTLCommandBuffer> commandBuffer,
                     NSArray<MPSImage *> *sources, NSArray<MPSState *> *states) {
    MPSKernel *base = (MPSKernel *)kernel;
    CNNRequire(base.device == commandBuffer.device, @"The CNN command buffer belongs to another device");
    MPSImageDescriptor *descriptor = [(id)kernel destinationImageDescriptorForSourceImages:sources sourceStates:states];
    for (MPSState *state in states) {
        [state mpsCheckCommandBuffer:commandBuffer];
        descriptor = [state destinationImageDescriptorForSourceImages:sources sourceStates:states forKernel:base
                                                 suggestedDescriptor:descriptor];
    }
    id<MPSNNPadding> padding = kernel.padding;
    if (padding.paddingMethod & MPSNNPaddingMethodCustom) {
        CNNRequire([padding respondsToSelector:@selector(destinationImageDescriptorForSourceImages:sourceStates:forKernel:suggestedDescriptor:)],
            @"Custom CNN padding requires a destination descriptor callback");
        descriptor = [padding destinationImageDescriptorForSourceImages:sources sourceStates:states forKernel:base
                                                     suggestedDescriptor:descriptor];
    }
    CNNRequire(descriptor.width && descriptor.height && descriptor.featureChannels && descriptor.numberOfImages,
        @"CNN padding produced an empty destination image");
    id<MPSImageAllocator> allocator = kernel.destinationImageAllocator;
    MPSImage *image;
    if (batchReads && [allocator respondsToSelector:@selector(imageBatchForCommandBuffer:imageDescriptor:kernel:count:)]) {
        MPSImageBatch *batch = [allocator imageBatchForCommandBuffer:commandBuffer imageDescriptor:descriptor kernel:base count:1];
        CNNCheckBatch(batch, 1);
        image = batch.firstObject;
    } else {
        image = [allocator imageForCommandBuffer:commandBuffer imageDescriptor:descriptor kernel:base];
    }
    CNNRequire(image != nil, @"The CNN destination allocator failed");
    return image;
}

static void invoke(id<MPSCNNInternal> kernel, id<MTLCommandBuffer> commandBuffer,
                   NSArray<MPSImage *> *sources, MPSState *state, MPSImage *destination) {
    MPSKernel *base = (MPSKernel *)kernel;
    CNNRequire(base.device && base.device == commandBuffer.device, @"The CNN command buffer belongs to another device");
    CNNRequire(sources.count == kernel.mpsSourceCount && destination, @"Wrong number of CNN images");
    [destination mpsCheckCommandBuffer:commandBuffer];
    [state mpsCheckCommandBuffer:commandBuffer];
    CNNRequire(!state.isTemporary || state.readCount, @"The CNN state has expired");
    for (MPSImage *source in sources) {
        [source mpsCheckCommandBuffer:commandBuffer];
        CNNRequire(source.mpsBackingTexture != destination.mpsBackingTexture,
            @"A CNN destination may not alias a source image");
    }
    BOOL group = (base.options & MPSKernelOptionsInsertDebugGroups) != 0;
    if (group) {
        [commandBuffer pushDebugGroup:base.label ?: NSStringFromClass(base.class)];
    }
    @try {
        [kernel mpsEncode:commandBuffer images:sources state:state destination:destination];
        for (NSUInteger i = 0; i < sources.count; ++i) {
            if ([sources indexOfObjectIdenticalTo:sources[i]] == i) {
                consume(sources[i]);
            }
        }
    } @finally {
        if (group) {
            [commandBuffer popDebugGroup];
        }
    }
}

void CNNInvoke(id<MPSCNNInternal> kernel, id<MTLCommandBuffer> commandBuffer,
               NSArray<MPSImage *> *sources, MPSState *state, MPSImage *destination) {
    invoke(kernel, commandBuffer, sources, state, destination);
}

#define COMMON_CONFIG \
- (MTLRegion)clipRect { return _cnn->clip; } \
- (void)setClipRect:(MTLRegion)value { _cnn->clip = value; } \
- (NSUInteger)destinationFeatureChannelOffset { return _cnn->channelOffset; } \
- (void)setDestinationFeatureChannelOffset:(NSUInteger)value { _cnn->channelOffset = value; } \
- (id<MPSNNPadding>)padding { return _cnn->padding; } \
- (void)setPadding:(id<MPSNNPadding>)value { \
    CNNRequire(value != nil, @"A CNN kernel needs a padding policy"); \
    [value retain]; \
    [_cnn->padding release]; \
    _cnn->padding = value; \
} \
- (id<MPSImageAllocator>)destinationImageAllocator { return _cnn->allocator; } \
- (void)setDestinationImageAllocator:(id<MPSImageAllocator>)value { \
    CNNRequire(value != nil, @"A CNN kernel needs a destination allocator"); \
    [value retain]; \
    [_cnn->allocator release]; \
    _cnn->allocator = value; \
} \
- (NSUInteger)mpsSourceCount { return _cnn->count; } \
- (CNNSource *)mpsSourceAtIndex:(NSUInteger)index { \
    CNNRequire(index < _cnn->count, @"CNN source index is out of bounds"); \
    return &_cnn->sources[index]; \
} \
- (BOOL)isBackwards { return NO; } \
- (BOOL)isStateModified { return NO; } \
- (BOOL)isResultStateReusedAcrossBatch { return NO; } \
- (BOOL)appendBatchBarrier { return NO; } \
- (NSUInteger)mpsOutputChannels:(NSArray<MPSImage *> *)sources { \
    return CNNChannels(sources[0], _cnn->sources); \
} \
- (MPSImageDescriptor *)destinationImageDescriptorForSourceImages:(NSArray *)sourceImages sourceStates:(NSArray *)sourceStates { \
    return suggestedDescriptor(self, sourceImages); \
} \
- (void)mpsEncode:(id<MTLCommandBuffer>)commandBuffer images:(NSArray *)sources state:(MPSState *)state destination:(MPSImage *)destination { \
    [NSException raise:NSInvalidArgumentException format:@"%@ requires a concrete CNN kernel", self.class]; \
} \
- (void)encodeWithCoder:(NSCoder *)coder { \
    [super encodeWithCoder:coder]; \
    [coder encodeInteger:_cnn->count forKey:@"sourceCount"]; \
    [_cnn encode:coder]; \
} \
- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device { \
    typeof(self) copy = [self mpsNewCopyWithZone:zone device:device ?: self.device]; \
    if (copy) { \
        [_cnn copyTo:copy->_cnn]; \
        copy.label = self.label; \
        copy.options = self.options; \
    } \
    return copy; \
} \
- (void)dealloc { [_cnn release]; [super dealloc]; }

#define SOURCE_GET(type, getter, index, field) - (type)getter { return _cnn->sources[index].field; }
#define SOURCE_SET(type, setter, index, field) - (void)setter:(type)value { _cnn->sources[index].field = value; }
#define SOURCE_ACCESS(type, getter, setter, index, field) \
    SOURCE_GET(type, getter, index, field) SOURCE_SET(type, setter, index, field)
#define COMMON_INIT(n) \
- (instancetype)initWithDevice:(id<MTLDevice>)device { \
    if (!MPSSupportsMTLDevice(device)) { [self release]; return nil; } \
    if ((self = [super initWithDevice:device])) { _cnn = [[MPSCNNConfiguration alloc] initWithCount:n]; } \
    return self; \
} \
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device { \
    if (!MPSSupportsMTLDevice(device)) { [self release]; return nil; } \
    if ((self = [super initWithCoder:coder device:device])) { \
        _cnn = [[MPSCNNConfiguration alloc] initWithCount:n]; \
        [_cnn decode:coder]; \
    } \
    return self; \
} \
- (instancetype)mpsNewCopyWithZone:(NSZone *)zone device:(id<MTLDevice>)device { \
    return [[[self class] allocWithZone:zone] initWithDevice:device]; \
}

typedef MPSImage *(^CNNBatchAllocate)(NSArray *, NSArray *);
typedef MPSState *(^CNNBatchMakeState)(NSArray *, NSArray *, MPSImage *);
typedef void (^CNNBatchEncode)(NSArray *, MPSState *, MPSImage *);

static MPSStateBatch *batchStates(NSArray<NSArray *> *sourceBatches, NSArray *inputStates, MPSImageBatch *destinations,
                                BOOL shared, CNNBatchMakeState makeState) {
    NSMutableArray *states = [NSMutableArray arrayWithCapacity:destinations.count];
    for (NSUInteger i = 0; i < destinations.count; ++i) {
        NSMutableArray *sources = [NSMutableArray arrayWithCapacity:sourceBatches.count];
        for (NSArray *batch in sourceBatches) {
            CNNCheckBatch(batch, destinations.count);
            [sources addObject:batch[i]];
        }
        MPSState *state = (shared && i) ? states[0] :
            makeState(sources, CNNStateRow(inputStates, i, destinations.count), destinations[i]);
        if (!state) {
            return nil;
        }
        [states addObject:state];
    }
    return states.count ? states : nil;
}

static MPSImageBatch *encodeBatch(NSArray<NSArray *> *sourceBatches, NSArray *inputStates, MPSImageBatch *destinations,
    MPSStateBatch *explicitStates, MPSStateBatch **outStates, BOOL shared, CNNBatchAllocate allocate,
    CNNBatchMakeState makeState, CNNBatchEncode encode) {
    NSUInteger count = [sourceBatches.firstObject count];
    for (NSArray *batch in sourceBatches) {
        CNNCheckBatch(batch, count);
    }
    if (destinations) {
        CNNCheckBatch(destinations, count);
    }
    if (explicitStates) {
        CNNCheckBatch(explicitStates, count);
    }
    NSMutableArray *images = destinations ? nil : [NSMutableArray arrayWithCapacity:count];
    NSMutableArray *states = outStates ? [NSMutableArray arrayWithCapacity:count] : nil;
    CNNBeginBatch();
    @try {
        for (NSUInteger i = 0; i < count; ++i) {
            CNNSetBatchIndex(i);
            NSMutableArray *sources = [NSMutableArray arrayWithCapacity:sourceBatches.count];
            for (NSArray *batch in sourceBatches) {
                [sources addObject:batch[i]];
            }
            NSArray *rowStates = CNNStateRow(inputStates, i, count);
            MPSImage *destination = destinations ? destinations[i] : allocate(sources, rowStates);
            CNNRequire(destination.numberOfImages == 1, @"CNN batch allocators must return single images");
            MPSState *state = explicitStates ? explicitStates[i] : nil;
            if (outStates) {
                state = (shared && i) ? states.firstObject : makeState(sources, rowStates, destination);
                if (state) {
                    [states addObject:state];
                }
            }
            encode(sources, state, destination);
            [images addObject:destination];
        }
    } @finally {
        CNNEndBatch();
    }
    if (outStates) {
        *outStates = states.count ? states : nil;
    }
    return images ?: destinations;
}
#endif

@implementation MPSCNNKernel {
#if __OBJC2__
    MPSCNNConfiguration *_cnn;
#endif
}
#if __OBJC2__
COMMON_INIT(1)
COMMON_CONFIG
SOURCE_ACCESS(MPSOffset, offset, setOffset, 0, offset)
SOURCE_ACCESS(NSUInteger, sourceFeatureChannelOffset, setSourceFeatureChannelOffset, 0, channelOffset)
SOURCE_ACCESS(NSUInteger, sourceFeatureChannelMaxCount, setSourceFeatureChannelMaxCount, 0, channelLimit)
SOURCE_ACCESS(MPSImageEdgeMode, edgeMode, setEdgeMode, 0, edge)
SOURCE_GET(NSUInteger, kernelWidth, 0, width)
SOURCE_GET(NSUInteger, kernelHeight, 0, height)
SOURCE_GET(NSUInteger, strideInPixelsX, 0, strideX)
SOURCE_GET(NSUInteger, strideInPixelsY, 0, strideY)
SOURCE_GET(NSUInteger, dilationRateX, 0, dilationX)
SOURCE_GET(NSUInteger, dilationRateY, 0, dilationY)

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImage:(MPSImage *)source destinationImage:(MPSImage *)destination {
    [self encodeToCommandBuffer:cb sourceImage:source destinationState:nil destinationImage:destination];
}
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImage:(MPSImage *)source
    destinationState:(MPSState *)state destinationImage:(MPSImage *)destination {
    invoke(self, cb, @[source], state, destination);
}
- (MPSImage *)encodeToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImage:(MPSImage *)source {
    return [self encodeToCommandBuffer:cb sourceImage:source destinationState:NULL destinationStateIsTemporary:NO];
}
- (MPSImage *)encodeToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImage:(MPSImage *)source
    destinationState:(MPSState **)outState destinationStateIsTemporary:(BOOL)temporary {
    MPSImage *destination = CNNAllocate(self, cb, @[source], nil);
    if (outState) {
        *outState = temporary ? [self temporaryResultStateForCommandBuffer:cb sourceImage:source sourceStates:nil destinationImage:destination] :
                               [self resultStateForSourceImage:source sourceStates:nil destinationImage:destination];
    }
    [self encodeToCommandBuffer:cb sourceImage:source destinationState:outState ? *outState : nil destinationImage:destination];
    return destination;
}
- (void)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImages:(MPSImageBatch *)sources
    destinationImages:(MPSImageBatch *)destinations {
    [self encodeBatchToCommandBuffer:cb sourceImages:sources destinationStates:nil destinationImages:destinations];
}
- (void)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImages:(MPSImageBatch *)sources
    destinationStates:(MPSStateBatch *)states destinationImages:(MPSImageBatch *)destinations {
    encodeBatch(@[sources], nil, destinations, states, NULL, NO, nil, nil, ^(NSArray *row, MPSState *state, MPSImage *dst) {
        [self encodeToCommandBuffer:cb sourceImage:row[0] destinationState:state destinationImage:dst];
    });
}
- (MPSImageBatch *)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImages:(MPSImageBatch *)sources {
    return [self encodeBatchToCommandBuffer:cb sourceImages:sources destinationStates:NULL destinationStateIsTemporary:NO];
}
- (MPSImageBatch *)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImages:(MPSImageBatch *)sources
    destinationStates:(MPSStateBatch **)states destinationStateIsTemporary:(BOOL)temporary {
    return encodeBatch(@[sources], nil, nil, nil, states, self.isResultStateReusedAcrossBatch,
        ^MPSImage *(NSArray *row, NSArray *inputs) {
            return CNNAllocate(self, cb, row, inputs);
        }, ^MPSState *(NSArray *row, NSArray *inputs, MPSImage *dst) {
            return temporary ? [self temporaryResultStateForCommandBuffer:cb sourceImage:row[0] sourceStates:inputs destinationImage:dst] :
                               [self resultStateForSourceImage:row[0] sourceStates:inputs destinationImage:dst];
        }, ^(NSArray *row, MPSState *state, MPSImage *dst) {
            [self encodeToCommandBuffer:cb sourceImage:row[0] destinationState:state destinationImage:dst];
        });
}
- (MPSState *)resultStateForSourceImage:(MPSImage *)source sourceStates:(NSArray *)states destinationImage:(MPSImage *)destination {
    return nil;
}
- (MPSState *)temporaryResultStateForCommandBuffer:(id<MTLCommandBuffer>)cb sourceImage:(MPSImage *)source
    sourceStates:(NSArray *)states destinationImage:(MPSImage *)destination {
    return nil;
}
- (MPSStateBatch *)resultStateBatchForSourceImage:(MPSImageBatch *)sources sourceStates:(NSArray *)states
    destinationImage:(MPSImageBatch *)destinations {
    CNNCheckBatch(sources, destinations.count);
    return batchStates(@[sources], states, destinations, self.isResultStateReusedAcrossBatch,
        ^MPSState *(NSArray *row, NSArray *inputs, MPSImage *dst) {
            return [self resultStateForSourceImage:row[0] sourceStates:inputs destinationImage:dst];
        });
}
- (MPSStateBatch *)temporaryResultStateBatchForCommandBuffer:(id<MTLCommandBuffer>)cb sourceImage:(MPSImageBatch *)sources
    sourceStates:(NSArray *)states destinationImage:(MPSImageBatch *)destinations {
    CNNCheckBatch(sources, destinations.count);
    return batchStates(@[sources], states, destinations, self.isResultStateReusedAcrossBatch,
        ^MPSState *(NSArray *row, NSArray *inputs, MPSImage *dst) {
            return [self temporaryResultStateForCommandBuffer:cb sourceImage:row[0] sourceStates:inputs destinationImage:dst];
        });
}
- (NSUInteger)encodingStorageSizeForSourceImage:(MPSImage *)source sourceStates:(NSArray *)states destinationImage:(MPSImage *)destination {
    return 0;
}
- (NSUInteger)batchEncodingStorageSizeForSourceImage:(MPSImageBatch *)sources sourceStates:(NSArray *)states destinationImage:(MPSImageBatch *)destinations {
    return 0;
}
#endif
@end

@implementation MPSCNNBinaryKernel {
#if __OBJC2__
    MPSCNNConfiguration *_cnn;
#endif
}
#if __OBJC2__
COMMON_CONFIG
COMMON_INIT(2)
SOURCE_ACCESS(MPSOffset, primaryOffset, setPrimaryOffset, 0, offset)
SOURCE_ACCESS(NSUInteger, primarySourceFeatureChannelOffset, setPrimarySourceFeatureChannelOffset, 0, channelOffset)
SOURCE_ACCESS(NSUInteger, primarySourceFeatureChannelMaxCount, setPrimarySourceFeatureChannelMaxCount, 0, channelLimit)
SOURCE_ACCESS(MPSImageEdgeMode, primaryEdgeMode, setPrimaryEdgeMode, 0, edge)
SOURCE_GET(NSUInteger, primaryKernelWidth, 0, width)
SOURCE_GET(NSUInteger, primaryKernelHeight, 0, height)
SOURCE_GET(NSUInteger, primaryStrideInPixelsX, 0, strideX)
- (void)setPrimaryStrideInPixelsX:(NSUInteger)value {
    CNNRequire(value > 0, @"CNN strides must be positive");
    _cnn->sources[0].strideX = CNNSize(value);
}
SOURCE_GET(NSUInteger, primaryStrideInPixelsY, 0, strideY)
- (void)setPrimaryStrideInPixelsY:(NSUInteger)value {
    CNNRequire(value > 0, @"CNN strides must be positive");
    _cnn->sources[0].strideY = CNNSize(value);
}
SOURCE_GET(NSUInteger, primaryDilationRateX, 0, dilationX)
SOURCE_GET(NSUInteger, primaryDilationRateY, 0, dilationY)
SOURCE_ACCESS(MPSOffset, secondaryOffset, setSecondaryOffset, 1, offset)
SOURCE_ACCESS(NSUInteger, secondarySourceFeatureChannelOffset, setSecondarySourceFeatureChannelOffset, 1, channelOffset)
SOURCE_ACCESS(NSUInteger, secondarySourceFeatureChannelMaxCount, setSecondarySourceFeatureChannelMaxCount, 1, channelLimit)
SOURCE_ACCESS(MPSImageEdgeMode, secondaryEdgeMode, setSecondaryEdgeMode, 1, edge)
SOURCE_GET(NSUInteger, secondaryKernelWidth, 1, width)
SOURCE_GET(NSUInteger, secondaryKernelHeight, 1, height)
SOURCE_GET(NSUInteger, secondaryStrideInPixelsX, 1, strideX)
- (void)setSecondaryStrideInPixelsX:(NSUInteger)value {
    CNNRequire(value > 0, @"CNN strides must be positive");
    _cnn->sources[1].strideX = CNNSize(value);
}
SOURCE_GET(NSUInteger, secondaryStrideInPixelsY, 1, strideY)
- (void)setSecondaryStrideInPixelsY:(NSUInteger)value {
    CNNRequire(value > 0, @"CNN strides must be positive");
    _cnn->sources[1].strideY = CNNSize(value);
}
SOURCE_GET(NSUInteger, secondaryDilationRateX, 1, dilationX)
SOURCE_GET(NSUInteger, secondaryDilationRateY, 1, dilationY)

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)cb primaryImage:(MPSImage *)primary secondaryImage:(MPSImage *)secondary
    destinationImage:(MPSImage *)destination {
    invoke(self, cb, @[primary, secondary], nil, destination);
}
- (void)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)cb primaryImages:(MPSImageBatch *)primary secondaryImages:(MPSImageBatch *)secondary
    destinationImages:(MPSImageBatch *)destinations {
    encodeBatch(@[primary, secondary], nil, destinations, nil, NULL, NO, nil, nil, ^(NSArray *row, MPSState *state, MPSImage *dst) {
        [self encodeToCommandBuffer:cb primaryImage:row[0] secondaryImage:row[1] destinationImage:dst];
    });
}
- (MPSImage *)encodeToCommandBuffer:(id<MTLCommandBuffer>)cb primaryImage:(MPSImage *)primary secondaryImage:(MPSImage *)secondary {
    return [self encodeToCommandBuffer:cb primaryImage:primary secondaryImage:secondary destinationState:NULL destinationStateIsTemporary:NO];
}
- (MPSImage *)encodeToCommandBuffer:(id<MTLCommandBuffer>)cb primaryImage:(MPSImage *)primary secondaryImage:(MPSImage *)secondary
    destinationState:(MPSState **)outState destinationStateIsTemporary:(BOOL)temporary {
    MPSImage *destination = CNNAllocate(self, cb, @[primary, secondary], nil);
    if (outState) {
        *outState = temporary ? [self temporaryResultStateForCommandBuffer:cb primaryImage:primary secondaryImage:secondary sourceStates:nil destinationImage:destination] :
                               [self resultStateForPrimaryImage:primary secondaryImage:secondary sourceStates:nil destinationImage:destination];
    }
    invoke(self, cb, @[primary, secondary], outState ? *outState : nil, destination);
    return destination;
}
- (MPSImageBatch *)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)cb primaryImages:(MPSImageBatch *)primary secondaryImages:(MPSImageBatch *)secondary {
    return [self encodeBatchToCommandBuffer:cb primaryImages:primary secondaryImages:secondary destinationStates:NULL destinationStateIsTemporary:NO];
}
- (MPSImageBatch *)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)cb primaryImages:(MPSImageBatch *)primary secondaryImages:(MPSImageBatch *)secondary
    destinationStates:(MPSStateBatch **)states destinationStateIsTemporary:(BOOL)temporary {
    return encodeBatch(@[primary, secondary], nil, nil, nil, states, self.isResultStateReusedAcrossBatch,
        ^MPSImage *(NSArray *row, NSArray *inputs) {
            return CNNAllocate(self, cb, row, inputs);
        }, ^MPSState *(NSArray *row, NSArray *inputs, MPSImage *dst) {
            return temporary ? [self temporaryResultStateForCommandBuffer:cb primaryImage:row[0] secondaryImage:row[1] sourceStates:inputs destinationImage:dst] :
                               [self resultStateForPrimaryImage:row[0] secondaryImage:row[1] sourceStates:inputs destinationImage:dst];
        }, ^(NSArray *row, MPSState *state, MPSImage *dst) {
            invoke(self, cb, row, state, dst);
        });
}
- (MPSState *)resultStateForPrimaryImage:(MPSImage *)primary secondaryImage:(MPSImage *)secondary
    sourceStates:(NSArray *)states destinationImage:(MPSImage *)destination {
    return nil;
}
- (MPSState *)temporaryResultStateForCommandBuffer:(id<MTLCommandBuffer>)cb primaryImage:(MPSImage *)primary secondaryImage:(MPSImage *)secondary
    sourceStates:(NSArray *)states destinationImage:(MPSImage *)destination {
    return nil;
}
- (MPSStateBatch *)resultStateBatchForPrimaryImage:(MPSImageBatch *)primary secondaryImage:(MPSImageBatch *)secondary
    sourceStates:(NSArray *)states destinationImage:(MPSImageBatch *)destinations {
    return batchStates(@[primary, secondary], states, destinations, self.isResultStateReusedAcrossBatch,
        ^MPSState *(NSArray *row, NSArray *inputs, MPSImage *dst) {
            return [self resultStateForPrimaryImage:row[0] secondaryImage:row[1] sourceStates:inputs destinationImage:dst];
        });
}
- (MPSStateBatch *)temporaryResultStateBatchForCommandBuffer:(id<MTLCommandBuffer>)cb primaryImage:(MPSImageBatch *)primary secondaryImage:(MPSImageBatch *)secondary
    sourceStates:(NSArray *)states destinationImage:(MPSImageBatch *)destinations {
    return batchStates(@[primary, secondary], states, destinations, self.isResultStateReusedAcrossBatch,
        ^MPSState *(NSArray *row, NSArray *inputs, MPSImage *dst) {
            return [self temporaryResultStateForCommandBuffer:cb primaryImage:row[0] secondaryImage:row[1] sourceStates:inputs destinationImage:dst];
        });
}

- (NSUInteger)encodingStorageSizeForPrimaryImage:(MPSImage *)primary secondaryImage:(MPSImage *)secondary
    sourceStates:(NSArray *)states destinationImage:(MPSImage *)destination {
    return 0;
}
- (NSUInteger)batchEncodingStorageSizeForPrimaryImage:(MPSImageBatch *)primary secondaryImage:(MPSImageBatch *)secondary
    sourceStates:(NSArray *)states destinationImage:(MPSImageBatch *)destinations {
    return 0;
}
#endif
@end

@implementation MPSCNNMultiaryKernel {
#if __OBJC2__
    MPSCNNConfiguration *_cnn;
#endif
}
#if __OBJC2__
COMMON_CONFIG

- (instancetype)initWithDevice:(id<MTLDevice>)device sourceCount:(NSUInteger)count {
    if (!MPSSupportsMTLDevice(device)) {
        [self release];
        return nil;
    }
    if ((self = [super initWithDevice:device])) {
        _cnn = [[MPSCNNConfiguration alloc] initWithCount:count];
    }
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if (!MPSSupportsMTLDevice(device)) {
        [self release];
        return nil;
    }
    if ((self = [super initWithCoder:coder device:device])) {
        NSInteger count = [coder decodeIntegerForKey:@"sourceCount"];
        CNNRequire(count > 0, @"A CNN multiary kernel needs a source count");
        _cnn = [[MPSCNNConfiguration alloc] initWithCount:(NSUInteger)count];
        [_cnn decode:coder];
    }
    return self;
}
- (instancetype)mpsNewCopyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    return [[[self class] allocWithZone:zone] initWithDevice:device sourceCount:self.sourceCount];
}
- (NSUInteger)sourceCount { return _cnn->count; }

#define INDEXED_SOURCE(type, getter, setter, field)     - (type)getter:(NSUInteger)index { return [self mpsSourceAtIndex:index]->field; }     - (void)setter:(type)value atIndex:(NSUInteger)index { [self mpsSourceAtIndex:index]->field = value; }
INDEXED_SOURCE(MPSOffset, offsetAtIndex, setOffset, offset)
INDEXED_SOURCE(NSUInteger, sourceFeatureChannelOffsetAtIndex, setSourceFeatureChannelOffset, channelOffset)
INDEXED_SOURCE(NSUInteger, sourceFeatureChannelMaxCountAtIndex, setSourceFeatureChannelMaxCount, channelLimit)
INDEXED_SOURCE(MPSImageEdgeMode, edgeModeAtIndex, setEdgeMode, edge)
#undef INDEXED_SOURCE

#define INDEXED_WINDOW(getter, setter, field)     - (NSUInteger)getter:(NSUInteger)index { return [self mpsSourceAtIndex:index]->field; }     - (void)setter:(NSUInteger)value atIndex:(NSUInteger)index {         CNNSource *target = [self mpsSourceAtIndex:index];         CNNSource next = *target;         next.field = value;         CNNSetWindow(target, next.width, next.height, next.strideX, next.strideY, next.dilationX, next.dilationY);     }
INDEXED_WINDOW(kernelWidthAtIndex, setKernelWidth, width)
INDEXED_WINDOW(kernelHeightAtIndex, setKernelHeight, height)
INDEXED_WINDOW(strideInPixelsXatIndex, setStrideInPixelsX, strideX)
INDEXED_WINDOW(strideInPixelsYatIndex, setStrideInPixelsY, strideY)
INDEXED_WINDOW(dilationRateXatIndex, setDilationRateX, dilationX)
INDEXED_WINDOW(dilationRateYatIndex, setDilationRateY, dilationY)
#undef INDEXED_WINDOW


- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImages:(NSArray *)sources
    destinationImage:(MPSImage *)destination {
    invoke(self, cb, sources, nil, destination);
}
- (void)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImages:(NSArray *)sources
    destinationImages:(MPSImageBatch *)destinations {
    encodeBatch(sources, nil, destinations, nil, NULL, NO, nil, nil, ^(NSArray *row, MPSState *state, MPSImage *dst) {
        [self encodeToCommandBuffer:cb sourceImages:row destinationImage:dst];
    });
}
- (MPSImage *)encodeToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImages:(NSArray *)sources {
    return [self encodeToCommandBuffer:cb sourceImages:sources destinationState:NULL destinationStateIsTemporary:NO];
}
- (MPSImage *)encodeToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImages:(NSArray *)sources
    destinationState:(MPSState **)outState destinationStateIsTemporary:(BOOL)temporary {
    MPSImage *destination = CNNAllocate(self, cb, sources, nil);
    if (outState) {
        *outState = temporary ? [self temporaryResultStateForCommandBuffer:cb sourceImages:sources sourceStates:nil destinationImage:destination] :
                               [self resultStateForSourceImages:sources sourceStates:nil destinationImage:destination];
    }
    invoke(self, cb, sources, outState ? *outState : nil, destination);
    return destination;
}
- (MPSImageBatch *)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImages:(NSArray *)sources {
    return [self encodeBatchToCommandBuffer:cb sourceImages:sources destinationStates:NULL destinationStateIsTemporary:NO];
}
- (MPSImageBatch *)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImages:(NSArray *)sources
    destinationStates:(MPSStateBatch **)states destinationStateIsTemporary:(BOOL)temporary {
    return encodeBatch(sources, nil, nil, nil, states, self.isResultStateReusedAcrossBatch,
        ^MPSImage *(NSArray *row, NSArray *inputs) {
            return CNNAllocate(self, cb, row, inputs);
        }, ^MPSState *(NSArray *row, NSArray *inputs, MPSImage *dst) {
            return temporary ? [self temporaryResultStateForCommandBuffer:cb sourceImages:row sourceStates:inputs destinationImage:dst] :
                               [self resultStateForSourceImages:row sourceStates:inputs destinationImage:dst];
        }, ^(NSArray *row, MPSState *state, MPSImage *dst) {
            invoke(self, cb, row, state, dst);
        });
}
- (MPSState *)resultStateForSourceImages:(NSArray *)sources
    sourceStates:(NSArray *)states destinationImage:(MPSImage *)destination {
    return nil;
}
- (MPSState *)temporaryResultStateForCommandBuffer:(id<MTLCommandBuffer>)cb sourceImages:(NSArray *)sources
    sourceStates:(NSArray *)states destinationImage:(MPSImage *)destination {
    return nil;
}
- (MPSStateBatch *)resultStateBatchForSourceImages:(NSArray *)sources
    sourceStates:(NSArray *)states destinationImage:(MPSImageBatch *)destinations {
    return batchStates(sources, states, destinations, self.isResultStateReusedAcrossBatch,
        ^MPSState *(NSArray *row, NSArray *inputs, MPSImage *dst) {
            return [self resultStateForSourceImages:row sourceStates:inputs destinationImage:dst];
        });
}
- (MPSStateBatch *)temporaryResultStateBatchForCommandBuffer:(id<MTLCommandBuffer>)cb sourceImages:(NSArray *)sources
    sourceStates:(NSArray *)states destinationImage:(MPSImageBatch *)destinations {
    return batchStates(sources, states, destinations, self.isResultStateReusedAcrossBatch,
        ^MPSState *(NSArray *row, NSArray *inputs, MPSImage *dst) {
            return [self temporaryResultStateForCommandBuffer:cb sourceImages:row sourceStates:inputs destinationImage:dst];
        });
}
#endif
@end

@implementation MPSCNNGradientKernel
#if __OBJC2__
@synthesize kernelOffsetX = _kernelOffsetX, kernelOffsetY = _kernelOffsetY;

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    return [super initWithDevice:device];
}
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        _kernelOffsetX = [coder decodeIntegerForKey:@"kernelOffsetX"];
        _kernelOffsetY = [coder decodeIntegerForKey:@"kernelOffsetY"];
    }
    return self;
}
- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [coder encodeInteger:_kernelOffsetX forKey:@"kernelOffsetX"];
    [coder encodeInteger:_kernelOffsetY forKey:@"kernelOffsetY"];
}
- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSCNNGradientKernel *copy = [super copyWithZone:zone device:device];
    copy.kernelOffsetX = self.kernelOffsetX;
    copy.kernelOffsetY = self.kernelOffsetY;
    return copy;
}
- (BOOL)isBackwards { return YES; }
- (NSUInteger)mpsOutputChannels:(NSArray<MPSImage *> *)sources {
    return CNNChannels(sources[1], [self mpsSourceAtIndex:1]);
}
- (MPSImageDescriptor *)destinationImageDescriptorForSourceImages:(NSArray<MPSImage *> *)sources sourceStates:(NSArray *)states {
    CNNRequire(sources.count == 2, @"A CNN gradient needs its incoming gradient and forward source image");
    MPSImage *source = sources[1];
    self.primaryOffset = (MPSOffset){0, 0, 0};
    self.secondaryOffset = (MPSOffset){0, 0, 0};
    return [MPSImageDescriptor imageDescriptorWithChannelFormat:source.featureChannelFormat
        width:source.width height:source.height
        featureChannels:MPSCheckedAdd(self.destinationFeatureChannelOffset, [self mpsOutputChannels:sources])
        numberOfImages:source.numberOfImages usage:MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite];
}
- (MPSImage *)encodeToCommandBuffer:(id<MTLCommandBuffer>)cb sourceGradient:(MPSImage *)gradient
    sourceImage:(MPSImage *)source gradientState:(MPSState *)state {
    MPSImage *destination = CNNAllocate(self, cb, @[gradient, source], state ? @[state] : nil);
    [self encodeToCommandBuffer:cb sourceGradient:gradient sourceImage:source gradientState:state destinationGradient:destination];
    return destination;
}
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)cb sourceGradient:(MPSImage *)gradient
    sourceImage:(MPSImage *)source gradientState:(MPSState *)state destinationGradient:(MPSImage *)destination {
    invoke(self, cb, @[gradient, source], state, destination);
    CNNConsumeState(state);
}
- (MPSImageBatch *)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)cb sourceGradients:(MPSImageBatch *)gradients
    sourceImages:(MPSImageBatch *)sources gradientStates:(MPSStateBatch *)states {
    return encodeBatch(@[gradients, sources], states ? @[states] : nil, nil, states, NULL, NO,
        ^MPSImage *(NSArray *row, NSArray *inputs) {
            return CNNAllocate(self, cb, row, inputs);
        }, nil, ^(NSArray *row, MPSState *state, MPSImage *dst) {
            [self encodeToCommandBuffer:cb sourceGradient:row[0] sourceImage:row[1] gradientState:state destinationGradient:dst];
        });
}
- (void)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)cb sourceGradients:(MPSImageBatch *)gradients
    sourceImages:(MPSImageBatch *)sources gradientStates:(MPSStateBatch *)states destinationGradients:(MPSImageBatch *)destinations {
    encodeBatch(@[gradients, sources], nil, destinations, states, NULL, NO, nil, nil,
        ^(NSArray *row, MPSState *state, MPSImage *dst) {
            [self encodeToCommandBuffer:cb sourceGradient:row[0] sourceImage:row[1] gradientState:state destinationGradient:dst];
        });
}
#endif
@end

#if __OBJC2__
typedef struct {
    CNNSource source;
    MTLRegion region;
    NSUInteger width, height;
} CNNForwardGeometry;
#endif

@implementation MPSNNGradientState {
#if __OBJC2__
    CNNForwardGeometry _geometry;
    NSMutableDictionary *_batchGeometry;
#endif
}
#if __OBJC2__
- (void)mpsSetSource:(MPSImage *)source destination:(MPSImage *)destination kernel:(MPSCNNKernel *)kernel {
    [self mpsSetSource:source destination:destination kernel:kernel sourceGeometry:*[kernel mpsSourceAtIndex:0]];
}
- (void)mpsSetSource:(MPSImage *)source destination:(MPSImage *)destination kernel:(MPSCNNKernel *)kernel
    sourceGeometry:(CNNSource)geometry {
    NSUInteger channels = [kernel mpsOutputChannels:@[source]];
    NSUInteger start = MIN(destination.featureChannels, kernel.destinationFeatureChannelOffset);
    CNNOutputInfo clip = CNNOutput(kernel, destination, MIN(channels, destination.featureChannels - start));
    CNNForwardGeometry record = {
        geometry,
        MTLRegionMake3D(clip.x, clip.y, clip.image, clip.width, clip.height, clip.count),
        source.width, source.height,
    };
    NSUInteger item = CNNBatchIndex();
    if (item) {
        if (!_batchGeometry) _batchGeometry = [[NSMutableDictionary alloc] init];
        [_batchGeometry setObject:[NSData dataWithBytes:&record length:sizeof(record)] forKey:@(item)];
    } else {
        _geometry = record;
    }
}
- (CNNForwardGeometry)mpsGeometry {
    NSUInteger item = CNNBatchIndex();
    NSData *value = item ? [_batchGeometry objectForKey:@(item)] : nil;
    CNNForwardGeometry geometry = _geometry;
    if (value) [value getBytes:&geometry length:sizeof(geometry)];
    return geometry;
}
- (CNNSource)mpsForwardSource { return self.mpsGeometry.source; }
- (MTLRegion)mpsForwardClip { return self.mpsGeometry.region; }
- (NSUInteger)sourceWidth { return self.mpsGeometry.width; }
- (NSUInteger)sourceHeight { return self.mpsGeometry.height; }
- (void)dealloc {
    [_batchGeometry release];
    [super dealloc];
}

- (MPSImageDescriptor *)destinationImageDescriptorForSourceImages:(NSArray<MPSImage *> *)images sourceStates:(NSArray *)states
    forKernel:(MPSKernel *)kernel suggestedDescriptor:(MPSImageDescriptor *)descriptor {
    CNNForwardGeometry geometry = self.mpsGeometry;
    if ([kernel isKindOfClass:[MPSCNNGradientKernel class]] && geometry.source.width) {
        MPSCNNGradientKernel *gradient = (MPSCNNGradientKernel *)kernel;
        *[gradient mpsSourceAtIndex:1] = geometry.source;
        gradient.primaryOffset = (MPSOffset){geometry.region.origin.x, geometry.region.origin.y, geometry.region.origin.z};
        gradient.kernelOffsetX = -geometry.source.offset.x + (((geometry.source.width - 1) * geometry.source.dilationX) & 1);
        gradient.kernelOffsetY = -geometry.source.offset.y + (((geometry.source.height - 1) * geometry.source.dilationY) & 1);
    }
    return descriptor;
}
#endif
@end

@implementation MPSNNBinaryGradientState
@end

@implementation MPSNNMultiaryGradientState
@end

#if __OBJC2__
MPSState *CNNResultState(Class cls, id<MTLCommandBuffer> cb, MPSImage *source, MPSImage *destination,
                        MPSCNNKernel *kernel, MPSStateResourceList *resources) {
    MPSNNGradientState *state;
    if (resources) {
        state = cb ? [cls temporaryStateWithCommandBuffer:cb resourceList:resources] :
            [[[cls alloc] initWithDevice:kernel.device resourceList:resources] autorelease];
    } else {
        state = [[[cls alloc] initWithResource:nil] autorelease];
    }
    [state mpsSetSource:source destination:destination kernel:kernel];
    return state;
}
#endif
