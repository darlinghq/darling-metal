// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSCNNConvolutionInternal.h"
#import <Metal/stubs.h>

#if __OBJC2__
static NSString *const shader = @
#include "mps/cnn-image.metal.inc"
#include "mps/cnn-activation.metal.inc"
#include "mps/cnn-convolution.metal.inc"
;

typedef struct {
    const float *outputBias, *outputScale, *inputBias, *inputScale;
    float scale;
    BOOL useSourceBias;
} BinaryTerms;

static NSData *floatData(const float *values, NSUInteger count) {
    return values ? [NSData dataWithBytes:values length:MPSCheckedMultiply(count, sizeof(float))] : nil;
}

__attribute__((visibility("hidden")))
@interface MPSCNNWeightData : NSObject <MPSCNNConvolutionDataSource>
@property (nonatomic, retain) MPSCNNConvolutionDescriptor *descriptor;
@property (nonatomic, retain) NSData *weightData;
@property (nonatomic, retain) NSData *biasData;
@property (nonatomic) MPSDataType internalType;
@property (nonatomic, copy) NSString *sourceLabel;
@end

@implementation MPSCNNWeightData
- (MPSDataType)dataType { return MPSDataTypeFloat32; }
- (MPSDataType)kernelWeightsDataType { return _internalType ?: MPSDataTypeFloat16; }
- (void *)weights { return (void *)self.weightData.bytes; }
- (float *)biasTerms { return (float *)self.biasData.bytes; }
- (BOOL)load { return YES; }
- (void)purge {}
- (NSString *)label { return _sourceLabel; }
- (id)copyWithZone:(NSZone *)zone { return [self retain]; }
- (void)dealloc {
    [_descriptor release];
    [_weightData release];
    [_biasData release];
    [_sourceLabel release];
    [super dealloc];
}
@end

__attribute__((visibility("hidden")))
@interface MPSCNNWeights : NSObject {
@public
    MPSCNNConvolutionDescriptor *descriptor;
    id<MPSCNNConvolutionDataSource> source;
    id<MTLBuffer> weights, terms;
    NSData *cpuWeights, *cpuTerms;
    NSString *label;
    id<MTLCommandBuffer> updateCommand;
    MPSDataType weightType;
    uint32_t type, beta, inputBias, inputScale, outputScale;
    BOOL legacy;
}
- (instancetype)initWithDevice:(id<MTLDevice>)device source:(id<MPSCNNConvolutionDataSource>)data
    binaryType:(uint32_t)binaryType beta:(BOOL)useBeta terms:(const BinaryTerms *)binaryTerms;
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device;
- (void)encodeWithCoder:(NSCoder *)coder;
- (MPSCNNWeights *)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device;
- (void)reloadOnDevice:(id<MTLDevice>)device;
- (void)reload:(id<MTLCommandBuffer>)cb kernel:(MPSKernel *)kernel state:(MPSCNNConvolutionWeightsAndBiasesState *)state;
- (MPSCNNConvolutionWeightsAndBiasesState *)export:(id<MTLCommandBuffer>)cb kernel:(MPSKernel *)kernel temporary:(BOOL)temporary;
@end

static id<MTLBuffer> newBuffer(id<MTLDevice> device, NSData *data) {
    id<MTLBuffer> buffer = [device newBufferWithBytes:data.bytes length:data.length options:MTLResourceStorageModeShared];
    CNNRequire(buffer != nil, @"Could not allocate CNN weights or bias terms");
    return buffer;
}

static NSUInteger weightsLength(MPSCNNConvolutionDescriptor *d) {
    return MPSCheckedMultiply(d.mpsWeightCount, sizeof(float));
}

static NSUInteger biasesLength(MPSCNNConvolutionDescriptor *d) {
    return MPSCheckedMultiply(d.outputFeatureChannels, sizeof(float));
}

static NSUInteger packedWeightCount(MPSCNNConvolutionDescriptor *d) {
    return MPSCheckedMultiply(MPSCheckedMultiply(MPSCheckedMultiply(d.kernelWidth, d.kernelHeight),
        d.outputFeatureChannels), (d.inputFeatureChannels + 31) / 32);
}

static BOOL sameGeometry(MPSCNNConvolutionDescriptor *a, MPSCNNConvolutionDescriptor *b) {
    return a.inputFeatureChannels == b.inputFeatureChannels && a.outputFeatureChannels == b.outputFeatureChannels &&
        a.kernelWidth == b.kernelWidth && a.kernelHeight == b.kernelHeight && a.groups == b.groups &&
        a.dilationRateX == b.dilationRateX && a.dilationRateY == b.dilationRateY &&
        a.strideInPixelsX == b.strideInPixelsX && a.strideInPixelsY == b.strideInPixelsY &&
        a.mpsChannelMultiplier == b.mpsChannelMultiplier && a.mpsSubPixel == b.mpsSubPixel;
}

void CNNConvertWeights(id<MPSCNNConvolutionDataSource> source, MPSCNNConvolutionDescriptor *d, const void *raw,
                           MPSDataType inputType, float *converted) {
    NSUInteger perFilter = [d mpsWeightsPerFilter];
    NSUInteger count = [d mpsWeightCount];
    if (inputType == MPSDataTypeFloat32) {
        memcpy(converted, raw, count * sizeof(float));
    } else if (inputType == MPSDataTypeFloat16) {
        const _Float16 *half = raw;
        for (NSUInteger i = 0; i < count; ++i) converted[i] = half[i];
    } else if (inputType == MPSDataTypeUInt8) {
        MPSCNNWeightsQuantizationType quantization = MPSCNNWeightsQuantizationTypeNone;
        if ([source respondsToSelector:@selector(weightsQuantizationType)]) {
            quantization = [source weightsQuantizationType];
        } else if ([source respondsToSelector:@selector(rangesForUInt8Kernel)]) {
            // GUESS: With no explicit quantization type, infer it from the supplied parameters.
            quantization = MPSCNNWeightsQuantizationTypeLinear;
        } else if ([source respondsToSelector:@selector(lookupTableForUInt8Kernel)]) {
            quantization = MPSCNNWeightsQuantizationTypeLookupTable;
        }
        const uint8_t *input = raw;
        if (quantization == MPSCNNWeightsQuantizationTypeLinear) {
            const vector_float2 *ranges = [source respondsToSelector:@selector(rangesForUInt8Kernel)] ? [source rangesForUInt8Kernel] : NULL;
            CNNRequire(ranges != NULL, @"Linearly quantized convolution weights require per-output ranges");
            for (NSUInteger i = 0; i < count; ++i) {
                vector_float2 range = ranges[i / perFilter];
                converted[i] = (float)input[i] / 255.0f * (range[1] - range[0]) + range[0];
            }
        } else if (quantization == MPSCNNWeightsQuantizationTypeLookupTable) {
            const float *table = [source respondsToSelector:@selector(lookupTableForUInt8Kernel)] ? [source lookupTableForUInt8Kernel] : NULL;
            CNNRequire(table != NULL, @"Lookup convolution weights require a 256-entry table");
            for (NSUInteger i = 0; i < count; ++i) converted[i] = table[input[i]];
        } else {
            CNNRequire(quantization == MPSCNNWeightsQuantizationTypeNone, @"Invalid convolution weights quantization type");
            for (NSUInteger i = 0; i < count; ++i) converted[i] = input[i];
        }
    } else {
        CNNRequire(NO, @"Convolution weights require Float16, Float32 or UInt8 data");
    }
}

@implementation MPSCNNWeights
- (instancetype)initWithDevice:(id<MTLDevice>)device source:(id<MPSCNNConvolutionDataSource>)data
    binaryType:(uint32_t)binaryType beta:(BOOL)useBeta terms:(const BinaryTerms *)binaryTerms {
    if (!(self = [super init])) return nil;
    @try {
        CNNRequire(data != nil, @"Convolution requires a weights data source");
        if (![data load]) {
            [self release];
            return nil;
        }
        @try {
            descriptor = [[data descriptor] copy];
            CNNValidateConvolution(descriptor);
            if ([data respondsToSelector:@selector(weightsLayout)]) {
                CNNRequire([data weightsLayout] == MPSCNNConvolutionWeightsLayoutOHWI, @"Convolution requires the OHWI weights layout");
            }
            const void *raw = [data weights];
            CNNRequire(raw != NULL, @"Convolution data source returned no weights");
            const float *biases = [data biasTerms];
            source = [data retain];
            label = [[data label] copy];
            type = binaryType;
            beta = useBeta;
            NSUInteger outputs = descriptor.outputFeatureChannels, inputs = descriptor.inputFeatureChannels;
            if (binaryType) {
                CNNRequire(descriptor.groups == 1 && !descriptor.mpsChannelMultiplier && descriptor.mpsSubPixel == 1,
                    @"Binary convolution requires a regular one-group descriptor");
                CNNRequire(binaryType <= 3, @"Invalid binary convolution type");
                weightType = MPSDataTypeUInt32;
                cpuWeights = [[NSData alloc] initWithBytes:raw length:MPSCheckedMultiply(packedWeightCount(descriptor), sizeof(uint32_t))];
                NSUInteger count = MPSCheckedAdd(MPSCheckedMultiply(outputs, 2), MPSCheckedMultiply(inputs, 2));
                NSMutableData *allTerms = [NSMutableData dataWithLength:MPSCheckedMultiply(count, sizeof(float))];
                float *values = allTerms.mutableBytes;
                // GUESS: An explicit output bias array takes the place of the data source bias.
                const float *bias = binaryTerms->useSourceBias ? biases : binaryTerms->outputBias;
                if (bias) memcpy(values, bias, biasesLength(descriptor));
                outputScale = CNNSize(outputs);
                for (NSUInteger i = 0; i < outputs; ++i) {
                    values[outputs + i] = binaryTerms->outputScale ? binaryTerms->outputScale[i] : binaryTerms->scale;
                }
                if (binaryTerms->inputBias) {
                    inputBias = CNNSize(2 * outputs);
                    memcpy(values + inputBias, binaryTerms->inputBias, inputs * sizeof(float));
                }
                if (binaryTerms->inputScale) {
                    inputScale = CNNSize(2 * outputs + inputs);
                    memcpy(values + inputScale, binaryTerms->inputScale, inputs * sizeof(float));
                }
                cpuTerms = [allTerms copy];
            } else {
                MPSDataType inputType = [data dataType];
                weightType = [data respondsToSelector:@selector(kernelWeightsDataType)] ?
                    [data kernelWeightsDataType] : MPSDataTypeFloat16;
                CNNRequire(weightType == MPSDataTypeFloat16 || (weightType == MPSDataTypeFloat32 && inputType == MPSDataTypeFloat32),
                    @"Convolution cannot convert the data source weights to the requested internal precision");
                NSMutableData *converted = [NSMutableData dataWithLength:weightsLength(descriptor)];
                NSMutableData *convertedBias = [NSMutableData dataWithLength:biasesLength(descriptor)];
                float *values = converted.mutableBytes;
                CNNConvertWeights(data, descriptor, raw, inputType, values);
                if (biases) memcpy(convertedBias.mutableBytes, biases, convertedBias.length);
                [descriptor mpsFoldNormalizationIntoWeights:values biases:convertedBias.mutableBytes countPerOutput:descriptor.mpsWeightsPerFilter];
                if (weightType == MPSDataTypeFloat16) {
                    for (NSUInteger i = 0; i < descriptor.mpsWeightCount; ++i) values[i] = (float)(_Float16)values[i];
                }
                cpuWeights = [converted copy];
                cpuTerms = [convertedBias copy];
            }
        } @finally {
            [data purge];
        }
        weights = newBuffer(device, cpuWeights);
        terms = newBuffer(device, cpuTerms);
    } @catch (id exception) {
        [self release];
        @throw;
    }
    return self;
}
- (void)encodeWithCoder:(NSCoder *)coder {
    CNNRequire(!legacy, @"Convolution created with raw weights cannot be archived");
    @synchronized (self) {
        CNNRequire(cpuWeights || updateCommand.status == MTLCommandBufferStatusCompleted,
            @"Finish the GPU weight update before archiving convolution weights");
        NSData *savedWeights = cpuWeights ?: [NSData dataWithBytes:weights.contents length:weights.length];
        NSData *savedTerms = cpuTerms ?: [NSData dataWithBytes:terms.contents length:terms.length];
        [coder encodeObject:descriptor forKey:@"descriptor"];
        [coder encodeObject:savedWeights forKey:@"weights"];
        [coder encodeObject:savedTerms forKey:@"terms"];
        [coder encodeObject:label forKey:@"weightsLabel"];
        if ([source conformsToProtocol:@protocol(NSSecureCoding)]) [coder encodeObject:source forKey:@"dataSource"];
        [coder encodeInt64:weightType forKey:@"weightType"];
        [coder encodeInt64:type forKey:@"binaryType"];
        [coder encodeInt64:beta forKey:@"beta"];
        [coder encodeInt64:inputBias forKey:@"inputBias"];
        [coder encodeInt64:inputScale forKey:@"inputScale"];
        [coder encodeInt64:outputScale forKey:@"outputScale"];
    }
}
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if (!(self = [super init])) return nil;
    @try {
        descriptor = [[coder decodeObjectOfClasses:[NSSet setWithObjects:[MPSCNNConvolutionDescriptor class],
            [MPSCNNDepthWiseConvolutionDescriptor class], [MPSCNNSubPixelConvolutionDescriptor class], nil] forKey:@"descriptor"] retain];
        CNNValidateConvolution(descriptor);
        cpuWeights = [[coder decodeObjectOfClass:[NSData class] forKey:@"weights"] copy];
        cpuTerms = [[coder decodeObjectOfClass:[NSData class] forKey:@"terms"] copy];
        label = [[coder decodeObjectOfClass:[NSString class] forKey:@"weightsLabel"] copy];
        weightType = (MPSDataType)[coder decodeInt64ForKey:@"weightType"];
        type = (uint32_t)[coder decodeInt64ForKey:@"binaryType"];
        beta = (uint32_t)[coder decodeInt64ForKey:@"beta"];
        inputBias = (uint32_t)[coder decodeInt64ForKey:@"inputBias"];
        inputScale = (uint32_t)[coder decodeInt64ForKey:@"inputScale"];
        outputScale = (uint32_t)[coder decodeInt64ForKey:@"outputScale"];
        NSUInteger in = descriptor.inputFeatureChannels, out = descriptor.outputFeatureChannels;
        NSUInteger termCount = cpuTerms.length / sizeof(float);
        CNNRequire(cpuWeights.length == (type ? packedWeightCount(descriptor) * sizeof(uint32_t) : weightsLength(descriptor)) &&
            termCount >= out && (!outputScale || (outputScale <= termCount && out <= termCount - outputScale)) &&
            (!inputBias || (inputBias <= termCount && in <= termCount - inputBias)) &&
            (!inputScale || (inputScale <= termCount && in <= termCount - inputScale)),
            @"Invalid convolution weights in archive");
        weights = newBuffer(device, cpuWeights);
        terms = newBuffer(device, cpuTerms);
        if ([coder containsValueForKey:@"dataSource"]) {
            source = [[coder decodeObjectForKey:@"dataSource"] retain];
            CNNRequire([source conformsToProtocol:@protocol(MPSCNNConvolutionDataSource)], @"Invalid convolution data source in archive");
        } else if (!type) {
            // The archive stores folded weights. Reloading this snapshot must not fold them again.
            MPSCNNWeightData *snapshot = [[MPSCNNWeightData alloc] init];
            snapshot.descriptor = [[descriptor copy] autorelease];
            [snapshot.descriptor setBatchNormalizationParametersForInferenceWithMean:NULL variance:NULL gamma:NULL beta:NULL epsilon:0];
            snapshot.weightData = cpuWeights;
            snapshot.biasData = cpuTerms;
            snapshot.internalType = weightType;
            snapshot.sourceLabel = label;
            source = snapshot;
        }
    } @catch (id exception) {
        [self release];
        @throw;
    }
    return self;
}
- (MPSCNNWeights *)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSCNNWeights *copy = [[[self class] allocWithZone:zone] init];
    @synchronized (self) {
        @try {
            if ([source respondsToSelector:@selector(copyWithZone:device:)]) copy->source = [source copyWithZone:zone device:device];
            else if ([source respondsToSelector:@selector(copyWithZone:)]) copy->source = [source copyWithZone:zone];
            else copy->source = [source retain];
            copy->descriptor = [descriptor copy];
            copy->label = [label copy];
            copy->weightType = weightType;
            copy->legacy = legacy;
            copy->type = type;
            copy->beta = beta;
            copy->inputBias = inputBias;
            copy->inputScale = inputScale;
            copy->outputScale = outputScale;
            copy->cpuWeights = [cpuWeights retain];
            copy->cpuTerms = [cpuTerms retain];
            if (weights.device == device) {
                copy->weights = [weights retain];
                copy->terms = [terms retain];
                copy->updateCommand = [updateCommand retain];
            } else {
                CNNRequire(cpuWeights || updateCommand.status == MTLCommandBufferStatusCompleted,
                    @"Finish the GPU weight update before copying convolution weights to another device");
                if (!copy->cpuWeights) {
                    copy->cpuWeights = [[NSData alloc] initWithBytes:weights.contents length:weights.length];
                    copy->cpuTerms = [[NSData alloc] initWithBytes:terms.contents length:terms.length];
                }
                copy->weights = newBuffer(device, copy->cpuWeights);
                copy->terms = newBuffer(device, copy->cpuTerms);
            }
        } @catch (id exception) {
            [copy release];
            @throw;
        }
    }
    return copy;
}
- (void)reloadOnDevice:(id<MTLDevice>)device {
    CNNRequire(!legacy && source != nil, @"The convolution has no reloadable weights data source");
    MPSCNNWeights *next = [[[MPSCNNWeights alloc] initWithDevice:device source:source binaryType:0 beta:NO terms:NULL] autorelease];
    CNNRequire(next != nil, @"The convolution data source could not reload weights");
    CNNRequire(sameGeometry(descriptor, next->descriptor) && weightType == next->weightType,
        @"Reloaded convolution weights must retain their geometry and precision");
    @synchronized (self) {
        [weights release];
        weights = [next->weights retain];
        [terms release];
        terms = [next->terms retain];
        [cpuWeights release];
        cpuWeights = [next->cpuWeights retain];
        [cpuTerms release];
        cpuTerms = [next->cpuTerms retain];
        [updateCommand release];
        updateCommand = nil;
    }
}
- (void)reload:(id<MTLCommandBuffer>)cb kernel:(MPSKernel *)kernel state:(MPSCNNConvolutionWeightsAndBiasesState *)state {
    CNNRequire(!legacy, @"A convolution created with raw weights cannot be trained");
    CNNRequire(cb.device == kernel.device, @"Convolution reload requires a command buffer on the kernel device");
    [state mpsCheckCommandBuffer:cb];
    id<MTLBuffer> sourceWeights = state.weights, sourceBiases = state.biases;
    NSUInteger weightBytes = weightsLength(descriptor), biasBytes = biasesLength(descriptor);
    CNNRequire(sourceWeights.device == cb.device && state.weightsOffset <= sourceWeights.length &&
        weightBytes <= sourceWeights.length - state.weightsOffset, @"Convolution state weights are missing or too short");
    CNNRequire(!sourceBiases || (sourceBiases.device == cb.device && state.biasesOffset <= sourceBiases.length &&
        biasBytes <= sourceBiases.length - state.biasesOffset), @"Convolution state biases are too short");
    id<MTLBuffer> newWeights = [[cb.device newBufferWithLength:weightBytes options:MTLResourceStorageModeShared] autorelease];
    id<MTLBuffer> newBiases = [[cb.device newBufferWithLength:biasBytes options:MTLResourceStorageModeShared] autorelease];
    CNNRequire(newWeights && newBiases, @"Could not allocate convolution weights for reload");
    uint32_t p[] = {CNNSize(weightBytes / sizeof(float)), weightType == MPSDataTypeFloat16};
    NSUInteger offsets[] = {state.weightsOffset, 0};
    CNNDispatch(kernel, MPSPhysicalCommandBuffer(cb), shader, @"cnnReloadWeights", @[], nil, p, sizeof(p), @[sourceWeights, newWeights], offsets, MTLSizeMake(p[0], 1, 1));
    id<MTLBlitCommandEncoder> blit = [cb blitCommandEncoder];
    CNNRequire(blit != nil, @"Could not encode convolution bias reload");
    if (sourceBiases) {
        MPSImageKeepAlive(cb, @[sourceBiases, newBiases]);
        [blit copyFromBuffer:sourceBiases sourceOffset:state.biasesOffset toBuffer:newBiases destinationOffset:0 size:biasBytes];
    } else {
        MPSImageKeepAlive(cb, @[newBiases]);
        [blit fillBuffer:newBiases range:NSMakeRange(0, biasBytes) value:0];
    }
    [blit endEncoding];
    @synchronized (self) {
        [weights release];
        weights = [newWeights retain];
        [terms release];
        terms = [newBiases retain];
        [cpuWeights release];
        cpuWeights = nil;
        [cpuTerms release];
        cpuTerms = nil;
        id<MTLCommandBuffer> physical = [MPSPhysicalCommandBuffer(cb) retain];
        [updateCommand release];
        updateCommand = physical;
    }
    CNNConsumeState(state);
}
- (MPSCNNConvolutionWeightsAndBiasesState *)export:(id<MTLCommandBuffer>)cb kernel:(MPSKernel *)kernel temporary:(BOOL)temporary {
    CNNRequire(!legacy, @"A convolution created with raw weights cannot be trained");
    CNNRequire(cb.device == kernel.device, @"Convolution export requires a command buffer on the kernel device");
    MPSCNNConvolutionWeightsAndBiasesState *result = temporary ?
        [MPSCNNConvolutionWeightsAndBiasesState temporaryCNNConvolutionWeightsAndBiasesStateWithCommandBuffer:cb cnnConvolutionDescriptor:descriptor] :
        [[[MPSCNNConvolutionWeightsAndBiasesState alloc] initWithDevice:cb.device cnnConvolutionDescriptor:descriptor] autorelease];
    id<MTLBuffer> toWeights = result.weights, toBiases = result.biases;
    @synchronized (self) {
        MPSImageKeepAlive(cb, @[weights, terms, toWeights, toBiases]);
        id<MTLBlitCommandEncoder> blit = [cb blitCommandEncoder];
        CNNRequire(blit != nil, @"Could not encode convolution weights export");
        [blit copyFromBuffer:weights sourceOffset:0 toBuffer:toWeights destinationOffset:0 size:weightsLength(descriptor)];
        [blit copyFromBuffer:terms sourceOffset:0 toBuffer:toBiases destinationOffset:0 size:biasesLength(descriptor)];
        [blit endEncoding];
    }
    return result;
}
- (void)dealloc {
    [descriptor release];
    [source release];
    [label release];
    [weights release];
    [terms release];
    [cpuWeights release];
    [cpuTerms release];
    [updateCommand release];
    [super dealloc];
}
@end

static NSArray<id<MTLResource>> *sharedWeightResources(id<MTLDevice> device, MPSCNNConvolutionDescriptor *descriptor) {
    CNNValidateConvolution(descriptor);
    id<MTLBuffer> weights = [[device newBufferWithLength:weightsLength(descriptor) options:MTLResourceStorageModeShared] autorelease];
    id<MTLBuffer> biases = [[device newBufferWithLength:biasesLength(descriptor) options:MTLResourceStorageModeShared] autorelease];
    CNNRequire(weights && biases, @"Could not allocate CPU-readable convolution state buffers");
    return @[weights, biases];
}

static MPSStateResourceList *weightResources(MPSCNNConvolutionDescriptor *descriptor) {
    CNNValidateConvolution(descriptor);
    MPSStateResourceList *resources = [MPSStateResourceList resourceList];
    [resources appendBuffer:weightsLength(descriptor)];
    [resources appendBuffer:biasesLength(descriptor)];
    return resources;
}
#endif

@implementation MPSCNNConvolutionWeightsAndBiasesState
#if __OBJC2__
@synthesize weightsOffset = _weightsOffset, biasesOffset = _biasesOffset;
- (instancetype)initWithWeights:(id<MTLBuffer>)weights biases:(id<MTLBuffer>)biases {
    CNNRequire(weights != nil && weights.length % sizeof(float) == 0 &&
        (!biases || biases.length % sizeof(float) == 0), @"Convolution state buffers must contain whole floats");
    return [super initWithResources:biases ? @[weights, biases] : @[weights]];
}
- (instancetype)initWithWeights:(id<MTLBuffer>)weights weightsOffset:(NSUInteger)wOffset biases:(id<MTLBuffer>)biases
    biasesOffset:(NSUInteger)bOffset cnnConvolutionDescriptor:(MPSCNNConvolutionDescriptor *)descriptor {
    CNNValidateConvolution(descriptor);
    NSUInteger wLength = weightsLength(descriptor), bLength = biasesLength(descriptor);
    CNNRequire(wOffset % sizeof(float) == 0 && bOffset % sizeof(float) == 0 &&
        wOffset <= weights.length && wLength <= weights.length - wOffset &&
        (!biases || (bOffset <= biases.length && bLength <= biases.length - bOffset)),
        @"Convolution state buffer offsets and lengths must fit the buffers and be aligned to floats");
    if ((self = [self initWithWeights:weights biases:biases])) {
        _weightsOffset = wOffset;
        _biasesOffset = bOffset;
    }
    return self;
}
- (instancetype)initWithDevice:(id<MTLDevice>)device cnnConvolutionDescriptor:(MPSCNNConvolutionDescriptor *)descriptor {
    return [super initWithResources:sharedWeightResources(device, descriptor)];
}
+ (instancetype)temporaryCNNConvolutionWeightsAndBiasesStateWithCommandBuffer:(id<MTLCommandBuffer>)cb
    cnnConvolutionDescriptor:(MPSCNNConvolutionDescriptor *)descriptor {
    return [self temporaryStateWithCommandBuffer:cb resourceList:weightResources(descriptor)];
}
- (id<MTLBuffer>)weights { return (id)[self resourceAtIndex:0 allocateMemory:YES]; }
- (id<MTLBuffer>)biases { return (id)[self resourceAtIndex:1 allocateMemory:YES]; }
#endif
@end

#if __OBJC2__
@interface MPSCNNConvolutionGradientState (MPSCNNConvolutionGeometry)
- (void)mpsSetConvolution:(MPSCNNConvolution *)convolution transpose:(MPSCNNConvolutionTranspose *)transpose
    pairedState:(MPSCNNConvolutionGradientState *)paired weights:(MPSCNNWeights *)weights;
- (MPSCNNConvolutionGradientState *)mpsPairedState;
- (void)mpsPrepareAccumulation:(id<MTLCommandBuffer>)cb;
- (MPSOffset)mpsTransposeKernelOffset;
- (void)mpsRecordTransposeKernelOffset:(MPSCNNConvolutionTranspose *)transpose;
@end
#endif

@implementation MPSCNNConvolutionGradientState {
#if __OBJC2__
    MPSCNNConvolution *_convolution;
    MPSCNNConvolutionGradientState *_paired;
    MPSOffset _transposeOffset;
    NSMutableDictionary *_batchTransposeOffsets;
    BOOL _initialized;
#endif
}
#if __OBJC2__
- (id<MTLBuffer>)gradientForWeights { return (id)[self resourceAtIndex:0 allocateMemory:YES]; }
- (id<MTLBuffer>)gradientForBiases { return (id)[self resourceAtIndex:1 allocateMemory:YES]; }
- (MPSCNNConvolution *)convolution { return _convolution; }
- (MPSCNNConvolutionWeightsLayout)gradientForWeightsLayout { return MPSCNNConvolutionWeightsLayoutOHWI; }
- (MPSCNNConvolutionGradientState *)mpsPairedState { return _paired; }
- (MPSOffset)mpsTransposeKernelOffset {
    NSUInteger item = CNNBatchIndex();
    NSData *value = item ? [_batchTransposeOffsets objectForKey:@(item)] : nil;
    MPSOffset offset = _transposeOffset;
    if (value) [value getBytes:&offset length:sizeof(offset)];
    return offset;
}
- (void)mpsRecordTransposeKernelOffset:(MPSCNNConvolutionTranspose *)transpose {
    MPSOffset offset = {transpose.kernelOffsetX, transpose.kernelOffsetY, 0};
    NSUInteger item = CNNBatchIndex();
    if (item) {
        if (!_batchTransposeOffsets) _batchTransposeOffsets = [[NSMutableDictionary alloc] init];
        [_batchTransposeOffsets setObject:[NSData dataWithBytes:&offset length:sizeof(offset)] forKey:@(item)];
    } else {
        _transposeOffset = offset;
    }
}
- (void)mpsSetConvolution:(MPSCNNConvolution *)convolution transpose:(MPSCNNConvolutionTranspose *)transpose
    pairedState:(MPSCNNConvolutionGradientState *)paired weights:(MPSCNNWeights *)weights {
    _convolution = [(convolution ?: paired.convolution) retain];
    _paired = [paired retain];
    if (transpose) [self mpsRecordTransposeKernelOffset:transpose];
}
- (NSUInteger)sourceWidth { return [super sourceWidth]; }
- (NSUInteger)sourceHeight { return [super sourceHeight]; }
- (void)mpsPrepareAccumulation:(id<MTLCommandBuffer>)cb {
    @synchronized (self) {
        // GUESS: Clear a new state's gradients once and sum subsequent gradient encodes.
        if (_initialized) return;
        id<MTLBuffer> w = self.gradientForWeights, b = self.gradientForBiases;
        MPSImageKeepAlive(cb, @[w, b]);
        id<MTLBlitCommandEncoder> blit = [cb blitCommandEncoder];
        CNNRequire(blit != nil, @"Could not clear the convolution gradient state");
        [blit fillBuffer:w range:NSMakeRange(0, w.length) value:0];
        [blit fillBuffer:b range:NSMakeRange(0, b.length) value:0];
        [blit endEncoding];
        _initialized = YES;
    }
}
- (MPSImageDescriptor *)destinationImageDescriptorForSourceImages:(NSArray *)images sourceStates:(NSArray *)states
    forKernel:(MPSKernel *)kernel suggestedDescriptor:(MPSImageDescriptor *)descriptor {
    descriptor = [super destinationImageDescriptorForSourceImages:images sourceStates:states forKernel:kernel
                                             suggestedDescriptor:descriptor];
    CNNSource forward = self.mpsForwardSource;
    if ([kernel isKindOfClass:[MPSCNNConvolutionTranspose class]]) {
        MPSCNNConvolutionTranspose *transpose = (MPSCNNConvolutionTranspose *)kernel;
        descriptor.width = self.sourceWidth;
        descriptor.height = self.sourceHeight;
        transpose.offset = (MPSOffset){0, 0, self.mpsForwardClip.origin.z};
        transpose.kernelOffsetX = -forward.offset.x + (((forward.width - 1) * forward.dilationX) & 1);
        transpose.kernelOffsetY = -forward.offset.y + (((forward.height - 1) * forward.dilationY) & 1);
    } else if ([kernel isKindOfClass:[MPSCNNConvolutionGradient class]]) {
        MPSCNNConvolutionGradient *gradient = (MPSCNNConvolutionGradient *)kernel;
        gradient.primaryOffset = (MPSOffset){0, 0, 0};
        gradient.secondaryOffset = (MPSOffset){
            forward.offset.x - (NSInteger)((forward.width - 1) * forward.dilationX + 1) / 2,
            forward.offset.y - (NSInteger)((forward.height - 1) * forward.dilationY + 1) / 2,
            forward.offset.z,
        };
    } else if ([kernel isKindOfClass:[MPSCNNConvolutionTransposeGradient class]]) {
        MPSCNNConvolutionTransposeGradient *gradient = (MPSCNNConvolutionTransposeGradient *)kernel;
        gradient.primaryOffset = (MPSOffset){0, 0, 0};
        gradient.secondaryOffset = forward.offset;
        MPSOffset offset = self.mpsTransposeKernelOffset;
        gradient.kernelOffsetX = offset.x;
        gradient.kernelOffsetY = offset.y;
    }
    return descriptor;
}
- (void)dealloc {
    [_convolution release];
    [_paired release];
    [_batchTransposeOffsets release];
    [super dealloc];
}
#endif
@end

@implementation MPSCNNConvolutionTransposeGradientState
#if __OBJC2__
@synthesize convolutionTranspose = _convolutionTranspose;
- (void)mpsSetConvolution:(MPSCNNConvolution *)convolution transpose:(MPSCNNConvolutionTranspose *)transpose
    pairedState:(MPSCNNConvolutionGradientState *)paired weights:(MPSCNNWeights *)weights {
    [super mpsSetConvolution:convolution transpose:transpose pairedState:paired weights:weights];
    _convolutionTranspose = [transpose retain];
}
- (void)dealloc {
    [_convolutionTranspose release];
    [super dealloc];
}
#endif
@end

#if __OBJC2__
static void applyWindow(CNNSource *source, MPSCNNConvolutionDescriptor *d) {
    CNNSetWindow(source, d.kernelWidth, d.kernelHeight, d.strideInPixelsX, d.strideInPixelsY, d.dilationRateX, d.dilationRateY);
}

static BOOL isFullyConnected(MPSCNNKernel *kernel) {
    return [kernel isKindOfClass:[MPSCNNFullyConnected class]] || [kernel isKindOfClass:[MPSCNNBinaryFullyConnected class]];
}

static void validateFullyConnected(MPSCNNConvolutionDescriptor *d) {
    CNNRequire(d.strideInPixelsX == 1 && d.strideInPixelsY == 1 && d.groups == 1 &&
        d.dilationRateX == 1 && d.dilationRateY == 1 && d.mpsSubPixel == 1 && d.mpsChannelMultiplier == 0,
        @"Fully connected kernels require unit strides, dilation and groups");
}

static CNNConvolutionPass convolutionPass(MPSCNNWeights *w) {
    MPSCNNConvolutionDescriptor *d = w->descriptor;
    CNNConvolutionPass p = {0};
    p.activation = CNNNeuronParameters(d.fusedNeuronDescriptor);
    p.inputs = CNNSize(d.inputFeatureChannels);
    p.outputs = CNNSize(d.outputFeatureChannels);
    p.groups = CNNSize(d.groups);
    p.multiplier = CNNSize(d.mpsChannelMultiplier);
    p.subPixel = CNNSize(d.mpsSubPixel);
    p.type = w->type;
    p.beta = w->beta;
    p.inputBias = w->inputBias;
    p.inputScale = w->inputScale;
    p.outputScale = w->outputScale;
    return p;
}

static NSUInteger convolutionChannels(MPSCNNWeights *w) {
    MPSCNNConvolutionDescriptor *d = w->descriptor;
    return d.outputFeatureChannels / (d.mpsSubPixel * d.mpsSubPixel);
}

static void encodeForward(MPSCNNKernel *kernel, MPSCNNWeights *w, id<MTLCommandBuffer> cb,
                          NSArray<MPSImage *> *images, MPSImage *destination,
                          NSInteger kernelX, NSInteger kernelY, MPSNNConvolutionAccumulatorPrecisionOption precision) {
    CNNConvolutionPass p = convolutionPass(w);
    CNNSource geometry = *[kernel mpsSourceAtIndex:0];
    MPSImage *image = images[0];
    p.dst = CNNOutput(kernel, destination, convolutionChannels(w));
    if (isFullyConnected(kernel)) {
        CNNRequire(image.width == geometry.width && image.height == geometry.height &&
            p.dst.width <= 1 && p.dst.height <= 1, @"Fully connected kernels require source-sized weights and a 1 by 1 result");
        geometry.offset.x = geometry.width / 2;
        geometry.offset.y = geometry.height / 2;
    }
    p.src = CNNImage(image, geometry, p.dst.count);
    CNNRequire(p.src.channels >= p.inputs, @"The convolution source does not have enough feature channels");
    p.transposed = kernel.isBackwards;
    p.kernelX = MPSImageShaderOffset(kernelX);
    p.kernelY = MPSImageShaderOffset(kernelY);
    CNNRequire(precision == MPSNNConvolutionAccumulatorPrecisionOptionHalf ||
        precision == MPSNNConvolutionAccumulatorPrecisionOptionFloat, @"Invalid convolution accumulator precision");
    p.halfAccumulator = precision == MPSNNConvolutionAccumulatorPrecisionOptionHalf;
    CNNRequire(!p.halfAccumulator || w->weightType != MPSDataTypeFloat32,
        @"Float32 convolution weights require Float accumulator precision");
    @synchronized (w) {
        CNNDispatch(kernel, cb, shader, @"cnnConvolution", images, destination, &p, sizeof(p),
            @[w->weights, w->terms, CNNNeuronSlopes(kernel.device, w->descriptor.fusedNeuronDescriptor, p.outputs)], NULL, CNNGrid(p.dst));
    }
}

static MPSCNNConvolutionGradientState *newGradientState(MPSCNNKernel *kernel, MPSCNNWeights *weights,
    id<MTLCommandBuffer> cb, MPSImage *source, MPSImage *destination, NSArray *inputStates, BOOL transpose) {
    CNNRequire(!weights->legacy, @"A convolution created with raw weights cannot be trained");
    CNNRequire(weights->descriptor.mpsSubPixel == 1, @"Subpixel convolution gradients are unavailable");
    Class cls = transpose ? [MPSCNNConvolutionTransposeGradientState class] : [MPSCNNConvolutionGradientState class];
    MPSCNNConvolutionGradientState *state = cb ?
        (id)CNNResultState(cls, cb, source, destination, kernel, weightResources(weights->descriptor)) :
        [[[cls alloc] initWithResources:sharedWeightResources(kernel.device, weights->descriptor)] autorelease];
    if (!cb) [state mpsSetSource:source destination:destination kernel:kernel];
    if (isFullyConnected(kernel)) {
        CNNSource *geometry = [kernel mpsSourceAtIndex:0];
        MPSOffset previous = geometry->offset;
        geometry->offset.x = geometry->width / 2;
        geometry->offset.y = geometry->height / 2;
        @try {
            [state mpsSetSource:source destination:destination kernel:kernel];
        } @finally {
            geometry->offset = previous;
        }
    }
    MPSCNNConvolutionGradientState *paired = [inputStates firstObject];
    CNNRequire(!paired || [paired isKindOfClass:[MPSCNNConvolutionGradientState class]], @"Transpose convolution requires a convolution gradient state");
    [state mpsSetConvolution:transpose ? nil : (MPSCNNConvolution *)kernel
                   transpose:transpose ? (MPSCNNConvolutionTranspose *)kernel : nil pairedState:paired weights:weights];
    return state;
}

#define WEIGHT_COPY \
- (instancetype)mpsInitWithDevice:(id<MTLDevice>)device storage:(MPSCNNWeights *)storage { \
    if ((self = [super initWithDevice:device])) { _weights = [storage retain]; } \
    return self; \
} \
- (instancetype)mpsNewCopyWithZone:(NSZone *)zone device:(id<MTLDevice>)device { \
    MPSCNNWeights *storage = [[_weights copyWithZone:zone device:device] autorelease]; \
    return [[[self class] allocWithZone:zone] mpsInitWithDevice:device storage:storage]; \
}

@interface MPSKernel (MPSConvolutionStorage)
- (MPSCNNWeights *)mpsConvolutionStorage;
@end

#define WEIGHT_SOURCE \
- (MPSCNNWeights *)mpsConvolutionStorage { return _weights; } \
- (id<MPSCNNConvolutionDataSource>)dataSource { return _weights->source; } \
- (NSUInteger)groups { return _weights->descriptor.groups; } \
- (void)reloadWeightsAndBiasesFromDataSource { [_weights reloadOnDevice:self.device]; } \
- (void)reloadWeightsAndBiasesWithCommandBuffer:(id<MTLCommandBuffer>)cb state:(MPSCNNConvolutionWeightsAndBiasesState *)state { \
    [_weights reload:cb kernel:self state:state]; \
}

#define FORWARD_PROPERTIES \
- (NSUInteger)inputFeatureChannels { return _weights->descriptor.inputFeatureChannels; } \
- (NSUInteger)outputFeatureChannels { return _weights->descriptor.outputFeatureChannels; } \
- (NSUInteger)mpsOutputChannels:(NSArray<MPSImage *> *)sources { return convolutionChannels(_weights); }

#define FORWARD_CODING \
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device { \
    if ((self = [super initWithCoder:coder device:device])) { \
        _weights = [[MPSCNNWeights alloc] initWithCoder:coder device:device]; \
        _accumulatorPrecisionOption = [coder decodeIntegerForKey:@"accumulatorPrecisionOption"]; \
        [self mpsDecodeGeometry:coder]; \
    } \
    return self; \
} \
- (void)encodeWithCoder:(NSCoder *)coder { \
    [super encodeWithCoder:coder]; \
    [coder encodeInteger:_accumulatorPrecisionOption forKey:@"accumulatorPrecisionOption"]; \
    [_weights encodeWithCoder:coder]; \
    [self mpsEncodeGeometry:coder]; \
} \
- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device { \
    typeof(self) copy = [super copyWithZone:zone device:device]; \
    copy.accumulatorPrecisionOption = self.accumulatorPrecisionOption; \
    [self mpsCopyGeometry:copy]; \
    return copy; \
} \
- (void)dealloc { [_weights release]; [super dealloc]; }

#define FORWARD_EXPORT \
- (MPSCNNConvolutionWeightsAndBiasesState *)exportWeightsAndBiasesWithCommandBuffer:(id<MTLCommandBuffer>)cb \
    resultStateCanBeTemporary:(BOOL)temporary { return [_weights export:cb kernel:self temporary:temporary]; } \
- (BOOL)isResultStateReusedAcrossBatch { return YES; }

#define FORWARD_STATES(kind, transpose) \
- (kind *)resultStateForSourceImage:(MPSImage *)source sourceStates:(NSArray *)states destinationImage:(MPSImage *)destination { \
    return (kind *)newGradientState(self, _weights, nil, source, destination, states, transpose); \
} \
- (kind *)temporaryResultStateForCommandBuffer:(id<MTLCommandBuffer>)cb sourceImage:(MPSImage *)source \
    sourceStates:(NSArray *)states destinationImage:(MPSImage *)destination { \
    return (kind *)newGradientState(self, _weights, cb, source, destination, states, transpose); \
} \
- (NSArray *)resultStateBatchForSourceImage:(MPSImageBatch *)sources sourceStates:(NSArray *)states destinationImage:(MPSImageBatch *)destinations { \
    return [super resultStateBatchForSourceImage:sources sourceStates:states destinationImage:destinations]; \
} \
- (NSArray *)temporaryResultStateBatchForCommandBuffer:(id<MTLCommandBuffer>)cb sourceImage:(MPSImageBatch *)sources \
    sourceStates:(NSArray *)states destinationImage:(MPSImageBatch *)destinations { \
    return [super temporaryResultStateBatchForCommandBuffer:cb sourceImage:sources sourceStates:states destinationImage:destinations]; \
}
#endif

@implementation MPSCNNConvolution {
#if __OBJC2__
    MPSCNNWeights *_weights;
#endif
}
#if __OBJC2__
@synthesize accumulatorPrecisionOption = _accumulatorPrecisionOption;
WEIGHT_SOURCE
WEIGHT_COPY
FORWARD_PROPERTIES
FORWARD_STATES(MPSCNNConvolutionGradientState, NO)
FORWARD_EXPORT
FORWARD_CODING
- (void)mpsDecodeGeometry:(NSCoder *)coder {}
- (void)mpsEncodeGeometry:(NSCoder *)coder {}
- (void)mpsCopyGeometry:(MPSCNNConvolution *)copy {}
- (instancetype)initWithDevice:(id<MTLDevice>)device weights:(id<MPSCNNConvolutionDataSource>)source {
    if ((self = [super initWithDevice:device])) {
        _weights = [[MPSCNNWeights alloc] initWithDevice:device source:source binaryType:0 beta:NO terms:NULL];
        if (!_weights) { [self release]; return nil; }
        applyWindow([self mpsSourceAtIndex:0], _weights->descriptor);
        self.label = _weights->label;
        _accumulatorPrecisionOption = MPSNNConvolutionAccumulatorPrecisionOptionFloat;
        if (isFullyConnected(self)) {
            validateFullyConnected(_weights->descriptor);
            // QUIRK: a fully connected layer allocates with valid-only padding. Evidence: black box
            // on macOS 27.3, arm64 (tier 2). Test: guest/mps_cnn1.m.
            self.padding = [MPSNNDefaultPadding paddingWithMethod:MPSNNPaddingMethodSizeValidOnly];
        }
    }
    return self;
}
- (instancetype)initWithDevice:(id<MTLDevice>)device convolutionDescriptor:(const MPSCNNConvolutionDescriptor *)descriptor
    kernelWeights:(const float *)weights biasTerms:(const float *)biases flags:(MPSCNNConvolutionFlags)flags {
    MPSCNNConvolutionDescriptor *d = (MPSCNNConvolutionDescriptor *)descriptor;
    CNNValidateConvolution(d);
    CNNRequire(flags == MPSCNNConvolutionFlagsNone && weights, @"Invalid raw convolution weights or flags");
    MPSCNNWeightData *source = [[[MPSCNNWeightData alloc] init] autorelease];
    source.descriptor = d;
    source.weightData = floatData(weights, d.mpsWeightCount);
    source.biasData = floatData(biases, d.outputFeatureChannels);
    if ((self = [self initWithDevice:device weights:source])) _weights->legacy = YES;
    return self;
}
- (NSUInteger)subPixelScaleFactor { return [_weights->descriptor mpsSubPixel]; }
- (NSUInteger)channelMultiplier { return [_weights->descriptor mpsChannelMultiplier]; }
- (const MPSCNNNeuron *)neuron { return _weights->descriptor.neuron; }
- (MPSCNNNeuronType)neuronType { return _weights->descriptor.fusedNeuronDescriptor.neuronType; }
- (float)neuronParameterA { return _weights->descriptor.fusedNeuronDescriptor.a; }
- (float)neuronParameterB { return _weights->descriptor.fusedNeuronDescriptor.b; }
- (float)neuronParameterC { return _weights->descriptor.fusedNeuronDescriptor.c; }
- (MPSNNNeuronDescriptor *)fusedNeuronDescriptor { return _weights->descriptor.fusedNeuronDescriptor; }
- (void)reloadWeightsAndBiasesWithDataSource:(id<MPSCNNConvolutionDataSource>)ignored {
    [self reloadWeightsAndBiasesFromDataSource];
}
- (MPSImageDescriptor *)destinationImageDescriptorForSourceImages:(NSArray<MPSImage *> *)images sourceStates:(NSArray *)states {
    MPSImageDescriptor *desc = [super destinationImageDescriptorForSourceImages:images sourceStates:states];
    if (isFullyConnected(self)) {
        desc.width = desc.height = 1;
    } else {
        desc.width = CNNSize(MPSCheckedMultiply(desc.width, self.subPixelScaleFactor));
        desc.height = CNNSize(MPSCheckedMultiply(desc.height, self.subPixelScaleFactor));
    }
    return desc;
}
- (void)mpsEncode:(id<MTLCommandBuffer>)cb images:(NSArray<MPSImage *> *)images state:(MPSState *)state destination:(MPSImage *)destination {
    encodeForward(self, _weights, cb, images, destination, 0, 0, self.accumulatorPrecisionOption);
    if ([state isKindOfClass:[MPSCNNConvolutionGradientState class]]) {
        CNNSource geometry = *[self mpsSourceAtIndex:0];
        if (isFullyConnected(self)) {
            geometry.offset.x = geometry.width / 2;
            geometry.offset.y = geometry.height / 2;
        }
        [(MPSNNGradientState *)state mpsSetSource:images[0] destination:destination kernel:self sourceGeometry:geometry];
    }
}
#endif
@end

@implementation MPSCNNFullyConnected
#if __OBJC2__
- (instancetype)initWithDevice:(id<MTLDevice>)device weights:(id<MPSCNNConvolutionDataSource>)weights {
    return [super initWithDevice:device weights:weights];
}
- (instancetype)initWithDevice:(id<MTLDevice>)device convolutionDescriptor:(const MPSCNNConvolutionDescriptor *)descriptor
    kernelWeights:(const float *)weights biasTerms:(const float *)biases flags:(MPSCNNConvolutionFlags)flags {
    return [super initWithDevice:device convolutionDescriptor:descriptor kernelWeights:weights biasTerms:biases flags:flags];
}
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    return [super initWithCoder:coder device:device];
}
#endif
@end

@implementation MPSCNNBinaryConvolution {
#if __OBJC2__
    MPSCNNWeights *_weights;
#endif
}
#if __OBJC2__
WEIGHT_COPY
FORWARD_PROPERTIES

- (instancetype)mpsInitWithDevice:(id<MTLDevice>)device convolutionData:(id<MPSCNNConvolutionDataSource>)source
    type:(MPSCNNBinaryConvolutionType)type flags:(MPSCNNBinaryConvolutionFlags)flags terms:(const BinaryTerms *)terms {
    CNNRequire(type <= MPSCNNBinaryConvolutionTypeAND && !(flags & ~MPSCNNBinaryConvolutionFlagsUseBetaScaling),
        @"Invalid binary convolution type or flags");
    if ((self = [super initWithDevice:device])) {
        _weights = [[MPSCNNWeights alloc] initWithDevice:device source:source binaryType:(uint32_t)type + 1
            beta:(flags & MPSCNNBinaryConvolutionFlagsUseBetaScaling) != 0 terms:terms];
        if (!_weights) { [self release]; return nil; }
        self.padding = [MPSNNDefaultPadding paddingWithMethod:MPSNNPaddingMethodSizeValidOnly];
        self.label = _weights->label;
        applyWindow([self mpsSourceAtIndex:0], _weights->descriptor);
        if (isFullyConnected(self)) validateFullyConnected(_weights->descriptor);
    }
    return self;
}
- (instancetype)initWithDevice:(id<MTLDevice>)device convolutionData:(id<MPSCNNConvolutionDataSource>)source
    scaleValue:(float)scale type:(MPSCNNBinaryConvolutionType)type flags:(MPSCNNBinaryConvolutionFlags)flags {
    BinaryTerms terms = {.scale = scale, .useSourceBias = YES};
    return [self mpsInitWithDevice:device convolutionData:source type:type flags:flags terms:&terms];
}
- (instancetype)initWithDevice:(id<MTLDevice>)device convolutionData:(id<MPSCNNConvolutionDataSource>)source
    outputBiasTerms:(const float *)outputBias outputScaleTerms:(const float *)outputScale inputBiasTerms:(const float *)inputBias
    inputScaleTerms:(const float *)inputScale type:(MPSCNNBinaryConvolutionType)type flags:(MPSCNNBinaryConvolutionFlags)flags {
    BinaryTerms terms = {outputBias, outputScale, inputBias, inputScale, 1, NO};
    return [self mpsInitWithDevice:device convolutionData:source type:type flags:flags terms:&terms];
}
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        _weights = [[MPSCNNWeights alloc] initWithCoder:coder device:device];
        CNNRequire(_weights->type != 0, @"The archive does not hold binary convolution weights");
    }
    return self;
}
- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [_weights encodeWithCoder:coder];
}
- (MPSImageDescriptor *)destinationImageDescriptorForSourceImages:(NSArray<MPSImage *> *)images sourceStates:(NSArray *)states {
    MPSImageDescriptor *desc = [super destinationImageDescriptorForSourceImages:images sourceStates:states];
    if (isFullyConnected(self)) desc.width = desc.height = 1;
    return desc;
}
- (void)mpsEncode:(id<MTLCommandBuffer>)cb images:(NSArray<MPSImage *> *)images state:(MPSState *)state destination:(MPSImage *)destination {
    encodeForward(self, _weights, cb, images, destination, 0, 0, MPSNNConvolutionAccumulatorPrecisionOptionFloat);
}
- (void)dealloc { [_weights release]; [super dealloc]; }
#endif
@end

@implementation MPSCNNBinaryFullyConnected
#if __OBJC2__
- (instancetype)initWithDevice:(id<MTLDevice>)device convolutionData:(id<MPSCNNConvolutionDataSource>)source
    scaleValue:(float)scale type:(MPSCNNBinaryConvolutionType)type flags:(MPSCNNBinaryConvolutionFlags)flags {
    return [super initWithDevice:device convolutionData:source scaleValue:scale type:type flags:flags];
}
- (instancetype)initWithDevice:(id<MTLDevice>)device convolutionData:(id<MPSCNNConvolutionDataSource>)source
    outputBiasTerms:(const float *)outputBias outputScaleTerms:(const float *)outputScale inputBiasTerms:(const float *)inputBias
    inputScaleTerms:(const float *)inputScale type:(MPSCNNBinaryConvolutionType)type flags:(MPSCNNBinaryConvolutionFlags)flags {
    return [super initWithDevice:device convolutionData:source outputBiasTerms:outputBias outputScaleTerms:outputScale
        inputBiasTerms:inputBias inputScaleTerms:inputScale type:type flags:flags];
}
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    return [super initWithCoder:coder device:device];
}
#endif
@end

@implementation MPSCNNConvolutionTranspose {
#if __OBJC2__
    MPSCNNWeights *_weights;
#endif
}
#if __OBJC2__
@synthesize accumulatorPrecisionOption = _accumulatorPrecisionOption;
@synthesize kernelOffsetX = _kernelOffsetX, kernelOffsetY = _kernelOffsetY;
WEIGHT_COPY
WEIGHT_SOURCE
FORWARD_PROPERTIES
FORWARD_STATES(MPSCNNConvolutionTransposeGradientState, YES)
FORWARD_EXPORT
FORWARD_CODING
- (instancetype)initWithDevice:(id<MTLDevice>)device weights:(id<MPSCNNConvolutionDataSource>)source {
    if ((self = [super initWithDevice:device])) {
        _weights = [[MPSCNNWeights alloc] initWithDevice:device source:source binaryType:0 beta:NO terms:NULL];
        if (!_weights) { [self release]; return nil; }
        CNNRequire(_weights->descriptor.mpsSubPixel == 1, @"Transpose convolution does not support a subpixel descriptor");
        applyWindow([self mpsSourceAtIndex:0], _weights->descriptor);
        self.label = _weights->label;
        _accumulatorPrecisionOption = MPSNNConvolutionAccumulatorPrecisionOptionFloat;
    }
    return self;
}
- (void)mpsDecodeGeometry:(NSCoder *)coder {
    _kernelOffsetX = [coder decodeIntegerForKey:@"transposeOffsetX"];
    _kernelOffsetY = [coder decodeIntegerForKey:@"transposeOffsetY"];
}
- (void)mpsEncodeGeometry:(NSCoder *)coder {
    [coder encodeInteger:_kernelOffsetX forKey:@"transposeOffsetX"];
    [coder encodeInteger:_kernelOffsetY forKey:@"transposeOffsetY"];
}
- (void)mpsCopyGeometry:(MPSCNNConvolutionTranspose *)copy {
    copy.kernelOffsetX = self.kernelOffsetX;
    copy.kernelOffsetY = self.kernelOffsetY;
}
- (void)mpsEncode:(id<MTLCommandBuffer>)cb images:(NSArray<MPSImage *> *)images state:(MPSState *)state destination:(MPSImage *)destination {
    MPSCNNConvolutionGradientState *paired = nil;
    if ([state isKindOfClass:[MPSCNNConvolutionTransposeGradientState class]]) paired = [(id)state mpsPairedState];
    else if ([state isKindOfClass:[MPSCNNConvolutionGradientState class]]) paired = (id)state;
    [paired mpsCheckCommandBuffer:cb];
    CNNRequire(!paired.isTemporary || paired.readCount, @"The paired convolution state has expired");
    encodeForward(self, _weights, cb, images, destination, self.kernelOffsetX, self.kernelOffsetY, self.accumulatorPrecisionOption);
    CNNConsumeState(paired);
}
- (BOOL)isBackwards { return YES; }
- (MPSImage *)encodeToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImage:(MPSImage *)source
    convolutionGradientState:(MPSCNNConvolutionGradientState *)paired {
    return [self encodeToCommandBuffer:cb sourceImage:source convolutionGradientState:paired destinationState:NULL destinationStateIsTemporary:NO];
}
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImage:(MPSImage *)source
    convolutionGradientState:(MPSCNNConvolutionGradientState *)paired destinationImage:(MPSImage *)destination {
    [self encodeToCommandBuffer:cb sourceImage:source destinationState:(MPSState * _Nonnull)paired destinationImage:destination];
}
- (MPSImage *)encodeToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImage:(MPSImage *)source
    convolutionGradientState:(MPSCNNConvolutionGradientState *)paired
    destinationState:(MPSCNNConvolutionTransposeGradientState **)outState destinationStateIsTemporary:(BOOL)temporary {
    NSArray *inputStates = paired ? @[paired] : nil;
    MPSImage *destination = CNNAllocate(self, cb, @[source], inputStates);
    if (outState) {
        *outState = (id)newGradientState(self, _weights, temporary ? cb : nil, source, destination, inputStates, YES);
    }
    [self encodeToCommandBuffer:cb sourceImage:source destinationState:outState ? *outState : paired destinationImage:destination];
    return destination;
}
- (MPSImageBatch *)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImages:(MPSImageBatch *)sources
    convolutionGradientStates:(MPSCNNConvolutionGradientStateBatch *)paired {
    return [self encodeBatchToCommandBuffer:cb sourceImages:sources convolutionGradientStates:paired destinationStates:NULL destinationStateIsTemporary:NO];
}
- (void)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImages:(MPSImageBatch *)sources
    convolutionGradientStates:(MPSCNNConvolutionGradientStateBatch *)paired destinationImages:(MPSImageBatch *)destinations {
    [self encodeBatchToCommandBuffer:cb sourceImages:sources destinationStates:paired destinationImages:destinations];
}
- (MPSImageBatch *)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)cb sourceImages:(MPSImageBatch *)sources
    convolutionGradientStates:(MPSCNNConvolutionGradientStateBatch *)paired
    destinationStates:(MPSCNNConvolutionTransposeGradientStateBatch **)states destinationStateIsTemporary:(BOOL)temporary {
    if (paired) CNNCheckBatch(paired, sources.count);
    CNNCheckBatch(sources, sources.count);
    NSMutableArray *images = [NSMutableArray arrayWithCapacity:sources.count];
    NSMutableArray *results = states ? [NSMutableArray arrayWithCapacity:sources.count] : nil;
    CNNBeginBatch();
    @try {
        MPSCNNConvolutionTransposeGradientState *shared = nil;
        for (NSUInteger i = 0; i < sources.count; ++i) {
            CNNSetBatchIndex(i);
            NSArray *input = paired ? @[paired[i]] : nil;
            MPSImage *dst = CNNAllocate(self, cb, @[sources[i]], input);
            if (states && !shared) shared = (id)newGradientState(self, _weights, temporary ? cb : nil, sources[i], dst, input, YES);
            [self encodeToCommandBuffer:cb sourceImage:sources[i] convolutionGradientState:paired ? paired[i] : nil destinationImage:dst];
            [images addObject:dst];
            if (shared) {
                [shared mpsSetSource:sources[i] destination:dst kernel:self];
                [shared mpsRecordTransposeKernelOffset:self];
                [results addObject:shared];
            }
        }
    } @finally {
        CNNEndBatch();
    }
    if (states) *states = results;
    return images;
}
#endif
@end

#if __OBJC2__
static void encodeGradient(MPSCNNGradientKernel *kernel, MPSCNNWeights *w, id<MTLCommandBuffer> cb,
    NSArray<MPSImage *> *images, MPSState *state, MPSImage *destination,
    MPSCNNConvolutionGradientOption option, BOOL transposed) {
    CNNConvolutionPass p = convolutionPass(w);
    CNNSource primary = *[kernel mpsSourceAtIndex:0], secondary = *[kernel mpsSourceAtIndex:1];
    CNNRequire(option && !(option & ~MPSCNNConvolutionGradientOptionAll), @"Invalid convolution gradient option");
    CNNRequire(!state || [state isKindOfClass:transposed ? [MPSCNNConvolutionTransposeGradientState class] :
        [MPSCNNConvolutionGradientState class]], @"The convolution gradient requires a matching forward state");
    MPSCNNConvolutionGradientState *gradient = (id)state;
    MTLRegion forwardClip = gradient ? gradient.mpsForwardClip : MTLRegionMake3D(0, 0, 0, images[0].width, images[0].height,
        images[0].numberOfImages);
    p.dst = CNNOutput(kernel, destination, p.inputs);
    p.gradientWidth = CNNSize(forwardClip.size.width);
    p.gradientHeight = CNNSize(forwardClip.size.height);
    p.gradientCount = CNNSize(forwardClip.size.depth);
    p.transposed = transposed;
    p.targetX = p.dst.x;
    p.targetY = p.dst.y;
    applyWindow(&secondary, w->descriptor);
    CNNSource incoming = primary;
    incoming.offset.x = incoming.offset.y = 0;
    p.original = CNNImage(images[0], incoming, p.gradientCount);
    p.src = CNNImage(images[1], secondary, p.gradientCount);
    CNNRequire(p.src.channels >= p.inputs && p.original.channels >= p.outputs,
        @"The convolution gradient images do not have enough feature channels");
    CNNRequire(p.original.width >= p.gradientWidth && p.original.height >= p.gradientHeight,
        @"The incoming gradient is smaller than the forward convolution clip");
    if (transposed) {
        // GUESS: Use the adjoint of the transpose convolution's sampling coordinates.
        p.kernelX = MPSImageShaderOffset(kernel.kernelOffsetX);
        p.kernelY = MPSImageShaderOffset(kernel.kernelOffsetY);
    }
    int radiusX = (int)(((secondary.width - 1) * secondary.dilationX + 1) / 2);
    int radiusY = (int)(((secondary.height - 1) * secondary.dilationY + 1) / 2);
    if (option & MPSCNNConvolutionGradientOptionGradientWithWeightsAndBias) {
        CNNRequire(gradient != nil, @"Convolution weight gradients require a forward result state");
        CNNRequire(p.original.width == p.gradientWidth && p.original.height == p.gradientHeight,
            @"Crop the incoming gradient to the forward convolution clip before computing weight gradients");
        if (!transposed) {
            p.src.x += radiusX;
            p.src.y += radiusY;
        }
        id<MTLBuffer> dw = gradient.gradientForWeights, db = gradient.gradientForBiases;
        CNNRequire(dw.device == cb.device && db.device == cb.device && dw.length == weightsLength(w->descriptor) &&
            db.length == biasesLength(w->descriptor), @"Convolution gradient state does not match the weights geometry");
        [gradient mpsPrepareAccumulation:cb];
        p.addGradient = YES;
        CNNDispatch(kernel, cb, shader, @"cnnConvolutionWeightGradient", @[images[1], images[0]], nil, &p, sizeof(p),
            @[dw, db], NULL, MTLSizeMake(w->descriptor.mpsWeightCount + p.outputs, 1, 1));
    }
    if (option & MPSCNNConvolutionGradientOptionGradientWithData) {
        if (!transposed) {
            NSInteger evenX = ((secondary.width - 1) * secondary.dilationX) & 1;
            NSInteger evenY = ((secondary.height - 1) * secondary.dilationY) & 1;
            p.src.x = MPSImageShaderOffset(evenX - (int64_t)MPSImageShaderOffset(primary.offset.x) * secondary.strideX -
                MPSImageShaderOffset(kernel.kernelOffsetX));
            p.src.y = MPSImageShaderOffset(evenY - (int64_t)MPSImageShaderOffset(primary.offset.y) * secondary.strideY -
                MPSImageShaderOffset(kernel.kernelOffsetY));
        }
        @synchronized (w) {
            CNNDispatch(kernel, cb, shader, @"cnnConvolutionDataGradient", @[images[0]], destination, &p, sizeof(p),
                @[w->weights], NULL, CNNGrid(p.dst));
        }
    }
}

@interface MPSCNNGradientKernel (MPSConvolutionGradientStorage)
- (instancetype)mpsInitWithDevice:(id<MTLDevice>)device storage:(MPSCNNWeights *)storage;
- (void)mpsConfigureConvolutionGradient;
@end

MPSCNNGradientKernel *CNNNewConvolutionGradientWithForwardKernel(Class cls,
    id<MTLDevice> device, MPSKernel *forward) {
    MPSCNNGradientKernel *gradient = [[cls alloc] mpsInitWithDevice:device storage:[forward mpsConvolutionStorage]];
    [gradient mpsConfigureConvolutionGradient];
    return gradient;
}

#define GRADIENT_STORAGE(transpose) \
@synthesize gradientOption = _gradientOption; \
WEIGHT_SOURCE \
WEIGHT_COPY \
- (NSUInteger)sourceGradientFeatureChannels { return _weights->descriptor.outputFeatureChannels; } \
- (NSUInteger)sourceImageFeatureChannels { return _weights->descriptor.inputFeatureChannels; } \
- (NSUInteger)mpsOutputChannels:(NSArray *)sources { return self.sourceImageFeatureChannels; } \
- (BOOL)isStateModified { return (_gradientOption & MPSCNNConvolutionGradientOptionGradientWithWeightsAndBias) != 0; } \
- (void)mpsConfigureConvolutionGradient { \
    CNNRequire(_weights->descriptor.mpsSubPixel == 1, @"Subpixel convolution gradients are unavailable"); \
    if ([self isKindOfClass:[MPSCNNFullyConnectedGradient class]]) validateFullyConnected(_weights->descriptor); \
    applyWindow([self mpsSourceAtIndex:1], _weights->descriptor); \
    self.primaryStrideInPixelsX = _weights->descriptor.strideInPixelsX; \
    self.primaryStrideInPixelsY = _weights->descriptor.strideInPixelsY; \
    self.label = _weights->label; \
    _gradientOption = MPSCNNConvolutionGradientOptionAll; \
} \
- (instancetype)initWithDevice:(id<MTLDevice>)device weights:(id<MPSCNNConvolutionDataSource>)source { \
    if ((self = [super initWithDevice:device])) { \
        _weights = [[MPSCNNWeights alloc] initWithDevice:device source:source binaryType:0 beta:NO terms:NULL]; \
        if (!_weights) { [self release]; return nil; } \
        [self mpsConfigureConvolutionGradient]; \
    } \
    return self; \
} \
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device { \
    if ((self = [super initWithCoder:coder device:device])) { \
        _weights = [[MPSCNNWeights alloc] initWithCoder:coder device:device]; \
        _gradientOption = [coder decodeIntegerForKey:@"gradientOption"]; \
        CNNRequire(_weights->descriptor.mpsSubPixel == 1, @"Subpixel convolution gradients are unavailable"); \
    } \
    return self; \
} \
- (void)encodeWithCoder:(NSCoder *)coder { \
    [super encodeWithCoder:coder]; \
    [_weights encodeWithCoder:coder]; \
    [coder encodeInteger:_gradientOption forKey:@"gradientOption"]; \
} \
- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device { \
    typeof(self) copy = [super copyWithZone:zone device:device]; \
    copy.gradientOption = self.gradientOption; \
    return copy; \
} \
- (void)mpsEncode:(id<MTLCommandBuffer>)cb images:(NSArray<MPSImage *> *)images state:(MPSState *)state destination:(MPSImage *)destination { \
    encodeGradient(self, _weights, cb, images, state, destination, self.gradientOption, transpose); \
} \
- (void)dealloc { [_weights release]; [super dealloc]; }

static NSString *const gramShader = @
#include "mps/cnn-image.metal.inc"
#include "mps/cnn-gram.metal.inc"
;

__attribute__((visibility("hidden")))
@interface MPSGramResultState : MPSNNGradientState
@property (nonatomic) float alpha;
@end
@implementation MPSGramResultState
@end

#define GRAM_ALPHA \
@synthesize alpha = _alpha; \
- (instancetype)initWithDevice:(id<MTLDevice>)device { return [self initWithDevice:device alpha:1.0f]; } \
- (instancetype)initWithDevice:(id<MTLDevice>)device alpha:(float)alpha { \
    if ((self = [super initWithDevice:device])) _alpha = alpha; \
    return self; \
} \
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device { \
    if ((self = [super initWithCoder:coder device:device])) _alpha = [coder decodeFloatForKey:@"alpha"]; \
    return self; \
} \
- (void)encodeWithCoder:(NSCoder *)coder { \
    [super encodeWithCoder:coder]; \
    [coder encodeFloat:_alpha forKey:@"alpha"]; \
} \
- (instancetype)mpsNewCopyWithZone:(NSZone *)zone device:(id<MTLDevice>)device { \
    return [[[self class] allocWithZone:zone] initWithDevice:device alpha:_alpha]; \
}

static void gramValidate(MTLRegion clip, MPSOffset offset) {
    CNNRequire(clip.origin.x == 0 && clip.origin.y == 0 && clip.origin.z == 0 &&
        clip.size.width == MPSRectNoClip.size.width && clip.size.height == MPSRectNoClip.size.height &&
        clip.size.depth == MPSRectNoClip.size.depth && !offset.x && !offset.y && !offset.z,
        @"Gram matrix kernels require the default clip rectangle and offset");
}
#endif

@implementation MPSCNNConvolutionGradient {
#if __OBJC2__
    MPSCNNWeights *_weights;
#endif
}
#if __OBJC2__
GRADIENT_STORAGE(NO)
- (NSUInteger)channelMultiplier { return _weights->descriptor.mpsChannelMultiplier; }
- (BOOL)serializeWeightsAndBiases { return NO; }
- (void)setSerializeWeightsAndBiases:(BOOL)value {}
#endif
@end

@implementation MPSCNNConvolutionTransposeGradient {
#if __OBJC2__
    MPSCNNWeights *_weights;
#endif
}
#if __OBJC2__
GRADIENT_STORAGE(YES)
- (BOOL)isBackwards { return NO; }
#endif
@end

@implementation MPSCNNFullyConnectedGradient
#if __OBJC2__
- (instancetype)initWithDevice:(id<MTLDevice>)device weights:(id<MPSCNNConvolutionDataSource>)weights {
    return [super initWithDevice:device weights:weights];
}
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    return [super initWithCoder:coder device:device];
}
#endif
@end

@implementation MPSNNGramMatrixCalculation
#if __OBJC2__
GRAM_ALPHA
- (MPSImageDescriptor *)destinationImageDescriptorForSourceImages:(NSArray<MPSImage *> *)images sourceStates:(NSArray *)states {
    gramValidate(self.clipRect, self.offset);
    MPSImageDescriptor *desc = [super destinationImageDescriptorForSourceImages:images sourceStates:states];
    desc.width = [self mpsOutputChannels:images];
    desc.height = 1;
    return desc;
}
- (void)mpsEncode:(id<MTLCommandBuffer>)cb images:(NSArray<MPSImage *> *)images state:(MPSState *)state destination:(MPSImage *)destination {
    gramValidate(self.clipRect, self.offset);
    CNNGramPass p = {0};
    NSUInteger channels = [self mpsOutputChannels:images];
    p.dst = CNNOutput(self, destination, channels);
    CNNRequire(p.dst.width == channels && p.dst.height == 1, @"A Gram matrix image must be one row with a column per channel");
    p.src = CNNImage(images[0], *[self mpsSourceAtIndex:0], p.dst.count);
    p.alpha = self.alpha;
    CNNDispatch(self, cb, gramShader, @"cnnGram", images, destination, &p, sizeof(p), nil, NULL, CNNGrid(p.dst));
}
- (MPSState *)mpsResultState:(id<MTLCommandBuffer>)cb source:(MPSImage *)source destination:(MPSImage *)destination {
    MPSGramResultState *state = (id)CNNResultState([MPSGramResultState class], cb, source, destination,
        self, nil);
    state.alpha = self.alpha;
    return state;
}
- (MPSState *)resultStateForSourceImage:(MPSImage *)source sourceStates:(NSArray *)states destinationImage:(MPSImage *)destination {
    return [self mpsResultState:nil source:source destination:destination];
}
- (MPSState *)temporaryResultStateForCommandBuffer:(id<MTLCommandBuffer>)cb sourceImage:(MPSImage *)source
    sourceStates:(NSArray *)states destinationImage:(MPSImage *)destination {
    return [self mpsResultState:cb source:source destination:destination];
}
#endif
@end

@implementation MPSNNGramMatrixCalculationGradient
#if __OBJC2__
GRAM_ALPHA
- (BOOL)isBackwards { return NO; }
- (void)mpsEncode:(id<MTLCommandBuffer>)cb images:(NSArray<MPSImage *> *)images state:(MPSState *)state destination:(MPSImage *)destination {
    gramValidate(self.clipRect, self.primaryOffset);
    gramValidate(self.clipRect, self.secondaryOffset);
    CNNGramPass p = {0};
    p.dst = CNNOutput(self, destination, [self mpsOutputChannels:images]);
    p.src = CNNImage(images[0], *[self mpsSourceAtIndex:0], p.dst.count);
    p.original = CNNImage(images[1], *[self mpsSourceAtIndex:1], p.dst.count);
    CNNRequire(p.src.width == p.dst.channels && p.src.channels == p.dst.channels && p.src.height == 1,
        @"The Gram matrix gradient needs a square matrix stored in one image row");
    p.alpha = [state isKindOfClass:[MPSGramResultState class]] ? [(MPSGramResultState *)state alpha] : self.alpha;
    CNNDispatch(self, cb, gramShader, @"cnnGramGradient", images, destination, &p, sizeof(p), nil, NULL, CNNGrid(p.dst));
}
#endif
@end

#if !__OBJC2__
// code that only asks for the protocol needs no device
__attribute__((used)) static Protocol *mpsConvolutionDataSourceProtocol(void) {
    return @protocol(MPSCNNConvolutionDataSource);
}
#endif
