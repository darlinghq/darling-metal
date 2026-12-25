// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLRenderCommandEncoderInternal.h>
#import <Metal/MTLIndiumErrors.h>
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
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setTileBufferOffset: (NSUInteger)a0 atIndex: (NSUInteger)a1
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setTileBuffers: (id<MTLBuffer>  _Nullable const * _Nonnull)a0 offsets: (const NSUInteger * _Nonnull)a1 withRange: (NSRange)a2
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setTileBytes: (const void * _Nonnull)a0 length: (NSUInteger)a1 atIndex: (NSUInteger)a2
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setTileSamplerState: (id<MTLSamplerState> _Nullable)a0 atIndex: (NSUInteger)a1
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setTileSamplerState: (id<MTLSamplerState> _Nullable)a0 lodMinClamp: (float)a1 lodMaxClamp: (float)a2 atIndex: (NSUInteger)a3
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setTileSamplerStates: (id<MTLSamplerState>  _Nullable const * _Nonnull)a0 lodMinClamps: (const float * _Nonnull)a1 lodMaxClamps: (const float * _Nonnull)a2 withRange: (NSRange)a3
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setTileSamplerStates: (id<MTLSamplerState>  _Nullable const * _Nonnull)a0 withRange: (NSRange)a1
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setTileTexture: (id<MTLTexture> _Nullable)a0 atIndex: (NSUInteger)a1
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setTileTextures: (id<MTLTexture>  _Nullable const * _Nonnull)a0 withRange: (NSRange)a1
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setThreadgroupMemoryLength: (NSUInteger)a0 offset: (NSUInteger)a1 atIndex: (NSUInteger)a2
{
	// binds a resource of a stage that no pipeline on this device has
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
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setTessellationFactorScale: (float)a0
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)drawPatches: (NSUInteger)a0 patchStart: (NSUInteger)a1 patchCount: (NSUInteger)a2 patchIndexBuffer: (id<MTLBuffer> _Nullable)a3 patchIndexBufferOffset: (NSUInteger)a4 instanceCount: (NSUInteger)a5 baseInstance: (NSUInteger)a6
{
	[NSException raise: NSInvalidArgumentException format: @"Metal: the device does not support tessellation"];
}

- (void)drawPatches: (NSUInteger)a0 patchIndexBuffer: (id<MTLBuffer> _Nullable)a1 patchIndexBufferOffset: (NSUInteger)a2 indirectBuffer: (id<MTLBuffer> _Nonnull)a3 indirectBufferOffset: (NSUInteger)a4
{
	[NSException raise: NSInvalidArgumentException format: @"Metal: the device does not support tessellation"];
}

- (void)drawIndexedPatches: (NSUInteger)a0 patchStart: (NSUInteger)a1 patchCount: (NSUInteger)a2 patchIndexBuffer: (id<MTLBuffer> _Nullable)a3 patchIndexBufferOffset: (NSUInteger)a4 controlPointIndexBuffer: (id<MTLBuffer> _Nonnull)a5 controlPointIndexBufferOffset: (NSUInteger)a6 instanceCount: (NSUInteger)a7 baseInstance: (NSUInteger)a8
{
	[NSException raise: NSInvalidArgumentException format: @"Metal: the device does not support tessellation"];
}

- (void)drawIndexedPatches: (NSUInteger)a0 patchIndexBuffer: (id<MTLBuffer> _Nullable)a1 patchIndexBufferOffset: (NSUInteger)a2 controlPointIndexBuffer: (id<MTLBuffer> _Nonnull)a3 controlPointIndexBufferOffset: (NSUInteger)a4 indirectBuffer: (id<MTLBuffer> _Nonnull)a5 indirectBufferOffset: (NSUInteger)a6
{
	[NSException raise: NSInvalidArgumentException format: @"Metal: the device does not support tessellation"];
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
	[NSException raise: NSInvalidArgumentException format: @"Metal: the device does not support tile shaders"];
}

- (NSUInteger)tileWidth
{
	return 0;
}

- (NSUInteger)tileHeight
{
	return 0;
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
