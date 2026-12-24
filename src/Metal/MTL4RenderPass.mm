// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTL4RenderPass.h>
#import <Metal/MTLBuffer.h>
#import <Metal/stubs.h>
#include <stdlib.h>
#include <string.h>

@implementation MTL4RenderPassDescriptor

#if DARLING_METAL_ENABLED

{
	MTLSamplePosition* _samplePositions;
	NSUInteger _sampleCount;
}

@synthesize colorAttachments = _colorAttachments;
@synthesize depthAttachment = _depthAttachment;
@synthesize stencilAttachment = _stencilAttachment;
@synthesize renderTargetArrayLength = _renderTargetArrayLength;
@synthesize renderTargetWidth = _renderTargetWidth;
@synthesize renderTargetHeight = _renderTargetHeight;
@synthesize imageblockSampleLength = _imageblockSampleLength;
@synthesize threadgroupMemoryLength = _threadgroupMemoryLength;
@synthesize tileWidth = _tileWidth;
@synthesize tileHeight = _tileHeight;
@synthesize defaultRasterSampleCount = _defaultRasterSampleCount;
@synthesize supportColorAttachmentMapping = _supportColorAttachmentMapping;
@synthesize visibilityResultType = _visibilityResultType;
@synthesize visibilityResultBuffer = _visibilityResultBuffer;
@synthesize rasterizationRateMap = _rasterizationRateMap;

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_colorAttachments = [MTLRenderPassColorAttachmentDescriptorArray new];
	}
	return self;
}

- (void)dealloc
{
	[_colorAttachments release];
	[_depthAttachment release];
	[_stencilAttachment release];
	[(id)_visibilityResultBuffer release];
	[(id)_rasterizationRateMap release];
	free(_samplePositions);
	[super dealloc];
}

// The depth and stencil descriptors always exist; setting nil brings back a default one.
- (MTLRenderPassDepthAttachmentDescriptor*)depthAttachment
{
	if (_depthAttachment == nil) {
		_depthAttachment = [MTLRenderPassDepthAttachmentDescriptor new];
	}
	return _depthAttachment;
}

- (MTLRenderPassStencilAttachmentDescriptor*)stencilAttachment
{
	if (_stencilAttachment == nil) {
		_stencilAttachment = [MTLRenderPassStencilAttachmentDescriptor new];
	}
	return _stencilAttachment;
}

- (void)setSamplePositions: (const MTLSamplePosition*)positions
                     count: (NSUInteger)count
{
	MTLSamplePosition* copied = NULL;
	if (count > 0) {
		// GUESS: whether the count is a sample count the device supports is checked at encoding, not here
		copied = static_cast<MTLSamplePosition*>(calloc(count, sizeof(*copied)));
		if (positions == NULL || copied == NULL) {
			free(copied);
			[NSException raise: NSInvalidArgumentException format: @"Invalid sample positions"];
		}
		memcpy(copied, positions, count * sizeof(*copied));
	}
	free(_samplePositions);
	_samplePositions = copied;
	_sampleCount = count;
}

- (NSUInteger)getSamplePositions: (MTLSamplePosition*)positions
                           count: (NSUInteger)count
{
	if (positions != NULL && _sampleCount > 0 && count >= _sampleCount) {
		memcpy(positions, _samplePositions, _sampleCount * sizeof(*positions));
	}
	return _sampleCount;
}

- (id)copyWithZone: (NSZone*)zone
{
	MTL4RenderPassDescriptor* copy = [[MTL4RenderPassDescriptor allocWithZone: zone] init];
	[copy->_colorAttachments release];
	copy->_colorAttachments = [_colorAttachments copy];
	copy.depthAttachment = _depthAttachment;
	copy.stencilAttachment = _stencilAttachment;
	copy.renderTargetArrayLength = _renderTargetArrayLength;
	copy.renderTargetWidth = _renderTargetWidth;
	copy.renderTargetHeight = _renderTargetHeight;
	copy.imageblockSampleLength = _imageblockSampleLength;
	copy.threadgroupMemoryLength = _threadgroupMemoryLength;
	copy.tileWidth = _tileWidth;
	copy.tileHeight = _tileHeight;
	copy.defaultRasterSampleCount = _defaultRasterSampleCount;
	copy.supportColorAttachmentMapping = _supportColorAttachmentMapping;
	copy.visibilityResultType = _visibilityResultType;
	copy.visibilityResultBuffer = _visibilityResultBuffer;
	copy.rasterizationRateMap = _rasterizationRateMap;
	[copy setSamplePositions: _samplePositions count: _sampleCount];
	return copy;
}

#else

@dynamic colorAttachments;
@dynamic depthAttachment;
@dynamic stencilAttachment;
@dynamic renderTargetArrayLength;
@dynamic renderTargetWidth;
@dynamic renderTargetHeight;
@dynamic imageblockSampleLength;
@dynamic threadgroupMemoryLength;
@dynamic tileWidth;
@dynamic tileHeight;
@dynamic defaultRasterSampleCount;
@dynamic supportColorAttachmentMapping;
@dynamic visibilityResultType;
@dynamic visibilityResultBuffer;
@dynamic rasterizationRateMap;

MTL_UNSUPPORTED_CLASS

#endif

@end
