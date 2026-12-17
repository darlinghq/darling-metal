// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0
//
// The private Indium cancellation API supplies a deterministic queue failure without
// needing an external-memory-capable GPU. Everything observed is a Metal property or
// callback, a GPU buffer readback, or the seed of an owned IOSurface.

#import <Foundation/Foundation.h>
#import <IOSurface/IOSurfaceRef.h>
#import <Metal/Metal.h>
#import <Metal/MTLCommandBufferInternal.h>
#import <Metal/MTLDeviceInternal.h>
#import <Metal/MTLIOSurfaceCopy.h>

#include <indium/command-buffer.private.hpp>
#include <indium/device.private.hpp>

#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <cstring>

static void checkCondition(bool result, const char* message)
{
	if (!result) {
		std::fprintf(stderr, "FAIL %s\n", message);
		std::exit(1);
	}
}

static void fill(id<MTLCommandBuffer> commands, id<MTLBuffer> buffer, uint8_t value)
{
	id<MTLBlitCommandEncoder> blit = [commands blitCommandEncoder];
	[blit fillBuffer: buffer range: NSMakeRange(0, buffer.length) value: value];
	[blit endEncoding];
}

static bool allBytes(id<MTLBuffer> buffer, uint8_t value)
{
	const auto* bytes = static_cast<const uint8_t*>(buffer.contents);
	return std::all_of(bytes, bytes + buffer.length, [=](uint8_t actual) { return actual == value; });
}

static void checkExpiredTexture(const std::shared_ptr<Indium::PrivateDevice>& nativeDevice,
                                const std::shared_ptr<Indium::CommandQueue>& nativeQueue,
                                id<MTLCommandQueue> queue)
{
	if (!nativeDevice->supportsDMABufExport()) {
		puts("SKIP expired peer texture requires DMA-BUF and SYNC_FD export");
		return;
	}
	auto descriptor = Indium::TextureDescriptor::texture2DDescriptor(Indium::PixelFormat::RGBA8Unorm, 4, 4, false);
	descriptor.resourceOptions = Indium::ResourceOptions::StorageModePrivate;
	descriptor.usage = Indium::TextureUsage::RenderTarget;
	auto texture = nativeDevice->newVulkanPeerTextureWithExport(descriptor, nullptr);
	checkCondition(!!texture, "allocate the peer admission fixture texture");

	auto native = std::static_pointer_cast<Indium::PrivateCommandBuffer>(nativeQueue->commandBuffer());
	MTLCommandBufferInternal* commands = [[MTLCommandBufferInternal alloc]
		initWithCommandBuffer: native commandQueue: queue];
	native->noteTextureReference(texture);
	texture.reset();
	[commands commit];
	[commands waitUntilCompleted];
	checkCondition(commands.status == MTLCommandBufferStatusError
		&& [commands.error.domain isEqualToString: MTLCommandBufferErrorDomain]
		&& commands.error.code == MTLCommandBufferErrorInvalidResource,
		"normal Metal commit reports a released peer reference as invalid resource");
	[commands release];
	puts("PASS a rejected peer root maps to Metal invalid resource");
}

int main()
{
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (!device) {
			return 77;
		}
		id<MTLCommandQueue> queue = [device newCommandQueue];
		checkCondition(queue != nil, "create a Metal queue");
		auto nativeDevice = std::static_pointer_cast<Indium::PrivateDevice>([(MTLDeviceInternal*)device device]);
		auto nativeQueue = nativeDevice->newCommandQueue();
		auto nativeFailure = std::static_pointer_cast<Indium::PrivateCommandBuffer>(nativeQueue->commandBuffer());
		MTLCommandBufferInternal* failed = [[MTLCommandBufferInternal alloc]
			initWithCommandBuffer: nativeFailure commandQueue: queue];

		id<MTLBuffer> storage = [device newBufferWithLength: 64 options: MTLResourceStorageModeShared];
		checkCondition(storage != nil, "allocate shared readback buffer");
		std::memset(storage.contents, 0, storage.length);
		fill(failed, storage, 0xb1);
		auto surface = IOSurfaceCreate((CFDictionaryRef)@{
			(id)kIOSurfaceWidth: @4,
			(id)kIOSurfaceHeight: @4,
			(id)kIOSurfaceBytesPerElement: @4,
		});
		checkCondition(surface != nullptr, "allocate an owned IOSurface");
		const auto seed = IOSurfaceGetSeed(surface);
		MTLIOSurfaceCopyCommitted(nativeFailure, { { surface, false } });

		checkCondition(failed.status == MTLCommandBufferStatusNotEnqueued && failed.error == nil,
			"new command buffer has no error");
		__block unsigned scheduled = 0;
		__block unsigned completed = 0;
		[failed addScheduledHandler: ^(id<MTLCommandBuffer> commands) {
			checkCondition(commands.status == MTLCommandBufferStatusScheduled && commands.error == nil,
				"scheduled handler runs before terminal error");
			++scheduled;
		}];
		[failed addCompletedHandler: ^(id<MTLCommandBuffer> commands) {
			@autoreleasepool {
				NSError* error = commands.error;
				checkCondition(scheduled == 1 && commands.status == MTLCommandBufferStatusError,
					"completed handler sees terminal error after scheduling");
				checkCondition([error.domain isEqualToString: MTLCommandBufferErrorDomain]
					&& error.code == MTLCommandBufferErrorInternal
					&& [error.localizedDescription rangeOfString: @"cancelled"].location != NSNotFound,
					"translated error preserves the cancellation cause");
				checkCondition(IOSurfaceGetSeed(surface) == seed, "cancelled commands report no IOSurface writes");
				++completed;
			}
		}];
		[failed enqueue];
		checkCondition(nativeFailure->cancel(), "reject the already encoded buffer through Indium");
		[failed waitUntilScheduled];
		[failed waitUntilCompleted];
		checkCondition(scheduled == 1 && completed == 1
			&& failed.status == MTLCommandBufferStatusError
			&& failed.error.code == MTLCommandBufferErrorInternal,
			"waits preserve the terminal status and first error");
		checkCondition(failed.GPUStartTime == 0 && failed.GPUEndTime == 0 && allBytes(storage, 0),
			"rejected commands have no GPU time or readback writes");

		id<MTLCommandBuffer> success = [queue commandBuffer];
		fill(success, storage, 0x7d);
		[success addCompletedHandler: ^(id<MTLCommandBuffer> commands) {
			checkCondition(commands.status == MTLCommandBufferStatusCompleted && commands.error == nil,
				"successful commands keep their completed status and no error");
		}];
		[success commit];
		[success waitUntilCompleted];
		checkCondition(success.status == MTLCommandBufferStatusCompleted && success.error == nil
			&& success.GPUStartTime > 0 && success.GPUEndTime >= success.GPUStartTime
			&& allBytes(storage, 0x7d), "ordinary Metal submission writes the expected bytes");
		puts("PASS Metal status, NSError, callbacks, waits, IOSurface seed, and GPU readback");

		checkExpiredTexture(nativeDevice, nativeQueue, queue);
		CFRelease(surface);
		[failed release];
		[storage release];
		[queue release];
		[device release];
	}
	return 0;
}
