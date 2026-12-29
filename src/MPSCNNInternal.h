// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSImageInternal.h"
#import "MPSTemporaryResources.h"
#import "MPSCNNShaderTypes.h"

#if __OBJC2__
#define CNN_PRIVATE __attribute__((visibility("hidden")))

typedef struct {
    MPSOffset offset;
    NSUInteger channelOffset, channelLimit;
    MPSImageEdgeMode edge;
    NSUInteger width, height, strideX, strideY, dilationX, dilationY;
} CNNSource;

@interface MPSState (MPSCNNLifetime)
- (void)mpsCheckCommandBuffer:(id<MTLCommandBuffer>)commandBuffer;
@end

@protocol MPSCNNInternal <NSObject>
@property (nonatomic) MTLRegion clipRect;
@property (nonatomic) NSUInteger destinationFeatureChannelOffset;
@property (nonatomic, readonly) BOOL isBackwards;
@property (nonatomic, retain) id<MPSNNPadding> padding;
@property (nonatomic, retain) id<MPSImageAllocator> destinationImageAllocator;
- (CNNSource *)mpsSourceAtIndex:(NSUInteger)index;
- (NSUInteger)mpsSourceCount;
- (NSUInteger)mpsOutputChannels:(NSArray<MPSImage *> *)sources;
- (void)mpsEncode:(id<MTLCommandBuffer>)commandBuffer images:(NSArray<MPSImage *> *)sources
    state:(MPSState *)state destination:(MPSImage *)destination;
@end

@interface MPSCNNKernel () <MPSCNNInternal>
- (instancetype)mpsNewCopyWithZone:(NSZone *)zone device:(id<MTLDevice>)device;
@end

@interface MPSCNNBinaryKernel () <MPSCNNInternal>
- (instancetype)mpsNewCopyWithZone:(NSZone *)zone device:(id<MTLDevice>)device;
@end

@interface MPSCNNMultiaryKernel () <MPSCNNInternal>
@end

@interface MPSNNGradientState (MPSCNNGeometry)
- (void)mpsSetSource:(MPSImage *)source destination:(MPSImage *)destination kernel:(MPSCNNKernel *)kernel;
- (void)mpsSetSource:(MPSImage *)source destination:(MPSImage *)destination kernel:(MPSCNNKernel *)kernel
    sourceGeometry:(CNNSource)geometry;
- (CNNSource)mpsForwardSource;
- (MTLRegion)mpsForwardClip;
@end

CNN_PRIVATE MPSState *CNNResultState(Class cls, id<MTLCommandBuffer> commandBuffer, MPSImage *source,
    MPSImage *destination, MPSCNNKernel *kernel, MPSStateResourceList *resources);
CNN_PRIVATE void CNNConsumeImage(MPSImage *image);
CNN_PRIVATE void CNNConsumeState(MPSState *state);
CNN_PRIVATE void CNNRequire(BOOL condition, NSString *message);
CNN_PRIVATE uint32_t CNNSize(NSUInteger value);
CNN_PRIVATE NSUInteger CNNChannels(MPSImage *image, const CNNSource *source);
CNN_PRIVATE CNNImageInfo CNNImage(MPSImage *image, CNNSource source, NSUInteger images);
CNN_PRIVATE CNNOutputInfo CNNOutput(id<MPSCNNInternal> kernel, MPSImage *image, NSUInteger channels);
CNN_PRIVATE void CNNDispatch(MPSKernel *kernel, id<MTLCommandBuffer> commandBuffer, NSString *shader, NSString *name,
    NSArray<MPSImage *> *sources, MPSImage *destination, const void *params, NSUInteger length,
    NSArray<id<MTLBuffer>> *buffers, const NSUInteger *offsets, MTLSize grid);
CNN_PRIVATE MTLSize CNNGrid(CNNOutputInfo out);
CNN_PRIVATE void CNNInvoke(id<MPSCNNInternal> kernel, id<MTLCommandBuffer> commandBuffer,
    NSArray<MPSImage *> *sources, MPSState *state, MPSImage *destination);
CNN_PRIVATE void CNNSetWindow(CNNSource *source, NSUInteger width, NSUInteger height, NSUInteger strideX,
    NSUInteger strideY, NSUInteger dilationX, NSUInteger dilationY);
CNN_PRIVATE MPSImage *CNNAllocate(id<MPSCNNInternal> kernel, id<MTLCommandBuffer> commandBuffer,
    NSArray<MPSImage *> *sources, NSArray<MPSState *> *states);
CNN_PRIVATE NSArray *CNNStateRow(NSArray<MPSStateBatch *> *batches, NSUInteger index, NSUInteger count);
CNN_PRIVATE void CNNCheckBatch(NSArray *batch, NSUInteger count);
CNN_PRIVATE void CNNBeginBatch(void);
CNN_PRIVATE void CNNWithGraphSourceImages(NSArray<NSArray *> *sources, NSArray<NSNumber *> *reads, void (^encode)(void));
CNN_PRIVATE void CNNEndBatch(void);
CNN_PRIVATE void CNNSetBatchIndex(NSUInteger index);
CNN_PRIVATE NSUInteger CNNBatchIndex(void);

#endif

#if __OBJC2__
CNN_PRIVATE CNNActivation CNNNeuronParameters(MPSNNNeuronDescriptor *descriptor);
CNN_PRIVATE id<MTLBuffer> CNNNeuronSlopes(id<MTLDevice> device, MPSNNNeuronDescriptor *descriptor, NSUInteger channels);
CNN_PRIVATE MPSNNNeuronDescriptor *CNNNeuronNewDescriptor(MPSCNNNeuron *neuron);
#endif
