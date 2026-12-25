// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLComputeCommandEncoderInternal.h>
#import <Metal/MTLIndiumErrors.h>
#import <Metal/Metal.h>
#import <Metal/stubs.h>

#if DARLING_METAL_ENABLED

static NSError* unsupported(void)
{
	return MTLErrorWithCode(MTLLibraryErrorUnsupported, @"This is not supported on this device");
}

@implementation MTLComputeCommandEncoderInternal (ComputeEncoderExtras)

- (void)setBuffer: (id<MTLBuffer> _Nonnull)a0 offset: (NSUInteger)a1 attributeStride: (NSUInteger)a2 atIndex: (NSUInteger)a3
{
	// the stride applies to a function's stage_in arguments, which compute pipelines here do not have
	[self setBuffer: a0 offset: a1 atIndex: a3];
}

- (void)setBuffers: (id<MTLBuffer>  _Nullable const * _Nonnull)a0 offsets: (const NSUInteger * _Nonnull)a1 attributeStrides: (const NSUInteger * _Nonnull)a2 withRange: (NSRange)a3
{
	[self setBuffers: a0 offsets: a1 withRange: a3];
}

- (void)setBufferOffset: (NSUInteger)a0 attributeStride: (NSUInteger)a1 atIndex: (NSUInteger)a2
{
	[self setBufferOffset: a0 atIndex: a2];
}

- (void)setBytes: (const void * _Nonnull)a0 length: (NSUInteger)a1 attributeStride: (NSUInteger)a2 atIndex: (NSUInteger)a3
{
	[self setBytes: a0 length: a1 atIndex: a3];
}

- (void)executeCommandsInBuffer: (id<MTLIndirectCommandBuffer> _Nonnull)a0 indirectBuffer: (id<MTLBuffer> _Nonnull)a1 indirectBufferOffset: (NSUInteger)a2
{
	const NSUInteger length = a1.length;
	const char* contents = static_cast<const char*>(a1.contents);
	if (contents == NULL || (a2 & 3) != 0 || a2 > length || length - a2 < sizeof(MTLIndirectCommandBufferExecutionRange)) {
		[NSException raise: NSInvalidArgumentException format: @"MTLComputeCommandEncoder: no execution range at offset %lu of the buffer", (unsigned long)a2];
	}
	// The commands are replayed by the CPU while encoding, so the range is read now as well: a range that
	// the GPU writes earlier in the same command buffer is not seen.
	MTLIndirectCommandBufferExecutionRange range;
	memcpy(&range, contents + a2, sizeof(range));
	[self executeCommandsInBuffer: a0 withRange: NSMakeRange(range.location, range.length)];
}

- (void)setStageInRegionWithIndirectBuffer: (id<MTLBuffer> _Nonnull)a0 indirectBufferOffset: (NSUInteger)a1
{
	const char* contents = static_cast<const char*>(a0.contents);
	if (contents == NULL || a1 > a0.length || a0.length - a1 < sizeof(MTLStageInRegionIndirectArguments)) {
		[NSException raise: NSInvalidArgumentException format: @"MTLComputeCommandEncoder: no stage-in region at offset %lu of the buffer", (unsigned long)a1];
	}
	// read while encoding, like the indirect execution range above
	MTLStageInRegionIndirectArguments arguments;
	memcpy(&arguments, contents + a1, sizeof(arguments));
	[self setStageInRegion: MTLRegionMake3D(arguments.stageInOrigin[0], arguments.stageInOrigin[1], arguments.stageInOrigin[2],
	                                        arguments.stageInSize[0], arguments.stageInSize[1], arguments.stageInSize[2])];
}

- (void)setImageblockWidth: (NSUInteger)a0 height: (NSUInteger)a1
{
	// sizes imageblock memory, which no kernel here can use
}

- (void)setAccelerationStructure: (id<MTLAccelerationStructure> _Nullable)a0 atBufferIndex: (NSUInteger)a1
{
	// no acceleration structure can be made, so only nil can arrive here
}

- (void)setIntersectionFunctionTable: (id<MTLIntersectionFunctionTable> _Nullable)a0 atBufferIndex: (NSUInteger)a1
{
	// no intersection function table can be made, so only nil can arrive here
}

- (void)setIntersectionFunctionTables: (id<MTLIntersectionFunctionTable>  _Nullable const * _Nonnull)a0 withBufferRange: (NSRange)a1
{
	// no intersection function table can be made, so only nil can arrive here
}

@end

#endif // DARLING_METAL_ENABLED
