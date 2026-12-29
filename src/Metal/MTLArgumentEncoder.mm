// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLArgumentEncoderInternal.h>

#if __LP64__ && DARLING_METAL_ENABLED

#import <Metal/MTLBufferInternal.h>
#import <Metal/MTLSamplerStateInternal.h>
#import <Metal/MTLTextureInternal.h>

#include <stdexcept>
#include <vector>

// Leave the current binding in place when a write cannot be encoded.
#define ENCODE(statement) \
	try { \
		statement; \
	} catch (const std::invalid_argument&) { \
	}

@implementation MTLArgumentEncoderInternal
{
	std::shared_ptr<Indium::ArgumentEncoder> _encoder;
	id<MTLDevice> _device;
	NSString* _label;
}

@synthesize device = _device;
@synthesize label = _label;

- (instancetype)initWithEncoder: (std::shared_ptr<Indium::ArgumentEncoder>)encoder device: (id<MTLDevice>)device
{
	self = [super init];
	if (self != nil) {
		_encoder = encoder;
		_device = [device retain];
	}
	return self;
}

- (void)dealloc
{
	[_device release];
	[_label release];
	[super dealloc];
}

- (NSUInteger)encodedLength
{
	return _encoder->encodedLength();
}

- (NSUInteger)alignment
{
	return _encoder->alignment();
}

- (void)setArgumentBuffer: (id<MTLBuffer>)argumentBuffer offset: (NSUInteger)offset
{
	// A nil buffer leaves the current binding in place.
	if (argumentBuffer == nil) {
		return;
	}
	ENCODE(_encoder->setArgumentBuffer(MTLBufferGetIndium(argumentBuffer), offset));
}

- (void)setArgumentBuffer: (id<MTLBuffer>)argumentBuffer startOffset: (NSUInteger)startOffset arrayElement: (NSUInteger)arrayElement
{
	NSUInteger alignment = self.alignment;
	NSUInteger length = self.encodedLength;
	if (!alignment || length > NSUIntegerMax - (alignment - 1)) return;
	NSUInteger stride = (length + alignment - 1) / alignment * alignment;
	if (stride && arrayElement > (NSUIntegerMax - startOffset) / stride) return;
	[self setArgumentBuffer: argumentBuffer offset: startOffset + arrayElement * stride];
}

- (void)setBuffer: (id<MTLBuffer>)buffer offset: (NSUInteger)offset atIndex: (NSUInteger)index
{
	auto& resource = MTLBufferGetIndium(buffer);
	if (buffer && !resource) return;
	ENCODE(_encoder->setBuffer(resource, offset, index));
}

- (void)setBuffers: (const id<MTLBuffer>*)buffers offsets: (const NSUInteger*)offsets withRange: (NSRange)range
{
	if (!buffers || !offsets || range.length > NSUIntegerMax - range.location) return;
	for (NSUInteger i = 0; i < range.length; ++i) {
		[self setBuffer: buffers[i] offset: offsets[i] atIndex: range.location + i];
	}
}

- (void)setTexture: (id<MTLTexture>)texture atIndex: (NSUInteger)index
{
	auto& resource = MTLTextureGetIndium(texture);
	if (texture && !resource) return;
	ENCODE(_encoder->setTexture(resource, index));
}

- (void)setTextures: (const id<MTLTexture>*)textures withRange: (NSRange)range
{
	if (!textures || range.length > NSUIntegerMax - range.location) return;
	for (NSUInteger i = 0; i < range.length; ++i) {
		[self setTexture: textures[i] atIndex: range.location + i];
	}
}

- (void)setSamplerState: (id<MTLSamplerState>)sampler atIndex: (NSUInteger)index
{
	auto& resource = MTLSamplerStateGetIndium(sampler);
	if (sampler && !resource) return;
	ENCODE(_encoder->setSamplerState(resource, index));
}

- (void)setSamplerStates: (const id<MTLSamplerState>*)samplers withRange: (NSRange)range
{
	if (!samplers || range.length > NSUIntegerMax - range.location) return;
	for (NSUInteger i = 0; i < range.length; ++i) {
		[self setSamplerState: samplers[i] atIndex: range.location + i];
	}
}

- (void*)constantDataAtIndex: (NSUInteger)index
{
	void* result = NULL;
	ENCODE(result = _encoder->constantData(index));
	return result;
}

// Pipeline and indirect command buffer slots are unsupported.
- (void)setRenderPipelineState: (id<MTLRenderPipelineState>)pipeline atIndex: (NSUInteger)index
{
}

- (void)setRenderPipelineStates: (const id<MTLRenderPipelineState>*)pipelines withRange: (NSRange)range
{
}

- (void)setComputePipelineState: (id<MTLComputePipelineState>)pipeline atIndex: (NSUInteger)index
{
}

- (void)setIndirectCommandBuffer: (id<MTLIndirectCommandBuffer>)indirectCommandBuffer atIndex: (NSUInteger)index
{
}

- (void)setIndirectCommandBuffers: (const id<MTLIndirectCommandBuffer>*)buffers withRange: (NSRange)range
{
}

- (id<MTLArgumentEncoder>)newArgumentEncoderForBufferAtIndex: (NSUInteger)index
{
	ENCODE(
		auto encoder = _encoder->newArgumentEncoder(index);
		if (encoder) return [[MTLArgumentEncoderInternal alloc] initWithEncoder: encoder device: _device];
	);
	return nil;
}

@end

#endif // __LP64__ && DARLING_METAL_ENABLED
