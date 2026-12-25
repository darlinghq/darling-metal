// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

// The descriptors of Metal 4. No device here supports Metal 4 (supportsFamily: says so and the
// methods that would use them fail), but programs link these classes and fill them in.

#ifndef _METAL_MTL4DESCRIPTORS_H_
#define _METAL_MTL4DESCRIPTORS_H_

#import <Foundation/Foundation.h>

#import <Metal/MTLAPITypes.h>
#import <Metal/MTLAccelerationStructureDescriptor.h>
#import <Metal/MTLAccelerationStructureGeometryDescriptor.h>
#import <Metal/MTLDepthStencilDescriptor.h>
#import <Metal/MTLRenderPipeline.h>
#import <Metal/MTLTileRenderPipeline.h>
#import <Metal/MTLVertexDescriptor.h>
#import <Metal/MTLDescriptorObjects.h>

METAL_DECLARATIONS_BEGIN

@protocol MTL4Archive;
@protocol MTL4BinaryFunction;
@protocol MTL4PipelineDataSetSerializer;
@protocol MTLBinding;
@protocol MTLDynamicLibrary;
@protocol MTLLibrary;
@protocol MTLLogState;
@class MTLCompileOptions;
@class MTLFunctionConstantValues;
@class MTLFunctionStitchingGraph;
@class MTLTensorExtents;
@class MTLTileRenderPipelineColorAttachmentDescriptorArray;
@class MTLVertexDescriptor;
@class MTL4AccelerationStructureGeometryDescriptor;
@class MTL4AccelerationStructureBoundingBoxGeometryDescriptor;
@class MTL4AccelerationStructureCurveGeometryDescriptor;
@class MTL4AccelerationStructureDescriptor;
@class MTL4AccelerationStructureMotionBoundingBoxGeometryDescriptor;
@class MTL4AccelerationStructureMotionCurveGeometryDescriptor;
@class MTL4AccelerationStructureMotionTriangleGeometryDescriptor;
@class MTL4AccelerationStructureTriangleGeometryDescriptor;
@class MTL4BinaryFunctionDescriptor;
@class MTL4CommandAllocatorDescriptor;
@class MTL4CommandBufferOptions;
@class MTL4CommandQueueDescriptor;
@class MTL4CommitOptions;
@class MTL4CompilerDescriptor;
@class MTL4CompilerTaskOptions;
@class MTL4PipelineDescriptor;
@class MTL4ComputePipelineDescriptor;
@class MTL4CounterHeapDescriptor;
@class MTL4FunctionDescriptor;
@class MTL4IndirectInstanceAccelerationStructureDescriptor;
@class MTL4InstanceAccelerationStructureDescriptor;
@class MTL4LibraryDescriptor;
@class MTL4LibraryFunctionDescriptor;
@class MTL4MachineLearningPipelineDescriptor;
@class MTL4MachineLearningPipelineReflection;
@class MTL4MeshRenderPipelineDescriptor;
@class MTL4PipelineDataSetSerializerDescriptor;
@class MTL4PipelineOptions;
@class MTL4PipelineStageDynamicLinkingDescriptor;
@class MTL4PrimitiveAccelerationStructureDescriptor;
@class MTL4RenderPipelineBinaryFunctionsDescriptor;
@class MTL4RenderPipelineColorAttachmentDescriptor;
@class MTL4RenderPipelineColorAttachmentDescriptorArray;
@class MTL4RenderPipelineDescriptor;
@class MTL4RenderPipelineDynamicLinkingDescriptor;
@class MTL4SpecializedFunctionDescriptor;
@class MTL4StaticLinkingDescriptor;
@class MTL4StitchedFunctionDescriptor;
@class MTL4TileRenderPipelineDescriptor;

MTL_EXPORT
@interface MTL4AccelerationStructureGeometryDescriptor : NSObject <NSCopying>

@property(nonatomic) BOOL allowDuplicateIntersectionFunctionInvocation;
@property(nonatomic) NSUInteger intersectionFunctionTableOffset;
@property(nonatomic, copy) NSString * _Nullable label;
@property(nonatomic) BOOL opaque;
@property(nonatomic) MTL4BufferRange primitiveDataBuffer;
@property(nonatomic) NSUInteger primitiveDataElementSize;
@property(nonatomic) NSUInteger primitiveDataStride;

@end

MTL_EXPORT
@interface MTL4AccelerationStructureBoundingBoxGeometryDescriptor : MTL4AccelerationStructureGeometryDescriptor

@property(nonatomic) MTL4BufferRange boundingBoxBuffer;
@property(nonatomic) NSUInteger boundingBoxCount;
@property(nonatomic) NSUInteger boundingBoxStride;

@end

MTL_EXPORT
@interface MTL4AccelerationStructureCurveGeometryDescriptor : MTL4AccelerationStructureGeometryDescriptor

@property(nonatomic) MTL4BufferRange controlPointBuffer;
@property(nonatomic) NSUInteger controlPointCount;
@property(nonatomic) MTLAttributeFormat controlPointFormat;
@property(nonatomic) NSUInteger controlPointStride;
@property(nonatomic) MTLCurveBasis curveBasis;
@property(nonatomic) MTLCurveEndCaps curveEndCaps;
@property(nonatomic) MTLCurveType curveType;
@property(nonatomic) MTL4BufferRange indexBuffer;
@property(nonatomic) MTLIndexType indexType;
@property(nonatomic) MTL4BufferRange radiusBuffer;
@property(nonatomic) MTLAttributeFormat radiusFormat;
@property(nonatomic) NSUInteger radiusStride;
@property(nonatomic) NSUInteger segmentControlPointCount;
@property(nonatomic) NSUInteger segmentCount;

@end

MTL_EXPORT
@interface MTL4AccelerationStructureDescriptor : MTLAccelerationStructureDescriptor


@end

MTL_EXPORT
@interface MTL4AccelerationStructureMotionBoundingBoxGeometryDescriptor : MTL4AccelerationStructureGeometryDescriptor

@property(nonatomic) MTL4BufferRange boundingBoxBuffers;
@property(nonatomic) NSUInteger boundingBoxCount;
@property(nonatomic) NSUInteger boundingBoxStride;

@end

MTL_EXPORT
@interface MTL4AccelerationStructureMotionCurveGeometryDescriptor : MTL4AccelerationStructureGeometryDescriptor

@property(nonatomic) MTL4BufferRange controlPointBuffers;
@property(nonatomic) NSUInteger controlPointCount;
@property(nonatomic) MTLAttributeFormat controlPointFormat;
@property(nonatomic) NSUInteger controlPointStride;
@property(nonatomic) MTLCurveBasis curveBasis;
@property(nonatomic) MTLCurveEndCaps curveEndCaps;
@property(nonatomic) MTLCurveType curveType;
@property(nonatomic) MTL4BufferRange indexBuffer;
@property(nonatomic) MTLIndexType indexType;
@property(nonatomic) MTL4BufferRange radiusBuffers;
@property(nonatomic) MTLAttributeFormat radiusFormat;
@property(nonatomic) NSUInteger radiusStride;
@property(nonatomic) NSUInteger segmentControlPointCount;
@property(nonatomic) NSUInteger segmentCount;

@end

MTL_EXPORT
@interface MTL4AccelerationStructureMotionTriangleGeometryDescriptor : MTL4AccelerationStructureGeometryDescriptor

@property(nonatomic) MTL4BufferRange indexBuffer;
@property(nonatomic) MTLIndexType indexType;
@property(nonatomic) MTL4BufferRange transformationMatrixBuffer;
@property(nonatomic) MTLMatrixLayout transformationMatrixLayout;
@property(nonatomic) NSUInteger triangleCount;
@property(nonatomic) MTL4BufferRange vertexBuffers;
@property(nonatomic) MTLAttributeFormat vertexFormat;
@property(nonatomic) NSUInteger vertexStride;

@end

MTL_EXPORT
@interface MTL4AccelerationStructureTriangleGeometryDescriptor : MTL4AccelerationStructureGeometryDescriptor

@property(nonatomic) MTL4BufferRange indexBuffer;
@property(nonatomic) MTLIndexType indexType;
@property(nonatomic) MTL4BufferRange transformationMatrixBuffer;
@property(nonatomic) MTLMatrixLayout transformationMatrixLayout;
@property(nonatomic) NSUInteger triangleCount;
@property(nonatomic) MTL4BufferRange vertexBuffer;
@property(nonatomic) MTLAttributeFormat vertexFormat;
@property(nonatomic) NSUInteger vertexStride;

@end

MTL_EXPORT
@interface MTL4BinaryFunctionDescriptor : NSObject <NSCopying>

@property(nonatomic, copy) MTL4FunctionDescriptor * _Nonnull functionDescriptor;
@property(nonatomic, copy) NSString * _Nonnull name;
@property(nonatomic) MTL4BinaryFunctionOptions options;

@end

MTL_EXPORT
@interface MTL4CommandAllocatorDescriptor : NSObject <NSCopying>

@property(nonatomic, copy) NSString * _Nullable label;

@end

MTL_EXPORT
@interface MTL4CommandBufferOptions : NSObject <NSCopying>

@property(nonatomic, retain) id<MTLLogState> _Nullable logState;

@end

MTL_EXPORT
@interface MTL4CommandQueueDescriptor : NSObject <NSCopying>

@property(nonatomic) dispatch_queue_t _Nullable feedbackQueue;
@property(nonatomic, copy) NSString * _Nullable label;

@end

MTL_EXPORT
@interface MTL4CommitOptions : NSObject

- (void)addFeedbackHandler: (MTL4CommitFeedbackHandler)block;

@end

MTL_EXPORT
@interface MTL4CompilerDescriptor : NSObject <NSCopying>

@property(nonatomic, copy) NSString * _Nullable label;
@property(nonatomic, retain) id<MTL4PipelineDataSetSerializer> _Nullable pipelineDataSetSerializer;

@end

MTL_EXPORT
@interface MTL4CompilerTaskOptions : NSObject <NSCopying>

@property(nonatomic, copy) NSArray<id<MTL4Archive>> * _Nullable lookupArchives;

@end

MTL_EXPORT
@interface MTL4PipelineDescriptor : NSObject <NSCopying>

@property(nonatomic, copy) NSString * _Nullable label;
@property(nonatomic, retain) MTL4PipelineOptions * _Nullable options;

@end

MTL_EXPORT
@interface MTL4ComputePipelineDescriptor : MTL4PipelineDescriptor

@property(nonatomic, copy) MTL4FunctionDescriptor * _Nullable computeFunctionDescriptor;
@property(nonatomic) NSUInteger maxTotalThreadsPerThreadgroup;
@property(nonatomic) MTLSize requiredThreadsPerThreadgroup;
@property(nonatomic, copy) MTL4StaticLinkingDescriptor * _Nullable staticLinkingDescriptor;
@property(nonatomic) BOOL supportBinaryLinking;
@property(nonatomic) MTL4IndirectCommandBufferSupportState supportIndirectCommandBuffers;
@property(nonatomic) BOOL threadGroupSizeIsMultipleOfThreadExecutionWidth;
- (void)reset;

@end

MTL_EXPORT
@interface MTL4CounterHeapDescriptor : NSObject <NSCopying>

@property(nonatomic) NSUInteger count;
@property(nonatomic) MTL4CounterHeapType type;

@end

MTL_EXPORT
@interface MTL4FunctionDescriptor : NSObject <NSCopying>


@end

MTL_EXPORT
@interface MTL4IndirectInstanceAccelerationStructureDescriptor : MTL4AccelerationStructureDescriptor

@property(nonatomic) MTL4BufferRange instanceCountBuffer;
@property(nonatomic) MTL4BufferRange instanceDescriptorBuffer;
@property(nonatomic) NSUInteger instanceDescriptorStride;
@property(nonatomic) MTLAccelerationStructureInstanceDescriptorType instanceDescriptorType;
@property(nonatomic) MTLMatrixLayout instanceTransformationMatrixLayout;
@property(nonatomic) NSUInteger maxInstanceCount;
@property(nonatomic) NSUInteger maxMotionTransformCount;
@property(nonatomic) MTL4BufferRange motionTransformBuffer;
@property(nonatomic) MTL4BufferRange motionTransformCountBuffer;
@property(nonatomic) NSUInteger motionTransformStride;
@property(nonatomic) MTLTransformType motionTransformType;

@end

MTL_EXPORT
@interface MTL4InstanceAccelerationStructureDescriptor : MTL4AccelerationStructureDescriptor

@property(nonatomic) NSUInteger instanceCount;
@property(nonatomic) MTL4BufferRange instanceDescriptorBuffer;
@property(nonatomic) NSUInteger instanceDescriptorStride;
@property(nonatomic) MTLAccelerationStructureInstanceDescriptorType instanceDescriptorType;
@property(nonatomic) MTLMatrixLayout instanceTransformationMatrixLayout;
@property(nonatomic) MTL4BufferRange motionTransformBuffer;
@property(nonatomic) NSUInteger motionTransformCount;
@property(nonatomic) NSUInteger motionTransformStride;
@property(nonatomic) MTLTransformType motionTransformType;

@end

MTL_EXPORT
@interface MTL4LibraryDescriptor : NSObject <NSCopying>

@property(nonatomic, copy) NSString * _Nullable name;
@property(nonatomic, copy) MTLCompileOptions * _Nullable options;
@property(nonatomic, copy) NSString * _Nullable source;

@end

MTL_EXPORT
@interface MTL4LibraryFunctionDescriptor : MTL4FunctionDescriptor

@property(nonatomic, retain) id<MTLLibrary> _Nullable library;
@property(nonatomic, copy) NSString * _Nullable name;

@end

MTL_EXPORT
@interface MTL4MachineLearningPipelineDescriptor : MTL4PipelineDescriptor

@property(nonatomic, copy) NSString * _Nullable label;
@property(nonatomic, copy) MTL4FunctionDescriptor * _Nullable machineLearningFunctionDescriptor;
- (void)reset;
- (void)setInputDimensions: (nullable MTLTensorExtents*)dimensions atBufferIndex: (NSInteger)bufferIndex;
- (void)setInputDimensions: (NSArray<MTLTensorExtents*>*)dimensions withRange: (NSRange)range;
- (nullable MTLTensorExtents*)inputDimensionsAtBufferIndex: (NSInteger)bufferIndex;

@end

MTL_EXPORT
@interface MTL4MachineLearningPipelineReflection : NSObject

@property(nonatomic, readonly) NSArray<id<MTLBinding>> * _Nonnull bindings;

@end

MTL_EXPORT
@interface MTL4MeshRenderPipelineDescriptor : MTL4PipelineDescriptor

@property(nonatomic) MTL4AlphaToCoverageState alphaToCoverageState;
@property(nonatomic) MTL4AlphaToOneState alphaToOneState;
@property(nonatomic) MTL4LogicalToPhysicalColorAttachmentMappingState colorAttachmentMappingState;
@property(nonatomic, readonly) MTL4RenderPipelineColorAttachmentDescriptorArray * _Nonnull colorAttachments;
@property(nonatomic, copy) MTL4FunctionDescriptor * _Nullable fragmentFunctionDescriptor;
@property(nonatomic, copy) MTL4StaticLinkingDescriptor * _Null_unspecified fragmentStaticLinkingDescriptor;
@property(nonatomic) NSUInteger maxTotalThreadgroupsPerMeshGrid;
@property(nonatomic) NSUInteger maxTotalThreadsPerMeshThreadgroup;
@property(nonatomic) NSUInteger maxTotalThreadsPerObjectThreadgroup;
@property(nonatomic) NSUInteger maxVertexAmplificationCount;
@property(nonatomic, copy) MTL4FunctionDescriptor * _Nullable meshFunctionDescriptor;
@property(nonatomic, copy) MTL4StaticLinkingDescriptor * _Null_unspecified meshStaticLinkingDescriptor;
@property(nonatomic) BOOL meshThreadgroupSizeIsMultipleOfThreadExecutionWidth;
@property(nonatomic, copy) MTL4FunctionDescriptor * _Nullable objectFunctionDescriptor;
@property(nonatomic, copy) MTL4StaticLinkingDescriptor * _Null_unspecified objectStaticLinkingDescriptor;
@property(nonatomic) BOOL objectThreadgroupSizeIsMultipleOfThreadExecutionWidth;
@property(nonatomic) NSUInteger payloadMemoryLength;
@property(nonatomic) NSUInteger rasterSampleCount;
@property(nonatomic, getter=isRasterizationEnabled) BOOL rasterizationEnabled;
@property(nonatomic) MTLSize requiredThreadsPerMeshThreadgroup;
@property(nonatomic) MTLSize requiredThreadsPerObjectThreadgroup;
@property(nonatomic) BOOL supportFragmentBinaryLinking;
@property(nonatomic) MTL4IndirectCommandBufferSupportState supportIndirectCommandBuffers;
@property(nonatomic) BOOL supportMeshBinaryLinking;
@property(nonatomic) BOOL supportObjectBinaryLinking;
- (void)reset;

@end

MTL_EXPORT
@interface MTL4PipelineDataSetSerializerDescriptor : NSObject <NSCopying>

@property(nonatomic) MTL4PipelineDataSetSerializerConfiguration configuration;

@end

MTL_EXPORT
@interface MTL4PipelineOptions : NSObject <NSCopying>

@property(nonatomic) MTL4ShaderReflection shaderReflection;
@property(nonatomic) MTLShaderValidation shaderValidation;

@end

MTL_EXPORT
@interface MTL4PipelineStageDynamicLinkingDescriptor : NSObject <NSCopying>

@property(nonatomic, copy) NSArray<id<MTL4BinaryFunction>> * _Nullable binaryLinkedFunctions;
@property(nonatomic) NSUInteger maxCallStackDepth;
@property(nonatomic, copy) NSArray<id<MTLDynamicLibrary>> * _Nonnull preloadedLibraries;

@end

MTL_EXPORT
@interface MTL4PrimitiveAccelerationStructureDescriptor : MTL4AccelerationStructureDescriptor

@property(nonatomic, retain) NSArray<MTL4AccelerationStructureGeometryDescriptor *> * _Nullable geometryDescriptors;
@property(nonatomic) MTLMotionBorderMode motionEndBorderMode;
@property(nonatomic) float motionEndTime;
@property(nonatomic) NSUInteger motionKeyframeCount;
@property(nonatomic) MTLMotionBorderMode motionStartBorderMode;
@property(nonatomic) float motionStartTime;

@end

MTL_EXPORT
@interface MTL4RenderPipelineBinaryFunctionsDescriptor : NSObject <NSCopying>

@property(nonatomic, copy) NSArray<id<MTL4BinaryFunction>> * _Nullable fragmentAdditionalBinaryFunctions;
@property(nonatomic, copy) NSArray<id<MTL4BinaryFunction>> * _Nullable meshAdditionalBinaryFunctions;
@property(nonatomic, copy) NSArray<id<MTL4BinaryFunction>> * _Nullable objectAdditionalBinaryFunctions;
@property(nonatomic, copy) NSArray<id<MTL4BinaryFunction>> * _Nullable tileAdditionalBinaryFunctions;
@property(nonatomic, copy) NSArray<id<MTL4BinaryFunction>> * _Nullable vertexAdditionalBinaryFunctions;
- (void)reset;

@end

MTL_EXPORT
@interface MTL4RenderPipelineColorAttachmentDescriptor : NSObject <NSCopying>

@property(nonatomic) MTLBlendOperation alphaBlendOperation;
@property(nonatomic) MTL4BlendState blendingState;
@property(nonatomic) MTLBlendFactor destinationAlphaBlendFactor;
@property(nonatomic) MTLBlendFactor destinationRGBBlendFactor;
@property(nonatomic) MTLPixelFormat pixelFormat;
@property(nonatomic) MTLBlendOperation rgbBlendOperation;
@property(nonatomic) MTLBlendFactor sourceAlphaBlendFactor;
@property(nonatomic) MTLBlendFactor sourceRGBBlendFactor;
@property(nonatomic) MTLColorWriteMask writeMask;
- (void)reset;

@end

MTL_EXPORT
@interface MTL4RenderPipelineColorAttachmentDescriptorArray : NSObject <NSCopying>

- (MTL4RenderPipelineColorAttachmentDescriptor*)objectAtIndexedSubscript: (NSUInteger)index;
- (void)setObject: (nullable MTL4RenderPipelineColorAttachmentDescriptor*)object atIndexedSubscript: (NSUInteger)index;
- (void)reset;

@end

MTL_EXPORT
@interface MTL4RenderPipelineDescriptor : MTL4PipelineDescriptor

@property(nonatomic) MTL4AlphaToCoverageState alphaToCoverageState;
@property(nonatomic) MTL4AlphaToOneState alphaToOneState;
@property(nonatomic) MTL4LogicalToPhysicalColorAttachmentMappingState colorAttachmentMappingState;
@property(nonatomic, readonly) MTL4RenderPipelineColorAttachmentDescriptorArray * _Nonnull colorAttachments;
@property(nonatomic, copy) MTL4FunctionDescriptor * _Nullable fragmentFunctionDescriptor;
@property(nonatomic, copy) MTL4StaticLinkingDescriptor * _Null_unspecified fragmentStaticLinkingDescriptor;
@property(nonatomic) MTLPrimitiveTopologyClass inputPrimitiveTopology;
@property(nonatomic) NSUInteger maxVertexAmplificationCount;
@property(nonatomic) NSUInteger rasterSampleCount;
@property(nonatomic, getter=isRasterizationEnabled) BOOL rasterizationEnabled;
@property(nonatomic) BOOL supportFragmentBinaryLinking;
@property(nonatomic) MTL4IndirectCommandBufferSupportState supportIndirectCommandBuffers;
@property(nonatomic) BOOL supportVertexBinaryLinking;
@property(nonatomic, copy) MTLVertexDescriptor * _Nullable vertexDescriptor;
@property(nonatomic, copy) MTL4FunctionDescriptor * _Nullable vertexFunctionDescriptor;
@property(nonatomic, copy) MTL4StaticLinkingDescriptor * _Null_unspecified vertexStaticLinkingDescriptor;
- (void)reset;

@end

MTL_EXPORT
@interface MTL4RenderPipelineDynamicLinkingDescriptor : NSObject <NSCopying>

@property(nonatomic, readonly) MTL4PipelineStageDynamicLinkingDescriptor * _Nonnull fragmentLinkingDescriptor;
@property(nonatomic, readonly) MTL4PipelineStageDynamicLinkingDescriptor * _Nonnull meshLinkingDescriptor;
@property(nonatomic, readonly) MTL4PipelineStageDynamicLinkingDescriptor * _Nonnull objectLinkingDescriptor;
@property(nonatomic, readonly) MTL4PipelineStageDynamicLinkingDescriptor * _Nonnull tileLinkingDescriptor;
@property(nonatomic, readonly) MTL4PipelineStageDynamicLinkingDescriptor * _Nonnull vertexLinkingDescriptor;

@end

MTL_EXPORT
@interface MTL4SpecializedFunctionDescriptor : MTL4FunctionDescriptor

@property(nonatomic, copy) MTLFunctionConstantValues * _Nullable constantValues;
@property(nonatomic, copy) MTL4FunctionDescriptor * _Nullable functionDescriptor;
@property(nonatomic, copy) NSString * _Nullable specializedName;

@end

MTL_EXPORT
@interface MTL4StaticLinkingDescriptor : NSObject <NSCopying>

@property(nonatomic, copy) NSArray<MTL4FunctionDescriptor *> * _Nullable functionDescriptors;
@property(nonatomic, copy) NSDictionary<NSString *,NSArray<MTL4FunctionDescriptor *> *> * _Nullable groups;
@property(nonatomic, copy) NSArray<MTL4FunctionDescriptor *> * _Nullable privateFunctionDescriptors;

@end

MTL_EXPORT
@interface MTL4StitchedFunctionDescriptor : MTL4FunctionDescriptor

@property(nonatomic, copy) NSArray<MTL4FunctionDescriptor *> * _Nullable functionDescriptors;
@property(nonatomic, copy) MTLFunctionStitchingGraph * _Nullable functionGraph;

@end

MTL_EXPORT
@interface MTL4TileRenderPipelineDescriptor : MTL4PipelineDescriptor

@property(nonatomic, readonly) MTLTileRenderPipelineColorAttachmentDescriptorArray * _Nonnull colorAttachments;
@property(nonatomic) NSUInteger maxTotalThreadsPerThreadgroup;
@property(nonatomic) NSUInteger rasterSampleCount;
@property(nonatomic) MTLSize requiredThreadsPerThreadgroup;
@property(nonatomic, copy) MTL4StaticLinkingDescriptor * _Null_unspecified staticLinkingDescriptor;
@property(nonatomic) BOOL supportBinaryLinking;
@property(nonatomic) BOOL threadgroupSizeMatchesTileSize;
@property(nonatomic, copy) MTL4FunctionDescriptor * _Nullable tileFunctionDescriptor;
- (void)reset;

@end

METAL_DECLARATIONS_END

#endif // _METAL_MTL4DESCRIPTORS_H_
