// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTL4Descriptors.h>
#import <Metal/MTL4RenderPass.h>
#import <Metal/MTLFunctionStitching.h>

#if __LP64__

@implementation MTL4AccelerationStructureGeometryDescriptor

@synthesize allowDuplicateIntersectionFunctionInvocation = _allowDuplicateIntersectionFunctionInvocation;
@synthesize intersectionFunctionTableOffset = _intersectionFunctionTableOffset;
@synthesize label = _label;
@synthesize opaque = _opaque;
@synthesize primitiveDataBuffer = _primitiveDataBuffer;
@synthesize primitiveDataElementSize = _primitiveDataElementSize;
@synthesize primitiveDataStride = _primitiveDataStride;

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_allowDuplicateIntersectionFunctionInvocation = YES;
	}
	return self;
}

- (void)dealloc
{
	[_label release];
	[super dealloc];
}

- (id)copyWithZone: (NSZone*)zone
{
	MTL4AccelerationStructureGeometryDescriptor* copy = [[[self class] allocWithZone: zone] init];
	copy.allowDuplicateIntersectionFunctionInvocation = _allowDuplicateIntersectionFunctionInvocation;
	copy.intersectionFunctionTableOffset = _intersectionFunctionTableOffset;
	copy.label = _label;
	copy.opaque = _opaque;
	copy.primitiveDataBuffer = _primitiveDataBuffer;
	copy.primitiveDataElementSize = _primitiveDataElementSize;
	copy.primitiveDataStride = _primitiveDataStride;
	return copy;
}

@end

@implementation MTL4AccelerationStructureBoundingBoxGeometryDescriptor

@synthesize boundingBoxBuffer = _boundingBoxBuffer;
@synthesize boundingBoxCount = _boundingBoxCount;
@synthesize boundingBoxStride = _boundingBoxStride;

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_boundingBoxStride = 24;
	}
	return self;
}

@end

@implementation MTL4AccelerationStructureCurveGeometryDescriptor

@synthesize controlPointBuffer = _controlPointBuffer;
@synthesize controlPointCount = _controlPointCount;
@synthesize controlPointFormat = _controlPointFormat;
@synthesize controlPointStride = _controlPointStride;
@synthesize curveBasis = _curveBasis;
@synthesize curveEndCaps = _curveEndCaps;
@synthesize curveType = _curveType;
@synthesize indexBuffer = _indexBuffer;
@synthesize indexType = _indexType;
@synthesize radiusBuffer = _radiusBuffer;
@synthesize radiusFormat = _radiusFormat;
@synthesize radiusStride = _radiusStride;
@synthesize segmentControlPointCount = _segmentControlPointCount;
@synthesize segmentCount = _segmentCount;

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_controlPointFormat = static_cast<MTLAttributeFormat>(30);
		_indexType = static_cast<MTLIndexType>(1);
		_radiusFormat = static_cast<MTLAttributeFormat>(28);
	}
	return self;
}

@end

@implementation MTL4AccelerationStructureDescriptor


@end

@implementation MTL4AccelerationStructureMotionBoundingBoxGeometryDescriptor

@synthesize boundingBoxBuffers = _boundingBoxBuffers;
@synthesize boundingBoxCount = _boundingBoxCount;
@synthesize boundingBoxStride = _boundingBoxStride;

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_boundingBoxStride = 24;
	}
	return self;
}

@end

@implementation MTL4AccelerationStructureMotionCurveGeometryDescriptor

@synthesize controlPointBuffers = _controlPointBuffers;
@synthesize controlPointCount = _controlPointCount;
@synthesize controlPointFormat = _controlPointFormat;
@synthesize controlPointStride = _controlPointStride;
@synthesize curveBasis = _curveBasis;
@synthesize curveEndCaps = _curveEndCaps;
@synthesize curveType = _curveType;
@synthesize indexBuffer = _indexBuffer;
@synthesize indexType = _indexType;
@synthesize radiusBuffers = _radiusBuffers;
@synthesize radiusFormat = _radiusFormat;
@synthesize radiusStride = _radiusStride;
@synthesize segmentControlPointCount = _segmentControlPointCount;
@synthesize segmentCount = _segmentCount;

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_controlPointFormat = static_cast<MTLAttributeFormat>(30);
		_indexType = static_cast<MTLIndexType>(1);
		_radiusFormat = static_cast<MTLAttributeFormat>(28);
	}
	return self;
}

@end

@implementation MTL4AccelerationStructureMotionTriangleGeometryDescriptor

@synthesize indexBuffer = _indexBuffer;
@synthesize indexType = _indexType;
@synthesize transformationMatrixBuffer = _transformationMatrixBuffer;
@synthesize transformationMatrixLayout = _transformationMatrixLayout;
@synthesize triangleCount = _triangleCount;
@synthesize vertexBuffers = _vertexBuffers;
@synthesize vertexFormat = _vertexFormat;
@synthesize vertexStride = _vertexStride;

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_indexType = static_cast<MTLIndexType>(1);
		_vertexFormat = static_cast<MTLAttributeFormat>(30);
	}
	return self;
}

@end

@implementation MTL4AccelerationStructureTriangleGeometryDescriptor

@synthesize indexBuffer = _indexBuffer;
@synthesize indexType = _indexType;
@synthesize transformationMatrixBuffer = _transformationMatrixBuffer;
@synthesize transformationMatrixLayout = _transformationMatrixLayout;
@synthesize triangleCount = _triangleCount;
@synthesize vertexBuffer = _vertexBuffer;
@synthesize vertexFormat = _vertexFormat;
@synthesize vertexStride = _vertexStride;

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_indexType = static_cast<MTLIndexType>(1);
		_vertexFormat = static_cast<MTLAttributeFormat>(30);
	}
	return self;
}

@end

@implementation MTL4BinaryFunctionDescriptor

@synthesize functionDescriptor = _functionDescriptor;
@synthesize name = _name;
@synthesize options = _options;

- (void)dealloc
{
	[_functionDescriptor release];
	[_name release];
	[super dealloc];
}

- (id)copyWithZone: (NSZone*)zone
{
	MTL4BinaryFunctionDescriptor* copy = [[[self class] allocWithZone: zone] init];
	copy.functionDescriptor = _functionDescriptor;
	copy.name = _name;
	copy.options = _options;
	return copy;
}

@end

@implementation MTL4CommandAllocatorDescriptor

@synthesize label = _label;

- (void)dealloc
{
	[_label release];
	[super dealloc];
}

- (id)copyWithZone: (NSZone*)zone
{
	MTL4CommandAllocatorDescriptor* copy = [[[self class] allocWithZone: zone] init];
	copy.label = _label;
	return copy;
}

@end

@implementation MTL4CommandBufferOptions

@synthesize logState = _logState;

- (void)dealloc
{
	[_logState release];
	[super dealloc];
}

- (id)copyWithZone: (NSZone*)zone
{
	MTL4CommandBufferOptions* copy = [[[self class] allocWithZone: zone] init];
	copy.logState = _logState;
	return copy;
}

@end

@implementation MTL4CommandQueueDescriptor

@synthesize feedbackQueue = _feedbackQueue;
@synthesize label = _label;

- (void)dealloc
{
	[_label release];
	[super dealloc];
}

- (id)copyWithZone: (NSZone*)zone
{
	MTL4CommandQueueDescriptor* copy = [[[self class] allocWithZone: zone] init];
	copy.feedbackQueue = _feedbackQueue;
	copy.label = _label;
	return copy;
}

@end

@implementation MTL4CommitOptions


// Nothing can be committed to a Metal 4 queue (no device creates one), so a handler is never called.
- (void)addFeedbackHandler: (MTL4CommitFeedbackHandler)block
{
}

@end

@implementation MTL4CompilerDescriptor

@synthesize label = _label;
@synthesize pipelineDataSetSerializer = _pipelineDataSetSerializer;

- (void)dealloc
{
	[_label release];
	[_pipelineDataSetSerializer release];
	[super dealloc];
}

- (id)copyWithZone: (NSZone*)zone
{
	MTL4CompilerDescriptor* copy = [[[self class] allocWithZone: zone] init];
	copy.label = _label;
	copy.pipelineDataSetSerializer = _pipelineDataSetSerializer;
	return copy;
}

@end

@implementation MTL4CompilerTaskOptions

@synthesize lookupArchives = _lookupArchives;

- (void)dealloc
{
	[_lookupArchives release];
	[super dealloc];
}

- (id)copyWithZone: (NSZone*)zone
{
	MTL4CompilerTaskOptions* copy = [[[self class] allocWithZone: zone] init];
	copy.lookupArchives = _lookupArchives;
	return copy;
}

@end

@implementation MTL4PipelineDescriptor

@synthesize label = _label;
@synthesize options = _options;

- (void)dealloc
{
	[_label release];
	[_options release];
	[super dealloc];
}

- (id)copyWithZone: (NSZone*)zone
{
	MTL4PipelineDescriptor* copy = [[[self class] allocWithZone: zone] init];
	copy.label = _label;
	copy.options = _options;
	return copy;
}

@end

@implementation MTL4ComputePipelineDescriptor

@synthesize computeFunctionDescriptor = _computeFunctionDescriptor;
@synthesize maxTotalThreadsPerThreadgroup = _maxTotalThreadsPerThreadgroup;
@synthesize requiredThreadsPerThreadgroup = _requiredThreadsPerThreadgroup;
@synthesize staticLinkingDescriptor = _staticLinkingDescriptor;
@synthesize supportBinaryLinking = _supportBinaryLinking;
@synthesize supportIndirectCommandBuffers = _supportIndirectCommandBuffers;
@synthesize threadGroupSizeIsMultipleOfThreadExecutionWidth = _threadGroupSizeIsMultipleOfThreadExecutionWidth;

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_staticLinkingDescriptor = [MTL4StaticLinkingDescriptor new];
	}
	return self;
}

- (void)dealloc
{
	[_computeFunctionDescriptor release];
	[_staticLinkingDescriptor release];
	[super dealloc];
}

- (void)setStaticLinkingDescriptor: (MTL4StaticLinkingDescriptor * _Nullable)staticLinkingDescriptor
{
	MTL4StaticLinkingDescriptor * value = staticLinkingDescriptor != nil ? [staticLinkingDescriptor copy] : [MTL4StaticLinkingDescriptor new];
	[_staticLinkingDescriptor release];
	_staticLinkingDescriptor = value;
}

- (void)reset
{
	MTL4ComputePipelineDescriptor* fresh = [[[self class] new] autorelease];
	self.computeFunctionDescriptor = fresh.computeFunctionDescriptor;
	self.maxTotalThreadsPerThreadgroup = fresh.maxTotalThreadsPerThreadgroup;
	self.requiredThreadsPerThreadgroup = fresh.requiredThreadsPerThreadgroup;
	self.staticLinkingDescriptor = fresh.staticLinkingDescriptor;
	self.supportBinaryLinking = fresh.supportBinaryLinking;
	self.supportIndirectCommandBuffers = fresh.supportIndirectCommandBuffers;
	self.threadGroupSizeIsMultipleOfThreadExecutionWidth = fresh.threadGroupSizeIsMultipleOfThreadExecutionWidth;
	self.label = fresh.label;
	self.options = fresh.options;
}

@end

@implementation MTL4CounterHeapDescriptor

@synthesize count = _count;
@synthesize type = _type;

- (id)copyWithZone: (NSZone*)zone
{
	MTL4CounterHeapDescriptor* copy = [[[self class] allocWithZone: zone] init];
	copy.count = _count;
	copy.type = _type;
	return copy;
}

@end

@implementation MTL4FunctionDescriptor


- (id)copyWithZone: (NSZone*)zone
{
	MTL4FunctionDescriptor* copy = [[[self class] allocWithZone: zone] init];
	return copy;
}

@end

@implementation MTL4IndirectInstanceAccelerationStructureDescriptor

@synthesize instanceCountBuffer = _instanceCountBuffer;
@synthesize instanceDescriptorBuffer = _instanceDescriptorBuffer;
@synthesize instanceDescriptorStride = _instanceDescriptorStride;
@synthesize instanceDescriptorType = _instanceDescriptorType;
@synthesize instanceTransformationMatrixLayout = _instanceTransformationMatrixLayout;
@synthesize maxInstanceCount = _maxInstanceCount;
@synthesize maxMotionTransformCount = _maxMotionTransformCount;
@synthesize motionTransformBuffer = _motionTransformBuffer;
@synthesize motionTransformCountBuffer = _motionTransformCountBuffer;
@synthesize motionTransformStride = _motionTransformStride;
@synthesize motionTransformType = _motionTransformType;

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_instanceDescriptorType = static_cast<MTLAccelerationStructureInstanceDescriptorType>(3);
	}
	return self;
}

@end

@implementation MTL4InstanceAccelerationStructureDescriptor

@synthesize instanceCount = _instanceCount;
@synthesize instanceDescriptorBuffer = _instanceDescriptorBuffer;
@synthesize instanceDescriptorStride = _instanceDescriptorStride;
@synthesize instanceDescriptorType = _instanceDescriptorType;
@synthesize instanceTransformationMatrixLayout = _instanceTransformationMatrixLayout;
@synthesize motionTransformBuffer = _motionTransformBuffer;
@synthesize motionTransformCount = _motionTransformCount;
@synthesize motionTransformStride = _motionTransformStride;
@synthesize motionTransformType = _motionTransformType;

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_instanceDescriptorType = static_cast<MTLAccelerationStructureInstanceDescriptorType>(3);
	}
	return self;
}

@end

@implementation MTL4LibraryDescriptor

@synthesize name = _name;
@synthesize options = _options;
@synthesize source = _source;

- (void)dealloc
{
	[_name release];
	[_options release];
	[_source release];
	[super dealloc];
}

- (id)copyWithZone: (NSZone*)zone
{
	MTL4LibraryDescriptor* copy = [[[self class] allocWithZone: zone] init];
	copy.name = _name;
	copy.options = _options;
	copy.source = _source;
	return copy;
}

@end

@implementation MTL4LibraryFunctionDescriptor

@synthesize library = _library;
@synthesize name = _name;

- (void)dealloc
{
	[_library release];
	[_name release];
	[super dealloc];
}

@end

@implementation MTL4MachineLearningPipelineDescriptor {
	NSMutableDictionary* _inputDimensions;
}

@synthesize machineLearningFunctionDescriptor = _machineLearningFunctionDescriptor;

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_inputDimensions = [NSMutableDictionary new];
	}
	return self;
}

- (void)dealloc
{
	[_machineLearningFunctionDescriptor release];
	[_inputDimensions release];
	[super dealloc];
}

- (void)reset
{
	[_inputDimensions removeAllObjects];
	MTL4MachineLearningPipelineDescriptor* fresh = [[[self class] new] autorelease];
	self.label = fresh.label;
	self.machineLearningFunctionDescriptor = fresh.machineLearningFunctionDescriptor;
	self.label = fresh.label;
	self.options = fresh.options;
}

- (void)setInputDimensions: (MTLTensorExtents*)dimensions atBufferIndex: (NSInteger)bufferIndex
{
	if (dimensions == nil) {
		[_inputDimensions removeObjectForKey: @(bufferIndex)];
	} else {
		[_inputDimensions setObject: dimensions forKey: @(bufferIndex)];
	}
}

- (void)setInputDimensions: (NSArray<MTLTensorExtents*>*)dimensions withRange: (NSRange)range
{
	for (NSUInteger i = 0; i < range.length; ++i) {
		[self setInputDimensions: dimensions[i] atBufferIndex: range.location + i];
	}
}

- (MTLTensorExtents*)inputDimensionsAtBufferIndex: (NSInteger)bufferIndex
{
	return [_inputDimensions objectForKey: @(bufferIndex)];
}

@end

@implementation MTL4MachineLearningPipelineReflection

@synthesize bindings = _bindings;

- (void)dealloc
{
	[_bindings release];
	[super dealloc];
}

@end

@implementation MTL4MeshRenderPipelineDescriptor

@synthesize alphaToCoverageState = _alphaToCoverageState;
@synthesize alphaToOneState = _alphaToOneState;
@synthesize colorAttachmentMappingState = _colorAttachmentMappingState;
@synthesize colorAttachments = _colorAttachments;
@synthesize fragmentFunctionDescriptor = _fragmentFunctionDescriptor;
@synthesize fragmentStaticLinkingDescriptor = _fragmentStaticLinkingDescriptor;
@synthesize maxTotalThreadgroupsPerMeshGrid = _maxTotalThreadgroupsPerMeshGrid;
@synthesize maxTotalThreadsPerMeshThreadgroup = _maxTotalThreadsPerMeshThreadgroup;
@synthesize maxTotalThreadsPerObjectThreadgroup = _maxTotalThreadsPerObjectThreadgroup;
@synthesize maxVertexAmplificationCount = _maxVertexAmplificationCount;
@synthesize meshFunctionDescriptor = _meshFunctionDescriptor;
@synthesize meshStaticLinkingDescriptor = _meshStaticLinkingDescriptor;
@synthesize meshThreadgroupSizeIsMultipleOfThreadExecutionWidth = _meshThreadgroupSizeIsMultipleOfThreadExecutionWidth;
@synthesize objectFunctionDescriptor = _objectFunctionDescriptor;
@synthesize objectStaticLinkingDescriptor = _objectStaticLinkingDescriptor;
@synthesize objectThreadgroupSizeIsMultipleOfThreadExecutionWidth = _objectThreadgroupSizeIsMultipleOfThreadExecutionWidth;
@synthesize payloadMemoryLength = _payloadMemoryLength;
@synthesize rasterSampleCount = _rasterSampleCount;
@synthesize rasterizationEnabled = _rasterizationEnabled;
@synthesize requiredThreadsPerMeshThreadgroup = _requiredThreadsPerMeshThreadgroup;
@synthesize requiredThreadsPerObjectThreadgroup = _requiredThreadsPerObjectThreadgroup;
@synthesize supportFragmentBinaryLinking = _supportFragmentBinaryLinking;
@synthesize supportIndirectCommandBuffers = _supportIndirectCommandBuffers;
@synthesize supportMeshBinaryLinking = _supportMeshBinaryLinking;
@synthesize supportObjectBinaryLinking = _supportObjectBinaryLinking;

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_colorAttachments = [MTL4RenderPipelineColorAttachmentDescriptorArray new];
		_fragmentStaticLinkingDescriptor = [MTL4StaticLinkingDescriptor new];
		_maxVertexAmplificationCount = 1;
		_meshStaticLinkingDescriptor = [MTL4StaticLinkingDescriptor new];
		_objectStaticLinkingDescriptor = [MTL4StaticLinkingDescriptor new];
		_rasterSampleCount = 1;
		_rasterizationEnabled = YES;
	}
	return self;
}

- (void)dealloc
{
	[_colorAttachments release];
	[_fragmentFunctionDescriptor release];
	[_fragmentStaticLinkingDescriptor release];
	[_meshFunctionDescriptor release];
	[_meshStaticLinkingDescriptor release];
	[_objectFunctionDescriptor release];
	[_objectStaticLinkingDescriptor release];
	[super dealloc];
}

- (void)setFragmentStaticLinkingDescriptor: (MTL4StaticLinkingDescriptor * _Null_unspecified)fragmentStaticLinkingDescriptor
{
	MTL4StaticLinkingDescriptor * _Null_unspecified value = fragmentStaticLinkingDescriptor != nil ? [fragmentStaticLinkingDescriptor copy] : [MTL4StaticLinkingDescriptor new];
	[_fragmentStaticLinkingDescriptor release];
	_fragmentStaticLinkingDescriptor = value;
}

- (void)setMeshStaticLinkingDescriptor: (MTL4StaticLinkingDescriptor * _Null_unspecified)meshStaticLinkingDescriptor
{
	MTL4StaticLinkingDescriptor * _Null_unspecified value = meshStaticLinkingDescriptor != nil ? [meshStaticLinkingDescriptor copy] : [MTL4StaticLinkingDescriptor new];
	[_meshStaticLinkingDescriptor release];
	_meshStaticLinkingDescriptor = value;
}

- (void)setObjectStaticLinkingDescriptor: (MTL4StaticLinkingDescriptor * _Null_unspecified)objectStaticLinkingDescriptor
{
	MTL4StaticLinkingDescriptor * _Null_unspecified value = objectStaticLinkingDescriptor != nil ? [objectStaticLinkingDescriptor copy] : [MTL4StaticLinkingDescriptor new];
	[_objectStaticLinkingDescriptor release];
	_objectStaticLinkingDescriptor = value;
}

- (void)reset
{
	MTL4MeshRenderPipelineDescriptor* fresh = [[[self class] new] autorelease];
	self.alphaToCoverageState = fresh.alphaToCoverageState;
	self.alphaToOneState = fresh.alphaToOneState;
	self.colorAttachmentMappingState = fresh.colorAttachmentMappingState;
	self.fragmentFunctionDescriptor = fresh.fragmentFunctionDescriptor;
	self.fragmentStaticLinkingDescriptor = fresh.fragmentStaticLinkingDescriptor;
	self.maxTotalThreadgroupsPerMeshGrid = fresh.maxTotalThreadgroupsPerMeshGrid;
	self.maxTotalThreadsPerMeshThreadgroup = fresh.maxTotalThreadsPerMeshThreadgroup;
	self.maxTotalThreadsPerObjectThreadgroup = fresh.maxTotalThreadsPerObjectThreadgroup;
	self.maxVertexAmplificationCount = fresh.maxVertexAmplificationCount;
	self.meshFunctionDescriptor = fresh.meshFunctionDescriptor;
	self.meshStaticLinkingDescriptor = fresh.meshStaticLinkingDescriptor;
	self.meshThreadgroupSizeIsMultipleOfThreadExecutionWidth = fresh.meshThreadgroupSizeIsMultipleOfThreadExecutionWidth;
	self.objectFunctionDescriptor = fresh.objectFunctionDescriptor;
	self.objectStaticLinkingDescriptor = fresh.objectStaticLinkingDescriptor;
	self.objectThreadgroupSizeIsMultipleOfThreadExecutionWidth = fresh.objectThreadgroupSizeIsMultipleOfThreadExecutionWidth;
	self.payloadMemoryLength = fresh.payloadMemoryLength;
	self.rasterSampleCount = fresh.rasterSampleCount;
	self.rasterizationEnabled = fresh.rasterizationEnabled;
	self.requiredThreadsPerMeshThreadgroup = fresh.requiredThreadsPerMeshThreadgroup;
	self.requiredThreadsPerObjectThreadgroup = fresh.requiredThreadsPerObjectThreadgroup;
	self.supportFragmentBinaryLinking = fresh.supportFragmentBinaryLinking;
	self.supportIndirectCommandBuffers = fresh.supportIndirectCommandBuffers;
	self.supportMeshBinaryLinking = fresh.supportMeshBinaryLinking;
	self.supportObjectBinaryLinking = fresh.supportObjectBinaryLinking;
	self.label = fresh.label;
	self.options = fresh.options;
}

@end

@implementation MTL4PipelineDataSetSerializerDescriptor

@synthesize configuration = _configuration;

- (id)copyWithZone: (NSZone*)zone
{
	MTL4PipelineDataSetSerializerDescriptor* copy = [[[self class] allocWithZone: zone] init];
	copy.configuration = _configuration;
	return copy;
}

@end

@implementation MTL4PipelineOptions

@synthesize shaderReflection = _shaderReflection;
@synthesize shaderValidation = _shaderValidation;

- (id)copyWithZone: (NSZone*)zone
{
	MTL4PipelineOptions* copy = [[[self class] allocWithZone: zone] init];
	copy.shaderReflection = _shaderReflection;
	copy.shaderValidation = _shaderValidation;
	return copy;
}

@end

@implementation MTL4PipelineStageDynamicLinkingDescriptor

@synthesize binaryLinkedFunctions = _binaryLinkedFunctions;
@synthesize maxCallStackDepth = _maxCallStackDepth;
@synthesize preloadedLibraries = _preloadedLibraries;

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_maxCallStackDepth = 1;
	}
	return self;
}

- (void)dealloc
{
	[_binaryLinkedFunctions release];
	[_preloadedLibraries release];
	[super dealloc];
}

- (id)copyWithZone: (NSZone*)zone
{
	MTL4PipelineStageDynamicLinkingDescriptor* copy = [[[self class] allocWithZone: zone] init];
	copy.binaryLinkedFunctions = _binaryLinkedFunctions;
	copy.maxCallStackDepth = _maxCallStackDepth;
	copy.preloadedLibraries = _preloadedLibraries;
	return copy;
}

@end

@implementation MTL4PrimitiveAccelerationStructureDescriptor

@synthesize geometryDescriptors = _geometryDescriptors;
@synthesize motionEndBorderMode = _motionEndBorderMode;
@synthesize motionEndTime = _motionEndTime;
@synthesize motionKeyframeCount = _motionKeyframeCount;
@synthesize motionStartBorderMode = _motionStartBorderMode;
@synthesize motionStartTime = _motionStartTime;

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_motionEndTime = 1;
		_motionKeyframeCount = 1;
	}
	return self;
}

- (void)dealloc
{
	[_geometryDescriptors release];
	[super dealloc];
}

@end

@implementation MTL4RenderPipelineBinaryFunctionsDescriptor

@synthesize fragmentAdditionalBinaryFunctions = _fragmentAdditionalBinaryFunctions;
@synthesize meshAdditionalBinaryFunctions = _meshAdditionalBinaryFunctions;
@synthesize objectAdditionalBinaryFunctions = _objectAdditionalBinaryFunctions;
@synthesize tileAdditionalBinaryFunctions = _tileAdditionalBinaryFunctions;
@synthesize vertexAdditionalBinaryFunctions = _vertexAdditionalBinaryFunctions;

- (void)dealloc
{
	[_fragmentAdditionalBinaryFunctions release];
	[_meshAdditionalBinaryFunctions release];
	[_objectAdditionalBinaryFunctions release];
	[_tileAdditionalBinaryFunctions release];
	[_vertexAdditionalBinaryFunctions release];
	[super dealloc];
}

- (id)copyWithZone: (NSZone*)zone
{
	MTL4RenderPipelineBinaryFunctionsDescriptor* copy = [[[self class] allocWithZone: zone] init];
	copy.fragmentAdditionalBinaryFunctions = _fragmentAdditionalBinaryFunctions;
	copy.meshAdditionalBinaryFunctions = _meshAdditionalBinaryFunctions;
	copy.objectAdditionalBinaryFunctions = _objectAdditionalBinaryFunctions;
	copy.tileAdditionalBinaryFunctions = _tileAdditionalBinaryFunctions;
	copy.vertexAdditionalBinaryFunctions = _vertexAdditionalBinaryFunctions;
	return copy;
}

- (void)reset
{
	MTL4RenderPipelineBinaryFunctionsDescriptor* fresh = [[[self class] new] autorelease];
	self.fragmentAdditionalBinaryFunctions = fresh.fragmentAdditionalBinaryFunctions;
	self.meshAdditionalBinaryFunctions = fresh.meshAdditionalBinaryFunctions;
	self.objectAdditionalBinaryFunctions = fresh.objectAdditionalBinaryFunctions;
	self.tileAdditionalBinaryFunctions = fresh.tileAdditionalBinaryFunctions;
	self.vertexAdditionalBinaryFunctions = fresh.vertexAdditionalBinaryFunctions;
}

@end

@implementation MTL4RenderPipelineColorAttachmentDescriptor

@synthesize alphaBlendOperation = _alphaBlendOperation;
@synthesize blendingState = _blendingState;
@synthesize destinationAlphaBlendFactor = _destinationAlphaBlendFactor;
@synthesize destinationRGBBlendFactor = _destinationRGBBlendFactor;
@synthesize pixelFormat = _pixelFormat;
@synthesize rgbBlendOperation = _rgbBlendOperation;
@synthesize sourceAlphaBlendFactor = _sourceAlphaBlendFactor;
@synthesize sourceRGBBlendFactor = _sourceRGBBlendFactor;
@synthesize writeMask = _writeMask;

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_sourceAlphaBlendFactor = static_cast<MTLBlendFactor>(1);
		_sourceRGBBlendFactor = static_cast<MTLBlendFactor>(1);
		_writeMask = static_cast<MTLColorWriteMask>(15);
	}
	return self;
}

- (id)copyWithZone: (NSZone*)zone
{
	MTL4RenderPipelineColorAttachmentDescriptor* copy = [[[self class] allocWithZone: zone] init];
	copy.alphaBlendOperation = _alphaBlendOperation;
	copy.blendingState = _blendingState;
	copy.destinationAlphaBlendFactor = _destinationAlphaBlendFactor;
	copy.destinationRGBBlendFactor = _destinationRGBBlendFactor;
	copy.pixelFormat = _pixelFormat;
	copy.rgbBlendOperation = _rgbBlendOperation;
	copy.sourceAlphaBlendFactor = _sourceAlphaBlendFactor;
	copy.sourceRGBBlendFactor = _sourceRGBBlendFactor;
	copy.writeMask = _writeMask;
	return copy;
}

- (void)reset
{
	MTL4RenderPipelineColorAttachmentDescriptor* fresh = [[[self class] new] autorelease];
	self.alphaBlendOperation = fresh.alphaBlendOperation;
	self.blendingState = fresh.blendingState;
	self.destinationAlphaBlendFactor = fresh.destinationAlphaBlendFactor;
	self.destinationRGBBlendFactor = fresh.destinationRGBBlendFactor;
	self.pixelFormat = fresh.pixelFormat;
	self.rgbBlendOperation = fresh.rgbBlendOperation;
	self.sourceAlphaBlendFactor = fresh.sourceAlphaBlendFactor;
	self.sourceRGBBlendFactor = fresh.sourceRGBBlendFactor;
	self.writeMask = fresh.writeMask;
}

@end

@implementation MTL4RenderPipelineColorAttachmentDescriptorArray {
	NSMutableDictionary* _objects;
}


- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_objects = [NSMutableDictionary new];
	}
	return self;
}

- (void)dealloc
{
	[_objects release];
	[super dealloc];
}

- (MTL4RenderPipelineColorAttachmentDescriptor*)objectAtIndexedSubscript: (NSUInteger)index
{
	MTL4RenderPipelineColorAttachmentDescriptor* object = [_objects objectForKey: @(index)];
	if (object == nil) {
		object = [[MTL4RenderPipelineColorAttachmentDescriptor new] autorelease];
		[_objects setObject: object forKey: @(index)];
	}
	return object;
}

- (void)setObject: (MTL4RenderPipelineColorAttachmentDescriptor*)object atIndexedSubscript: (NSUInteger)index
{
	if (object == nil) {
		[_objects removeObjectForKey: @(index)];
	} else {
		[_objects setObject: [[object copy] autorelease] forKey: @(index)];
	}
}

- (id)copyWithZone: (NSZone*)zone
{
	MTL4RenderPipelineColorAttachmentDescriptorArray* copy = [[[self class] allocWithZone: zone] init];
	for (NSNumber* index in _objects) {
		[copy setObject: [_objects objectForKey: index] atIndexedSubscript: index.unsignedIntegerValue];
	}
	return copy;
}

- (void)reset
{
	[_objects removeAllObjects];
}

@end

@implementation MTL4RenderPipelineDescriptor

@synthesize alphaToCoverageState = _alphaToCoverageState;
@synthesize alphaToOneState = _alphaToOneState;
@synthesize colorAttachmentMappingState = _colorAttachmentMappingState;
@synthesize colorAttachments = _colorAttachments;
@synthesize fragmentFunctionDescriptor = _fragmentFunctionDescriptor;
@synthesize fragmentStaticLinkingDescriptor = _fragmentStaticLinkingDescriptor;
@synthesize inputPrimitiveTopology = _inputPrimitiveTopology;
@synthesize maxVertexAmplificationCount = _maxVertexAmplificationCount;
@synthesize rasterSampleCount = _rasterSampleCount;
@synthesize rasterizationEnabled = _rasterizationEnabled;
@synthesize supportFragmentBinaryLinking = _supportFragmentBinaryLinking;
@synthesize supportIndirectCommandBuffers = _supportIndirectCommandBuffers;
@synthesize supportVertexBinaryLinking = _supportVertexBinaryLinking;
@synthesize vertexDescriptor = _vertexDescriptor;
@synthesize vertexFunctionDescriptor = _vertexFunctionDescriptor;
@synthesize vertexStaticLinkingDescriptor = _vertexStaticLinkingDescriptor;

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_colorAttachments = [MTL4RenderPipelineColorAttachmentDescriptorArray new];
		_fragmentStaticLinkingDescriptor = [MTL4StaticLinkingDescriptor new];
		_maxVertexAmplificationCount = 1;
		_rasterSampleCount = 1;
		_rasterizationEnabled = YES;
		_vertexDescriptor = [MTLVertexDescriptor new];
		_vertexStaticLinkingDescriptor = [MTL4StaticLinkingDescriptor new];
	}
	return self;
}

- (void)dealloc
{
	[_colorAttachments release];
	[_fragmentFunctionDescriptor release];
	[_fragmentStaticLinkingDescriptor release];
	[_vertexDescriptor release];
	[_vertexFunctionDescriptor release];
	[_vertexStaticLinkingDescriptor release];
	[super dealloc];
}

- (void)setFragmentStaticLinkingDescriptor: (MTL4StaticLinkingDescriptor * _Null_unspecified)fragmentStaticLinkingDescriptor
{
	MTL4StaticLinkingDescriptor * _Null_unspecified value = fragmentStaticLinkingDescriptor != nil ? [fragmentStaticLinkingDescriptor copy] : [MTL4StaticLinkingDescriptor new];
	[_fragmentStaticLinkingDescriptor release];
	_fragmentStaticLinkingDescriptor = value;
}

- (void)setVertexDescriptor: (MTLVertexDescriptor * _Nullable)vertexDescriptor
{
	MTLVertexDescriptor * value = vertexDescriptor != nil ? [vertexDescriptor copy] : [MTLVertexDescriptor new];
	[_vertexDescriptor release];
	_vertexDescriptor = value;
}

- (void)setVertexStaticLinkingDescriptor: (MTL4StaticLinkingDescriptor * _Null_unspecified)vertexStaticLinkingDescriptor
{
	MTL4StaticLinkingDescriptor * _Null_unspecified value = vertexStaticLinkingDescriptor != nil ? [vertexStaticLinkingDescriptor copy] : [MTL4StaticLinkingDescriptor new];
	[_vertexStaticLinkingDescriptor release];
	_vertexStaticLinkingDescriptor = value;
}

- (void)reset
{
	MTL4RenderPipelineDescriptor* fresh = [[[self class] new] autorelease];
	self.alphaToCoverageState = fresh.alphaToCoverageState;
	self.alphaToOneState = fresh.alphaToOneState;
	self.colorAttachmentMappingState = fresh.colorAttachmentMappingState;
	self.fragmentFunctionDescriptor = fresh.fragmentFunctionDescriptor;
	self.fragmentStaticLinkingDescriptor = fresh.fragmentStaticLinkingDescriptor;
	self.inputPrimitiveTopology = fresh.inputPrimitiveTopology;
	self.maxVertexAmplificationCount = fresh.maxVertexAmplificationCount;
	self.rasterSampleCount = fresh.rasterSampleCount;
	self.rasterizationEnabled = fresh.rasterizationEnabled;
	self.supportFragmentBinaryLinking = fresh.supportFragmentBinaryLinking;
	self.supportIndirectCommandBuffers = fresh.supportIndirectCommandBuffers;
	self.supportVertexBinaryLinking = fresh.supportVertexBinaryLinking;
	self.vertexDescriptor = fresh.vertexDescriptor;
	self.vertexFunctionDescriptor = fresh.vertexFunctionDescriptor;
	self.vertexStaticLinkingDescriptor = fresh.vertexStaticLinkingDescriptor;
	self.label = fresh.label;
	self.options = fresh.options;
}

@end

@implementation MTL4RenderPipelineDynamicLinkingDescriptor

@synthesize fragmentLinkingDescriptor = _fragmentLinkingDescriptor;
@synthesize meshLinkingDescriptor = _meshLinkingDescriptor;
@synthesize objectLinkingDescriptor = _objectLinkingDescriptor;
@synthesize tileLinkingDescriptor = _tileLinkingDescriptor;
@synthesize vertexLinkingDescriptor = _vertexLinkingDescriptor;

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_fragmentLinkingDescriptor = [MTL4PipelineStageDynamicLinkingDescriptor new];
		_meshLinkingDescriptor = [MTL4PipelineStageDynamicLinkingDescriptor new];
		_objectLinkingDescriptor = [MTL4PipelineStageDynamicLinkingDescriptor new];
		_tileLinkingDescriptor = [MTL4PipelineStageDynamicLinkingDescriptor new];
		_vertexLinkingDescriptor = [MTL4PipelineStageDynamicLinkingDescriptor new];
	}
	return self;
}

- (void)dealloc
{
	[_fragmentLinkingDescriptor release];
	[_meshLinkingDescriptor release];
	[_objectLinkingDescriptor release];
	[_tileLinkingDescriptor release];
	[_vertexLinkingDescriptor release];
	[super dealloc];
}

- (id)copyWithZone: (NSZone*)zone
{
	MTL4RenderPipelineDynamicLinkingDescriptor* copy = [[[self class] allocWithZone: zone] init];
	[copy->_fragmentLinkingDescriptor release];
	copy->_fragmentLinkingDescriptor = [_fragmentLinkingDescriptor copy];
	[copy->_meshLinkingDescriptor release];
	copy->_meshLinkingDescriptor = [_meshLinkingDescriptor copy];
	[copy->_objectLinkingDescriptor release];
	copy->_objectLinkingDescriptor = [_objectLinkingDescriptor copy];
	[copy->_tileLinkingDescriptor release];
	copy->_tileLinkingDescriptor = [_tileLinkingDescriptor copy];
	[copy->_vertexLinkingDescriptor release];
	copy->_vertexLinkingDescriptor = [_vertexLinkingDescriptor copy];
	return copy;
}

@end

@implementation MTL4SpecializedFunctionDescriptor

@synthesize constantValues = _constantValues;
@synthesize functionDescriptor = _functionDescriptor;
@synthesize specializedName = _specializedName;

- (void)dealloc
{
	[_constantValues release];
	[_functionDescriptor release];
	[_specializedName release];
	[super dealloc];
}

@end

@implementation MTL4StaticLinkingDescriptor

@synthesize functionDescriptors = _functionDescriptors;
@synthesize groups = _groups;
@synthesize privateFunctionDescriptors = _privateFunctionDescriptors;

- (void)dealloc
{
	[_functionDescriptors release];
	[_groups release];
	[_privateFunctionDescriptors release];
	[super dealloc];
}

- (id)copyWithZone: (NSZone*)zone
{
	MTL4StaticLinkingDescriptor* copy = [[[self class] allocWithZone: zone] init];
	copy.functionDescriptors = _functionDescriptors;
	copy.groups = _groups;
	copy.privateFunctionDescriptors = _privateFunctionDescriptors;
	return copy;
}

@end

@implementation MTL4StitchedFunctionDescriptor

@synthesize functionDescriptors = _functionDescriptors;
@synthesize functionGraph = _functionGraph;

- (void)dealloc
{
	[_functionDescriptors release];
	[_functionGraph release];
	[super dealloc];
}

@end

@implementation MTL4TileRenderPipelineDescriptor

@synthesize colorAttachments = _colorAttachments;
@synthesize maxTotalThreadsPerThreadgroup = _maxTotalThreadsPerThreadgroup;
@synthesize rasterSampleCount = _rasterSampleCount;
@synthesize requiredThreadsPerThreadgroup = _requiredThreadsPerThreadgroup;
@synthesize staticLinkingDescriptor = _staticLinkingDescriptor;
@synthesize supportBinaryLinking = _supportBinaryLinking;
@synthesize threadgroupSizeMatchesTileSize = _threadgroupSizeMatchesTileSize;
@synthesize tileFunctionDescriptor = _tileFunctionDescriptor;

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_colorAttachments = [MTLTileRenderPipelineColorAttachmentDescriptorArray new];
		_rasterSampleCount = 1;
		_staticLinkingDescriptor = [MTL4StaticLinkingDescriptor new];
	}
	return self;
}

- (void)dealloc
{
	[_colorAttachments release];
	[_staticLinkingDescriptor release];
	[_tileFunctionDescriptor release];
	[super dealloc];
}

- (void)setStaticLinkingDescriptor: (MTL4StaticLinkingDescriptor * _Null_unspecified)staticLinkingDescriptor
{
	MTL4StaticLinkingDescriptor * _Null_unspecified value = staticLinkingDescriptor != nil ? [staticLinkingDescriptor copy] : [MTL4StaticLinkingDescriptor new];
	[_staticLinkingDescriptor release];
	_staticLinkingDescriptor = value;
}

- (void)reset
{
	MTL4TileRenderPipelineDescriptor* fresh = [[[self class] new] autorelease];
	self.maxTotalThreadsPerThreadgroup = fresh.maxTotalThreadsPerThreadgroup;
	self.rasterSampleCount = fresh.rasterSampleCount;
	self.requiredThreadsPerThreadgroup = fresh.requiredThreadsPerThreadgroup;
	self.staticLinkingDescriptor = fresh.staticLinkingDescriptor;
	self.supportBinaryLinking = fresh.supportBinaryLinking;
	self.threadgroupSizeMatchesTileSize = fresh.threadgroupSizeMatchesTileSize;
	self.tileFunctionDescriptor = fresh.tileFunctionDescriptor;
	self.label = fresh.label;
	self.options = fresh.options;
}

@end

#endif // __LP64__
