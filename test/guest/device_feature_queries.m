// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
// MTLDevice feature queries (32-bit float filtering, BC compression, pull-model interpolation,
// programmable sample positions, raster order groups, location, transfer rate, counter sets). The answers claimed as YES must be backed by working textures.
// Exits 77 when there is no Metal device.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static id<MTLTexture> makeTexture(id<MTLDevice> device, MTLPixelFormat format) {
	MTLTextureDescriptor* d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat: format width: 16 height: 16 mipmapped: NO];
	d.usage = MTLTextureUsageShaderRead;
	return [device newTextureWithDescriptor: d];
}

int main(void) {
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (device == nil) {
			printf("SKIP: no Metal device\n");
			return 77;
		}

		// what the backend cannot lower stays NO
		CHECK(device.supportsPullModelInterpolation == NO);
		CHECK(device.areProgrammableSamplePositionsSupported == NO);
		CHECK(device.areRasterOrderGroupsSupported == device.rasterOrderGroupsSupported);

		MTLSamplePosition positions[] = { MTLSamplePositionMake(0.25f, 0.25f), MTLSamplePositionMake(0.75f, 0.75f) };
		MTLRenderPassDescriptor* pass = [MTLRenderPassDescriptor renderPassDescriptor];
		[pass setSamplePositions: positions count: 2];
		MTLSamplePosition read[2] = {};
		CHECK([pass getSamplePositions: read count: 2] == 2);
		CHECK(read[0].x == positions[0].x && read[1].y == positions[1].y);
		MTLRenderPassDescriptor* passCopy = [[pass copy] autorelease];
		CHECK([passCopy getSamplePositions: read count: 2] == 2 && read[1].x == positions[1].x);
		id<MTLCommandQueue> queue = [[device newCommandQueue] autorelease];
		id<MTLCommandBuffer> commands = [queue commandBuffer];
		MTLTextureDescriptor* targetDescriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:
			MTLPixelFormatRGBA8Unorm width: 4 height: 4 mipmapped: NO];
		targetDescriptor.usage = MTLTextureUsageRenderTarget;
		id<MTLTexture> target = [[device newTextureWithDescriptor: targetDescriptor] autorelease];
		CHECK(target != nil);
		pass.colorAttachments[0].texture = target;
		pass.colorAttachments[0].loadAction = MTLLoadActionClear;
		pass.colorAttachments[0].storeAction = MTLStoreActionStore;
		id<MTLRenderCommandEncoder> render = [commands renderCommandEncoderWithDescriptor: pass];
		CHECK(render != nil);
		[render endEncoding];
		id<MTLParallelRenderCommandEncoder> parallel = [commands parallelRenderCommandEncoderWithDescriptor: pass];
		CHECK(parallel != nil);
		render = [parallel renderCommandEncoder];
		CHECK(render != nil);
		[render endEncoding];
		[parallel endEncoding];
		[commands commit];
		[commands waitUntilCompleted];
		CHECK(commands.status == MTLCommandBufferStatusCompleted);
		CHECK([pass getSamplePositions: read count: 2] == 2 && read[1].y == positions[1].y);
		[pass setSamplePositions: positions count: 3];
		CHECK([pass getSamplePositions: NULL count: 0] == 0);
		[pass setSamplePositions: positions count: 2];
		MTLSamplePosition invalid = MTLSamplePositionMake(1.0f, 0.25f);
		[pass setSamplePositions: &invalid count: 1];
		CHECK([pass getSamplePositions: NULL count: 0] == 0);
		[pass setSamplePositions: positions count: 2];
		[pass setSamplePositions: NULL count: 0];
		CHECK([pass getSamplePositions: NULL count: 0] == 0);

		// a YES must be backed by textures that can be made
		if (device.supports32BitFloatFiltering) {
			CHECK(makeTexture(device, MTLPixelFormatR32Float) != nil);
			CHECK(makeTexture(device, MTLPixelFormatRGBA32Float) != nil);
		}
		if (device.supportsBCTextureCompression) {
			CHECK(makeTexture(device, MTLPixelFormatBC1_RGBA) != nil);
			CHECK(makeTexture(device, MTLPixelFormatBC7_RGBAUnorm) != nil);
		}

		MTLDeviceLocation location = device.location;
		CHECK(location == MTLDeviceLocationBuiltIn || location == MTLDeviceLocationSlot
			|| location == MTLDeviceLocationExternal || location == MTLDeviceLocationUnspecified);
		if (location == MTLDeviceLocationBuiltIn) {
			CHECK(device.locationNumber == (device.isLowPower ? 0 : 1));
		} else {
			CHECK(device.locationNumber == 0);
		}

		// Apple specifies 0 for built-in GPUs; Vulkan gives no rate for the others either
		CHECK([device respondsToSelector: @selector(maxTransferRate)]);
		if ([device respondsToSelector: @selector(maxTransferRate)]) {
			CHECK(device.maxTransferRate == 0);
		}

		// the timestamp set is the only counter set a device offers here (test counters covers it)
		for (id<MTLCounterSet> set in device.counterSets) {
			CHECK([set.name isEqualToString: MTLCommonCounterSetTimestamp]);
		}
	}
	printf(failures ? "FAILED: %d\n" : "OK\n", failures);
	return failures != 0;
}
