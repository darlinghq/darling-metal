// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSCNNInternal.h"
#import <Metal/stubs.h>

@implementation MPSNNNeuronDescriptor
@synthesize neuronType = _neuronType, a = _a, b = _b, c = _c, data = _data;

static const CNNActivation defaults[MPSCNNNeuronTypeCount] = {
    [MPSCNNNeuronTypeLinear] = {.a = 1},
    [MPSCNNNeuronTypeHardSigmoid] = {.a = 0.2f, .b = 0.5f},
    [MPSCNNNeuronTypeTanH] = {.a = 1, .b = 1},
    [MPSCNNNeuronTypeSoftPlus] = {.a = 1, .b = 1},
    [MPSCNNNeuronTypeELU] = {.a = 1},
    [MPSCNNNeuronTypeReLUN] = {.a = 1, .b = 6},
    // GUESS: Use unit input scaling and the natural base when no parameter is supplied.
    [MPSCNNNeuronTypePower] = {.a = 1, .c = 1},
    [MPSCNNNeuronTypeExponential] = {.a = 1, .c = -1},
    [MPSCNNNeuronTypeLogarithm] = {.a = 1, .c = -1},
};

+ (MPSNNNeuronDescriptor *)cnnNeuronDescriptorWithType:(MPSCNNNeuronType)type {
    if ((uint32_t)type >= MPSCNNNeuronTypeCount) {
        [NSException raise:NSInvalidArgumentException format:@"Invalid CNN neuron type %d", type];
    }
    CNNActivation p = defaults[type];
    return [self cnnNeuronDescriptorWithType:type a:p.a b:p.b c:p.c];
}
+ (MPSNNNeuronDescriptor *)cnnNeuronDescriptorWithType:(MPSCNNNeuronType)type a:(float)a {
    MPSNNNeuronDescriptor *descriptor = [self cnnNeuronDescriptorWithType:type];
    descriptor.a = a;
    return descriptor;
}
+ (MPSNNNeuronDescriptor *)cnnNeuronDescriptorWithType:(MPSCNNNeuronType)type a:(float)a b:(float)b {
    MPSNNNeuronDescriptor *descriptor = [self cnnNeuronDescriptorWithType:type a:a];
    descriptor.b = b;
    return descriptor;
}
+ (MPSNNNeuronDescriptor *)cnnNeuronDescriptorWithType:(MPSCNNNeuronType)type a:(float)a b:(float)b c:(float)c {
    if ((uint32_t)type >= MPSCNNNeuronTypeCount) {
        [NSException raise:NSInvalidArgumentException format:@"Invalid CNN neuron type %d", type];
    }
    MPSNNNeuronDescriptor *descriptor = [[[self alloc] mpsInitWithType:type a:a b:b c:c] autorelease];
    return descriptor;
}
+ (MPSNNNeuronDescriptor *)cnnNeuronPReLUDescriptorWithData:(NSData *)data noCopy:(bool)noCopy {
    if (data.length == 0 || data.length % sizeof(float)) {
        [NSException raise:NSInvalidArgumentException format:@"PReLU slopes must be a nonempty array of floats"];
    }
    MPSNNNeuronDescriptor *descriptor = [self cnnNeuronDescriptorWithType:MPSCNNNeuronTypePReLU];
    descriptor.data = noCopy ? data : [[data copy] autorelease];
    return descriptor;
}
- (instancetype)mpsInitWithType:(MPSCNNNeuronType)type a:(float)a b:(float)b c:(float)c {
    if ((self = [super init])) {
        _neuronType = type;
        _a = a;
        _b = b;
        _c = c;
    }
    return self;
}
+ (BOOL)supportsSecureCoding { return YES; }
- (instancetype)initWithCoder:(NSCoder *)coder {
    // Neuron parameters are keyed by property name in Darling archives.
    if ((self = [self mpsInitWithType:[coder decodeInt32ForKey:@"neuronType"]
                                  a:[coder decodeFloatForKey:@"a"] b:[coder decodeFloatForKey:@"b"] c:[coder decodeFloatForKey:@"c"]])) {
        _data = [[coder decodeObjectOfClass:[NSData class] forKey:@"data"] retain];
    }
    return self;
}
- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeInt32:_neuronType forKey:@"neuronType"];
    [coder encodeFloat:_a forKey:@"a"];
    [coder encodeFloat:_b forKey:@"b"];
    [coder encodeFloat:_c forKey:@"c"];
    [coder encodeObject:_data forKey:@"data"];
}
- (id)copyWithZone:(NSZone *)zone {
    MPSNNNeuronDescriptor *copy = [[[self class] allocWithZone:zone] mpsInitWithType:_neuronType a:_a b:_b c:_c];
    copy.data = _data;
    return copy;
}
- (void)dealloc {
    [_data release];
    [super dealloc];
}
@end

#if __OBJC2__
static NSString *const shader = @
#include "mps/cnn-image.metal.inc"
#include "mps/cnn-activation.metal.inc"
#include "mps/cnn-neuron.metal.inc"
;

CNNActivation CNNNeuronParameters(MPSNNNeuronDescriptor *descriptor) {
    CNNRequire((uint32_t)descriptor.neuronType < MPSCNNNeuronTypeCount, @"Invalid CNN neuron type");
    return (CNNActivation){descriptor.neuronType, descriptor.a, descriptor.b, descriptor.c};
}

MPSNNNeuronDescriptor *CNNNeuronNewDescriptor(MPSCNNNeuron *neuron) {
    MPSNNNeuronDescriptor *desc = [MPSNNNeuronDescriptor cnnNeuronDescriptorWithType:neuron.neuronType
        a:neuron.a b:neuron.b c:neuron.c];
    desc.data = neuron.data;
    return [desc retain];
}

id<MTLBuffer> CNNNeuronSlopes(id<MTLDevice> device, MPSNNNeuronDescriptor *descriptor, NSUInteger channels) {
    float unused = 0;
    const void *bytes = &unused;
    NSUInteger length = sizeof(unused);
    if (descriptor.neuronType == MPSCNNNeuronTypePReLU) {
        // GUESS: Require a slope for each participating channel.
        length = MPSCheckedMultiply(channels, sizeof(float));
        CNNRequire(descriptor.data.length >= length, @"PReLU needs a slope for every feature channel");
        if (length) {
            bytes = descriptor.data.bytes;
        } else {
            length = sizeof(unused);
        }
    }
    id<MTLBuffer> slopes = [[device newBufferWithBytes:bytes length:length options:MTLResourceStorageModeShared] autorelease];
    CNNRequire(slopes != nil, @"Could not allocate CNN neuron slopes");
    return slopes;
}

#define NEURON_DESCRIPTOR \
- (instancetype)initWithDevice:(id<MTLDevice>)device neuronDescriptor:(MPSNNNeuronDescriptor *)descriptor { \
    CNNRequire(descriptor != nil, @"A CNN neuron requires a descriptor"); \
    if ((self = [super initWithDevice:device])) { _descriptor = [descriptor copy]; } \
    return self; \
} \
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device { \
    if ((self = [super initWithCoder:coder device:device])) { \
        _descriptor = [[coder decodeObjectOfClass:[MPSNNNeuronDescriptor class] forKey:@"neuronDescriptor"] copy]; \
        if (!_descriptor) { [self release]; return nil; } \
    } \
    return self; \
} \
- (void)encodeWithCoder:(NSCoder *)coder { \
    [super encodeWithCoder:coder]; \
    [coder encodeObject:_descriptor forKey:@"neuronDescriptor"]; \
} \
- (instancetype)mpsNewCopyWithZone:(NSZone *)zone device:(id<MTLDevice>)device { \
    return [[[self class] allocWithZone:zone] initWithDevice:device neuronDescriptor:_descriptor]; \
} \
- (MPSCNNNeuronType)neuronType { return _descriptor.neuronType; } \
- (float)a { return _descriptor.a; } \
- (float)b { return _descriptor.b; } \
- (float)c { return _descriptor.c; } \
- (NSData *)data { return _descriptor.data; } \
- (void)dealloc { [_descriptor release]; [super dealloc]; }
#endif

@implementation MPSCNNNeuron {
#if __OBJC2__
    MPSNNNeuronDescriptor *_descriptor;
#endif
}
#if __OBJC2__
NEURON_DESCRIPTOR

- (void)mpsEncode:(id<MTLCommandBuffer>)cb images:(NSArray<MPSImage *> *)sources state:(MPSState *)state destination:(MPSImage *)destination {
    MPSImage *source = sources[0];
    CNNSource geometry = *[self mpsSourceAtIndex:0];
    CNNNeuronPass p = {0};
    // GUESS: If the destination is narrower, apply the neuron to the matching prefix.
    NSUInteger channels = MIN(CNNChannels(source, &geometry),
        destination.featureChannels - MIN(destination.featureChannels, self.destinationFeatureChannelOffset));
    p.dst = CNNOutput(self, destination, channels);
    p.src = CNNImage(source, geometry, p.dst.count);
    p.activation = CNNNeuronParameters(_descriptor);
    CNNDispatch(self, cb, shader, @"cnnNeuron", sources, destination, &p, sizeof(p),
        @[CNNNeuronSlopes(self.device, _descriptor, p.dst.channels)], NULL, CNNGrid(p.dst));
}
- (MPSState *)resultStateForSourceImage:(MPSImage *)source sourceStates:(NSArray *)states destinationImage:(MPSImage *)destination {
    return CNNResultState([MPSNNGradientState class], nil, source, destination, self, nil);
}
- (MPSState *)temporaryResultStateForCommandBuffer:(id<MTLCommandBuffer>)cb sourceImage:(MPSImage *)source
    sourceStates:(NSArray *)states destinationImage:(MPSImage *)destination {
    return CNNResultState([MPSNNGradientState class], cb, source, destination, self, nil);
}
#endif
@end

@implementation MPSCNNNeuronGradient {
#if __OBJC2__
    MPSNNNeuronDescriptor *_descriptor;
#endif
}
#if __OBJC2__
NEURON_DESCRIPTOR

- (void)mpsEncode:(id<MTLCommandBuffer>)cb images:(NSArray<MPSImage *> *)sources state:(MPSState *)state destination:(MPSImage *)destination {
    CNNSource primary = *[self mpsSourceAtIndex:0], secondary = *[self mpsSourceAtIndex:1];
    CNNNeuronPass p = {0};
    p.dst = CNNOutput(self, destination, MIN(CNNChannels(sources[0], &primary), CNNChannels(sources[1], &secondary)));
    p.src = CNNImage(sources[0], primary, p.dst.count);
    p.original = CNNImage(sources[1], secondary, p.dst.count);
    p.gradientX = MPSImageShaderOffset(primary.offset.x + self.kernelOffsetX + p.dst.x);
    p.gradientY = MPSImageShaderOffset(primary.offset.y + self.kernelOffsetY + p.dst.y);
    p.sourceX = MPSImageShaderOffset(secondary.offset.x + p.dst.x);
    p.sourceY = MPSImageShaderOffset(secondary.offset.y + p.dst.y);
    if ([state isKindOfClass:[MPSNNGradientState class]]) {
        p.sourceX = p.dst.x;
        p.sourceY = p.dst.y;
    }
    p.activation = CNNNeuronParameters(_descriptor);
    CNNDispatch(self, cb, shader, @"cnnNeuronGradient", sources, destination, &p, sizeof(p),
        @[CNNNeuronSlopes(self.device, _descriptor, p.dst.channels)], NULL, CNNGrid(p.dst));
}
#endif
@end

#if __OBJC2__
#define SIMPLE_NEURON(type) \
    - (instancetype)initWithDevice:(id<MTLDevice>)device { \
        return [super initWithDevice:device neuronDescriptor:[MPSNNNeuronDescriptor cnnNeuronDescriptorWithType:type]]; \
    }
#define ONE_PARAMETER(type) \
    - (instancetype)initWithDevice:(id<MTLDevice>)device a:(float)a { \
        return [super initWithDevice:device neuronDescriptor:[MPSNNNeuronDescriptor cnnNeuronDescriptorWithType:type a:a]]; \
    }
#define TWO_PARAMETERS(type) \
    - (instancetype)initWithDevice:(id<MTLDevice>)device a:(float)a b:(float)b { \
        return [super initWithDevice:device neuronDescriptor:[MPSNNNeuronDescriptor cnnNeuronDescriptorWithType:type a:a b:b]]; \
    }
#define THREE_PARAMETERS(type) \
    - (instancetype)initWithDevice:(id<MTLDevice>)device a:(float)a b:(float)b c:(float)c { \
        return [super initWithDevice:device neuronDescriptor:[MPSNNNeuronDescriptor cnnNeuronDescriptorWithType:type a:a b:b c:c]]; \
    }
#else
#define SIMPLE_NEURON(type)
#define ONE_PARAMETER(type)
#define TWO_PARAMETERS(type)
#define THREE_PARAMETERS(type)
#endif

@implementation MPSCNNNeuronAbsolute
SIMPLE_NEURON(MPSCNNNeuronTypeAbsolute)
@end

@implementation MPSCNNNeuronSigmoid
SIMPLE_NEURON(MPSCNNNeuronTypeSigmoid)
@end

@implementation MPSCNNNeuronSoftSign
SIMPLE_NEURON(MPSCNNNeuronTypeSoftSign)
@end

@implementation MPSCNNNeuronELU
ONE_PARAMETER(MPSCNNNeuronTypeELU)
@end

@implementation MPSCNNNeuronReLU
ONE_PARAMETER(MPSCNNNeuronTypeReLU)
@end

@implementation MPSCNNNeuronHardSigmoid
TWO_PARAMETERS(MPSCNNNeuronTypeHardSigmoid)
@end

@implementation MPSCNNNeuronLinear
TWO_PARAMETERS(MPSCNNNeuronTypeLinear)
@end

@implementation MPSCNNNeuronReLUN
TWO_PARAMETERS(MPSCNNNeuronTypeReLUN)
@end

@implementation MPSCNNNeuronSoftPlus
TWO_PARAMETERS(MPSCNNNeuronTypeSoftPlus)
@end

@implementation MPSCNNNeuronTanH
TWO_PARAMETERS(MPSCNNNeuronTypeTanH)
@end

@implementation MPSCNNNeuronExponential
THREE_PARAMETERS(MPSCNNNeuronTypeExponential)
@end

@implementation MPSCNNNeuronLogarithm
THREE_PARAMETERS(MPSCNNNeuronTypeLogarithm)
@end

@implementation MPSCNNNeuronPower
THREE_PARAMETERS(MPSCNNNeuronTypePower)
@end

@implementation MPSCNNNeuronPReLU
#if __OBJC2__
- (instancetype)initWithDevice:(id<MTLDevice>)device a:(const float *)a count:(NSUInteger)count {
    CNNRequire(count && a, @"PReLU needs an array of slopes");
    NSData *data = [NSData dataWithBytes:a length:MPSCheckedMultiply(count, sizeof(float))];
    MPSNNNeuronDescriptor *descriptor = [MPSNNNeuronDescriptor cnnNeuronPReLUDescriptorWithData:data noCopy:NO];
    return [super initWithDevice:device neuronDescriptor:descriptor];
}
#endif
@end
