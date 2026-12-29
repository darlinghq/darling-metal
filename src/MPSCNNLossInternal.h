// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSCNNInternal.h"

#if __OBJC2__
#import <MetalPerformanceShaders/MPSCNNLoss.h>

CNN_PRIVATE MPSCNNLossDescriptor *CNNLossSnapshot(MPSCNNLossDescriptor *descriptor);
typedef float (^CNNGraphLossWeight)(MPSImage *source, MPSImage *destination);

@interface MPSNNForwardLoss (MPSGraphLossEncoding)
- (MPSImageBatch *)mpsEncodeGraph:(id<MTLCommandBuffer>)cb images:(MPSImageBatch *)images labels:(MPSImageBatch *)labels
    weights:(MPSImageBatch *)weights states:(MPSStateBatch **)outStates temporary:(BOOL)temporary
    weightCallback:(CNNGraphLossWeight)callback;
@end

@interface MPSNNLossGradient (MPSGraphLossEncoding)
- (MPSImageBatch *)mpsEncodeGraph:(id<MTLCommandBuffer>)cb gradients:(MPSImageBatch *)gradients
    images:(MPSImageBatch *)images labels:(MPSImageBatch *)labels weights:(MPSImageBatch *)weights
    states:(MPSStateBatch *)states weightCallback:(CNNGraphLossWeight)callback;
@end

CNN_PRIVATE void CNNFillGradientImage(MPSKernel<MPSCNNInternal> *kernel, id<MTLCommandBuffer> cb,
    MPSImage *image, float value, MTLRegion clip);
#endif
