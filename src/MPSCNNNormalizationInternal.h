// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSCNNImageOperations.h"

#if __OBJC2__
typedef enum { NormBatch, NormGroup, NormInstance } CNNNormKind;

typedef struct {
    id<MTLBuffer> gamma, beta, mean, variance, samples, dGamma, dBeta;
} CNNNormBuffers;

__attribute__((visibility("hidden")))
@interface MPSCNNNormConfiguration : NSObject {
@public
    id source;
    id<MTLBuffer> gamma, beta, mean, variance;
    MPSNNNeuronDescriptor *neuron;
    NSString *sourceLabel;
    uint32_t channels, groups;
    float epsilon;
    BOOL hasGamma, hasBeta;
    CNNNormKind kind;
    id<MTLCommandBuffer> weightUpdate, statisticsUpdate;
}
- (instancetype)initWithDevice:(id<MTLDevice>)device source:(id)dataSource kind:(CNNNormKind)kind
    neuron:(MPSNNNeuronDescriptor *)descriptor;
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device kind:(CNNNormKind)kind;
- (void)encodeWithCoder:(NSCoder *)coder;
- (MPSCNNNormConfiguration *)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device;
- (void)reloadFromSource:(id)dataSource device:(id<MTLDevice>)device weights:(BOOL)weights statistics:(BOOL)statistics;
- (void)reloadWeights:(MPSCNNNormalizationGammaAndBetaState *)state commandBuffer:(id<MTLCommandBuffer>)cb device:(id<MTLDevice>)device;
- (void)reloadStatistics:(MPSCNNNormalizationMeanAndVarianceState *)state commandBuffer:(id<MTLCommandBuffer>)cb device:(id<MTLDevice>)device;
@end

CNN_PRIVATE MPSState *CNNNormAllocateState(Class cls, id<MTLDevice> device, id<MTLCommandBuffer> cb,
                                           const NSUInteger *lengths, NSUInteger count);
CNN_PRIVATE NSUInteger CNNNormFloatBytes(NSUInteger channels);
CNN_PRIVATE void CNNNormStats(MPSKernel *kernel, id<MTLCommandBuffer> cb, MPSImage *src,
                              CNNNormPass p, CNNNormBuffers buffers);
CNN_PRIVATE void CNNNormForward(MPSKernel *kernel, id<MTLCommandBuffer> cb, MPSImage *src, MPSImage *dst,
                                CNNNormPass p, CNNNormBuffers buffers, MPSNNNeuronDescriptor *neuron);
CNN_PRIVATE void CNNNormGradientSums(MPSKernel *kernel, id<MTLCommandBuffer> cb, MPSImage *src, MPSImage *grad,
                                    CNNNormPass p, CNNNormBuffers buffers, MPSNNNeuronDescriptor *neuron);
CNN_PRIVATE void CNNNormGradient(MPSKernel *kernel, id<MTLCommandBuffer> cb, MPSImage *src, MPSImage *grad,
                                 MPSImage *dst, CNNNormPass p, CNNNormBuffers buffers, MPSNNNeuronDescriptor *neuron);
#endif
