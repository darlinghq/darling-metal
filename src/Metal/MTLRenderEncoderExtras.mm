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
	MTLCallIndiumVoid([&] { self.encoder->setMeshBuffer(MTLBufferGetIndium(a0), a1, a2); });
}

- (void)setMeshBufferOffset: (NSUInteger)a0 atIndex: (NSUInteger)a1
{
	MTLCallIndiumVoid([&] { self.encoder->setMeshBufferOffset(a0, a1); });
}

- (void)setMeshBuffers: (id<MTLBuffer>  _Nullable const * _Nonnull)a0 offsets: (const NSUInteger * _Nonnull)a1 withRange: (NSRange)a2
{
	MTLCallIndiumVoid([&] {
		std::vector<std::shared_ptr<Indium::Buffer>> buffers;
		for (NSUInteger i = 0; i < a2.length; ++i) buffers.push_back(MTLBufferGetIndium(a0[i]));
		self.encoder->setMeshBuffers(buffers, std::vector<size_t>(a1, a1 + a2.length), NSRangeToIndium(a2));
	});
}

- (void)setMeshBytes: (const void * _Nonnull)a0 length: (NSUInteger)a1 atIndex: (NSUInteger)a2
{
	MTLCallIndiumVoid([&] { self.encoder->setMeshBytes(a0, a1, a2); });
}

- (void)setMeshSamplerState: (id<MTLSamplerState> _Nullable)a0 atIndex: (NSUInteger)a1
{
	MTLCallIndiumVoid([&] { self.encoder->setMeshSamplerState(MTLSamplerStateGetIndium(a0), a1); });
}

- (void)setMeshSamplerState: (id<MTLSamplerState> _Nullable)a0 lodMinClamp: (float)a1 lodMaxClamp: (float)a2 atIndex: (NSUInteger)a3
{
	MTLCallIndiumVoid([&] { self.encoder->setMeshSamplerState(MTLSamplerStateGetIndium(a0), a1, a2, a3); });
}

- (void)setMeshSamplerStates: (id<MTLSamplerState>  _Nullable const * _Nonnull)a0 lodMinClamps: (const float * _Nonnull)a1 lodMaxClamps: (const float * _Nonnull)a2 withRange: (NSRange)a3
{
	MTLCallIndiumVoid([&] {
		std::vector<std::shared_ptr<Indium::SamplerState>> samplers;
		for (NSUInteger i = 0; i < a3.length; ++i) samplers.push_back(MTLSamplerStateGetIndium(a0[i]));
		self.encoder->setMeshSamplerStates(samplers, std::vector<float>(a1, a1 + a3.length), std::vector<float>(a2, a2 + a3.length), NSRangeToIndium(a3));
	});
}

- (void)setMeshSamplerStates: (id<MTLSamplerState>  _Nullable const * _Nonnull)a0 withRange: (NSRange)a1
{
	MTLCallIndiumVoid([&] {
		std::vector<std::shared_ptr<Indium::SamplerState>> samplers;
		for (NSUInteger i = 0; i < a1.length; ++i) samplers.push_back(MTLSamplerStateGetIndium(a0[i]));
		self.encoder->setMeshSamplerStates(samplers, NSRangeToIndium(a1));
	});
}

- (void)setMeshTexture: (id<MTLTexture> _Nullable)a0 atIndex: (NSUInteger)a1
{
	MTLCallIndiumVoid([&] { self.encoder->setMeshTexture(MTLTextureGetIndium(a0), a1); });
}

- (void)setMeshTextures: (id<MTLTexture>  _Nullable const * _Nonnull)a0 withRange: (NSRange)a1
{
	MTLCallIndiumVoid([&] {
		std::vector<std::shared_ptr<Indium::Texture>> textures;
		for (NSUInteger i = 0; i < a1.length; ++i) textures.push_back(MTLTextureGetIndium(a0[i]));
		self.encoder->setMeshTextures(textures, NSRangeToIndium(a1));
	});
}

- (void)setObjectBuffer: (id<MTLBuffer> _Nullable)a0 offset: (NSUInteger)a1 atIndex: (NSUInteger)a2
{
	MTLCallIndiumVoid([&] { self.encoder->setObjectBuffer(MTLBufferGetIndium(a0), a1, a2); });
}

- (void)setObjectBufferOffset: (NSUInteger)a0 atIndex: (NSUInteger)a1
{
	MTLCallIndiumVoid([&] { self.encoder->setObjectBufferOffset(a0, a1); });
}

- (void)setObjectBuffers: (id<MTLBuffer>  _Nullable const * _Nonnull)a0 offsets: (const NSUInteger * _Nonnull)a1 withRange: (NSRange)a2
{
	MTLCallIndiumVoid([&] {
		std::vector<std::shared_ptr<Indium::Buffer>> buffers;
		for (NSUInteger i = 0; i < a2.length; ++i) buffers.push_back(MTLBufferGetIndium(a0[i]));
		self.encoder->setObjectBuffers(buffers, std::vector<size_t>(a1, a1 + a2.length), NSRangeToIndium(a2));
	});
}

- (void)setObjectBytes: (const void * _Nonnull)a0 length: (NSUInteger)a1 atIndex: (NSUInteger)a2
{
	MTLCallIndiumVoid([&] { self.encoder->setObjectBytes(a0, a1, a2); });
}

- (void)setObjectSamplerState: (id<MTLSamplerState> _Nullable)a0 atIndex: (NSUInteger)a1
{
	MTLCallIndiumVoid([&] { self.encoder->setObjectSamplerState(MTLSamplerStateGetIndium(a0), a1); });
}

- (void)setObjectSamplerState: (id<MTLSamplerState> _Nullable)a0 lodMinClamp: (float)a1 lodMaxClamp: (float)a2 atIndex: (NSUInteger)a3
{
	MTLCallIndiumVoid([&] { self.encoder->setObjectSamplerState(MTLSamplerStateGetIndium(a0), a1, a2, a3); });
}

- (void)setObjectSamplerStates: (id<MTLSamplerState>  _Nullable const * _Nonnull)a0 lodMinClamps: (const float * _Nonnull)a1 lodMaxClamps: (const float * _Nonnull)a2 withRange: (NSRange)a3
{
	MTLCallIndiumVoid([&] {
		std::vector<std::shared_ptr<Indium::SamplerState>> samplers;
		for (NSUInteger i = 0; i < a3.length; ++i) samplers.push_back(MTLSamplerStateGetIndium(a0[i]));
		self.encoder->setObjectSamplerStates(samplers, std::vector<float>(a1, a1 + a3.length), std::vector<float>(a2, a2 + a3.length), NSRangeToIndium(a3));
	});
}

- (void)setObjectSamplerStates: (id<MTLSamplerState>  _Nullable const * _Nonnull)a0 withRange: (NSRange)a1
{
	MTLCallIndiumVoid([&] {
		std::vector<std::shared_ptr<Indium::SamplerState>> samplers;
		for (NSUInteger i = 0; i < a1.length; ++i) samplers.push_back(MTLSamplerStateGetIndium(a0[i]));
		self.encoder->setObjectSamplerStates(samplers, NSRangeToIndium(a1));
	});
}

- (void)setObjectTexture: (id<MTLTexture> _Nullable)a0 atIndex: (NSUInteger)a1
{
	MTLCallIndiumVoid([&] { self.encoder->setObjectTexture(MTLTextureGetIndium(a0), a1); });
}

- (void)setObjectTextures: (id<MTLTexture>  _Nullable const * _Nonnull)a0 withRange: (NSRange)a1
{
	MTLCallIndiumVoid([&] {
		std::vector<std::shared_ptr<Indium::Texture>> textures;
		for (NSUInteger i = 0; i < a1.length; ++i) textures.push_back(MTLTextureGetIndium(a0[i]));
		self.encoder->setObjectTextures(textures, NSRangeToIndium(a1));
	});
}

- (void)setObjectThreadgroupMemoryLength: (NSUInteger)a0 atIndex: (NSUInteger)a1
{
	MTLCallIndiumVoid([&] { self.encoder->setObjectThreadgroupMemoryLength(a0, a1); });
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
	MTLCallIndiumVoid([&] {
		self.encoder->drawMeshThreadgroups(Indium::Size { a0.width, a0.height, a0.depth },
			Indium::Size { a1.width, a1.height, a1.depth }, Indium::Size { a2.width, a2.height, a2.depth });
	});
}

- (void)drawMeshThreadgroupsWithIndirectBuffer: (id<MTLBuffer> _Nonnull)a0 indirectBufferOffset: (NSUInteger)a1 threadsPerObjectThreadgroup: (MTLSize)a2 threadsPerMeshThreadgroup: (MTLSize)a3
{
	MTLCallIndiumVoid([&] {
		self.encoder->drawMeshThreadgroups(MTLBufferGetIndium(a0), a1,
			Indium::Size { a2.width, a2.height, a2.depth }, Indium::Size { a3.width, a3.height, a3.depth });
	});
}

- (void)drawMeshThreads: (MTLSize)a0 threadsPerObjectThreadgroup: (MTLSize)a1 threadsPerMeshThreadgroup: (MTLSize)a2
{
	MTLCallIndiumVoid([&] {
		self.encoder->drawMeshThreads(Indium::Size { a0.width, a0.height, a0.depth },
			Indium::Size { a1.width, a1.height, a1.depth }, Indium::Size { a2.width, a2.height, a2.depth });
	});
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
