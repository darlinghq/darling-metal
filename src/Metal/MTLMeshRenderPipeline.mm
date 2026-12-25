// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLRenderPipeline.h>
#import <Metal/stubs.h>

@implementation MTLMeshRenderPipelineDescriptor

#if DARLING_METAL_ENABLED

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
}

- (void)dealloc
{
	[self _releaseValues];
	[super dealloc];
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

	return copy;
}

#else

MTL_UNSUPPORTED_CLASS

#endif

@end
