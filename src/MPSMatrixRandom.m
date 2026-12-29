// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSMatrixCompute.h"
#include <math.h>
#include <stdlib.h>

typedef struct {
    MPSMatrixRandomDistribution type;
    float minimum, maximum, mean, standardDeviation;
} RandomDistribution;

@implementation MPSMatrixRandomDistributionDescriptor {
#if __OBJC2__
    RandomDistribution _distribution;
#endif
}

- (RandomDistribution *)mpsDistribution {
#if __OBJC2__
    return &_distribution;
#else
    return _private;
#endif
}

- (instancetype)init {
    if ((self = [super init])) {
#if !__OBJC2__
        _private = calloc(1, sizeof(RandomDistribution));
        if (!_private) {
            [self release];
            [NSException raise:NSMallocException format:@"Could not allocate an MPS random distribution descriptor"];
        }
#endif
        // QUIRK: every field of a descriptor from -init is zero. Observed on macOS 27.3, arm64 (tier 2).
        // Test: mps_matrix_kernels.
        *[self mpsDistribution] = (RandomDistribution){0};
    }
    return self;
}

- (id)copyWithZone:(NSZone *)zone {
    MPSMatrixRandomDistributionDescriptor *copy = [[[self class] allocWithZone:zone] init];
    if (copy) *[copy mpsDistribution] = *[self mpsDistribution];
    return copy;
}

- (MPSMatrixRandomDistribution)distributionType { return [self mpsDistribution]->type; }
- (void)setDistributionType:(MPSMatrixRandomDistribution)value { [self mpsDistribution]->type = value; }
- (float)minimum { return [self mpsDistribution]->minimum; }
- (void)setMinimum:(float)value { [self mpsDistribution]->minimum = value; }
- (float)maximum { return [self mpsDistribution]->maximum; }
- (void)setMaximum:(float)value { [self mpsDistribution]->maximum = value; }
- (float)mean { return [self mpsDistribution]->mean; }
- (void)setMean:(float)value { [self mpsDistribution]->mean = value; }
- (float)standardDeviation { return [self mpsDistribution]->standardDeviation; }
- (void)setStandardDeviation:(float)value { [self mpsDistribution]->standardDeviation = value; }

+ (MPSMatrixRandomDistributionDescriptor *)defaultDistributionDescriptor {
    MPSMatrixRandomDistributionDescriptor *descriptor = [[[self alloc] init] autorelease];
    descriptor.distributionType = MPSMatrixRandomDistributionDefault;
    descriptor.maximum = 1.0f;
    return descriptor;
}

+ (MPSMatrixRandomDistributionDescriptor *)uniformDistributionDescriptorWithMinimum:(float)minimum maximum:(float)maximum {
    MPSMatrixRandomDistributionDescriptor *descriptor = [[[self alloc] init] autorelease];
    descriptor.distributionType = MPSMatrixRandomDistributionUniform;
    descriptor.minimum = minimum;
    descriptor.maximum = maximum;
    return descriptor;
}

+ (MPSMatrixRandomDistributionDescriptor *)normalDistributionDescriptorWithMean:(float)mean standardDeviation:(float)stddev {
    return [self normalDistributionDescriptorWithMean:mean standardDeviation:stddev minimum:-INFINITY maximum:INFINITY];
}

+ (MPSMatrixRandomDistributionDescriptor *)normalDistributionDescriptorWithMean:(float)mean standardDeviation:(float)stddev
                                                                         minimum:(float)minimum maximum:(float)maximum {
    MPSMatrixRandomDistributionDescriptor *descriptor = [[[self alloc] init] autorelease];
    descriptor.distributionType = MPSMatrixRandomDistributionNormal;
    descriptor.mean = mean;
    descriptor.standardDeviation = stddev;
    descriptor.minimum = minimum;
    descriptor.maximum = maximum;
    return descriptor;
}
#if !__OBJC2__
- (void)dealloc {
    free(_private);
    [super dealloc];
}
#endif
@end

#if __OBJC2__
static NSString *const randomSource = @""
#include "mps/matrix-compute.metal.inc"
#include "mps/matrix-random.metal.inc"
;

enum { MTGPWords = 352 };

static BOOL randomDestinationTypeSupported(MPSDataType type) {
    return type == MPSDataTypeFloat32 || type == MPSDataTypeUInt32;
}

@interface MPSMatrixRandom ()
- (instancetype)initWithDevice:(id<MTLDevice>)device randomDataType:(MPSDataType)type seed:(NSUInteger)seed
                       descriptor:(MPSMatrixRandomDistributionDescriptor *)descriptor;
- (void)mpsSynchronize:(id<MTLCommandBuffer>)command;
@end
#endif

@implementation MPSMatrixRandom {
#if __OBJC2__
    MPSDataType _destinationDataType;
    MPSMatrixRandomDistribution _distributionType;
    NSUInteger _batchStart, _batchSize;
    uint64_t _seed, _position;
    MPSMatrixPass _pass;
    id<MTLBuffer> _state;
    NSData *_snapshot;
    NSUInteger _stateGeneration, _snapshotGeneration;
#endif
}

#if __OBJC2__
@synthesize destinationDataType = _destinationDataType, distributionType = _distributionType;
@synthesize batchStart = _batchStart, batchSize = _batchSize;

- (instancetype)initWithDevice:(id<MTLDevice>)device randomDataType:(MPSDataType)type seed:(NSUInteger)seed
                       descriptor:(MPSMatrixRandomDistributionDescriptor *)descriptor {
    if ((self = [super initWithDevice:device])) {
        MPSMatrixRequire(descriptor != nil, @"An MPS random generator requires a distribution");
        MPSMatrixRequire(randomDestinationTypeSupported(type),
            @"MPS random destinations must be Float32 or UInt32");
        _destinationDataType = type;
        _distributionType = descriptor.distributionType;
        // QUIRK: one batch is filled unless batchSize is raised. Observed for MPSMatrixRandomPhilox on macOS 27.3, arm64
        // (tier 2), and taken to hold for the common base class. Test: mps_matrix_kernels.
        _batchSize = 1;
        _seed = seed;
        _pass.flags = (uint32_t)_distributionType;
        _pass.a = descriptor.minimum;
        _pass.b = descriptor.maximum;
        switch (_distributionType) {
            case MPSMatrixRandomDistributionDefault:
                _pass.a = 0;
                _pass.b = 1;
                break;
            case MPSMatrixRandomDistributionUniform:
                // QUIRK: equal bounds fill with that endpoint. Evidence: black box on macOS 27.3,
                // arm64 (tier 2). Test: mps-matrix.
                MPSMatrixRequire(isfinite(_pass.a) && isfinite(_pass.b) && _pass.a <= _pass.b,
                    @"MPS uniform distribution requires ordered finite bounds");
                break;
            case MPSMatrixRandomDistributionNormal:
                _pass.alpha = descriptor.mean;
                _pass.beta = descriptor.standardDeviation;
                MPSMatrixRequire(isfinite(_pass.alpha) && isfinite(_pass.beta) && _pass.beta >= 0 &&
                    _pass.a <= _pass.b && _pass.a < INFINITY && _pass.b > -INFINITY,
                    @"MPS normal distribution requires finite parameters and ordered bounds");
                break;
            default:
                MPSMatrixRequire(NO, @"Unknown MPS matrix random distribution");
        }
        if ([self isKindOfClass:[MPSMatrixRandomMTGP32 class]]) {
            // GUESS: The documentation is silent on MTGP seeding. Use the standard MT seed recurrence.
            // macOS 27.3 gives other numbers for the same seed, so neither this nor the parameter set is its choice.
            uint32_t words[MTGPWords];
            words[0] = (uint32_t)seed ^ (uint32_t)(_seed >> 32);
            for (uint32_t i = 1; i < MTGPWords - 1; ++i) {
                words[i] = 1812433253u * (words[i - 1] ^ (words[i - 1] >> 30)) + i;
            }
            words[MTGPWords - 1] = 0;
            _state = [device newBufferWithBytes:words length:sizeof(words) options:MTLResourceStorageModeShared];
            if (!_state) [NSException raise:NSMallocException format:@"Could not allocate MPS MTGP32 state"];
            _snapshot = [[NSData alloc] initWithBytes:words length:sizeof(words)];
        }
    }
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        MPSMatrixConfiguration configuration = MPSMatrixDecodeConfiguration(coder);
        _destinationDataType = configuration.index;
        if (!randomDestinationTypeSupported(_destinationDataType)) {
            [coder failWithError:[NSError errorWithDomain:NSCocoaErrorDomain code:NSCoderReadCorruptError
                userInfo:@{NSLocalizedDescriptionKey: @"MPS random destinations must be Float32 or UInt32"}]];
            [self release];
            return nil;
        }
        _distributionType = configuration.flags;
        _seed = [coder decodeInt64ForKey:@"seed"];
        _position = [coder decodeInt64ForKey:@"position"];
        _batchStart = [coder decodeInt64ForKey:@"batchStart"];
        _batchSize = [coder decodeInt64ForKey:@"batchSize"];
        _pass.flags = configuration.flags;
        _pass.a = configuration.a;
        _pass.b = configuration.b;
        _pass.alpha = configuration.alpha;
        _pass.beta = configuration.beta;
        if ([self isKindOfClass:[MPSMatrixRandomMTGP32 class]]) {
            NSData *snapshot = [coder decodeObjectOfClass:[NSData class] forKey:@"state"];
            uint32_t cursor = MTGPWords;
            if (snapshot.length == MTGPWords * sizeof(uint32_t)) {
                [snapshot getBytes:&cursor range:NSMakeRange((MTGPWords - 1) * sizeof(uint32_t), sizeof(cursor))];
            }
            if (cursor >= MTGPWords - 1) {
                [coder failWithError:[NSError errorWithDomain:NSCocoaErrorDomain code:NSCoderReadCorruptError
                    userInfo:@{NSLocalizedDescriptionKey: @"Invalid MPS MTGP32 state"}]];
                [self release];
                return nil;
            }
            _state = [device newBufferWithBytes:snapshot.bytes length:snapshot.length options:MTLResourceStorageModeShared];
            if (!_state) [NSException raise:NSMallocException format:@"Could not allocate decoded MPS MTGP32 state"];
            _snapshot = [snapshot copy];
        }
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    @synchronized (self) {
        MPSMatrixRequire(!_state || _snapshotGeneration == _stateGeneration,
            @"Synchronize the MPS MTGP32 state and wait for completion before archiving");
        MPSMatrixEncodeConfiguration(coder, (MPSMatrixConfiguration){.alpha = _pass.alpha, .beta = _pass.beta,
            .index = _destinationDataType, .flags = _pass.flags, .a = _pass.a, .b = _pass.b});
        [coder encodeInt64:_seed forKey:@"seed"];
        [coder encodeInt64:_position forKey:@"position"];
        [coder encodeInt64:_batchStart forKey:@"batchStart"];
        [coder encodeInt64:_batchSize forKey:@"batchSize"];
        [coder encodeObject:_snapshot forKey:@"state"];
    }
}

- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    @synchronized (self) {
        MPSMatrixRequire(!_state || _snapshotGeneration == _stateGeneration,
            @"Synchronize the MPS MTGP32 state and wait for completion before copying");
        MPSMatrixRandom *copy = [super copyWithZone:zone device:device];
        if (!copy) return nil;
        copy->_destinationDataType = _destinationDataType;
        copy->_distributionType = _distributionType;
        copy->_batchStart = _batchStart;
        copy->_batchSize = _batchSize;
        copy->_seed = _seed;
        copy->_position = _position;
        copy->_pass = _pass;
        if (_snapshot) {
            [copy->_state release];
            copy->_state = [copy.device newBufferWithBytes:_snapshot.bytes length:_snapshot.length options:MTLResourceStorageModeShared];
            [copy->_snapshot release];
            copy->_snapshot = [_snapshot retain];
            if (!copy->_state) {
                [copy release];
                [NSException raise:NSMallocException format:@"Could not copy MPS MTGP32 state"];
            }
        }
        return copy;
    }
}

- (void)mpsSynchronize:(id<MTLCommandBuffer>)command {
    MPSMatrixRequire(command.device == self.device && _state, @"MPS MTGP32 synchronization requires the kernel device");
    id<MTLBuffer> snapshot = [[self.device newBufferWithLength:_state.length options:MTLResourceStorageModeShared] autorelease];
    if (!snapshot) [NSException raise:NSMallocException format:@"Could not allocate MPS MTGP32 snapshot"];
    @synchronized (self) {
        NSUInteger generation = _stateGeneration;
        id<MTLBlitCommandEncoder> blit = [command blitCommandEncoder];
        if (!blit) [NSException raise:NSGenericException format:@"Could not create an MPS MTGP32 synchronization encoder"];
        [blit copyFromBuffer:_state sourceOffset:0 toBuffer:snapshot destinationOffset:0 size:_state.length];
        [blit endEncoding];
        MPSImageKeepAlive(command, @[_state, snapshot]);
        [command addCompletedHandler:^(id<MTLCommandBuffer> completed) {
            if (completed.status != MTLCommandBufferStatusCompleted) return;
            @synchronized (self) {
                if (generation >= _snapshotGeneration) {
                    [_snapshot release];
                    _snapshot = [[NSData alloc] initWithBytes:snapshot.contents length:snapshot.length];
                    _snapshotGeneration = generation;
                }
            }
        }];
    }
}

- (void)mpsEncode:(id<MTLCommandBuffer>)command binding:(MPSMatrixBinding)binding
             rows:(NSUInteger)rows columns:(NSUInteger)columns padded:(BOOL)padded {
    MPSMatrixRequire(binding.layout.type == self.destinationDataType, @"MPS random destination type differs from the generator type");
    uint32_t elements = MPSMatrixUInt(MPSCheckedMultiply(rows, columns));
    MPSMatrixBinding bindings[] = {binding, {_state, 0, 0, 0, {0}}};
    NSUInteger batches = MPSMatrixBatchCount(_batchStart, _batchSize, bindings, 1);
    if (!batches || !elements) return;
    // the results asked for, a matrix row counting up to its row stride
    NSUInteger filled = padded ? binding.layout.stride / ((binding.layout.type & 65535) / 8) : columns;
    // QUIRK: the Philox generator refuses a number of results that is not a multiple of four (macOS stops the process
    // with a failed assertion, this raises). Undocumented; observed on macOS 27.3, arm64 (tier 2).
    // Test: mps_matrix_kernels.
    MPSMatrixRequire(_state || MPSCheckedMultiply(padded ? rows : 1, filled) % 4 == 0,
        @"The number of results of an MPS Philox generator must be a multiple of 4");
    id<MTLComputePipelineState> pipeline = MPSMatrixPipeline(self, randomSource,
        _state ? @"mps_matrix_mtgp32" : @"mps_matrix_philox");
    // QUIRK: the Philox generator fills a matrix row up to its row stride, padding included, numbering the values as if
    // those were columns. Undocumented; observed on macOS 27.3, arm64 (tier 2). Test: mps_matrix_kernels.
    // GUESS: a row stride that is not a multiple of four elements starts the next row at the next multiple of four.
    NSUInteger last = _batchStart + batches - 1;
    if (padded && !_state &&
        binding.offset + last * binding.batchStride + rows * binding.layout.stride <= binding.buffer.length) {
        columns = filled;
    }
    MPSMatrixPass pass = _pass;
    pass.rows = MPSMatrixUInt(rows);
    pass.columns = MPSMatrixUInt(columns);
    pass.layout[6] = (MPSMatrixLayout){(uint32_t)_seed, (uint32_t)(_seed >> 32)};
    @synchronized (self) {
        for (NSUInteger batch = _batchStart; batch < _batchStart + batches; ++batch) {
            pass.interior = (uint32_t)_position;
            pass.index = (uint32_t)(_position >> 32);
            pass.neuron = (uint32_t)(batch - _batchStart);
            MPSMatrixDispatch(self, command, pipeline, pass, bindings, 2, batch, 1, _state ? 1 : columns, _state ? 1 : rows);
            if (_state) ++_stateGeneration;
            else ++_position;
        }
    }
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)command destinationMatrix:(MPSMatrix *)destination {
    MPSMatrixBinding binding = MPSMatrixBind(self, command, destination, MTLOriginMake(0, 0, 0),
        destination.rows, destination.columns, MPSMatrixNumeric);
    [self mpsEncode:command binding:binding rows:destination.rows columns:destination.columns padded:YES];
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)command destinationVector:(MPSVector *)destination {
    MPSMatrixBinding binding = MPSVectorBind(self, command, destination, 0, destination.length, MPSMatrixNumeric, NO);
    [self mpsEncode:command binding:binding rows:1 columns:destination.length padded:NO];
}

- (void)dealloc {
    [_state release];
    [_snapshot release];
    [super dealloc];
}
#else
MPS_MATRIX_UNAVAILABLE_GETTER(MPSDataType, destinationDataType)
MPS_MATRIX_UNAVAILABLE_GETTER(MPSMatrixRandomDistribution, distributionType)
MPS_MATRIX_UNAVAILABLE_PROPERTY(NSUInteger, batchStart, setBatchStart)
MPS_MATRIX_UNAVAILABLE_PROPERTY(NSUInteger, batchSize, setBatchSize)

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer destinationVector:(MPSVector *)destinationVector {
    MPSMatrixRequiresDevice();
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer destinationMatrix:(MPSMatrix *)destinationMatrix {
    MPSMatrixRequiresDevice();
}
#endif
@end

#if __OBJC2__
#define RANDOM_INITIALIZERS \
- (instancetype)initWithDevice:(id<MTLDevice>)device { \
    return [self initWithDevice:device destinationDataType:MPSDataTypeUInt32 seed:0]; \
} \
- (instancetype)initWithDevice:(id<MTLDevice>)device destinationDataType:(MPSDataType)type seed:(NSUInteger)seed { \
    return [self initWithDevice:device destinationDataType:type seed:seed \
        distributionDescriptor:[MPSMatrixRandomDistributionDescriptor defaultDistributionDescriptor]]; \
} \
- (instancetype)initWithDevice:(id<MTLDevice>)device destinationDataType:(MPSDataType)type seed:(NSUInteger)seed \
           distributionDescriptor:(MPSMatrixRandomDistributionDescriptor *)descriptor { \
    return [super initWithDevice:device randomDataType:type seed:seed descriptor:descriptor]; \
} \
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device { \
    return [super initWithCoder:coder device:device]; \
}
#endif

@implementation MPSMatrixRandomPhilox
#if __OBJC2__
RANDOM_INITIALIZERS
#else
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    MPSMatrixRequiresDevice();
}

- (instancetype)initWithDevice:(id<MTLDevice>)device destinationDataType:(MPSDataType)destinationDataType seed:(NSUInteger)seed {
    MPSMatrixRequiresDevice();
}

- (instancetype)initWithDevice:(id<MTLDevice>)device destinationDataType:(MPSDataType)destinationDataType seed:(NSUInteger)seed
           distributionDescriptor:(MPSMatrixRandomDistributionDescriptor *)distributionDescriptor {
    MPSMatrixRequiresDevice();
}

- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    MPSMatrixRequiresDevice();
}
#endif
@end

@implementation MPSMatrixRandomMTGP32
#if __OBJC2__
RANDOM_INITIALIZERS

- (void)synchronizeStateOnCommandBuffer:(id<MTLCommandBuffer>)command {
    [self mpsSynchronize:command];
}
#else
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    MPSMatrixRequiresDevice();
}

- (instancetype)initWithDevice:(id<MTLDevice>)device destinationDataType:(MPSDataType)destinationDataType seed:(NSUInteger)seed {
    MPSMatrixRequiresDevice();
}

- (instancetype)initWithDevice:(id<MTLDevice>)device destinationDataType:(MPSDataType)destinationDataType seed:(NSUInteger)seed
           distributionDescriptor:(MPSMatrixRandomDistributionDescriptor *)distributionDescriptor {
    MPSMatrixRequiresDevice();
}

- (nullable instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    MPSMatrixRequiresDevice();
}

- (void)synchronizeStateOnCommandBuffer:(id<MTLCommandBuffer>)commandBuffer {
    MPSMatrixRequiresDevice();
}
#endif
@end
