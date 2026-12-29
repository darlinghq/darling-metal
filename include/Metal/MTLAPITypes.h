// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

// Enumerations, structures and handler types of the Metal API that no other header of ours declares.

#ifndef _METAL_MTLAPITYPES_H_
#define _METAL_MTLAPITYPES_H_

#import <Foundation/Foundation.h>

#import <Metal/MTLDefines.h>
#import <Metal/MTLPixelFormat.h>
#import <Metal/MTLTypes.h>

METAL_DECLARATIONS_BEGIN

@protocol MTL4BinaryFunction;
@protocol MTL4CommitFeedback;
@protocol MTL4MachineLearningPipelineState;
@protocol MTLDynamicLibrary;
@protocol MTLIOCommandBuffer;

typedef NS_ENUM(NSInteger, MTLSparsePageSize) {
	MTLSparsePageSize16 = 101,
	MTLSparsePageSize64 = 102,
	MTLSparsePageSize256 = 103,
};

typedef NS_ENUM(NSInteger, MTL4AlphaToCoverageState) {
	MTL4AlphaToCoverageStateDisabled = 0,
	MTL4AlphaToCoverageStateEnabled = 1,
};

typedef NS_ENUM(NSInteger, MTL4AlphaToOneState) {
	MTL4AlphaToOneStateDisabled = 0,
	MTL4AlphaToOneStateEnabled = 1,
};

typedef NS_OPTIONS(NSUInteger, MTL4BinaryFunctionOptions) {
	MTL4BinaryFunctionOptionNone = 0,
	MTL4BinaryFunctionOptionPipelineIndependent = 2,
};

typedef NS_ENUM(NSInteger, MTL4BlendState) {
	MTL4BlendStateDisabled = 0,
	MTL4BlendStateEnabled = 1,
	MTL4BlendStateUnspecialized = 2,
};

typedef NS_ENUM(NSInteger, MTL4CommandQueueError) {
	MTL4CommandQueueErrorNone = 0,
	MTL4CommandQueueErrorTimeout = 1,
	MTL4CommandQueueErrorNotPermitted = 2,
	MTL4CommandQueueErrorOutOfMemory = 3,
	MTL4CommandQueueErrorDeviceRemoved = 4,
	MTL4CommandQueueErrorAccessRevoked = 5,
	MTL4CommandQueueErrorInternal = 6,
};

typedef NS_ENUM(NSInteger, MTL4CompilerTaskStatus) {
	MTL4CompilerTaskStatusNone = 0,
	MTL4CompilerTaskStatusScheduled = 1,
	MTL4CompilerTaskStatusCompiling = 2,
	MTL4CompilerTaskStatusFinished = 3,
};

typedef NS_ENUM(NSInteger, MTL4CounterHeapType) {
	MTL4CounterHeapTypeInvalid = 0,
	MTL4CounterHeapTypeTimestamp = 1,
};

typedef NS_ENUM(NSInteger, MTL4IndirectCommandBufferSupportState) {
	MTL4IndirectCommandBufferSupportStateDisabled = 0,
	MTL4IndirectCommandBufferSupportStateEnabled = 1,
};

typedef NS_ENUM(NSInteger, MTL4LogicalToPhysicalColorAttachmentMappingState) {
	MTL4LogicalToPhysicalColorAttachmentMappingStateIdentity = 0,
	MTL4LogicalToPhysicalColorAttachmentMappingStateInherited = 1,
};

typedef NS_ENUM(NSUInteger, MTL4PipelineDataSetSerializerConfiguration) {
	MTL4PipelineDataSetSerializerConfigurationCaptureDescriptors = 1,
	MTL4PipelineDataSetSerializerConfigurationCaptureBinaries = 2,
};

typedef NS_OPTIONS(NSUInteger, MTL4RenderEncoderOptions) {
	MTL4RenderEncoderOptionNone = 0,
	MTL4RenderEncoderOptionSuspending = 1,
	MTL4RenderEncoderOptionResuming = 2,
};

typedef NS_ENUM(NSUInteger, MTL4ShaderReflection) {
	MTL4ShaderReflectionNone = 0,
	MTL4ShaderReflectionBindingInfo = 1,
	MTL4ShaderReflectionBufferTypeInfo = 2,
};

typedef NS_ENUM(NSInteger, MTL4TimestampGranularity) {
	MTL4TimestampGranularityRelaxed = 0,
	MTL4TimestampGranularityPrecise = 1,
};

typedef NS_OPTIONS(NSUInteger, MTL4VisibilityOptions) {
	MTL4VisibilityOptionNone = 0,
	MTL4VisibilityOptionDevice = 1,
	MTL4VisibilityOptionResourceAlias = 2,
};

typedef NS_OPTIONS(uint32_t, MTLAccelerationStructureInstanceOptions) {
	MTLAccelerationStructureInstanceOptionNone = 0,
	MTLAccelerationStructureInstanceOptionDisableTriangleCulling = 1,
	MTLAccelerationStructureInstanceOptionTriangleFrontFacingWindingCounterClockwise = 2,
	MTLAccelerationStructureInstanceOptionOpaque = 4,
	MTLAccelerationStructureInstanceOptionNonOpaque = 8,
};

typedef NS_OPTIONS(NSUInteger, MTLAccelerationStructureRefitOptions) {
	MTLAccelerationStructureRefitOptionVertexData = 1,
	MTLAccelerationStructureRefitOptionPerPrimitiveData = 2,
};

typedef NS_OPTIONS(NSUInteger, MTLAccelerationStructureUsage) {
	MTLAccelerationStructureUsageNone = 0,
	MTLAccelerationStructureUsageRefit = 1,
	MTLAccelerationStructureUsagePreferFastBuild = 2,
	MTLAccelerationStructureUsageExtendedLimits = 4,
	MTLAccelerationStructureUsagePreferFastIntersection = 16,
	MTLAccelerationStructureUsageMinimizeMemory = 32,
};

typedef NS_ENUM(NSInteger, MTLBufferSparseTier) {
	MTLBufferSparseTierNone = 0,
	MTLBufferSparseTier1 = 1,
};

typedef NS_ENUM(NSInteger, MTLCommandEncoderErrorState) {
	MTLCommandEncoderErrorStateUnknown = 0,
	MTLCommandEncoderErrorStateCompleted = 1,
	MTLCommandEncoderErrorStateAffected = 2,
	MTLCommandEncoderErrorStatePending = 3,
	MTLCommandEncoderErrorStateFaulted = 4,
};

typedef NS_ENUM(NSInteger, MTLDeviceError) {
	MTLDeviceErrorNone = 0,
	MTLDeviceErrorNotSupported = 1,
};

typedef NS_ENUM(NSUInteger, MTLDynamicLibraryError) {
	MTLDynamicLibraryErrorNone = 0,
	MTLDynamicLibraryErrorInvalidFile = 1,
	MTLDynamicLibraryErrorCompilationFailure = 2,
	MTLDynamicLibraryErrorUnresolvedInstallName = 3,
	MTLDynamicLibraryErrorDependencyLoadFailure = 4,
	MTLDynamicLibraryErrorUnsupported = 5,
};

typedef NS_ENUM(NSUInteger, MTLFunctionLogType) {
	MTLFunctionLogTypeValidation = 0,
};

typedef NS_ENUM(NSInteger, MTLIOCommandQueueType) {
	MTLIOCommandQueueTypeConcurrent = 0,
	MTLIOCommandQueueTypeSerial = 1,
};

typedef NS_ENUM(NSInteger, MTLIOCompressionMethod) {
	MTLIOCompressionMethodZlib = 0,
	MTLIOCompressionMethodLZFSE = 1,
	MTLIOCompressionMethodLZ4 = 2,
	MTLIOCompressionMethodLZMA = 3,
	MTLIOCompressionMethodLZBitmap = 4,
};

typedef NS_ENUM(NSInteger, MTLIOCompressionStatus) {
	MTLIOCompressionStatusComplete = 0,
	MTLIOCompressionStatusError = 1,
};

typedef NS_ENUM(NSInteger, MTLIOError) {
	MTLIOErrorURLInvalid = 1,
	MTLIOErrorInternal = 2,
};

typedef NS_ENUM(NSInteger, MTLIOPriority) {
	MTLIOPriorityHigh = 0,
	MTLIOPriorityNormal = 1,
	MTLIOPriorityLow = 2,
};

typedef NS_ENUM(NSInteger, MTLIOStatus) {
	MTLIOStatusPending = 0,
	MTLIOStatusCancelled = 1,
	MTLIOStatusError = 2,
	MTLIOStatusComplete = 3,
};

typedef NS_OPTIONS(NSUInteger, MTLIntersectionFunctionSignature) {
	MTLIntersectionFunctionSignatureNone = 0,
	MTLIntersectionFunctionSignatureInstancing = 1,
	MTLIntersectionFunctionSignatureTriangleData = 2,
	MTLIntersectionFunctionSignatureWorldSpaceData = 4,
	MTLIntersectionFunctionSignatureInstanceMotion = 8,
	MTLIntersectionFunctionSignaturePrimitiveMotion = 16,
	MTLIntersectionFunctionSignatureExtendedLimits = 32,
	MTLIntersectionFunctionSignatureMaxLevels = 64,
	MTLIntersectionFunctionSignatureCurveData = 128,
	MTLIntersectionFunctionSignatureIntersectionFunctionBuffer = 256,
	MTLIntersectionFunctionSignatureUserData = 512,
};

typedef NS_ENUM(NSInteger, MTLLogLevel) {
	MTLLogLevelUndefined = 0,
	MTLLogLevelDebug = 1,
	MTLLogLevelInfo = 2,
	MTLLogLevelNotice = 3,
	MTLLogLevelError = 4,
	MTLLogLevelFault = 5,
};

typedef NS_ENUM(NSUInteger, MTLLogStateError) {
	MTLLogStateErrorInvalidSize = 1,
	MTLLogStateErrorInvalid = 2,
};

typedef NS_ENUM(NSUInteger, MTLSamplerReductionMode) {
	MTLSamplerReductionModeWeightedAverage = 0,
	MTLSamplerReductionModeMinimum = 1,
	MTLSamplerReductionModeMaximum = 2,
};

typedef NS_ENUM(NSInteger, MTLShaderValidation) {
	MTLShaderValidationDefault = 0,
	MTLShaderValidationEnabled = 1,
	MTLShaderValidationDisabled = 2,
};

typedef NS_ENUM(NSUInteger, MTLSparseTextureMappingMode) {
	MTLSparseTextureMappingModeMap = 0,
	MTLSparseTextureMappingModeUnmap = 1,
};

typedef NS_ENUM(NSUInteger, MTLSparseTextureRegionAlignmentMode) {
	MTLSparseTextureRegionAlignmentModeOutward = 0,
	MTLSparseTextureRegionAlignmentModeInward = 1,
};

typedef NS_OPTIONS(NSUInteger, MTLStages) {
	MTLStageVertex = 1,
	MTLStageFragment = 2,
	MTLStageTile = 4,
	MTLStageObject = 8,
	MTLStageMesh = 16,
	MTLStageResourceState = 67108864,
	MTLStageDispatch = 134217728,
	MTLStageBlit = 268435456,
	MTLStageAccelerationStructure = 536870912,
	MTLStageMachineLearning = 1073741824,
	MTLStageAll = NSIntegerMax,
};

typedef NS_ENUM(NSInteger, MTLTensorDataType) {
	MTLTensorDataTypeNone = 0,
	MTLTensorDataTypeFloat32 = 3,
	MTLTensorDataTypeFloat16 = 16,
	MTLTensorDataTypeInt32 = 29,
	MTLTensorDataTypeUInt32 = 33,
	MTLTensorDataTypeInt16 = 37,
	MTLTensorDataTypeUInt16 = 41,
	MTLTensorDataTypeInt8 = 45,
	MTLTensorDataTypeUInt8 = 49,
	MTLTensorDataTypeBFloat16 = 121,
	MTLTensorDataTypeInt4 = 143,
	MTLTensorDataTypeUInt4 = 144,
};

typedef NS_ENUM(NSInteger, MTLTensorError) {
	MTLTensorErrorNone = 0,
	MTLTensorErrorInternalError = 1,
	MTLTensorErrorInvalidDescriptor = 2,
};

typedef NS_OPTIONS(NSUInteger, MTLTensorUsage) {
	MTLTensorUsageCompute = 1,
	MTLTensorUsageRender = 2,
	MTLTensorUsageMachineLearning = 4,
};

typedef NS_ENUM(NSInteger, MTLTextureCompressionType) {
	MTLTextureCompressionTypeLossless = 0,
	MTLTextureCompressionTypeLossy = 1,
};

typedef NS_ENUM(NSInteger, MTLTextureSparseTier) {
	MTLTextureSparseTierNone = 0,
	MTLTextureSparseTier1 = 1,
	MTLTextureSparseTier2 = 2,
};

typedef uint64_t MTLGPUAddress;

typedef struct MTL4BufferRange {
	MTLGPUAddress bufferAddress;
	uint64_t length;
} MTL4BufferRange;

typedef struct MTLPackedFloatQuaternion {
	float x;
	float y;
	float z;
	float w;
} MTLPackedFloatQuaternion;

typedef void (^MTL4CommitFeedbackHandler)(id<MTL4CommitFeedback> _Nonnull);

typedef void (^MTL4NewBinaryFunctionCompletionHandler)(id<MTL4BinaryFunction> _Nullable, NSError * _Nullable);

typedef void (^MTL4NewMachineLearningPipelineStateCompletionHandler)(id<MTL4MachineLearningPipelineState> _Nullable, NSError * _Nullable);

typedef void (^MTLIOCommandBufferHandler)(id<MTLIOCommandBuffer> _Nonnull);

typedef void * MTLIOCompressionContext;

typedef void (^MTLNewDynamicLibraryCompletionHandler)(id<MTLDynamicLibrary> _Nullable, NSError * _Nullable);

typedef struct MTLAccelerationStructureSizes {
	NSUInteger accelerationStructureSize;
	NSUInteger buildScratchBufferSize;
	NSUInteger refitScratchBufferSize;
} MTLAccelerationStructureSizes;

typedef struct {
	uint32_t stageInOrigin[3];
	uint32_t stageInSize[3];
} MTLStageInRegionIndirectArguments API_AVAILABLE(macos(10.14), ios(12.0), tvos(12.0));

MTL_EXTERN MTL_EXPORT NSErrorDomain const MTLDeviceErrorDomain;
MTL_EXTERN MTL_EXPORT NSErrorDomain const MTLDynamicLibraryDomain;
MTL_EXTERN MTL_EXPORT NSErrorDomain const MTLIOErrorDomain;
MTL_EXTERN MTL_EXPORT NSErrorDomain const MTLLogStateErrorDomain;
MTL_EXTERN MTL_EXPORT NSErrorDomain const MTLTensorDomain;
MTL_EXTERN MTL_EXPORT NSErrorDomain const MTL4CommandQueueErrorDomain;

MTL_EXTERN MTL_EXPORT size_t MTLIOCompressionContextDefaultChunkSize(void);
MTL_EXTERN MTL_EXPORT MTLIOCompressionContext _Nullable MTLIOCreateCompressionContext(const char* path, MTLIOCompressionMethod type, size_t chunkSize);
MTL_EXTERN MTL_EXPORT void MTLIOCompressionContextAppendData(MTLIOCompressionContext context, const void* data, size_t size);
MTL_EXTERN MTL_EXPORT MTLIOCompressionStatus MTLIOFlushAndDestroyCompressionContext(MTLIOCompressionContext context);

METAL_DECLARATIONS_END

#endif // _METAL_MTLAPITYPES_H_
