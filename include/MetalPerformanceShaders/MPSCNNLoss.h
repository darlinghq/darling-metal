// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSCNNLoss_h
#define MPSCNNLoss_h

#import <MetalPerformanceShaders/MPSCNNKernel.h>
#import <MetalPerformanceShaders/MPSCNNTypes.h>

NS_ASSUME_NONNULL_BEGIN

@class MPSCNNLossDataDescriptor, MPSCNNLossDescriptor, MPSCNNLossLabels, MPSCNNYOLOLossDescriptor;

typedef NSArray<MPSCNNLossLabels *> MPSCNNLossLabelsBatch;

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNLoss : MPSCNNKernel

@property (nonatomic, readonly) MPSCNNLossType lossType;
@property (nonatomic, readonly) MPSCNNReductionType reductionType;
@property (nonatomic, readonly) float weight;
@property (nonatomic, readonly) float labelSmoothing;
@property (nonatomic, readonly) NSUInteger numberOfClasses;
@property (nonatomic, readonly) float epsilon;
@property (nonatomic, readonly) float delta;
@property (nonatomic, readonly) BOOL reduceAcrossBatch
    API_AVAILABLE(macos(11.0), ios(14.0), macCatalyst(14.0), tvos(14.0));
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;
- (instancetype)initWithDevice:(id<MTLDevice>)device lossDescriptor:(MPSCNNLossDescriptor *)lossDescriptor
    NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)aDecoder device:(id<MTLDevice>)device
    NS_DESIGNATED_INITIALIZER;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceImage:(MPSImage *)sourceImage
    labels:(MPSCNNLossLabels *)labels destinationImage:(MPSImage *)destinationImage
    NS_SWIFT_NAME(encode(commandBuffer:sourceImage:labels:destinationImage:));
- (MPSImage *)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceImage:(MPSImage *)sourceImage
    labels:(MPSCNNLossLabels *)labels NS_SWIFT_NAME(encode(commandBuffer:sourceImage:labels:));
- (void)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceImages:(MPSImageBatch *)sourceImage
    labels:(MPSCNNLossLabelsBatch *)labels destinationImages:(MPSImageBatch *)destinationImage
    NS_SWIFT_NAME(encode(commandBuffer:sourceImages:labels:destinationImages:));
- (MPSImageBatch *)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceImages:(MPSImageBatch *)sourceImage labels:(MPSCNNLossLabelsBatch *)labels
    NS_SWIFT_NAME(encode(commandBuffer:sourceImages:labels:));

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNLossDataDescriptor : NSObject

@property (nonatomic, readonly) MPSDataLayout layout;
@property (nonatomic, readonly) MTLSize size;
@property (nonatomic) NSUInteger bytesPerRow;
@property (nonatomic) NSUInteger bytesPerImage;
- (instancetype)init NS_UNAVAILABLE;
+ (MPSCNNLossDataDescriptor * _Nullable)cnnLossDataDescriptorWithData:(NSData *)data
    layout:(MPSDataLayout)layout size:(MTLSize)size;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNLossDescriptor : NSObject

@property (nonatomic) MPSCNNLossType lossType;
@property (nonatomic) MPSCNNReductionType reductionType;
@property (nonatomic) BOOL reduceAcrossBatch
    API_AVAILABLE(macos(11.0), ios(14.0), macCatalyst(14.0), tvos(14.0));
@property (nonatomic) float weight;
@property (nonatomic) float labelSmoothing;
@property (nonatomic) NSUInteger numberOfClasses;
@property (nonatomic) float epsilon;
@property (nonatomic) float delta;
- (instancetype)init NS_UNAVAILABLE;
+ (MPSCNNLossDescriptor *)cnnLossDescriptorWithType:(MPSCNNLossType)lossType
    reductionType:(MPSCNNReductionType)reductionType;

@end

API_AVAILABLE(macos(10.13.4), ios(11.3), macCatalyst(13.0), tvos(11.3))
@interface MPSCNNLossLabels : MPSState

- (instancetype)init NS_UNAVAILABLE;
- (instancetype)initWithDevice:(id<MTLDevice>)device
    labelsDescriptor:(MPSCNNLossDataDescriptor *)labelsDescriptor;
- (instancetype)initWithDevice:(id<MTLDevice>)device lossImageSize:(MTLSize)lossImageSize
    labelsDescriptor:(MPSCNNLossDataDescriptor *)labelsDescriptor
    weightsDescriptor:(MPSCNNLossDataDescriptor * _Nullable)weightsDescriptor NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithDevice:(id<MTLDevice>)device lossImageSize:(MTLSize)lossImageSize
    labelsImage:(MPSImage *)labelsImage weightsImage:(MPSImage * _Nullable)weightsImage
    NS_DESIGNATED_INITIALIZER API_AVAILABLE(macos(10.15.0), ios(13.0), macCatalyst(13.0), tvos(13.0));
- (MPSImage *)lossImage;
- (MPSImage *)labelsImage;
- (MPSImage *)weightsImage;

@end

API_AVAILABLE(macos(10.14), ios(12.0), macCatalyst(13.0), tvos(12.0))
@interface MPSCNNYOLOLoss : MPSCNNKernel

@property (nonatomic, readonly, retain) MPSCNNLoss *lossXY;
@property (nonatomic, readonly, retain) MPSCNNLoss *lossWH;
@property (nonatomic, readonly, retain) MPSCNNLoss *lossConfidence;
@property (nonatomic, readonly, retain) MPSCNNLoss *lossClasses;
@property (nonatomic, readonly) float scaleXY;
@property (nonatomic, readonly) float scaleWH;
@property (nonatomic, readonly) float scaleNoObject;
@property (nonatomic, readonly) float scaleObject;
@property (nonatomic, readonly) float scaleClass;
@property (nonatomic, readonly) float minIOUForObjectPresence;
@property (nonatomic, readonly) float maxIOUForObjectAbsence;
@property (nonatomic, readonly) MPSCNNReductionType reductionType;
@property (nonatomic, readonly) NSUInteger numberOfAnchorBoxes;
@property (nonatomic, readonly, retain) NSData *anchorBoxes;
@property (nonatomic, readonly) BOOL reduceAcrossBatch
    API_AVAILABLE(macos(11.0), ios(14.0), macCatalyst(14.0), tvos(14.0));
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;
- (instancetype)initWithDevice:(id<MTLDevice>)device lossDescriptor:(MPSCNNYOLOLossDescriptor *)lossDescriptor
    NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)aDecoder device:(id<MTLDevice>)device
    NS_DESIGNATED_INITIALIZER;
- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceImage:(MPSImage *)sourceImage
    labels:(MPSCNNLossLabels *)labels destinationImage:(MPSImage *)destinationImage
    NS_SWIFT_NAME(encode(commandBuffer:sourceImage:labels:destinationImage:));
- (MPSImage *)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceImage:(MPSImage *)sourceImage
    labels:(MPSCNNLossLabels *)labels NS_SWIFT_NAME(encode(commandBuffer:sourceImage:labels:));
- (void)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceImages:(MPSImageBatch *)sourceImage
    labels:(MPSCNNLossLabelsBatch *)labels destinationImages:(MPSImageBatch *)destinationImage
    NS_SWIFT_NAME(encode(commandBuffer:sourceImages:labels:destinationImages:));
- (MPSImageBatch *)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceImages:(MPSImageBatch *)sourceImage labels:(MPSCNNLossLabelsBatch *)labels
    NS_SWIFT_NAME(encode(commandBuffer:sourceImages:labels:));

@end

API_AVAILABLE(macos(10.14), ios(12.0), macCatalyst(13.0), tvos(12.0))
@interface MPSCNNYOLOLossDescriptor : NSObject

@property (nonatomic, retain) MPSCNNLossDescriptor *XYLossDescriptor;
@property (nonatomic, retain) MPSCNNLossDescriptor *WHLossDescriptor;
@property (nonatomic, retain) MPSCNNLossDescriptor *confidenceLossDescriptor;
@property (nonatomic, retain) MPSCNNLossDescriptor *classesLossDescriptor;
@property (nonatomic) MPSCNNReductionType reductionType;
@property (nonatomic) BOOL reduceAcrossBatch
    API_AVAILABLE(macos(11.0), ios(14.0), macCatalyst(14.0), tvos(14.0));
@property (nonatomic) BOOL rescore;
@property (nonatomic) float scaleXY;
@property (nonatomic) float scaleWH;
@property (nonatomic) float scaleNoObject;
@property (nonatomic) float scaleObject;
@property (nonatomic) float scaleClass;
@property (nonatomic) float minIOUForObjectPresence;
@property (nonatomic) float maxIOUForObjectAbsence;
@property (nonatomic) NSUInteger numberOfAnchorBoxes;
@property (nonatomic, retain) NSData *anchorBoxes;
- (instancetype)init NS_UNAVAILABLE;
+ (MPSCNNYOLOLossDescriptor *)cnnLossDescriptorWithXYLossType:(MPSCNNLossType)XYLossType
    WHLossType:(MPSCNNLossType)WHLossType confidenceLossType:(MPSCNNLossType)confidenceLossType
    classesLossType:(MPSCNNLossType)classesLossType reductionType:(MPSCNNReductionType)reductionType
    anchorBoxes:(NSData *)anchorBoxes numberOfAnchorBoxes:(NSUInteger)numberOfAnchorBoxes;

@end

API_AVAILABLE(macos(10.15.0), ios(13.0), macCatalyst(13.0), tvos(13.0))
@interface MPSNNForwardLoss : MPSCNNKernel

@property (nonatomic, readonly) MPSCNNLossType lossType;
@property (nonatomic, readonly) MPSCNNReductionType reductionType;
@property (nonatomic, readonly) BOOL reduceAcrossBatch
    API_AVAILABLE(macos(11.0), ios(14.0), macCatalyst(14.0), tvos(14.0));
@property (nonatomic, readonly) NSUInteger numberOfClasses;
@property (nonatomic) float weight;
@property (nonatomic) float labelSmoothing;
@property (nonatomic) float epsilon;
@property (nonatomic) float delta;
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;
- (instancetype)initWithDevice:(id<MTLDevice>)device lossDescriptor:(MPSCNNLossDescriptor *)lossDescriptor
    NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)aDecoder device:(id<MTLDevice>)device
    NS_DESIGNATED_INITIALIZER;
- (void)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceImages:(MPSImageBatch *)sourceImages labels:(MPSImageBatch *)labels
    weights:(MPSImageBatch * _Nullable)weights destinationStates:(MPSStateBatch * _Nullable)destinationStates
    destinationImages:(MPSImageBatch *)destinationImages
    NS_SWIFT_NAME(encodeBatch(commandBuffer:sourceImages:labels:weights:destinationStates:destinationImages:));
- (MPSImageBatch *)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceImages:(MPSImageBatch *)sourceImages labels:(MPSImageBatch *)labels
    weights:(MPSImageBatch * _Nullable)weights
    destinationStates:(__autoreleasing MPSStateBatch * _Nullable * _Nullable)outStates
    destinationStateIsTemporary:(BOOL)isTemporary
    NS_SWIFT_NAME(encodeBatch(commandBuffer:sourceImages:labels:weights:outStates:isTemporary:));

@end

API_AVAILABLE(macos(10.15), ios(13.0), macCatalyst(13.0), tvos(13.0))
@interface MPSNNInitialGradient : MPSCNNKernel

- (instancetype)initWithDevice:(id<MTLDevice>)device;

@end

API_AVAILABLE(macos(10.15.0), ios(13.0), macCatalyst(13.0), tvos(13.0))
@interface MPSNNLossGradient : MPSCNNBinaryKernel

@property (nonatomic, readonly) MPSCNNLossType lossType;
@property (nonatomic, readonly) MPSCNNReductionType reductionType;
@property (nonatomic, readonly) BOOL reduceAcrossBatch
    API_AVAILABLE(macos(11.0), ios(14.0), macCatalyst(14.0), tvos(14.0));
@property (nonatomic, readonly) NSUInteger numberOfClasses;
@property (nonatomic) float weight;
@property (nonatomic) float labelSmoothing;
@property (nonatomic) float epsilon;
@property (nonatomic) float delta;
@property (nonatomic) BOOL computeLabelGradients;
- (instancetype)initWithDevice:(id<MTLDevice>)device NS_UNAVAILABLE;
- (instancetype)initWithDevice:(id<MTLDevice>)device lossDescriptor:(MPSCNNLossDescriptor *)lossDescriptor
    NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)initWithCoder:(NSCoder *)aDecoder device:(id<MTLDevice>)device
    NS_DESIGNATED_INITIALIZER;
- (MPSImageBatch *)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceGradients:(MPSImageBatch *)sourceGradients sourceImages:(MPSImageBatch *)sourceImages
    labels:(MPSImageBatch *)labels weights:(MPSImageBatch * _Nullable)weights
    sourceStates:(MPSStateBatch * _Nullable)sourceStates
    NS_SWIFT_NAME(encodeBatch(commandBuffer:sourceGradients:sourceImages:labels:weights:sourceStates:));
- (void)encodeBatchToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    sourceGradients:(MPSImageBatch *)sourceGradients sourceImages:(MPSImageBatch *)sourceImages
    labels:(MPSImageBatch *)labels weights:(MPSImageBatch * _Nullable)weights
    sourceStates:(MPSStateBatch * _Nullable)sourceStates
    destinationGradients:(MPSImageBatch *)destinationGradients
    NS_SWIFT_NAME(encodeBatch(commandBuffer:sourceGradients:sourceImages:labels:weights:sourceStates:destinationGradients:));

@end

NS_ASSUME_NONNULL_END

#endif
