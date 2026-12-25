// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLArgumentEncoderInternal.h>

#if __LP64__ && DARLING_METAL_ENABLED

#import <Metal/MTLBufferInternal.h>
#import <Metal/MTLSamplerStateInternal.h>
#import <Metal/MTLTextureInternal.h>

#include <stdexcept>
#include <vector>

// Misuse (an unknown index, a resource of the wrong kind, no argument buffer set) is a programming error, which
// Metal reports with an assertion; indium reports it with std::invalid_argument.
#define ENCODE(statement) \
	try { \
		statement; \
	} catch (const std::invalid_argument& exception) { \
		[NSException raise: NSInvalidArgumentException format: @"MTLArgumentEncoder: %s", exception.what()]; \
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
	// nil detaches the encoder; indium has no such state, and nothing may be set until another buffer is given
	if (argumentBuffer == nil) {
		return;
	}
	ENCODE(_encoder->setArgumentBuffer(MTLBufferGetIndium(argumentBuffer), offset));
}

- (void)setArgumentBuffer: (id<MTLBuffer>)argumentBuffer startOffset: (NSUInteger)startOffset arrayElement: (NSUInteger)arrayElement
{
	NSUInteger alignment = self.alignment;
	NSUInteger stride = (self.encodedLength + alignment - 1) / alignment * alignment;
	[self setArgumentBuffer: argumentBuffer offset: startOffset + arrayElement * stride];
}

- (void)setBuffer: (id<MTLBuffer>)buffer offset: (NSUInteger)offset atIndex: (NSUInteger)index
{
	ENCODE(_encoder->setBuffer(MTLBufferGetIndium(buffer), offset, index));
}

- (void)setBuffers: (const id<MTLBuffer>*)buffers offsets: (const NSUInteger*)offsets withRange: (NSRange)range
{
	for (NSUInteger i = 0; i < range.length; ++i) {
		[self setBuffer: buffers[i] offset: offsets[i] atIndex: range.location + i];
	}
}

- (void)setTexture: (id<MTLTexture>)texture atIndex: (NSUInteger)index
{
	ENCODE(_encoder->setTexture(MTLTextureGetIndium(texture), index));
}

- (void)setTextures: (const id<MTLTexture>*)textures withRange: (NSRange)range
{
	for (NSUInteger i = 0; i < range.length; ++i) {
		[self setTexture: textures[i] atIndex: range.location + i];
	}
}

- (void)setSamplerState: (id<MTLSamplerState>)sampler atIndex: (NSUInteger)index
{
	ENCODE(_encoder->setSamplerState(MTLSamplerStateGetIndium(sampler), index));
}

- (void)setSamplerStates: (const id<MTLSamplerState>*)samplers withRange: (NSRange)range
{
	for (NSUInteger i = 0; i < range.length; ++i) {
		[self setSamplerState: samplers[i] atIndex: range.location + i];
	}
}

// The compiler refuses argument buffers with constants, pipeline states or nested argument buffers, so no encoder
// has a member of those kinds.
- (void*)constantDataAtIndex: (NSUInteger)index
{
	[NSException raise: NSInvalidArgumentException format: @"MTLArgumentEncoder: no constant at index %lu", (unsigned long)index];
	return NULL;
}

- (void)setRenderPipelineState: (id<MTLRenderPipelineState>)pipeline atIndex: (NSUInteger)index
{
	[NSException raise: NSInvalidArgumentException format: @"MTLArgumentEncoder: no pipeline state at index %lu", (unsigned long)index];
}

- (void)setRenderPipelineStates: (const id<MTLRenderPipelineState>*)pipelines withRange: (NSRange)range
{
	if (range.length > 0 && pipelines == NULL) {
		[NSException raise: NSInvalidArgumentException format: @"MTLArgumentEncoder: pipelines is NULL"];
	}
	for (NSUInteger i = 0; i < range.length; ++i) {
		[self setRenderPipelineState: pipelines[i] atIndex: range.location + i];
	}
}

- (void)setComputePipelineState: (id<MTLComputePipelineState>)pipeline atIndex: (NSUInteger)index
{
	[NSException raise: NSInvalidArgumentException format: @"MTLArgumentEncoder: no pipeline state at index %lu", (unsigned long)index];
}

- (void)setIndirectCommandBuffer: (id<MTLIndirectCommandBuffer>)indirectCommandBuffer atIndex: (NSUInteger)index
{
	[NSException raise: NSInvalidArgumentException format: @"MTLArgumentEncoder: no indirect command buffer at index %lu", (unsigned long)index];
}

- (void)setIndirectCommandBuffers: (const id<MTLIndirectCommandBuffer>*)buffers withRange: (NSRange)range
{
	if (range.length > 0 && buffers == NULL) {
		[NSException raise: NSInvalidArgumentException format: @"MTLArgumentEncoder: buffers is NULL"];
	}
	for (NSUInteger i = 0; i < range.length; ++i) {
		[self setIndirectCommandBuffer: buffers[i] atIndex: range.location + i];
	}
}

- (id<MTLArgumentEncoder>)newArgumentEncoderForBufferAtIndex: (NSUInteger)index
{
	return nil;
}

@end

#endif // __LP64__ && DARLING_METAL_ENABLED
