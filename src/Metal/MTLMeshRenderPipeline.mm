// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLLinkedFunctions.h>
#import <Metal/MTLRenderPipeline.h>
#import <Metal/MTLRenderPipelineInternal.h>
#import <Metal/MTLLibraryInternal.h>
#import <Metal/MTLPipelineInternal.h>
#import <Metal/stubs.h>

#include <stdexcept>

@implementation MTLMeshRenderPipelineDescriptor

#if DARLING_METAL_ENABLED

@synthesize binaryArchives = _binaryArchives;
@synthesize fragmentLinkedFunctions = _fragmentLinkedFunctions;
@synthesize meshLinkedFunctions = _meshLinkedFunctions;
@synthesize objectLinkedFunctions = _objectLinkedFunctions;
@synthesize requiredThreadsPerMeshThreadgroup = _requiredThreadsPerMeshThreadgroup;
@synthesize requiredThreadsPerObjectThreadgroup = _requiredThreadsPerObjectThreadgroup;
@synthesize shaderValidation = _shaderValidation;
@synthesize supportIndirectCommandBuffers = _supportIndirectCommandBuffers;
@synthesize label = _label;
@synthesize objectFunction = _objectFunction;
@synthesize meshFunction = _meshFunction;
@synthesize fragmentFunction = _fragmentFunction;
@synthesize maxTotalThreadsPerObjectThreadgroup = _maxTotalThreadsPerObjectThreadgroup;
@synthesize maxTotalThreadsPerMeshThreadgroup = _maxTotalThreadsPerMeshThreadgroup;
@synthesize objectThreadgroupSizeIsMultipleOfThreadExecutionWidth = _objectSizeIsMultiple;
@synthesize meshThreadgroupSizeIsMultipleOfThreadExecutionWidth = _meshSizeIsMultiple;
@synthesize payloadMemoryLength = _payloadMemoryLength;
@synthesize maxTotalThreadgroupsPerMeshGrid = _maxTotalThreadgroupsPerMeshGrid;
@synthesize objectBuffers = _objectBuffers;
@synthesize meshBuffers = _meshBuffers;
@synthesize fragmentBuffers = _fragmentBuffers;
@synthesize colorAttachments = _colorAttachments;
@synthesize depthAttachmentPixelFormat = _depthAttachmentPixelFormat;
@synthesize stencilAttachmentPixelFormat = _stencilAttachmentPixelFormat;
@synthesize rasterSampleCount = _rasterSampleCount;
@synthesize alphaToCoverageEnabled = _alphaToCoverageEnabled;
@synthesize alphaToOneEnabled = _alphaToOneEnabled;
@synthesize rasterizationEnabled = _rasterizationEnabled;
@synthesize maxVertexAmplificationCount = _maxVertexAmplificationCount;

- (void)_setDefaults
{
	_objectBuffers = [MTLPipelineBufferDescriptorArray new];
	_meshBuffers = [MTLPipelineBufferDescriptorArray new];
	_fragmentBuffers = [MTLPipelineBufferDescriptorArray new];
	_colorAttachments = [MTLRenderPipelineColorAttachmentDescriptorArray new];
	_rasterSampleCount = 1;
	_rasterizationEnabled = YES;
	_maxVertexAmplificationCount = 1;
	_fragmentLinkedFunctions = [MTLLinkedFunctions new];
	_meshLinkedFunctions = [MTLLinkedFunctions new];
	_objectLinkedFunctions = [MTLLinkedFunctions new];
}

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		[self _setDefaults];
	}
	return self;
}

- (void)_releaseValues
{
	[_label release];
	[_objectFunction release];
	[_meshFunction release];
	[_fragmentFunction release];
	[_objectBuffers release];
	[_meshBuffers release];
	[_fragmentBuffers release];
	[_colorAttachments release];
	[_binaryArchives release];
	[_fragmentLinkedFunctions release];
	[_meshLinkedFunctions release];
	[_objectLinkedFunctions release];
}

- (void)dealloc
{
	[self _releaseValues];
	[super dealloc];
}

- (void)setObjectLinkedFunctions: (MTLLinkedFunctions*)linkedFunctions
{
	MTLLinkedFunctions* value = linkedFunctions != nil ? [linkedFunctions copy] : [MTLLinkedFunctions new];
	[_objectLinkedFunctions release];
	_objectLinkedFunctions = value;
}

- (void)setMeshLinkedFunctions: (MTLLinkedFunctions*)linkedFunctions
{
	MTLLinkedFunctions* value = linkedFunctions != nil ? [linkedFunctions copy] : [MTLLinkedFunctions new];
	[_meshLinkedFunctions release];
	_meshLinkedFunctions = value;
}

- (void)setFragmentLinkedFunctions: (MTLLinkedFunctions*)linkedFunctions
{
	MTLLinkedFunctions* value = linkedFunctions != nil ? [linkedFunctions copy] : [MTLLinkedFunctions new];
	[_fragmentLinkedFunctions release];
	_fragmentLinkedFunctions = value;
}

- (void)reset
{
	[self _releaseValues];
	_label = nil;
	_objectFunction = nil;
	_meshFunction = nil;
	_fragmentFunction = nil;
	_maxTotalThreadsPerObjectThreadgroup = 0;
	_maxTotalThreadsPerMeshThreadgroup = 0;
	_objectSizeIsMultiple = NO;
	_meshSizeIsMultiple = NO;
	_payloadMemoryLength = 0;
	_maxTotalThreadgroupsPerMeshGrid = 0;
	_depthAttachmentPixelFormat = MTLPixelFormatInvalid;
	_stencilAttachmentPixelFormat = MTLPixelFormatInvalid;
	_alphaToCoverageEnabled = NO;
	_alphaToOneEnabled = NO;
	_binaryArchives = nil;
	_requiredThreadsPerMeshThreadgroup = MTLSizeMake(0, 0, 0);
	_requiredThreadsPerObjectThreadgroup = MTLSizeMake(0, 0, 0);
	_shaderValidation = MTLShaderValidationDefault;
	_supportIndirectCommandBuffers = NO;
	[self _setDefaults];
}

- (instancetype)copyWithZone: (NSZone*)zone
{
	MTLMeshRenderPipelineDescriptor* copy = [[MTLMeshRenderPipelineDescriptor allocWithZone: zone] init];

	copy.label = _label;
	copy.objectFunction = _objectFunction;
	copy.meshFunction = _meshFunction;
	copy.fragmentFunction = _fragmentFunction;
	copy.maxTotalThreadsPerObjectThreadgroup = _maxTotalThreadsPerObjectThreadgroup;
	copy.maxTotalThreadsPerMeshThreadgroup = _maxTotalThreadsPerMeshThreadgroup;
	copy.objectThreadgroupSizeIsMultipleOfThreadExecutionWidth = _objectSizeIsMultiple;
	copy.meshThreadgroupSizeIsMultipleOfThreadExecutionWidth = _meshSizeIsMultiple;
	copy.payloadMemoryLength = _payloadMemoryLength;
	copy.maxTotalThreadgroupsPerMeshGrid = _maxTotalThreadgroupsPerMeshGrid;
	[copy->_objectBuffers release];
	copy->_objectBuffers = [_objectBuffers copy];
	[copy->_meshBuffers release];
	copy->_meshBuffers = [_meshBuffers copy];
	[copy->_fragmentBuffers release];
	copy->_fragmentBuffers = [_fragmentBuffers copy];
	[copy->_colorAttachments release];
	copy->_colorAttachments = [_colorAttachments copy];
	copy.depthAttachmentPixelFormat = _depthAttachmentPixelFormat;
	copy.stencilAttachmentPixelFormat = _stencilAttachmentPixelFormat;
	copy.rasterSampleCount = _rasterSampleCount;
	copy.alphaToCoverageEnabled = _alphaToCoverageEnabled;
	copy.alphaToOneEnabled = _alphaToOneEnabled;
	copy.rasterizationEnabled = _rasterizationEnabled;
	copy.maxVertexAmplificationCount = _maxVertexAmplificationCount;
	copy.binaryArchives = _binaryArchives;
	copy.fragmentLinkedFunctions = _fragmentLinkedFunctions;
	copy.meshLinkedFunctions = _meshLinkedFunctions;
	copy.objectLinkedFunctions = _objectLinkedFunctions;
	copy.requiredThreadsPerMeshThreadgroup = _requiredThreadsPerMeshThreadgroup;
	copy.requiredThreadsPerObjectThreadgroup = _requiredThreadsPerObjectThreadgroup;
	copy.shaderValidation = _shaderValidation;
	copy.supportIndirectCommandBuffers = _supportIndirectCommandBuffers;

	return copy;
}

#else

MTL_UNSUPPORTED_CLASS

#endif

@end

@implementation MTLMeshRenderPipelineDescriptor (Internal)

#if DARLING_METAL_ENABLED

- (Indium::MeshRenderPipelineDescriptor)asIndiumDescriptor
{
	for (MTLLinkedFunctions* linked: { _objectLinkedFunctions, _meshLinkedFunctions, _fragmentLinkedFunctions }) {
		if (linked.functions.count || linked.privateFunctions.count || linked.groups.count || linked.binaryFunctions.count) {
			throw std::invalid_argument("Mesh render pipelines with explicit linked functions are not supported");
		}
	}
	return {
		((MTLFunctionInternal*)_objectFunction).function,
		((MTLFunctionInternal*)_meshFunction).function,
		((MTLFunctionInternal*)_fragmentFunction).function,
		_maxTotalThreadsPerObjectThreadgroup,
		_maxTotalThreadsPerMeshThreadgroup,
		static_cast<bool>(_objectSizeIsMultiple),
		static_cast<bool>(_meshSizeIsMultiple),
		_payloadMemoryLength,
		_maxTotalThreadgroupsPerMeshGrid,
		[_objectBuffers asIndiumDescriptors],
		[_meshBuffers asIndiumDescriptors],
		[_fragmentBuffers asIndiumDescriptors],
		[_colorAttachments asContiguousIndiumDescriptors],
		static_cast<Indium::PixelFormat>(_depthAttachmentPixelFormat),
		static_cast<Indium::PixelFormat>(_stencilAttachmentPixelFormat),
		_rasterSampleCount,
		static_cast<bool>(_alphaToCoverageEnabled),
		static_cast<bool>(_alphaToOneEnabled),
		static_cast<bool>(_rasterizationEnabled),
		_maxVertexAmplificationCount,
		static_cast<bool>(_supportIndirectCommandBuffers),
		Indium::Size { _requiredThreadsPerObjectThreadgroup.width, _requiredThreadsPerObjectThreadgroup.height, _requiredThreadsPerObjectThreadgroup.depth },
		Indium::Size { _requiredThreadsPerMeshThreadgroup.width, _requiredThreadsPerMeshThreadgroup.height, _requiredThreadsPerMeshThreadgroup.depth },
	};
}

#endif

@end
