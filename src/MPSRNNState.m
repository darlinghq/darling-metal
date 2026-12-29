// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSRNNInternal.h"

#if __OBJC2__
@protocol RNNStateLayout
- (void)mpsSetLayout:(NSArray *)layout;
- (NSArray *)mpsLayout;
@end

@protocol RNNTemporaryView
- (void)mpsUseState:(MPSState *)state resourceIndex:(NSUInteger)index;
@end

#define RNN_TEMPORARY_VIEW_STORAGE \
    MPSState *_state; \
    NSUInteger _index;

#define RNN_TEMPORARY_VIEW_LIFETIME \
- (void)mpsUseState:(MPSState *)state resourceIndex:(NSUInteger)index { \
    _state = [state retain]; \
    _index = index; \
} \
- (void)mpsCheckCommandBuffer:(id<MTLCommandBuffer>)command { \
    [_state mpsCheckCommandBuffer:command]; \
    [_state resourceAtIndex:_index allocateMemory:NO]; \
    [super mpsCheckCommandBuffer:command]; \
} \
- (void)dealloc { [_state release]; [super dealloc]; }

RNN_PRIVATE @interface MPSRNNTemporaryMatrixView : MPSMatrix <RNNTemporaryView>
@end
@implementation MPSRNNTemporaryMatrixView {
    RNN_TEMPORARY_VIEW_STORAGE
}
RNN_TEMPORARY_VIEW_LIFETIME
- (id<MTLBuffer>)data {
    [_state resourceAtIndex:_index allocateMemory:NO];
    return super.data;
}
@end

RNN_PRIVATE @interface MPSRNNTemporaryImageView : MPSImage <RNNTemporaryView>
@end
@implementation MPSRNNTemporaryImageView {
    RNN_TEMPORARY_VIEW_STORAGE
}
RNN_TEMPORARY_VIEW_LIFETIME
- (id<MTLTexture>)mpsBackingTexture {
    [_state resourceAtIndex:_index allocateMemory:NO];
    return [super mpsBackingTexture];
}
@end

static id stateEntry(MPSState<RNNStateLayout> *state, NSUInteger index, BOOL cell) {
    NSArray *layout = state.mpsLayout;
    if (index >= layout.count / 2) return nil;
    NSUInteger entry = 2 * index + cell;
    NSArray *record = layout[entry];
    if ((id)record == [NSNull null]) return nil;
    NSUInteger resourceIndex = [record[0] unsignedIntegerValue];
    id<MTLResource> resource = [state resourceAtIndex:resourceIndex allocateMemory:YES];
    id descriptor = record[1];
    id view;
    if ([descriptor isKindOfClass:[MPSMatrixDescriptor class]]) {
        Class cls = state.isTemporary ? [MPSRNNTemporaryMatrixView class] : [MPSMatrix class];
        view = [[[cls alloc] initWithBuffer:(id<MTLBuffer>)resource descriptor:descriptor] autorelease];
    } else {
        Class cls = state.isTemporary ? [MPSRNNTemporaryImageView class] : [MPSImage class];
        view = [[[cls alloc] initWithTexture:(id<MTLTexture>)resource
                            featureChannels:[descriptor unsignedIntegerValue]] autorelease];
    }
    if (state.isTemporary) [view mpsUseState:state resourceIndex:resourceIndex];
    return view;
}

#define RNN_STATE_LAYOUT \
- (void)mpsSetLayout:(NSArray *)layout { _layout = [layout copy]; } \
- (NSArray *)mpsLayout { return _layout; } \
- (void)dealloc { [_layout release]; [super dealloc]; }

@implementation MPSRNNRecurrentImageState {
    NSArray *_layout;
}
RNN_STATE_LAYOUT
- (MPSImage *)getRecurrentOutputImageForLayerIndex:(NSUInteger)index { return stateEntry((id)self, index, NO); }
- (MPSImage *)getMemoryCellImageForLayerIndex:(NSUInteger)index { return stateEntry((id)self, index, YES); }
@end

@implementation MPSRNNRecurrentMatrixState {
    NSArray *_layout;
}
RNN_STATE_LAYOUT
- (MPSMatrix *)getRecurrentOutputMatrixForLayerIndex:(NSUInteger)index { return stateEntry((id)self, index, NO); }
- (MPSMatrix *)getMemoryCellMatrixForLayerIndex:(NSUInteger)index { return stateEntry((id)self, index, YES); }
@end

@implementation MPSRNNMatrixTrainingState {
    RNNStep _step;
    MPSRNNModel *_model;
    id<MTLBuffer> _previous;
}
- (void)mpsSetStep:(RNNStep)step model:(MPSRNNModel *)model previous:(id<MTLBuffer>)previous {
    _step = step;
    _model = [model retain];
    _previous = [previous retain];
}
- (RNNStep)mpsStep { return _step; }
- (MPSRNNModel *)mpsModel { return _model; }
- (id<MTLBuffer>)mpsPrevious { return _previous; }
- (void)dealloc {
    [_model release];
    [_previous release];
    [super dealloc];
}
@end

static void addResource(MPSKernel *kernel, NSMutableArray *layout, NSMutableArray *persistent,
                        MPSStateResourceList *temporary, NSUInteger *index, RNNGeometry geo, NSUInteger channels, BOOL image) {
    id descriptor;
    // Recurrent outputs and cell values are kept in Float32 between encodes.
    if (image) {
        MPSImageDescriptor *imageDescriptor = [MPSImageDescriptor imageDescriptorWithChannelFormat:MPSImageFeatureChannelFormatFloat32
            width:geo.width height:geo.height featureChannels:channels numberOfImages:geo.images
            usage:MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite | MTLTextureUsagePixelFormatView];
        MTLTextureDescriptor *texture = MPSImageTextureDescriptor(imageDescriptor);
        if (temporary) [temporary appendTexture:texture];
        else {
            id<MTLTexture> backing = [[kernel.device newTextureWithDescriptor:texture] autorelease];
            CNNRequire(backing != nil, @"Could not allocate an RNN image state");
            [persistent addObject:backing];
        }
        descriptor = @(channels);
    } else {
        MPSMatrixDescriptor *matrix = RNNMatrixDescriptor(geo.images, channels, MPSDataTypeFloat32);
        if (temporary) [temporary appendBuffer:MPSMatrixStorageLength(matrix)];
        else {
            id<MTLBuffer> backing = [[kernel.device newBufferWithLength:MPSMatrixStorageLength(matrix)
                options:MTLResourceStorageModeShared] autorelease];
            CNNRequire(backing != nil, @"Could not allocate an RNN matrix state");
            [persistent addObject:backing];
        }
        descriptor = matrix;
    }
    [layout addObject:@[@((*index)++), descriptor]];
}

MPSState *RNNState(MPSKernel *kernel, id<MTLCommandBuffer> command, NSArray<MPSRNNModel *> *models,
                   RNNGeometry geo, BOOL image, BOOL temporary) {
    Class cls = image ? [MPSRNNRecurrentImageState class] : [MPSRNNRecurrentMatrixState class];
    NSMutableArray *layout = [NSMutableArray arrayWithCapacity:2 * models.count];
    NSMutableArray *persistent = temporary ? nil : [NSMutableArray array];
    MPSStateResourceList *resources = temporary ? [MPSStateResourceList resourceList] : nil;
    NSUInteger index = 0;
    for (MPSRNNModel *model in models) {
        addResource(kernel, layout, persistent, resources, &index, geo, model->config.output, image);
        if (model->config.cell == RNNLSTM) addResource(kernel, layout, persistent, resources, &index, geo, model->config.output, image);
        else [layout addObject:[NSNull null]];
    }
    MPSState<RNNStateLayout> *state = temporary ? [cls temporaryStateWithCommandBuffer:command resourceList:resources] :
        [[[cls alloc] initWithResources:persistent] autorelease];
    [state mpsSetLayout:layout];
    state.label = kernel.label;
    return state;
}

static NSArray *stateParts(MPSState *state, NSUInteger index, BOOL memory, BOOL image) {
    CNNRequire([state isKindOfClass:image ? [MPSRNNRecurrentImageState class] : [MPSRNNRecurrentMatrixState class]],
        @"An RNN recurrent input state has the wrong resource type");
    id h = stateEntry((id)state, index, NO), c = stateEntry((id)state, index, YES);
    CNNRequire(h && ((c != nil) == memory), @"An RNN recurrent state does not match the layer stack");
    return c ? @[h, c] : @[h];
}

static void transferState(MPSKernel *kernel, id<MTLCommandBuffer> command, NSArray *parts, MPSRNNModel *model,
                          RNNGeometry geo, BOOL image, id<MTLBuffer> packed, BOOL load) {
    NSUInteger channels = model->config.output, sites = RNNSites(geo);
    for (NSUInteger i = 0; i < parts.count; ++i) {
        if (image) {
            MPSImage *view = parts[i];
            CNNRequire(view.device == kernel.device && view.width == geo.width && view.height == geo.height &&
                view.numberOfImages == geo.images && view.featureChannels == channels, @"RNN image state shape differs from its layer");
            if (load) RNNImageLoad((id)kernel, command, view, packed, channels, i * sites * channels, NO);
            else RNNImageStore((id)kernel, command, view, packed, channels, i * sites * channels, NO);
        } else {
            MPSMatrix *view = parts[i];
            CNNRequire(view.rows == geo.images && view.columns == channels, @"RNN matrix state shape differs from its layer");
            MPSMatrixBinding binding = RNNBind(kernel, command, view, MTLOriginMake(0, 0, 0), geo.images, channels, 0);
            RNNTransfer(kernel, command, binding, packed, geo.images, channels, i * sites * channels,
                channels, load ? RNNLoadMatrix : RNNStoreMatrix);
        }
    }
}

id<MTLBuffer> RNNLoadState(MPSKernel *kernel, id<MTLCommandBuffer> command, MPSState *state, NSUInteger index,
                          MPSRNNModel *model, RNNGeometry geo, BOOL image) {
    if (!state) return nil;
    [state mpsCheckCommandBuffer:command];
    NSArray *parts = stateParts(state, index, model->config.cell == RNNLSTM, image);
    id<MTLBuffer> packed = RNNBuffer(kernel.device, MPSCheckedMultiply(parts.count,
        MPSCheckedMultiply(RNNSites(geo), model->config.output)));
    transferState(kernel, command, parts, model, geo, image, packed, YES);
    return packed;
}

void RNNStoreState(MPSKernel *kernel, id<MTLCommandBuffer> command, MPSState *state, NSUInteger index,
                   MPSRNNModel *model, RNNGeometry geo, BOOL image, id<MTLBuffer> packed) {
    if (!state) return;
    [state mpsCheckCommandBuffer:command];
    transferState(kernel, command, stateParts(state, index, model->config.cell == RNNLSTM, image),
        model, geo, image, packed, NO);
}
#else
@implementation MPSRNNRecurrentImageState
- (MPSImage *)getRecurrentOutputImageForLayerIndex:(NSUInteger)index { return nil; }
- (MPSImage *)getMemoryCellImageForLayerIndex:(NSUInteger)index { return nil; }
@end
@implementation MPSRNNRecurrentMatrixState
- (MPSMatrix *)getRecurrentOutputMatrixForLayerIndex:(NSUInteger)index { return nil; }
- (MPSMatrix *)getMemoryCellMatrixForLayerIndex:(NSUInteger)index { return nil; }
@end
@implementation MPSRNNMatrixTrainingState
@end
#endif
