// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0
// CFLAGS: -fno-objc-arc -framework Foundation -framework Metal -Wno-deprecated-declarations -Wno-nullability-completeness

// Verifies top-level texture_buffer parameters compiled from MSL source for
// access::read, access::write, and access::read_write.
// Exits 77 when there is no Metal device.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdio.h>
#include <string.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

enum { N = 8 };

static NSString* const kSource =
	@"#include <metal_stdlib>\n"
	"using namespace metal;\n"
	"kernel void tb_read(texture_buffer<float, access::read> src [[texture(0)]],\n"
	"                    device float4* out [[buffer(0)]],\n"
	"                    uint i [[thread_position_in_grid]]) {\n"
	"	out[i] = src.read(i);\n"
	"}\n"
	"kernel void tb_write(texture_buffer<float, access::write> dst [[texture(0)]],\n"
	"                     uint i [[thread_position_in_grid]]) {\n"
	"	dst.write(float4(i, i * 2, i * 3, 1), i);\n"
	"}\n"
	"kernel void tb_readwrite(texture_buffer<float, access::read_write> t [[texture(0)]],\n"
	"                         uint i [[thread_position_in_grid]]) {\n"
	"	float4 v = t.read(i);\n"
	"	t.write(v + float4(1.0f, 2.0f, 3.0f, 4.0f), i);\n"
	"}\n";

static id<MTLTexture> makeTextureBuffer(id<MTLBuffer> buf, NSUInteger count, MTLTextureUsage usage) {
	MTLTextureDescriptor* desc = [[[MTLTextureDescriptor alloc] init] autorelease];
	desc.textureType = MTLTextureTypeTextureBuffer;
	desc.pixelFormat = MTLPixelFormatRGBA32Float;
	desc.width = count;
	desc.height = 1;
	desc.usage = usage;
	desc.storageMode = MTLStorageModeShared;
	id<MTLTexture> tex = [[buf newTextureWithDescriptor: desc offset: 0 bytesPerRow: count * 16] autorelease];
	CHECK(tex != nil);
	return tex;
}

static BOOL runKernel(id<MTLDevice> device, id<MTLCommandQueue> queue, id<MTLLibrary> library,
	NSString* name, MTLBindingAccess expectedAccess, id<MTLBuffer> outBuf, id<MTLTexture> tex) {
	NSError* error = nil;
	id<MTLFunction> fn = [[library newFunctionWithName: name] autorelease];
	CHECK(fn != nil);
	if (fn == nil) {
		return NO;
	}
	MTLComputePipelineReflection* reflection = nil;
	id<MTLComputePipelineState> pso = [[device newComputePipelineStateWithFunction: fn
		options: MTLPipelineOptionBindingInfo reflection: &reflection error: &error] autorelease];
	CHECK(pso != nil);
	if (pso == nil) {
		printf("%s pipeline: %s\n", name.UTF8String, error.localizedDescription.UTF8String);
		return NO;
	}
	CHECK(reflection != nil);
	BOOL sawBinding = NO;
	for (id<MTLBinding> binding in reflection.bindings) {
		if (binding.type == MTLBindingTypeTexture && binding.index == 0) {
			sawBinding = YES;
			CHECK([binding conformsToProtocol: @protocol(MTLTextureBinding)]);
			if ([binding conformsToProtocol: @protocol(MTLTextureBinding)]) {
				CHECK([(id<MTLTextureBinding>)binding textureType] == MTLTextureTypeTextureBuffer);
			}
			CHECK(binding.access == expectedAccess);
		}
	}
	CHECK(sawBinding);
	id<MTLCommandBuffer> commands = [queue commandBuffer];
	id<MTLComputeCommandEncoder> compute = [commands computeCommandEncoder];
	[compute setComputePipelineState: pso];
	if (outBuf != nil) {
		[compute setBuffer: outBuf offset: 0 atIndex: 0];
	}
	[compute setTexture: tex atIndex: 0];
	[compute dispatchThreads: MTLSizeMake(N, 1, 1) threadsPerThreadgroup: MTLSizeMake(N, 1, 1)];
	[compute endEncoding];
	[commands commit];
	[commands waitUntilCompleted];
	CHECK(commands.status == MTLCommandBufferStatusCompleted);
	return commands.status == MTLCommandBufferStatusCompleted;
}

int main(void) {
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (device == nil) {
			printf("SKIP: no Metal device\n");
			return 77;
		}
		NSError* error = nil;
		id<MTLLibrary> library = [[device newLibraryWithSource: kSource options: nil error: &error] autorelease];
		CHECK(library != nil);
		if (library == nil) {
			printf("library: %s\nFAILED: %d\n", error.localizedDescription.UTF8String, failures);
			return 1;
		}
		id<MTLCommandQueue> queue = [[device newCommandQueue] autorelease];

		// Without a buffer of the caller's: in an automatic heap, in a placement heap and from the device alone. What a
		// kernel writes through the texture, another reads back.
		// automatic heap, placement heap, device alone; Example (#bybylang): for kind in [auto_heap, placed_heap, device] { t = texture(kind); write(t); check read(t) == written }
		for (int kind = 0; kind < 3; kind++) {
			MTLTextureDescriptor* desc = [MTLTextureDescriptor textureBufferDescriptorWithPixelFormat: MTLPixelFormatRGBA32Float
				width: N resourceOptions: MTLResourceStorageModePrivate usage: MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite];
			MTLHeapDescriptor* heapDesc = [[[MTLHeapDescriptor alloc] init] autorelease];
			heapDesc.size = 1 << 20;
			heapDesc.storageMode = MTLStorageModePrivate;
			heapDesc.type = kind == 1 ? MTLHeapTypePlacement : MTLHeapTypeAutomatic;
			id<MTLHeap> heap = kind == 2 ? nil : [[device newHeapWithDescriptor: heapDesc] autorelease];
			id<MTLTexture> tex = [(kind == 0 ? [heap newTextureWithDescriptor: desc] :
				kind == 1 ? [heap newTextureWithDescriptor: desc offset: 0] : [device newTextureWithDescriptor: desc]) autorelease];
			id<MTLBuffer> out = [[device newBufferWithLength: N * 16 options: MTLResourceStorageModeShared] autorelease];
			memset(out.contents, 0, N * 16);
			CHECK(tex != nil);
			if (tex != nil && runKernel(device, queue, library, @"tb_write", MTLBindingAccessWriteOnly, nil, tex) &&
				runKernel(device, queue, library, @"tb_read", MTLBindingAccessReadOnly, out, tex)) {
				const float* f = out.contents;
				BOOL same = YES;
				for (int i = 0; i < N; i++) {
					same = same && f[4 * i] == i && f[4 * i + 1] == i * 2 && f[4 * i + 2] == i * 3 && f[4 * i + 3] == 1;
				}
				if (!same) {
					printf("kind %d: ", kind);
				}
				CHECK(same);
			}
		}

		// Blits: the texels of a texture buffer are bytes, which are copied from and to buffers, images and other texture
		// buffers. Every step but the first leaves two texels out at the start.
		{
			MTLTextureDescriptor* desc = [MTLTextureDescriptor textureBufferDescriptorWithPixelFormat: MTLPixelFormatRGBA8Unorm
				width: 64 resourceOptions: MTLResourceStorageModePrivate usage: MTLTextureUsageShaderRead];
			MTLTextureDescriptor* imageDesc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat: MTLPixelFormatRGBA8Unorm
				width: 64 height: 2 mipmapped: NO];
			imageDesc.storageMode = MTLStorageModePrivate;
			id<MTLTexture> first = [[device newTextureWithDescriptor: desc] autorelease];
			id<MTLTexture> second = [[device newTextureWithDescriptor: desc] autorelease];
			id<MTLTexture> third = [[device newTextureWithDescriptor: desc] autorelease];
			id<MTLTexture> image = [[device newTextureWithDescriptor: imageDesc] autorelease];
			id<MTLBuffer> in = [[device newBufferWithLength: 256 options: MTLResourceStorageModeShared] autorelease];
			id<MTLBuffer> out = [[device newBufferWithLength: 256 options: MTLResourceStorageModeShared] autorelease];
			CHECK(first != nil && second != nil && third != nil && image != nil);
			for (int i = 0; i < 256; i++) {
				((unsigned char*)in.contents)[i] = (unsigned char)(i * 7 + 3);
			}
			memset(out.contents, 0, 256);
			id<MTLCommandBuffer> commands = [queue commandBuffer];
			id<MTLBlitCommandEncoder> blit = [commands blitCommandEncoder];
			[blit copyFromBuffer: in sourceOffset: 0 sourceBytesPerRow: 256 sourceBytesPerImage: 256 sourceSize: MTLSizeMake(64, 1, 1)
				toTexture: first destinationSlice: 0 destinationLevel: 0 destinationOrigin: MTLOriginMake(0, 0, 0)];
			[blit copyFromTexture: first sourceSlice: 0 sourceLevel: 0 sourceOrigin: MTLOriginMake(2, 0, 0) sourceSize: MTLSizeMake(60, 1, 1)
				toTexture: second destinationSlice: 0 destinationLevel: 0 destinationOrigin: MTLOriginMake(4, 0, 0)];
			[blit copyFromTexture: second sourceSlice: 0 sourceLevel: 0 sourceOrigin: MTLOriginMake(6, 0, 0) sourceSize: MTLSizeMake(58, 1, 1)
				toTexture: image destinationSlice: 0 destinationLevel: 0 destinationOrigin: MTLOriginMake(1, 1, 0)];
			[blit copyFromTexture: image sourceSlice: 0 sourceLevel: 0 sourceOrigin: MTLOriginMake(3, 1, 0) sourceSize: MTLSizeMake(56, 1, 1)
				toTexture: third destinationSlice: 0 destinationLevel: 0 destinationOrigin: MTLOriginMake(8, 0, 0)];
			[blit copyFromTexture: third sourceSlice: 0 sourceLevel: 0 sourceOrigin: MTLOriginMake(10, 0, 0) sourceSize: MTLSizeMake(54, 1, 1)
				toBuffer: out destinationOffset: 16 destinationBytesPerRow: 216 destinationBytesPerImage: 216];
			[blit endEncoding];
			[commands commit];
			[commands waitUntilCompleted];
			CHECK(commands.status == MTLCommandBufferStatusCompleted);
			// 2 + 2 + 2 + 2 texels were left out
			// what survived the chain of blits is the input from byte 32 on; Example (#bybylang): check out[16..232] == in[32..248]
			CHECK(memcmp((char*)out.contents + 16, (char*)in.contents + 32, 216) == 0);
			CHECK(((unsigned char*)out.contents)[15] == 0 && ((unsigned char*)out.contents)[232] == 0);
		}

		// access::read
		{
			id<MTLBuffer> src = [[device newBufferWithLength: N * 16 options: MTLResourceStorageModeShared] autorelease];
			id<MTLBuffer> out = [[device newBufferWithLength: N * 16 options: MTLResourceStorageModeShared] autorelease];
			float* f = src.contents;
			for (int i = 0; i < N * 4; i++) {
				f[i] = 0.5f * i + 1.0f;
			}
			memset(out.contents, 0, N * 16);
			id<MTLTexture> tex = makeTextureBuffer(src, N, MTLTextureUsageShaderRead);
			if (tex != nil && runKernel(device, queue, library, @"tb_read", MTLBindingAccessReadOnly, out, tex)) {
				CHECK(memcmp(out.contents, src.contents, N * 16) == 0);
			}
		}

		// access::write
		{
			id<MTLBuffer> dst = [[device newBufferWithLength: N * 16 options: MTLResourceStorageModeShared] autorelease];
			memset(dst.contents, 0, N * 16);
			id<MTLTexture> tex = makeTextureBuffer(dst, N, MTLTextureUsageShaderWrite);
			if (tex != nil && runKernel(device, queue, library, @"tb_write", MTLBindingAccessWriteOnly, nil, tex)) {
				const float* f = dst.contents;
				BOOL ok = YES;
				for (int i = 0; i < N; i++) {
					ok = ok && f[i * 4] == i && f[i * 4 + 1] == i * 2 && f[i * 4 + 2] == i * 3 && f[i * 4 + 3] == 1;
				}
				CHECK(ok);
			}
		}

		// access::read_write
		{
			id<MTLBuffer> rw = [[device newBufferWithLength: N * 16 options: MTLResourceStorageModeShared] autorelease];
			float* f = rw.contents;
			for (int i = 0; i < N * 4; i++) {
				f[i] = (float)(10 * i);
			}
			id<MTLTexture> tex = makeTextureBuffer(rw, N, MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite);
			if (tex != nil && runKernel(device, queue, library, @"tb_readwrite", MTLBindingAccessReadWrite, nil, tex)) {
				BOOL ok = YES;
				for (int i = 0; i < N; i++) {
					for (int c = 0; c < 4; c++) {
						ok = ok && f[i * 4 + c] == (float)(10 * (i * 4 + c) + c + 1);
					}
				}
				CHECK(ok);
			}
		}
	}

	if (failures) {
		printf("FAILED: %d\n", failures);
		return 1;
	}
	printf("PASSED\n");
	return 0;
}
