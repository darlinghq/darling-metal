// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

// Descriptor and value classes for features that no other header of ours declares.

#ifndef _METAL_MTLDESCRIPTOROBJECTS_H_
#define _METAL_MTLDESCRIPTOROBJECTS_H_

#import <Foundation/Foundation.h>

#import <Metal/MTLAPITypes.h>
#import <Metal/MTLAccelerationStructureDescriptor.h>
#import <Metal/MTLBuffer.h>
#import <Metal/MTLTexture.h>

METAL_DECLARATIONS_BEGIN

@protocol MTLBinding;
@protocol MTLBuffer;
@protocol MTLCounterSampleBuffer;
@protocol MTLFunction;
@protocol MTLIOScratchBufferAllocator;
@class MTLAccelerationStructurePassDescriptor;
@class MTLAccelerationStructurePassSampleBufferAttachmentDescriptor;
@class MTLAccelerationStructurePassSampleBufferAttachmentDescriptorArray;
@class MTLArchitecture;
@class MTLFunctionReflection;
@class MTLIOCommandQueueDescriptor;
@class MTLIndirectInstanceAccelerationStructureDescriptor;
@class MTLLogStateDescriptor;
@class MTLLogicalToPhysicalColorAttachmentMap;
@class MTLRasterizationRateLayerArray;
@class MTLRasterizationRateLayerDescriptor;
@class MTLRasterizationRateMapDescriptor;
@class MTLRasterizationRateSampleArray;
@class MTLRenderPipelineFunctionsDescriptor;
@class MTLResourceStatePassDescriptor;
@class MTLResourceStatePassSampleBufferAttachmentDescriptor;
@class MTLResourceStatePassSampleBufferAttachmentDescriptorArray;
@class MTLResourceViewPoolDescriptor;
@class MTLTensorDescriptor;
@class MTLTensorExtents;
@class MTLTextureViewDescriptor;

MTL_EXPORT
@interface MTLAccelerationStructurePassDescriptor : NSObject <NSCopying>

@property(nonatomic, readonly) MTLAccelerationStructurePassSampleBufferAttachmentDescriptorArray * _Nonnull sampleBufferAttachments;
+ (instancetype)accelerationStructurePassDescriptor;

@end

MTL_EXPORT
@interface MTLAccelerationStructurePassSampleBufferAttachmentDescriptor : NSObject <NSCopying>

@property(nonatomic) NSUInteger endOfEncoderSampleIndex;
@property(nonatomic, retain) id<MTLCounterSampleBuffer> _Nullable sampleBuffer;
@property(nonatomic) NSUInteger startOfEncoderSampleIndex;

@end

MTL_EXPORT
@interface MTLAccelerationStructurePassSampleBufferAttachmentDescriptorArray : NSObject

- (MTLAccelerationStructurePassSampleBufferAttachmentDescriptor*)objectAtIndexedSubscript: (NSUInteger)index;
- (void)setObject: (nullable MTLAccelerationStructurePassSampleBufferAttachmentDescriptor*)object atIndexedSubscript: (NSUInteger)index;

@end

MTL_EXPORT
@interface MTLArchitecture : NSObject <NSCopying>

@property(nonatomic, readonly) NSString * _Nonnull name;
- (instancetype)initWithName: (NSString*)name;

@end

MTL_EXPORT
@interface MTLFunctionReflection : NSObject

@property(nonatomic, readonly) NSArray<id<MTLBinding>> * _Nonnull bindings;
@property(nonatomic, readonly) NSString * _Nullable userAnnotation;

@end

MTL_EXPORT
@interface MTLIOCommandQueueDescriptor : NSObject <NSCopying>

@property(nonatomic) NSUInteger maxCommandBufferCount;
@property(nonatomic) NSUInteger maxCommandsInFlight;
@property(nonatomic) MTLIOPriority priority;
@property(nonatomic, retain) id<MTLIOScratchBufferAllocator> _Nullable scratchBufferAllocator;
@property(nonatomic) MTLIOCommandQueueType type;

@end

MTL_EXPORT
@interface MTLIndirectInstanceAccelerationStructureDescriptor : MTLAccelerationStructureDescriptor

@property(nonatomic, retain) id<MTLBuffer> _Nullable instanceCountBuffer;
@property(nonatomic) NSUInteger instanceCountBufferOffset;
@property(nonatomic, retain) id<MTLBuffer> _Nullable instanceDescriptorBuffer;
@property(nonatomic) NSUInteger instanceDescriptorBufferOffset;
@property(nonatomic) NSUInteger instanceDescriptorStride;
@property(nonatomic) MTLAccelerationStructureInstanceDescriptorType instanceDescriptorType;
@property(nonatomic) MTLMatrixLayout instanceTransformationMatrixLayout;
@property(nonatomic) NSUInteger maxInstanceCount;
@property(nonatomic) NSUInteger maxMotionTransformCount;
@property(nonatomic, retain) id<MTLBuffer> _Nullable motionTransformBuffer;
@property(nonatomic) NSUInteger motionTransformBufferOffset;
@property(nonatomic, retain) id<MTLBuffer> _Nullable motionTransformCountBuffer;
@property(nonatomic) NSUInteger motionTransformCountBufferOffset;
@property(nonatomic) NSUInteger motionTransformStride;
@property(nonatomic) MTLTransformType motionTransformType;
+ (instancetype)descriptor;

@end

MTL_EXPORT
@interface MTLLogStateDescriptor : NSObject <NSCopying>

@property(nonatomic) NSInteger bufferSize;
@property(nonatomic) MTLLogLevel level;

@end

MTL_EXPORT
@interface MTLLogicalToPhysicalColorAttachmentMap : NSObject <NSCopying>

- (void)setPhysicalIndex: (NSUInteger)physicalIndex forLogicalIndex: (NSUInteger)logicalIndex;
- (NSUInteger)getPhysicalIndexForLogicalIndex: (NSUInteger)logicalIndex;
- (void)reset;

@end

MTL_EXPORT
@interface MTLRasterizationRateLayerArray : NSObject

- (MTLRasterizationRateLayerDescriptor*)objectAtIndexedSubscript: (NSUInteger)index;
- (void)setObject: (nullable MTLRasterizationRateLayerDescriptor*)object atIndexedSubscript: (NSUInteger)index;

@end

MTL_EXPORT
@interface MTLRasterizationRateLayerDescriptor : NSObject <NSCopying>

@property(nonatomic, readonly) MTLRasterizationRateSampleArray * _Nonnull horizontal;
@property(nonatomic, readonly) float * _Nonnull horizontalSampleStorage;
@property(nonatomic, readonly) MTLSize maxSampleCount;
@property(nonatomic, readonly) MTLSize sampleCount;
@property(nonatomic, readonly) MTLRasterizationRateSampleArray * _Nonnull vertical;
@property(nonatomic, readonly) float * _Nonnull verticalSampleStorage;
- (instancetype)initWithSampleCount: (MTLSize)sampleCount;
- (instancetype)initWithSampleCount: (MTLSize)sampleCount horizontal: (const float*)horizontal vertical: (const float*)vertical;

@end

MTL_EXPORT
@interface MTLRasterizationRateMapDescriptor : NSObject <NSCopying>

@property(nonatomic, copy) NSString * _Nullable label;
@property(nonatomic, readonly) NSUInteger layerCount;
@property(nonatomic, readonly) MTLRasterizationRateLayerArray * _Nonnull layers;
@property(nonatomic) MTLSize screenSize;
+ (MTLRasterizationRateMapDescriptor*)rasterizationRateMapDescriptorWithScreenSize: (MTLSize)screenSize;
+ (MTLRasterizationRateMapDescriptor*)rasterizationRateMapDescriptorWithScreenSize: (MTLSize)screenSize layer: (MTLRasterizationRateLayerDescriptor*)layer;
+ (MTLRasterizationRateMapDescriptor*)rasterizationRateMapDescriptorWithScreenSize: (MTLSize)screenSize layerCount: (NSUInteger)layerCount layers: (MTLRasterizationRateLayerDescriptor* const _Nonnull* _Nonnull)layers;
- (nullable MTLRasterizationRateLayerDescriptor*)layerAtIndex: (NSUInteger)layerIndex;
- (void)setLayer: (nullable MTLRasterizationRateLayerDescriptor*)layer atIndex: (NSUInteger)layerIndex;

@end

MTL_EXPORT
@interface MTLRasterizationRateSampleArray : NSObject

- (instancetype)initWithSampleStorage: (float*)storage count: (NSUInteger)count;
- (NSNumber*)objectAtIndexedSubscript: (NSUInteger)index;
- (void)setObject: (NSNumber*)value atIndexedSubscript: (NSUInteger)index;

@end

MTL_EXPORT
@interface MTLRenderPipelineFunctionsDescriptor : NSObject <NSCopying>

@property(nonatomic, copy) NSArray<id<MTLFunction>> * _Nullable fragmentAdditionalBinaryFunctions;
@property(nonatomic, copy) NSArray<id<MTLFunction>> * _Nullable tileAdditionalBinaryFunctions;
@property(nonatomic, copy) NSArray<id<MTLFunction>> * _Nullable vertexAdditionalBinaryFunctions;

@end

MTL_EXPORT
@interface MTLResourceStatePassDescriptor : NSObject <NSCopying>

@property(nonatomic, readonly) MTLResourceStatePassSampleBufferAttachmentDescriptorArray * _Nonnull sampleBufferAttachments;
+ (instancetype)resourceStatePassDescriptor;

@end

MTL_EXPORT
@interface MTLResourceStatePassSampleBufferAttachmentDescriptor : NSObject <NSCopying>

@property(nonatomic) NSUInteger endOfEncoderSampleIndex;
@property(nonatomic, retain) id<MTLCounterSampleBuffer> _Nullable sampleBuffer;
@property(nonatomic) NSUInteger startOfEncoderSampleIndex;

@end

MTL_EXPORT
@interface MTLResourceStatePassSampleBufferAttachmentDescriptorArray : NSObject

- (MTLResourceStatePassSampleBufferAttachmentDescriptor*)objectAtIndexedSubscript: (NSUInteger)index;
- (void)setObject: (nullable MTLResourceStatePassSampleBufferAttachmentDescriptor*)object atIndexedSubscript: (NSUInteger)index;

@end

MTL_EXPORT
@interface MTLResourceViewPoolDescriptor : NSObject <NSCopying>

@property(nonatomic, copy) NSString * _Nullable label;
@property(nonatomic) NSUInteger resourceViewCount;

@end

MTL_EXPORT
@interface MTLTensorDescriptor : NSObject <NSCopying>

@property(nonatomic) MTLCPUCacheMode cpuCacheMode;
@property(nonatomic) MTLTensorDataType dataType;
@property(nonatomic, copy) MTLTensorExtents * _Nonnull dimensions;
@property(nonatomic) MTLHazardTrackingMode hazardTrackingMode;
@property(nonatomic) MTLResourceOptions resourceOptions;
@property(nonatomic) MTLStorageMode storageMode;
@property(nonatomic, copy) MTLTensorExtents * _Nullable strides;
@property(nonatomic) MTLTensorUsage usage;

@end

MTL_EXPORT
@interface MTLTensorExtents : NSObject

@property(nonatomic, readonly) NSUInteger rank;
- (nullable instancetype)initWithRank: (NSUInteger)rank values: (nullable const NSInteger*)values;
- (NSInteger)extentAtDimensionIndex: (NSUInteger)dimensionIndex;

@end

MTL_EXPORT
@interface MTLTextureViewDescriptor : NSObject <NSCopying>

@property(nonatomic) NSRange levelRange;
@property(nonatomic) MTLPixelFormat pixelFormat;
@property(nonatomic) NSRange sliceRange;
@property(nonatomic) MTLTextureSwizzleChannels swizzle;
@property(nonatomic) MTLTextureType textureType;

@end

METAL_DECLARATIONS_END

#endif // _METAL_MTLDESCRIPTOROBJECTS_H_
