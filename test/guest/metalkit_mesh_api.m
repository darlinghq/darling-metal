// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0
//
// The public MetalKit mesh classes and the MetalPerformanceShaders Gaussian blur must be declared, with the
// properties and methods of the documented API, and exist at run time, because applications that can use
// the Metal path (or choose another one at run time) link them. Darling has no ModelIO import, so no mesh
// can be created; this checks the declarations and the classes only.
// Spec: Apple's public documentation of MTKMesh, MTKSubmesh, MTKMeshBuffer, MPSImageGaussianBlur.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <MetalKit/MetalKit.h>
#import <MetalPerformanceShaders/MetalPerformanceShaders.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

// Never called: it only has to compile, which is what the declarations are for.
static void declarations(MTKMesh *mesh, MPSImageGaussianBlur *blur, id<MTLCommandBuffer> cb, id<MTLTexture> src, id<MTLTexture> dst) {
	for (MTKMeshBuffer *buffer in mesh.vertexBuffers) {
		id<MTLBuffer> metalBuffer = buffer.buffer;
		NSUInteger offset = buffer.offset, length = buffer.length;
		(void)metalBuffer; (void)offset; (void)length;
	}
	MDLVertexDescriptor *descriptor = mesh.vertexDescriptor;
	(void)descriptor;
	for (MTKSubmesh *submesh in mesh.submeshes) {
		MTLPrimitiveType primitive = submesh.primitiveType;
		MTLIndexType indexType = submesh.indexType;
		NSUInteger count = submesh.indexCount;
		id<MTLBuffer> indexBuffer = submesh.indexBuffer.buffer;
		(void)primitive; (void)indexType; (void)count; (void)indexBuffer;
	}
	NSUInteger vertexCount = mesh.vertexCount;
	(void)vertexCount;
	float sigma = blur.sigma;
	(void)sigma;
	[blur encodeToCommandBuffer:cb sourceTexture:src destinationTexture:dst];
}

int main(void) {
	CHECK([MTKMesh class] != Nil);
	CHECK([MTKSubmesh class] != Nil);
	CHECK([MTKMeshBuffer class] != Nil);
	CHECK([MTKMeshBufferAllocator class] != Nil);
	CHECK([MPSKernel class] != Nil);
	CHECK([MPSImageGaussianBlur class] != Nil);
	CHECK([MPSImageGaussianBlur isSubclassOfClass:[MPSKernel class]]);
	CHECK([MTKMeshBuffer conformsToProtocol:@protocol(MDLMeshBuffer)]);
	CHECK([MTKMeshBufferAllocator conformsToProtocol:@protocol(MDLMeshBufferAllocator)]);
	CHECK(&declarations != NULL);
	if (failures == 0) printf("PASS\n");
	return failures ? 1 : 0;
}
