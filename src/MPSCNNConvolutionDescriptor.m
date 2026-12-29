// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSCNNConvolutionInternal.h"
#import <Metal/stubs.h>

#if __OBJC2__
#import <math.h>

void CNNValidateConvolution(MPSCNNConvolutionDescriptor *d) {
    CNNRequire(d && d.inputFeatureChannels && d.outputFeatureChannels && d.groups,
        @"Convolution needs input and output channels and at least one group");
    CNNSize(d.inputFeatureChannels);
    CNNSize(d.outputFeatureChannels);
    CNNSource source;
    CNNSetWindow(&source, d.kernelWidth, d.kernelHeight, d.strideInPixelsX, d.strideInPixelsY, d.dilationRateX, d.dilationRateY);
    CNNRequire(d.inputFeatureChannels % d.groups == 0 && d.outputFeatureChannels % d.groups == 0,
        @"Convolution channels must divide evenly among groups");
    CNNRequire(d.groups == 1 || ((d.inputFeatureChannels / d.groups) % 4 == 0 && (d.outputFeatureChannels / d.groups) % 4 == 0),
        @"Grouped convolution needs multiples of four channels per group");
    if ([d isKindOfClass:[MPSCNNDepthWiseConvolutionDescriptor class]]) {
        CNNRequire(d.groups == 1 && d.outputFeatureChannels % d.inputFeatureChannels == 0,
            @"Depthwise convolution needs a whole number of outputs per input channel and one group");
    }
    NSUInteger scale = [d mpsSubPixel];
    NSUInteger area = MPSCheckedMultiply(scale, scale);
    CNNRequire(area && d.outputFeatureChannels % area == 0 && (d.groups == 1 || (d.outputFeatureChannels / area) % 4 == 0),
        @"Subpixel convolution output channels must match the scale and group sizes");
    CNNSize(MPSCheckedAdd([d mpsWeightCount], d.outputFeatureChannels));
}

static NSData *channelData(const float *values, NSUInteger channels) {
    return values ? [NSData dataWithBytes:values length:MPSCheckedMultiply(channels, sizeof(float))] : nil;
}
#endif

@implementation MPSCNNConvolutionDescriptor {
#if __OBJC2__
    MPSNNNeuronDescriptor *_fusedNeuronDescriptor;
    MPSCNNNeuron *_neuron;
    NSArray *_normalization;
    float _epsilon;
#endif
}
#if __OBJC2__
@synthesize kernelWidth = _kernelWidth, kernelHeight = _kernelHeight;
@synthesize inputFeatureChannels = _inputFeatureChannels, outputFeatureChannels = _outputFeatureChannels;
@synthesize strideInPixelsX = _strideInPixelsX, strideInPixelsY = _strideInPixelsY;
@synthesize dilationRateX = _dilationRateX, dilationRateY = _dilationRateY, groups = _groups;

- (instancetype)init {
    if ((self = [super init])) {
        _kernelWidth = _kernelHeight = 3;
        _strideInPixelsX = _strideInPixelsY = 1;
        _dilationRateX = _dilationRateY = _groups = 1;
        _fusedNeuronDescriptor = [[MPSNNNeuronDescriptor cnnNeuronDescriptorWithType:MPSCNNNeuronTypeNone a:1 b:1 c:1] retain];
    }
    return self;
}
+ (instancetype)cnnConvolutionDescriptorWithKernelWidth:(NSUInteger)width kernelHeight:(NSUInteger)height
    inputFeatureChannels:(NSUInteger)input outputFeatureChannels:(NSUInteger)output {
    MPSCNNConvolutionDescriptor *descriptor = [[[self alloc] init] autorelease];
    descriptor.kernelWidth = width;
    descriptor.kernelHeight = height;
    descriptor.inputFeatureChannels = input;
    descriptor.outputFeatureChannels = output;
    return descriptor;
}
+ (instancetype)cnnConvolutionDescriptorWithKernelWidth:(NSUInteger)width kernelHeight:(NSUInteger)height
    inputFeatureChannels:(NSUInteger)input outputFeatureChannels:(NSUInteger)output neuronFilter:(const MPSCNNNeuron *)neuron {
    MPSCNNConvolutionDescriptor *descriptor = [self cnnConvolutionDescriptorWithKernelWidth:width kernelHeight:height
        inputFeatureChannels:input outputFeatureChannels:output];
    if (neuron) descriptor.neuron = neuron;
    return descriptor;
}
- (MPSNNNeuronDescriptor *)fusedNeuronDescriptor { return _fusedNeuronDescriptor; }
- (void)setFusedNeuronDescriptor:(MPSNNNeuronDescriptor *)descriptor {
    CNNRequire(descriptor != nil, @"Convolution requires a neuron descriptor");
    [descriptor retain];
    [_fusedNeuronDescriptor release];
    _fusedNeuronDescriptor = descriptor;
    [_neuron release];
    _neuron = nil;
}
- (const MPSCNNNeuron *)neuron { return _neuron; }
- (void)setNeuron:(const MPSCNNNeuron *)neuron {
    MPSCNNNeuron *next = [(MPSCNNNeuron *)neuron retain];
    self.fusedNeuronDescriptor = next ? [CNNNeuronNewDescriptor(next) autorelease] :
        [MPSNNNeuronDescriptor cnnNeuronDescriptorWithType:MPSCNNNeuronTypeNone a:1 b:1 c:1];
    _neuron = next;
}
- (MPSCNNNeuronType)neuronType { return _fusedNeuronDescriptor.neuronType; }
- (float)neuronParameterA { return _fusedNeuronDescriptor.a; }
- (float)neuronParameterB { return _fusedNeuronDescriptor.b; }
- (void)setNeuronType:(MPSCNNNeuronType)type parameterA:(float)a parameterB:(float)b {
    CNNRequire(type != MPSCNNNeuronTypePReLU, @"PReLU requires the per-channel slope setter");
    self.fusedNeuronDescriptor = [MPSNNNeuronDescriptor cnnNeuronDescriptorWithType:type a:a b:b];
}
- (void)setNeuronToPReLUWithParametersA:(NSData *)slopes {
    CNNRequire(slopes.length == MPSCheckedMultiply(_outputFeatureChannels, sizeof(float)), @"Wrong number of PReLU slopes");
    self.fusedNeuronDescriptor = [MPSNNNeuronDescriptor cnnNeuronPReLUDescriptorWithData:slopes noCopy:NO];
}
- (void)setBatchNormalizationParametersForInferenceWithMean:(const float *)mean variance:(const float *)variance
    gamma:(const float *)gamma beta:(const float *)beta epsilon:(const float)epsilon {
    // GUESS: Missing arrays use identity parameters. All missing arrays disable folding.
    NSArray *normalization = nil;
    if (mean || variance || gamma || beta) {
        id absent = [NSNull null];
        normalization = @[channelData(mean, _outputFeatureChannels) ?: absent, channelData(variance, _outputFeatureChannels) ?: absent,
            channelData(gamma, _outputFeatureChannels) ?: absent, channelData(beta, _outputFeatureChannels) ?: absent];
    }
    [_normalization release];
    _normalization = [normalization retain];
    _epsilon = epsilon;
}
- (void)mpsFoldNormalizationIntoWeights:(float *)weights biases:(float *)biases countPerOutput:(NSUInteger)count {
    if (!_normalization) return;
    const float *arrays[4] = {0};
    NSUInteger len = MPSCheckedMultiply(_outputFeatureChannels, sizeof(float));
    for (NSUInteger i = 0; i < 4; ++i) {
        id item = _normalization[i];
        if (item != [NSNull null]) {
            CNNRequire([(NSData *)item length] == len, @"Batch normalization does not match the output channels");
            arrays[i] = [(NSData *)item bytes];
        }
    }
    for (NSUInteger out = 0; out < _outputFeatureChannels; ++out) {
        float mean = arrays[0] ? arrays[0][out] : 0;
        float variance = arrays[1] ? arrays[1][out] : 1;
        float gamma = arrays[2] ? arrays[2][out] : 1;
        float beta = arrays[3] ? arrays[3][out] : 0;
        float scale = gamma / sqrtf(variance + _epsilon);
        for (NSUInteger i = 0; i < count; ++i) weights[out * count + i] *= scale;
        biases[out] = scale * (biases[out] - mean) + beta;
    }
}
- (NSUInteger)mpsChannelMultiplier { return 0; }
- (NSUInteger)mpsSubPixel { return 1; }
- (NSUInteger)mpsWeightsPerFilter {
    NSUInteger perTap = self.mpsChannelMultiplier ? 1 : _inputFeatureChannels / _groups;
    return MPSCheckedMultiply(MPSCheckedMultiply(_kernelWidth, _kernelHeight), perTap);
}
- (NSUInteger)mpsWeightCount {
    CNNRequire(_groups != 0, @"Convolution groups must be positive");
    return MPSCheckedMultiply(self.mpsWeightsPerFilter, _outputFeatureChannels);
}

#define DESCRIPTOR_FIELDS(F) \
    F(kernelWidth) F(kernelHeight) F(inputFeatureChannels) F(outputFeatureChannels) \
    F(strideInPixelsX) F(strideInPixelsY) F(groups) F(dilationRateX) F(dilationRateY)

+ (BOOL)supportsSecureCoding { return YES; }
- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [self init])) {
        // Named convolution fields in Darling's keyed format.
#define DECODE(field) _##field = [coder decodeInt64ForKey:@#field];
        DESCRIPTOR_FIELDS(DECODE)
#undef DECODE
        MPSNNNeuronDescriptor *neuron = [coder decodeObjectOfClass:[MPSNNNeuronDescriptor class] forKey:@"fusedNeuronDescriptor"];
        if (neuron) self.fusedNeuronDescriptor = neuron;
        _normalization = [[coder decodeObjectOfClasses:[NSSet setWithObjects:[NSArray class], [NSData class], [NSNull class], nil]
                                                forKey:@"normalization"] retain];
        _epsilon = [coder decodeFloatForKey:@"epsilon"];
    }
    return self;
}
- (void)encodeWithCoder:(NSCoder *)coder {
#define ENCODE(field) [coder encodeInt64:_##field forKey:@#field];
    DESCRIPTOR_FIELDS(ENCODE)
#undef ENCODE
    [coder encodeObject:_fusedNeuronDescriptor forKey:@"fusedNeuronDescriptor"];
    [coder encodeObject:_normalization forKey:@"normalization"];
    [coder encodeFloat:_epsilon forKey:@"epsilon"];
}
- (id)copyWithZone:(NSZone *)zone {
    MPSCNNConvolutionDescriptor *copy = [[[self class] allocWithZone:zone] init];
#define COPY(field) copy->_##field = _##field;
    DESCRIPTOR_FIELDS(COPY)
#undef COPY
    copy.fusedNeuronDescriptor = [[_fusedNeuronDescriptor copy] autorelease];
    copy->_neuron = [_neuron retain];
    copy->_normalization = [_normalization retain];
    copy->_epsilon = _epsilon;
    return copy;
}
- (void)dealloc {
    [_fusedNeuronDescriptor release];
    [_neuron release];
    [_normalization release];
    [super dealloc];
}
#endif
@end

@implementation MPSCNNDepthWiseConvolutionDescriptor
#if __OBJC2__
- (NSUInteger)channelMultiplier {
    return self.inputFeatureChannels ? self.outputFeatureChannels / self.inputFeatureChannels : 0;
}
- (NSUInteger)mpsChannelMultiplier { return self.channelMultiplier; }
#endif
@end

@implementation MPSCNNSubPixelConvolutionDescriptor
#if __OBJC2__
@synthesize subPixelScaleFactor = _subPixelScaleFactor;
- (instancetype)init {
    if ((self = [super init])) _subPixelScaleFactor = 1;
    return self;
}
- (NSUInteger)mpsSubPixel { return _subPixelScaleFactor; }
- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super initWithCoder:coder])) _subPixelScaleFactor = [coder decodeInt64ForKey:@"subPixelScaleFactor"];
    return self;
}
- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [coder encodeInt64:_subPixelScaleFactor forKey:@"subPixelScaleFactor"];
}
- (id)copyWithZone:(NSZone *)zone {
    MPSCNNSubPixelConvolutionDescriptor *copy = [super copyWithZone:zone];
    copy.subPixelScaleFactor = _subPixelScaleFactor;
    return copy;
}
#endif
@end
