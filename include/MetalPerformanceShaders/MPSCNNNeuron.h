// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSCNNNeuron_h
#define MPSCNNNeuron_h

#import <MetalPerformanceShaders/MPSCNNKernel.h>
#import <MetalPerformanceShaders/MPSCNNNeuronType.h>

NS_ASSUME_NONNULL_BEGIN

API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3))
@interface MPSNNNeuronDescriptor : NSObject <NSCopying, NSSecureCoding> {
#if !__OBJC2__
@private
    MPSCNNNeuronType _neuronType;
    float _a, _b, _c;
    NSData *_data;
#endif
}

@property (nonatomic) MPSCNNNeuronType neuronType;
@property (nonatomic) float a;
@property (nonatomic) float b;
@property (nonatomic) float c;
@property (nonatomic, nullable, retain) NSData *data;

- (instancetype)init NS_UNAVAILABLE;
+ (MPSNNNeuronDescriptor *)cnnNeuronDescriptorWithType:(MPSCNNNeuronType)neuronType;
+ (MPSNNNeuronDescriptor *)cnnNeuronDescriptorWithType:(MPSCNNNeuronType)neuronType a:(float)a;
+ (MPSNNNeuronDescriptor *)cnnNeuronDescriptorWithType:(MPSCNNNeuronType)neuronType a:(float)a
    b:(float)b;
+ (MPSNNNeuronDescriptor *)cnnNeuronDescriptorWithType:(MPSCNNNeuronType)neuronType a:(float)a
    b:(float)b c:(float)c;
+ (MPSNNNeuronDescriptor *)cnnNeuronPReLUDescriptorWithData:(NSData *)data noCopy:(bool)noCopy;

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSCNNNeuron : MPSCNNKernel

@property (nonatomic, readonly) MPSCNNNeuronType neuronType API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));
@property (nonatomic, readonly) float a;
@property (nonatomic, readonly) float b;
@property (nonatomic, readonly) float c;
@property (nonatomic, nullable, readonly, retain) NSData *data API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;
- (instancetype)initWithDevice:(id<MTLDevice>)device
    neuronDescriptor:(MPSNNNeuronDescriptor *)neuronDescriptor NS_DESIGNATED_INITIALIZER API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3));
- (instancetype _Nullable)initWithCoder:(NSCoder *)aDecoder
    device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3))
@interface MPSCNNNeuronGradient : MPSCNNGradientKernel

@property (nonatomic, readonly) MPSCNNNeuronType neuronType;
@property (nonatomic, readonly) float a;
@property (nonatomic, readonly) float b;
@property (nonatomic, readonly) float c;
@property (nonatomic, nullable, readonly, retain) NSData *data;

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;
- (instancetype)initWithDevice:(id<MTLDevice>)device
    neuronDescriptor:(MPSNNNeuronDescriptor *)neuronDescriptor NS_DESIGNATED_INITIALIZER API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));
- (instancetype _Nullable)initWithCoder:(NSCoder *)aDecoder
    device:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER;

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSCNNNeuronAbsolute : MPSCNNNeuron

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER
    API_DEPRECATED("Use initWithDevice:neuronDescriptor:", macos(10.13, 10.14), ios(10.0, 12.0), tvos(10.0, 12.0));

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSCNNNeuronELU : MPSCNNNeuron

- (instancetype)initWithDevice:(id<MTLDevice>)device a:(float)a NS_DESIGNATED_INITIALIZER
    API_DEPRECATED("Use initWithDevice:neuronDescriptor:", macos(10.13, 10.14), ios(10.0, 12.0), tvos(10.0, 12.0));
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3))
@interface MPSCNNNeuronExponential : MPSCNNNeuron

- (instancetype)initWithDevice:(id<MTLDevice>)device a:(float)a b:(float)b
    c:(float)c NS_DESIGNATED_INITIALIZER
    API_DEPRECATED("Use initWithDevice:neuronDescriptor:", macos(10.13, 10.14), ios(10.0, 12.0), tvos(10.0, 12.0));
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSCNNNeuronHardSigmoid : MPSCNNNeuron

- (instancetype)initWithDevice:(id<MTLDevice>)device a:(float)a b:(float)b NS_DESIGNATED_INITIALIZER
    API_DEPRECATED("Use initWithDevice:neuronDescriptor:", macos(10.13, 10.14), ios(10.0, 12.0), tvos(10.0, 12.0));
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSCNNNeuronLinear : MPSCNNNeuron

- (instancetype)initWithDevice:(id<MTLDevice>)device a:(float)a b:(float)b NS_DESIGNATED_INITIALIZER
    API_DEPRECATED("Use initWithDevice:neuronDescriptor:", macos(10.13, 10.14), ios(10.0, 12.0), tvos(10.0, 12.0));
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3))
@interface MPSCNNNeuronLogarithm : MPSCNNNeuron

- (instancetype)initWithDevice:(id<MTLDevice>)device a:(float)a b:(float)b
    c:(float)c NS_DESIGNATED_INITIALIZER
    API_DEPRECATED("Use initWithDevice:neuronDescriptor:", macos(10.13, 10.14), ios(10.0, 12.0), tvos(10.0, 12.0));
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSCNNNeuronPReLU : MPSCNNNeuron

- (instancetype)initWithDevice:(id<MTLDevice>)device a:(const float *)a
    count:(NSUInteger)count NS_DESIGNATED_INITIALIZER
    API_DEPRECATED("Use initWithDevice:neuronDescriptor:", macos(10.13, 10.14), ios(10.0, 12.0), tvos(10.0, 12.0));
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), tvos(11.3))
@interface MPSCNNNeuronPower : MPSCNNNeuron

- (instancetype)initWithDevice:(id<MTLDevice>)device a:(float)a b:(float)b
    c:(float)c NS_DESIGNATED_INITIALIZER
    API_DEPRECATED("Use initWithDevice:neuronDescriptor:", macos(10.13, 10.14), ios(10.0, 12.0), tvos(10.0, 12.0));
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSCNNNeuronReLU : MPSCNNNeuron

- (instancetype)initWithDevice:(id<MTLDevice>)device a:(float)a NS_DESIGNATED_INITIALIZER
    API_DEPRECATED("Use initWithDevice:neuronDescriptor:", macos(10.13, 10.14), ios(10.0, 12.0), tvos(10.0, 12.0));
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSCNNNeuronReLUN : MPSCNNNeuron

- (instancetype)initWithDevice:(id<MTLDevice>)device a:(float)a b:(float)b NS_DESIGNATED_INITIALIZER
    API_DEPRECATED("Use initWithDevice:neuronDescriptor:", macos(10.13, 10.14), ios(10.0, 12.0), tvos(10.0, 12.0));
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSCNNNeuronSigmoid : MPSCNNNeuron

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER
    API_DEPRECATED("Use initWithDevice:neuronDescriptor:", macos(10.13, 10.14), ios(10.0, 12.0), tvos(10.0, 12.0));

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSCNNNeuronSoftPlus : MPSCNNNeuron

- (instancetype)initWithDevice:(id<MTLDevice>)device a:(float)a b:(float)b NS_DESIGNATED_INITIALIZER
    API_DEPRECATED("Use initWithDevice:neuronDescriptor:", macos(10.13, 10.14), ios(10.0, 12.0), tvos(10.0, 12.0));
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSCNNNeuronSoftSign : MPSCNNNeuron

- (instancetype)initWithDevice:(id<MTLDevice>)device NS_DESIGNATED_INITIALIZER
    API_DEPRECATED("Use initWithDevice:neuronDescriptor:", macos(10.13, 10.14), ios(10.0, 12.0), tvos(10.0, 12.0));

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MPSCNNNeuronTanH : MPSCNNNeuron

- (instancetype)initWithDevice:(id<MTLDevice>)device a:(float)a b:(float)b NS_DESIGNATED_INITIALIZER
    API_DEPRECATED("Use initWithDevice:neuronDescriptor:", macos(10.13, 10.14), ios(10.0, 12.0), tvos(10.0, 12.0));
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;

@end

NS_ASSUME_NONNULL_END
#endif
