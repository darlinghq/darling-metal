// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSCNNInternal.h"
#import <MetalPerformanceShaders/MPSNNGraph.h>

#if __OBJC2__
@interface MPSNNFilterNode (MPSGraphInternal)
- (instancetype)mpsInitWithImages:(NSArray<MPSNNImageNode *> *)images states:(NSArray<MPSNNStateNode *> *)states
    settings:(NSDictionary *)settings;
@property (nonatomic, readonly) NSArray<MPSNNImageNode *> *mpsInputs;
@property (nonatomic, readonly) NSArray<MPSNNStateNode *> *mpsInputStates;
@property (nonatomic, readonly) NSMutableDictionary *mpsSettings;
- (void)mpsRemoveImage:(MPSNNImageNode *)image;
- (void)mpsRemoveState:(MPSNNStateNode *)state;
@end

@interface MPSNNImageNode (MPSGraphInternal)
@property (nonatomic, readonly) MPSNNFilterNode *mpsProducer;
@property (nonatomic, readonly) NSMutableDictionary *mpsProperties;
@end

@interface MPSNNStateNode (MPSGraphInternal)
@property (nonatomic, readonly) MPSNNFilterNode *mpsProducer;
@property (nonatomic, readonly) NSMutableDictionary *mpsProperties;
@end

CNN_PRIVATE NSArray *MPSNNOrderedNodes(NSArray *roots, BOOL imagesOnly, NSMapTable **readCounts);
CNN_PRIVATE Class MPSNNResultStateClass(Class node);
CNN_PRIVATE Class MPSNNGradientClass(Class node);
CNN_PRIVATE NSArray *MPSNNMakeGradients(MPSNNFilterNode *node, MPSNNImageNode *gradient);
CNN_PRIVATE MPSKernel *MPSNNMakeKernel(MPSNNFilterNode *node, id<MTLDevice> device, MPSKernel *sharedForward);
#endif
