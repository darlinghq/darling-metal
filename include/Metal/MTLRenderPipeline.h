// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#ifndef _METAL_MTLRENDERPIPELINE_H_
#define _METAL_MTLRENDERPIPELINE_H_

#import <Metal/MTLAPITypes.h>
#import <Metal/MTLDefines.h>
#import <Foundation/Foundation.h>
#import <Metal/MTLPipeline.h>
#import <Metal/MTLPixelFormat.h>

METAL_DECLARATIONS_BEGIN

@protocol MTL4BinaryFunction;
@protocol MTLIntersectionFunctionTable;
@class MTL4PipelineDescriptor;
@class MTL4RenderPipelineBinaryFunctionsDescriptor;
@class MTLIntersectionFunctionTableDescriptor;
@class MTLRenderPipelineFunctionsDescriptor;
@class MTLRenderPipelineReflection;

@protocol MTLFunction;
@protocol MTLBinaryArchive;
@protocol MTLDynamicLibrary;
@protocol MTLDevice;
@class MTLVertexDescriptor;
@class MTLRenderPipelineColorAttachmentDescriptorArray;
@class MTLLinkedFunctions;
@class MTLRenderPipelineColorAttachmentDescriptor;

typedef NS_ENUM(NSUInteger, MTLPrimitiveTopologyClass) {
	MTLPrimitiveTopologyClassUnspecified = 0,
	MTLPrimitiveTopologyClassPoint = 1,
	MTLPrimitiveTopologyClassLine = 2,
	MTLPrimitiveTopologyClassTriangle = 3,
};

typedef NS_ENUM(NSUInteger, MTLWinding) {
	MTLWindingClockwise = 0,
	MTLWindingCounterClockwise = 1,
};

typedef NS_ENUM(NSUInteger, MTLTessellationFactorFormat) {
	MTLTessellationFactorFormatHalf = 0,
};

typedef NS_ENUM(NSUInteger, MTLTessellationControlPointIndexType) {
	MTLTessellationControlPointIndexTypeNone = 0,
	MTLTessellationControlPointIndexTypeUInt16 = 1,
	MTLTessellationControlPointIndexTypeUInt32 = 2,
};

typedef NS_ENUM(NSUInteger, MTLTessellationFactorStepFunction) {
	MTLTessellationFactorStepFunctionConstant = 0,
	MTLTessellationFactorStepFunctionPerPatch = 1,
	MTLTessellationFactorStepFunctionPerInstance = 2,
	MTLTessellationFactorStepFunctionPerPatchAndPerInstance = 3,
};

typedef NS_ENUM(NSUInteger, MTLTessellationPartitionMode) {
	MTLTessellationPartitionModePow2 = 0,
	MTLTessellationPartitionModeInteger = 1,
	MTLTessellationPartitionModeFractionalOdd = 2,
	MTLTessellationPartitionModeFractionalEven = 3,
};

typedef NS_OPTIONS(NSUInteger, MTLColorWriteMask) {
	MTLColorWriteMaskNone = 0,
	MTLColorWriteMaskAlpha = 1,
	MTLColorWriteMaskBlue = 2,
	MTLColorWriteMaskGreen = 4,
	MTLColorWriteMaskRed = 8,
	MTLColorWriteMaskAll = 15,
};

typedef NS_ENUM(NSUInteger, MTLBlendOperation) {
	MTLBlendOperationAdd = 0,
	MTLBlendOperationSubtract = 1,
	MTLBlendOperationReverseSubtract = 2,
	MTLBlendOperationMin = 3,
	MTLBlendOperationMax = 4,
};

typedef NS_ENUM(NSUInteger, MTLBlendFactor) {
	MTLBlendFactorZero = 0,
	MTLBlendFactorOne = 1,
	MTLBlendFactorSourceColor = 2,
	MTLBlendFactorOneMinusSourceColor = 3,
	MTLBlendFactorSourceAlpha = 4,
	MTLBlendFactorOneMinusSourceAlpha = 5,
	MTLBlendFactorDestinationColor = 6,
	MTLBlendFactorOneMinusDestinationColor = 7,
	MTLBlendFactorDestinationAlpha = 8,
	MTLBlendFactorOneMinusDestinationAlpha = 9,
	MTLBlendFactorSourceAlphaSaturated = 10,
	MTLBlendFactorBlendColor = 11,
	MTLBlendFactorOneMinusBlendColor = 12,
	MTLBlendFactorBlendAlpha = 13,
	MTLBlendFactorOneMinusBlendAlpha = 14,
	MTLBlendFactorSource1Color = 15,
	MTLBlendFactorOneMinusSource1Color = 16,
	MTLBlendFactorSource1Alpha = 17,
	MTLBlendFactorOneMinusSource1Alpha = 18,
};

MTL_EXPORT
@interface MTLRenderPipelineColorAttachmentDescriptor : NSObject <NSCopying>

@property(nonatomic) MTLPixelFormat pixelFormat;
@property(nonatomic) MTLColorWriteMask writeMask;
@property(nonatomic, getter=isBlendingEnabled) BOOL blendingEnabled;
@property(nonatomic) MTLBlendOperation alphaBlendOperation;
@property(nonatomic) MTLBlendOperation rgbBlendOperation;
@property(nonatomic) MTLBlendFactor destinationAlphaBlendFactor;
@property(nonatomic) MTLBlendFactor destinationRGBBlendFactor;
@property(nonatomic) MTLBlendFactor sourceAlphaBlendFactor;
@property(nonatomic) MTLBlendFactor sourceRGBBlendFactor;

@end

MTL_EXPORT
@interface MTLRenderPipelineColorAttachmentDescriptorArray : NSObject

- (MTLRenderPipelineColorAttachmentDescriptor*)objectAtIndexedSubscript:(NSUInteger)attachmentIndex;
-    (void)setObject: (MTLRenderPipelineColorAttachmentDescriptor*)attachment 
  atIndexedSubscript: (NSUInteger)attachmentIndex;

@end

MTL_EXPORT
@interface MTLRenderPipelineDescriptor : NSObject <NSCopying>

@property(nullable, readwrite, nonatomic, strong) id<MTLFunction> vertexFunction;
@property(nullable, readwrite, nonatomic, strong) id<MTLFunction> fragmentFunction;
@property(readwrite, nonatomic) NSUInteger maxVertexCallStackDepth;
@property(readwrite, nonatomic) NSUInteger maxFragmentCallStackDepth;
@property(nullable, copy, nonatomic) MTLVertexDescriptor* vertexDescriptor;
@property(readonly) MTLPipelineBufferDescriptorArray* vertexBuffers;
@property(readonly) MTLPipelineBufferDescriptorArray* fragmentBuffers;
@property(readonly) MTLRenderPipelineColorAttachmentDescriptorArray* colorAttachments;
@property(nonatomic) MTLPixelFormat depthAttachmentPixelFormat;
@property(nonatomic) MTLPixelFormat stencilAttachmentPixelFormat;
@property(readwrite, nonatomic) NSUInteger sampleCount;
@property(readwrite, nonatomic, getter=isAlphaToCoverageEnabled) BOOL alphaToCoverageEnabled;
@property(readwrite, nonatomic, getter=isAlphaToOneEnabled) BOOL alphaToOneEnabled;
@property(readwrite, nonatomic, getter=isRasterizationEnabled) BOOL rasterizationEnabled;
@property(readwrite, nonatomic) MTLPrimitiveTopologyClass inputPrimitiveTopology;
@property(readwrite, nonatomic) NSUInteger rasterSampleCount;
@property(readwrite, nonatomic) NSUInteger maxTessellationFactor;
@property(readwrite, nonatomic, getter=isTessellationFactorScaleEnabled) BOOL tessellationFactorScaleEnabled;
@property(readwrite, nonatomic) MTLTessellationFactorFormat tessellationFactorFormat;
@property(readwrite, nonatomic) MTLTessellationControlPointIndexType tessellationControlPointIndexType;
@property(readwrite, nonatomic) MTLTessellationFactorStepFunction tessellationFactorStepFunction;
@property(readwrite, nonatomic) MTLWinding tessellationOutputWindingOrder;
@property(readwrite, nonatomic) MTLTessellationPartitionMode tessellationPartitionMode;
@property(readwrite, nonatomic) BOOL supportIndirectCommandBuffers;
@property(readwrite, nonatomic) NSUInteger maxVertexAmplificationCount;
@property(readwrite, nonatomic) BOOL supportAddingVertexBinaryFunctions;
@property(readwrite, nonatomic) BOOL supportAddingFragmentBinaryFunctions;
@property(readwrite, nullable, nonatomic, copy) NSArray<id<MTLBinaryArchive>>* binaryArchives;
@property(copy, nonatomic) MTLLinkedFunctions* vertexLinkedFunctions;
@property(copy, nonatomic) MTLLinkedFunctions* fragmentLinkedFunctions;
@property(readwrite, nonnull, nonatomic, copy) NSArray<id<MTLDynamicLibrary>>* fragmentPreloadedLibraries;
@property(readwrite, nonnull, nonatomic, copy) NSArray<id<MTLDynamicLibrary>>* vertexPreloadedLibraries;
@property(nullable, copy, nonatomic) NSString* label;

- (void)reset;

@property(nonatomic) MTLShaderValidation shaderValidation;
@end

// The descriptor of a pipeline with mesh and object functions. Darling renders none: a device fails to create its state.
MTL_EXPORT
@interface MTLMeshRenderPipelineDescriptor : NSObject <NSCopying>

@property(nullable, copy, nonatomic) NSString* label;
@property(nullable, readwrite, nonatomic, strong) id<MTLFunction> objectFunction;
@property(nullable, readwrite, nonatomic, strong) id<MTLFunction> meshFunction;
@property(nullable, readwrite, nonatomic, strong) id<MTLFunction> fragmentFunction;
@property(readwrite, nonatomic) NSUInteger maxTotalThreadsPerObjectThreadgroup;
@property(readwrite, nonatomic) NSUInteger maxTotalThreadsPerMeshThreadgroup;
@property(readwrite, nonatomic) BOOL objectThreadgroupSizeIsMultipleOfThreadExecutionWidth;
@property(readwrite, nonatomic) BOOL meshThreadgroupSizeIsMultipleOfThreadExecutionWidth;
@property(readwrite, nonatomic) NSUInteger payloadMemoryLength;
@property(readwrite, nonatomic) NSUInteger maxTotalThreadgroupsPerMeshGrid;
@property(readonly) MTLPipelineBufferDescriptorArray* objectBuffers;
@property(readonly) MTLPipelineBufferDescriptorArray* meshBuffers;
@property(readonly) MTLPipelineBufferDescriptorArray* fragmentBuffers;
@property(readonly) MTLRenderPipelineColorAttachmentDescriptorArray* colorAttachments;
@property(nonatomic) MTLPixelFormat depthAttachmentPixelFormat;
@property(nonatomic) MTLPixelFormat stencilAttachmentPixelFormat;
@property(readwrite, nonatomic) NSUInteger rasterSampleCount;
@property(readwrite, nonatomic, getter=isAlphaToCoverageEnabled) BOOL alphaToCoverageEnabled;
@property(readwrite, nonatomic, getter=isAlphaToOneEnabled) BOOL alphaToOneEnabled;
@property(readwrite, nonatomic, getter=isRasterizationEnabled) BOOL rasterizationEnabled;
@property(readwrite, nonatomic) NSUInteger maxVertexAmplificationCount;

- (void)reset;

@property(nonatomic, copy) NSArray<id<MTLBinaryArchive>> * _Nullable binaryArchives;
@property(nonatomic, copy) MTLLinkedFunctions * _Null_unspecified fragmentLinkedFunctions;
@property(nonatomic, copy) MTLLinkedFunctions * _Null_unspecified meshLinkedFunctions;
@property(nonatomic, copy) MTLLinkedFunctions * _Null_unspecified objectLinkedFunctions;
@property(nonatomic) MTLSize requiredThreadsPerMeshThreadgroup;
@property(nonatomic) MTLSize requiredThreadsPerObjectThreadgroup;
@property(nonatomic) MTLShaderValidation shaderValidation;
@property(nonatomic) BOOL supportIndirectCommandBuffers;
@end

// declared here rather than with the render encoder, which imports this header
typedef NS_OPTIONS(NSUInteger, MTLRenderStages) {
	MTLRenderStageVertex = 1 << 0,
	MTLRenderStageFragment = 1 << 1,
	MTLRenderStageTile = 1 << 2,
	MTLRenderStageObject = 1 << 3,
	MTLRenderStageMesh = 1 << 4,
};

@protocol MTLFunction;
@protocol MTLFunctionHandle;
@protocol MTLVisibleFunctionTable;
@class MTLVisibleFunctionTableDescriptor;

@protocol MTLRenderPipelineState <NSObject>

@property(readonly) id<MTLDevice> device;
@property(readonly) NSString* label;

// The handle of a visible function that the stage (vertex or fragment) links, or nil for one it does not link.
- (id<MTLFunctionHandle>)functionHandleWithFunction: (id<MTLFunction>)function
                                              stage: (MTLRenderStages)stage;
// A function table for the stage (vertex or fragment), whose entries name no function yet.
- (id<MTLVisibleFunctionTable>)newVisibleFunctionTableWithDescriptor: (MTLVisibleFunctionTableDescriptor*)descriptor
                                                               stage: (MTLRenderStages)stage;

- (id<MTLFunctionHandle> _Nullable)functionHandleWithBinaryFunction: (id<MTL4BinaryFunction> _Nonnull)a0 stage: (MTLRenderStages)a1;
- (id<MTLFunctionHandle> _Nullable)functionHandleWithName: (NSString * _Nonnull)a0 stage: (MTLRenderStages)a1;
- (NSUInteger)imageblockMemoryLengthForDimensions: (MTLSize)a0;
- (NSUInteger)imageblockSampleLength;
- (NSUInteger)maxTotalThreadgroupsPerMeshGrid;
- (NSUInteger)maxTotalThreadsPerMeshThreadgroup;
- (NSUInteger)maxTotalThreadsPerObjectThreadgroup;
- (NSUInteger)maxTotalThreadsPerThreadgroup;
- (NSUInteger)meshThreadExecutionWidth;
- (id<MTLIntersectionFunctionTable> _Nullable)newIntersectionFunctionTableWithDescriptor: (MTLIntersectionFunctionTableDescriptor * _Nonnull)a0 stage: (MTLRenderStages)a1;
- (MTL4PipelineDescriptor * _Nonnull)newRenderPipelineDescriptorForSpecialization;
- (id<MTLRenderPipelineState> _Nullable)newRenderPipelineStateWithAdditionalBinaryFunctions: (MTLRenderPipelineFunctionsDescriptor * _Nonnull)a0 error: (NSError * _Nullable * _Nullable)a1;
- (id<MTLRenderPipelineState> _Nullable)newRenderPipelineStateWithBinaryFunctions: (MTL4RenderPipelineBinaryFunctionsDescriptor * _Nonnull)a0 error: (NSError * _Nullable * _Nullable)a1;
- (NSUInteger)objectThreadExecutionWidth;
- (MTLRenderPipelineReflection * _Nullable)reflection;
- (MTLSize)requiredThreadsPerMeshThreadgroup;
- (MTLSize)requiredThreadsPerObjectThreadgroup;
- (MTLSize)requiredThreadsPerTileThreadgroup;
- (MTLShaderValidation)shaderValidation;
- (BOOL)threadgroupSizeMatchesTileSize;
@end

METAL_DECLARATIONS_END

#endif // _METAL_MTLRENDERPIPELINE_H_
