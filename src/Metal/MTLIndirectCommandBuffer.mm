// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLIndirectCommandBuffer.h>

@implementation MTLIndirectCommandBufferDescriptor

@synthesize inheritCullMode = _inheritCullMode;
@synthesize inheritDepthBias = _inheritDepthBias;
@synthesize inheritDepthClipMode = _inheritDepthClipMode;
@synthesize inheritDepthStencilState = _inheritDepthStencilState;
@synthesize inheritFrontFacingWinding = _inheritFrontFacingWinding;
@synthesize inheritTriangleFillMode = _inheritTriangleFillMode;
@synthesize maxKernelThreadgroupMemoryBindCount = _maxKernelThreadgroupMemoryBindCount;
@synthesize maxMeshBufferBindCount = _maxMeshBufferBindCount;
@synthesize maxObjectBufferBindCount = _maxObjectBufferBindCount;
@synthesize maxObjectThreadgroupMemoryBindCount = _maxObjectThreadgroupMemoryBindCount;
@synthesize supportColorAttachmentMapping = _supportColorAttachmentMapping;
@synthesize supportRayTracing = _supportRayTracing;
@synthesize inheritPipelineState = _inheritPipelineState;
@synthesize inheritBuffers = _inheritBuffers;
@synthesize supportDynamicAttributeStride = _supportDynamicAttributeStride;
@synthesize maxVertexBufferBindCount = _maxVertexBufferBindCount;
@synthesize maxFragmentBufferBindCount = _maxFragmentBufferBindCount;
@synthesize maxKernelBufferBindCount = _maxKernelBufferBindCount;
@synthesize commandTypes = _commandTypes;

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_inheritCullMode = YES;
		_inheritDepthBias = YES;
		_inheritDepthClipMode = YES;
		_inheritDepthStencilState = YES;
		_inheritFrontFacingWinding = YES;
		_inheritTriangleFillMode = YES;
		_maxKernelThreadgroupMemoryBindCount = 31;
	}
	return self;
}

- (id)copyWithZone: (NSZone*)zone
{
	MTLIndirectCommandBufferDescriptor* copy =
		[[MTLIndirectCommandBufferDescriptor allocWithZone: zone] init];

	copy.inheritPipelineState = _inheritPipelineState;
	copy.inheritBuffers = _inheritBuffers;
	copy.supportDynamicAttributeStride = _supportDynamicAttributeStride;
	copy.maxVertexBufferBindCount = _maxVertexBufferBindCount;
	copy.maxFragmentBufferBindCount = _maxFragmentBufferBindCount;
	copy.maxKernelBufferBindCount = _maxKernelBufferBindCount;
	copy.commandTypes = _commandTypes;
	copy.inheritCullMode = _inheritCullMode;
	copy.inheritDepthBias = _inheritDepthBias;
	copy.inheritDepthClipMode = _inheritDepthClipMode;
	copy.inheritDepthStencilState = _inheritDepthStencilState;
	copy.inheritFrontFacingWinding = _inheritFrontFacingWinding;
	copy.inheritTriangleFillMode = _inheritTriangleFillMode;
	copy.maxKernelThreadgroupMemoryBindCount = _maxKernelThreadgroupMemoryBindCount;
	copy.maxMeshBufferBindCount = _maxMeshBufferBindCount;
	copy.maxObjectBufferBindCount = _maxObjectBufferBindCount;
	copy.maxObjectThreadgroupMemoryBindCount = _maxObjectThreadgroupMemoryBindCount;
	copy.supportColorAttachmentMapping = _supportColorAttachmentMapping;
	copy.supportRayTracing = _supportRayTracing;

	return copy;
}

@end
