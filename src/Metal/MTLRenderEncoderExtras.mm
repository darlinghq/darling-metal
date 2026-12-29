// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLRenderCommandEncoderInternal.h>
#import <Metal/MTLBufferInternal.h>
#import <Metal/MTLIndiumErrors.h>
#import <Metal/MTLSamplerStateInternal.h>
#import <Metal/MTLTextureInternal.h>
#import <Metal/MTLTypesInternal.h>
#import <Metal/Metal.h>
#import <Metal/stubs.h>

#if DARLING_METAL_ENABLED

static NSError* unsupported(void)
{
	return MTLErrorWithCode(MTLLibraryErrorUnsupported, @"This is not supported on this device");
}

@implementation MTLRenderCommandEncoderInternal (RenderEncoderExtras)

- (void)setMeshBuffer: (id<MTLBuffer> _Nullable)a0 offset: (NSUInteger)a1 atIndex: (NSUInteger)a2
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setMeshBufferOffset: (NSUInteger)a0 atIndex: (NSUInteger)a1
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setMeshBuffers: (id<MTLBuffer>  _Nullable const * _Nonnull)a0 offsets: (const NSUInteger * _Nonnull)a1 withRange: (NSRange)a2
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setMeshBytes: (const void * _Nonnull)a0 length: (NSUInteger)a1 atIndex: (NSUInteger)a2
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setMeshSamplerState: (id<MTLSamplerState> _Nullable)a0 atIndex: (NSUInteger)a1
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setMeshSamplerState: (id<MTLSamplerState> _Nullable)a0 lodMinClamp: (float)a1 lodMaxClamp: (float)a2 atIndex: (NSUInteger)a3
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setMeshSamplerStates: (id<MTLSamplerState>  _Nullable const * _Nonnull)a0 lodMinClamps: (const float * _Nonnull)a1 lodMaxClamps: (const float * _Nonnull)a2 withRange: (NSRange)a3
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setMeshSamplerStates: (id<MTLSamplerState>  _Nullable const * _Nonnull)a0 withRange: (NSRange)a1
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setMeshTexture: (id<MTLTexture> _Nullable)a0 atIndex: (NSUInteger)a1
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setMeshTextures: (id<MTLTexture>  _Nullable const * _Nonnull)a0 withRange: (NSRange)a1
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setObjectBuffer: (id<MTLBuffer> _Nullable)a0 offset: (NSUInteger)a1 atIndex: (NSUInteger)a2
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setObjectBufferOffset: (NSUInteger)a0 atIndex: (NSUInteger)a1
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setObjectBuffers: (id<MTLBuffer>  _Nullable const * _Nonnull)a0 offsets: (const NSUInteger * _Nonnull)a1 withRange: (NSRange)a2
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setObjectBytes: (const void * _Nonnull)a0 length: (NSUInteger)a1 atIndex: (NSUInteger)a2
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setObjectSamplerState: (id<MTLSamplerState> _Nullable)a0 atIndex: (NSUInteger)a1
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setObjectSamplerState: (id<MTLSamplerState> _Nullable)a0 lodMinClamp: (float)a1 lodMaxClamp: (float)a2 atIndex: (NSUInteger)a3
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setObjectSamplerStates: (id<MTLSamplerState>  _Nullable const * _Nonnull)a0 lodMinClamps: (const float * _Nonnull)a1 lodMaxClamps: (const float * _Nonnull)a2 withRange: (NSRange)a3
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setObjectSamplerStates: (id<MTLSamplerState>  _Nullable const * _Nonnull)a0 withRange: (NSRange)a1
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setObjectTexture: (id<MTLTexture> _Nullable)a0 atIndex: (NSUInteger)a1
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setObjectTextures: (id<MTLTexture>  _Nullable const * _Nonnull)a0 withRange: (NSRange)a1
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setObjectThreadgroupMemoryLength: (NSUInteger)a0 atIndex: (NSUInteger)a1
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setTileBuffer: (id<MTLBuffer> _Nullable)a0 offset: (NSUInteger)a1 atIndex: (NSUInteger)a2
{
	self.encoder->setTileBuffer(MTLBufferGetIndium(a0), a1, a2);
}

- (void)setTileBufferOffset: (NSUInteger)a0 atIndex: (NSUInteger)a1
{
	self.encoder->setTileBufferOffset(a0, a1);
}

- (void)setTileBuffers: (id<MTLBuffer>  _Nullable const * _Nonnull)a0 offsets: (const NSUInteger * _Nonnull)a1 withRange: (NSRange)a2
{
	std::vector<std::shared_ptr<Indium::Buffer>> buffers;
	std::vector<size_t> offsets;
	for (NSUInteger i = 0; i < a2.length; ++i) {
		buffers.push_back(MTLBufferGetIndium(a0[i]));
		offsets.push_back(a1[i]);
	}
	self.encoder->setTileBuffers(buffers, offsets, NSRangeToIndium(a2));
}

- (void)setTileBytes: (const void * _Nonnull)a0 length: (NSUInteger)a1 atIndex: (NSUInteger)a2
{
	self.encoder->setTileBytes(a0, a1, a2);
}

- (void)setTileSamplerState: (id<MTLSamplerState> _Nullable)a0 atIndex: (NSUInteger)a1
{
	self.encoder->setTileSamplerState(MTLSamplerStateGetIndium(a0), a1);
}

- (void)setTileSamplerState: (id<MTLSamplerState> _Nullable)a0 lodMinClamp: (float)a1 lodMaxClamp: (float)a2 atIndex: (NSUInteger)a3
{
	self.encoder->setTileSamplerState(MTLSamplerStateGetIndium(a0), a1, a2, a3);
}

- (void)setTileSamplerStates: (id<MTLSamplerState>  _Nullable const * _Nonnull)a0 lodMinClamps: (const float * _Nonnull)a1 lodMaxClamps: (const float * _Nonnull)a2 withRange: (NSRange)a3
{
	std::vector<std::shared_ptr<Indium::SamplerState>> samplers;
	std::vector<float> mins;
	std::vector<float> maxs;
	for (NSUInteger i = 0; i < a3.length; ++i) {
		samplers.push_back(MTLSamplerStateGetIndium(a0[i]));
		mins.push_back(a1[i]);
		maxs.push_back(a2[i]);
	}
	self.encoder->setTileSamplerStates(samplers, mins, maxs, NSRangeToIndium(a3));
}

- (void)setTileSamplerStates: (id<MTLSamplerState>  _Nullable const * _Nonnull)a0 withRange: (NSRange)a1
{
	std::vector<std::shared_ptr<Indium::SamplerState>> samplers;
	for (NSUInteger i = 0; i < a1.length; ++i) {
		samplers.push_back(MTLSamplerStateGetIndium(a0[i]));
	}
	self.encoder->setTileSamplerStates(samplers, NSRangeToIndium(a1));
}

- (void)setTileTexture: (id<MTLTexture> _Nullable)a0 atIndex: (NSUInteger)a1
{
	self.encoder->setTileTexture(MTLTextureGetIndium(a0), a1);
}

- (void)setTileTextures: (id<MTLTexture>  _Nullable const * _Nonnull)a0 withRange: (NSRange)a1
{
	std::vector<std::shared_ptr<Indium::Texture>> textures;
	for (NSUInteger i = 0; i < a1.length; ++i) {
		textures.push_back(MTLTextureGetIndium(a0[i]));
	}
	self.encoder->setTileTextures(textures, NSRangeToIndium(a1));
}

- (void)setThreadgroupMemoryLength: (NSUInteger)a0 offset: (NSUInteger)a1 atIndex: (NSUInteger)a2
{
	try {
		self.encoder->setTileThreadgroupMemoryLength(a0, a1, a2);
	} catch (const std::exception& e) {
		@throw [NSException exceptionWithName: NSInvalidArgumentException
			reason: [NSString stringWithUTF8String: e.what()] userInfo: nil];
	}
}

- (void)setTileAccelerationStructure: (id<MTLAccelerationStructure> _Nullable)a0 atBufferIndex: (NSUInteger)a1
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setTileIntersectionFunctionTable: (id<MTLIntersectionFunctionTable> _Nullable)a0 atBufferIndex: (NSUInteger)a1
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setTileIntersectionFunctionTables: (id<MTLIntersectionFunctionTable>  _Nullable const * _Nonnull)a0 withBufferRange: (NSRange)a1
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setTileVisibleFunctionTable: (id<MTLVisibleFunctionTable> _Nullable)a0 atBufferIndex: (NSUInteger)a1
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setTileVisibleFunctionTables: (id<MTLVisibleFunctionTable>  _Nullable const * _Nonnull)a0 withBufferRange: (NSRange)a1
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setVertexAccelerationStructure: (id<MTLAccelerationStructure> _Nullable)a0 atBufferIndex: (NSUInteger)a1
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setVertexIntersectionFunctionTable: (id<MTLIntersectionFunctionTable> _Nullable)a0 atBufferIndex: (NSUInteger)a1
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setVertexIntersectionFunctionTables: (id<MTLIntersectionFunctionTable>  _Nullable const * _Nonnull)a0 withBufferRange: (NSRange)a1
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setFragmentAccelerationStructure: (id<MTLAccelerationStructure> _Nullable)a0 atBufferIndex: (NSUInteger)a1
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setFragmentIntersectionFunctionTable: (id<MTLIntersectionFunctionTable> _Nullable)a0 atBufferIndex: (NSUInteger)a1
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setFragmentIntersectionFunctionTables: (id<MTLIntersectionFunctionTable>  _Nullable const * _Nonnull)a0 withBufferRange: (NSRange)a1
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setTessellationFactorBuffer: (id<MTLBuffer> _Nullable)a0 offset: (NSUInteger)a1 instanceStride: (NSUInteger)a2
{
	self.encoder->setTessellationFactorBuffer(MTLBufferGetIndium(a0), a1, a2);
}

- (void)setTessellationFactorScale: (float)a0
{
	self.encoder->setTessellationFactorScale(a0);
}

- (void)drawPatches: (NSUInteger)a0 patchStart: (NSUInteger)a1 patchCount: (NSUInteger)a2 patchIndexBuffer: (id<MTLBuffer> _Nullable)a3 patchIndexBufferOffset: (NSUInteger)a4 instanceCount: (NSUInteger)a5 baseInstance: (NSUInteger)a6
{
	self.encoder->drawPatches(a0, a1, a2, MTLBufferGetIndium(a3), a4, a5, a6);
}

- (void)drawPatches: (NSUInteger)a0 patchIndexBuffer: (id<MTLBuffer> _Nullable)a1 patchIndexBufferOffset: (NSUInteger)a2 indirectBuffer: (id<MTLBuffer> _Nonnull)a3 indirectBufferOffset: (NSUInteger)a4
{
	self.encoder->drawPatches(a0, MTLBufferGetIndium(a1), a2, MTLBufferGetIndium(a3), a4);
}

- (void)drawIndexedPatches: (NSUInteger)a0 patchStart: (NSUInteger)a1 patchCount: (NSUInteger)a2 patchIndexBuffer: (id<MTLBuffer> _Nullable)a3 patchIndexBufferOffset: (NSUInteger)a4 controlPointIndexBuffer: (id<MTLBuffer> _Nonnull)a5 controlPointIndexBufferOffset: (NSUInteger)a6 instanceCount: (NSUInteger)a7 baseInstance: (NSUInteger)a8
{
	self.encoder->drawIndexedPatches(a0, a1, a2, MTLBufferGetIndium(a3), a4,
		MTLBufferGetIndium(a5), a6, a7, a8);
}

- (void)drawIndexedPatches: (NSUInteger)a0 patchIndexBuffer: (id<MTLBuffer> _Nullable)a1 patchIndexBufferOffset: (NSUInteger)a2 controlPointIndexBuffer: (id<MTLBuffer> _Nonnull)a3 controlPointIndexBufferOffset: (NSUInteger)a4 indirectBuffer: (id<MTLBuffer> _Nonnull)a5 indirectBufferOffset: (NSUInteger)a6
{
	self.encoder->drawIndexedPatches(a0, MTLBufferGetIndium(a1), a2, MTLBufferGetIndium(a3), a4,
		MTLBufferGetIndium(a5), a6);
}

- (void)drawMeshThreadgroups: (MTLSize)a0 threadsPerObjectThreadgroup: (MTLSize)a1 threadsPerMeshThreadgroup: (MTLSize)a2
{
	[NSException raise: NSInvalidArgumentException format: @"Metal: the device does not support mesh shaders"];
}

- (void)drawMeshThreadgroupsWithIndirectBuffer: (id<MTLBuffer> _Nonnull)a0 indirectBufferOffset: (NSUInteger)a1 threadsPerObjectThreadgroup: (MTLSize)a2 threadsPerMeshThreadgroup: (MTLSize)a3
{
	[NSException raise: NSInvalidArgumentException format: @"Metal: the device does not support mesh shaders"];
}

- (void)drawMeshThreads: (MTLSize)a0 threadsPerObjectThreadgroup: (MTLSize)a1 threadsPerMeshThreadgroup: (MTLSize)a2
{
	[NSException raise: NSInvalidArgumentException format: @"Metal: the device does not support mesh shaders"];
}

- (void)dispatchThreadsPerTile: (MTLSize)a0
{
	try {
		self.encoder->dispatchThreadsPerTile(MTLSizeToIndium(a0));
	} catch (const std::exception& e) {
		@throw [NSException exceptionWithName: NSInvalidArgumentException
			reason: [NSString stringWithUTF8String: e.what()] userInfo: nil];
	}
}

- (NSUInteger)tileWidth
{
	return self.encoder->tileWidth();
}

- (NSUInteger)tileHeight
{
	return self.encoder->tileHeight();
}

- (void)setVertexAmplificationCount: (NSUInteger)a0 viewMappings: (const MTLVertexAmplificationViewMapping * _Nullable)a1
{
	// the descriptors and -supportsVertexAmplificationCount: allow one view only
	if (a0 != 1) {
		[NSException raise: NSInvalidArgumentException format: @"Metal: the device does not support a vertex amplification count of %lu", (unsigned long)a0];
	}
}

- (void)setColorAttachmentMap: (MTLLogicalToPhysicalColorAttachmentMap * _Nullable)a0
{
	for (NSUInteger i = 0; a0 != nil && i < 8; ++i) {
		if ([a0 getPhysicalIndexForLogicalIndex: i] != i) {
			[NSException raise: NSInvalidArgumentException format: @"Metal: the device does not support colour attachment mapping"];
		}
	}
}

@end

#endif // DARLING_METAL_ENABLED
