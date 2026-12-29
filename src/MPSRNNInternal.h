// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSRNNInternal_h
#define MPSRNNInternal_h

#import "MPSCNNConvolutionInternal.h"
#import "MPSMatrixCompute.h"
#import "MPSRNNShaderTypes.h"

#if __OBJC2__
#define RNN_PRIVATE __attribute__((visibility("hidden")))

RNN_PRIVATE @interface MPSRNNModel : NSObject {
@public
    RNNConfig config;
    MPSDataType weightType;
    MPSRNNSequenceDirection direction;
    NSString *sourceLabel;
    NSData *initial;
    id<MTLBuffer> data, parameters;
}
- (instancetype)initWithDevice:(id<MTLDevice>)device descriptor:(const MPSRNNDescriptor *)descriptor image:(BOOL)image;
- (instancetype)initWithDevice:(id<MTLDevice>)device snapshot:(NSDictionary *)snapshot;
- (NSDictionary *)snapshot;
@end

typedef struct {
    NSUInteger width, height, images;
} RNNGeometry;

typedef struct {
    BOOL temporary, all;
    MPSRNNBidirectionalCombineMode combination;
} RNNOutputOptions;

RNN_PRIVATE NSArray<MPSRNNModel *> *RNNModels(id<MTLDevice> device, NSArray<const MPSRNNDescriptor *> *descriptors, BOOL image);
RNN_PRIVATE NSArray<MPSRNNModel *> *RNNDecodeModels(id<MTLDevice> device, NSCoder *coder);
RNN_PRIVATE NSArray<MPSRNNModel *> *RNNCopyModels(id<MTLDevice> device, NSArray<MPSRNNModel *> *models);
RNN_PRIVATE void RNNEncodeModels(NSCoder *coder, NSArray<MPSRNNModel *> *models);
RNN_PRIVATE RNNOutputOptions RNNDecodeOptions(NSCoder *coder);
RNN_PRIVATE void RNNEncodeOptions(NSCoder *coder, RNNOutputOptions options);
RNN_PRIVATE id<MTLBuffer> RNNBuffer(id<MTLDevice> device, NSUInteger elements);
RNN_PRIVATE void RNNDispatch(MPSKernel *kernel, id<MTLCommandBuffer> command, NSString *name,
    const void *parameters, NSUInteger length, NSArray<id<MTLBuffer>> *buffers, NSUInteger elements);
RNN_PRIVATE MPSMatrixBinding RNNBind(MPSKernel *kernel, id<MTLCommandBuffer> command, MPSMatrix *matrix,
    MTLOrigin origin, NSUInteger rows, NSUInteger columns, NSUInteger extraBytes);
RNN_PRIVATE void RNNRequireDisjoint(MPSMatrixBinding destination, const MPSMatrixBinding *sources, NSUInteger count);
RNN_PRIVATE void RNNTransfer(MPSKernel *kernel, id<MTLCommandBuffer> command, MPSMatrixBinding matrix,
    id<MTLBuffer> packed, NSUInteger rows, NSUInteger columns, NSUInteger offset, NSUInteger stride, uint32_t mode);
RNN_PRIVATE void RNNImageLoad(MPSRNNImageInferenceLayer *kernel, id<MTLCommandBuffer> command, MPSImage *image,
    id<MTLBuffer> packed, NSUInteger channels, NSUInteger offset, BOOL external);
RNN_PRIVATE void RNNImageStore(MPSRNNImageInferenceLayer *kernel, id<MTLCommandBuffer> command, MPSImage *image,
    id<MTLBuffer> packed, NSUInteger channels, NSUInteger offset, BOOL external);
RNN_PRIVATE NSUInteger RNNSites(RNNGeometry geometry);
RNN_PRIVATE MPSMatrixDescriptor *RNNMatrixDescriptor(NSUInteger rows, NSUInteger columns, MPSDataType type);

@interface MPSRNNMatrixTrainingState (RNNTape)
- (void)mpsSetStep:(RNNStep)step model:(MPSRNNModel *)model previous:(id<MTLBuffer>)previous;
- (RNNStep)mpsStep;
- (MPSRNNModel *)mpsModel;
- (id<MTLBuffer>)mpsPrevious;
@end

RNN_PRIVATE MPSState *RNNState(MPSKernel *kernel, id<MTLCommandBuffer> command,
    NSArray<MPSRNNModel *> *models, RNNGeometry geometry, BOOL image, BOOL temporary);
RNN_PRIVATE id<MTLBuffer> RNNLoadState(MPSKernel *kernel, id<MTLCommandBuffer> command,
    MPSState *state, NSUInteger index, MPSRNNModel *model, RNNGeometry geometry, BOOL image);
RNN_PRIVATE void RNNStoreState(MPSKernel *kernel, id<MTLCommandBuffer> command, MPSState *state,
    NSUInteger index, MPSRNNModel *model, RNNGeometry geometry, BOOL image, id<MTLBuffer> packed);
RNN_PRIVATE NSUInteger RNNMatrixCapacity(NSArray<MPSMatrix *> *sources, MPSRNNRecurrentMatrixState *state);
RNN_PRIVATE void RNNEncodeMatrices(MPSKernel *kernel, id<MTLCommandBuffer> command,
    NSArray<MPSRNNModel *> *models, NSArray<MPSMatrix *> *sources, const NSUInteger *sourceOffsets,
    NSArray<MPSMatrix *> *destinations, const NSUInteger *destinationOffsets,
    MPSRNNRecurrentMatrixState *input, NSMutableArray<MPSRNNRecurrentMatrixState *> *outputs,
    RNNOutputOptions options, id<MTLBuffer> weights, NSMutableArray<MPSRNNMatrixTrainingState *> *training,
    BOOL temporaryTraining);
RNN_PRIVATE void RNNEncodeBidirectional(MPSKernel *kernel, id<MTLCommandBuffer> command,
    NSArray<MPSRNNModel *> *models, NSArray *sources, NSArray *forward, NSArray *backward,
    MPSRNNBidirectionalCombineMode mode, BOOL image);
RNN_PRIVATE void RNNEncodeImages(MPSRNNImageInferenceLayer *kernel, id<MTLCommandBuffer> command,
    NSArray<MPSRNNModel *> *models, NSArray<MPSImage *> *sources, NSArray<MPSImage *> *destinations,
    MPSRNNRecurrentImageState *input, NSMutableArray<MPSRNNRecurrentImageState *> *outputs,
    RNNOutputOptions options, MPSRNNRecurrentImageState *result, BOOL consumeSources);
#else

__attribute__((noreturn)) static inline void RNNRequiresDevice(void) {
    @throw [NSException exceptionWithName:NSGenericException
        reason:@"MPS recurrent layers require a 64-bit Metal device" userInfo:nil];
}

#endif
#endif
