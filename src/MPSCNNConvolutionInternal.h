// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSCNNInternal.h"

#if __OBJC2__
@interface MPSCNNConvolutionDescriptor (MPSWeightGeometry)
- (void)mpsFoldNormalizationIntoWeights:(float *)weights biases:(float *)biases countPerOutput:(NSUInteger)count;
- (NSUInteger)mpsWeightsPerFilter;
- (NSUInteger)mpsWeightCount;
- (NSUInteger)mpsChannelMultiplier;
- (NSUInteger)mpsSubPixel;
@end

CNN_PRIVATE void CNNConvertWeights(id<MPSCNNConvolutionDataSource> source, MPSCNNConvolutionDescriptor *descriptor,
    const void *raw, MPSDataType inputType, float *converted);
CNN_PRIVATE void CNNValidateConvolution(MPSCNNConvolutionDescriptor *descriptor);
CNN_PRIVATE MPSCNNGradientKernel *CNNNewConvolutionGradientWithForwardKernel(Class cls,
    id<MTLDevice> device, MPSKernel *forward);
@interface MPSCNNConvolutionTransposeGradientState (MPSGraphConvolution)
- (void)mpsRecordTransposeKernelOffset:(MPSCNNConvolutionTranspose *)transpose;
@end
#endif
