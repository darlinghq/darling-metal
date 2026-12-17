// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Metal/Metal.h>
#include <assert.h>
#include <stdio.h>
#include <string.h>

enum { width = 64, height = 4, rowBytes = width * 4 };

static void paintAndCheck(id<MTLCommandQueue> queue, id<MTLTexture> output,
                          id<MTLTexture> input, BOOL red)
{
	id<MTLBuffer> staging = [queue.device newBufferWithLength: rowBytes * height
	                                                options: MTLResourceStorageModeShared];
	assert(staging != nil);
	memset(staging.contents, 0x7f, rowBytes * height);
	id<MTLCommandBuffer> commands = [queue commandBuffer];
	MTLRenderPassDescriptor* pass = [MTLRenderPassDescriptor renderPassDescriptor];
	pass.colorAttachments[0].texture = output;
	pass.colorAttachments[0].loadAction = MTLLoadActionClear;
	pass.colorAttachments[0].storeAction = MTLStoreActionStore;
	pass.colorAttachments[0].clearColor = red ? MTLClearColorMake(1, 0, 0, 1)
	                                         : MTLClearColorMake(0, 0, 1, 1);
	id<MTLRenderCommandEncoder> render = [commands renderCommandEncoderWithDescriptor: pass];
	assert(render != nil);
	[render endEncoding];
	id<MTLBlitCommandEncoder> blit = [commands blitCommandEncoder];
	assert(blit != nil);
	[blit copyFromTexture: input sourceSlice: 0 sourceLevel: 0
	         sourceOrigin: MTLOriginMake(0, 0, 0) sourceSize: MTLSizeMake(width, height, 1)
	             toBuffer: staging destinationOffset: 0 destinationBytesPerRow: rowBytes
	     destinationBytesPerImage: rowBytes * height];
	[blit endEncoding];
	[commands commit];
	[commands waitUntilCompleted];
	assert(commands.status == MTLCommandBufferStatusCompleted);
	const uint8_t expected[4] = {red ? 255 : 0, 0, red ? 0 : 255, 255};
	const uint8_t* bytes = staging.contents;
	for (size_t offset = 0; offset < rowBytes * height; offset += 4) {
		assert(memcmp(bytes + offset, expected, sizeof(expected)) == 0);
	}
	[staging release];
}

int main(void)
{
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (device == nil) {
			fputs("SKIP no Metal device\n", stderr);
			return 77;
		}
		MTLTextureDescriptor* descriptor = [MTLTextureDescriptor
			texture2DDescriptorWithPixelFormat: MTLPixelFormatRGBA8Unorm
			                             width: width height: height mipmapped: NO];
		descriptor.storageMode = MTLStorageModePrivate;
		descriptor.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
		id<MTLTexture> ordinary = [device newTextureWithDescriptor: descriptor];
		assert(ordinary != nil && !ordinary.shareable && [ordinary newSharedTextureHandle] == nil);
		[ordinary release];
		id<MTLTexture> texture = [device newSharedTextureWithDescriptor: descriptor];
		if (!texture) {
			[device release];
			fputs("SKIP no exportable same-device texture for this descriptor\n", stderr);
			return 77;
		}
		assert(texture.shareable && texture.storageMode == MTLStorageModePrivate);
		MTLSharedTextureHandle* handle = [texture newSharedTextureHandle];
		assert(handle != nil && handle.device == device);
		id<MTLTexture> alias = [device newSharedTextureWithHandle: handle];
		assert(alias != nil && alias != texture && alias.shareable);
		assert(alias.width == width && alias.height == height && alias.pixelFormat == MTLPixelFormatRGBA8Unorm);
		[handle release];

		id<MTLCommandQueue> queue = [device newCommandQueue];
		assert(queue != nil);
		paintAndCheck(queue, texture, alias, YES);
		paintAndCheck(queue, alias, texture, NO);

		handle = [alias newSharedTextureHandle];
		[texture release];
		[alias release];
		alias = [device newSharedTextureWithHandle: handle];
		assert(alias != nil);
		[handle release];
		paintAndCheck(queue, alias, alias, YES);
		[alias release];
		[queue release];
		[device release];
		fputs("PASS shared texture GPU alias and handle lifetime\n", stderr);
	}
	return 0;
}
