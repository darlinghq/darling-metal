// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLAPITypes.h>
#import <Metal/Metal.h>
#if DARLING_METAL_ENABLED
#include <indium/indium.hpp>
#endif
#import <Metal/MTLDeviceInternal.h>
#import <Metal/stubs.h>

#if DARLING_METAL_ENABLED

// TODO: add some extension here that MetalKit needs.
//
// because MetalKit gets loaded after we do, it has no way to tell us what extensions it needs.
// so, we have to hardcode it here and always require those extensions, even if we don't actually
// use MetalKit. TODO: find some way to avoid hardcoding these extensions.
static const char* additionalExtensions[] = {
	// we don't render to these directly; see CAMetalDrawable.mm (in Cocotron's QuartzCore) for more details
	//"VK_KHR_xlib_surface",
	//"VK_KHR_surface",
	//"VK_KHR_swapchain",
};

// set once Indium::init has run. A process that never asked for a device never initialises Indium,
// so the exit-time teardown has to know whether there is anything to tear down.
static bool indiumInitialized = false;

void ensureMetalInitialized(void) {
	static dispatch_once_t onceToken = 0;
	dispatch_once(&onceToken, ^{
		bool enableValidation = false;

		if (getenv("METAL_INDIUM_VALIDATION")) {
			enableValidation = true;
		}

		Indium::init(additionalExtensions, sizeof(additionalExtensions) / sizeof(*additionalExtensions), enableValidation);
		indiumInitialized = true;
	});
};

__attribute__((destructor))
static void finitMetal(void) {
	MTLDeviceDestroyAll();
	if (indiumInitialized) {
		Indium::finit();
	}
};

#endif

MTL_EXTERN NSErrorDomain const MTLDeviceErrorDomain = @"MTLDeviceErrorDomain";
MTL_EXTERN NSErrorDomain const MTLDynamicLibraryDomain = @"MTLDynamicLibraryDomain";
MTL_EXTERN NSErrorDomain const MTLIOErrorDomain = @"MTLIOError";
MTL_EXTERN NSErrorDomain const MTLLogStateErrorDomain = @"MTLLogStateErrorDomain";
MTL_EXTERN NSErrorDomain const MTLTensorDomain = @"MTLTensorDomain";
MTL_EXTERN NSErrorDomain const MTL4CommandQueueErrorDomain = @"MTL4CommandQueueErrorDomain";

// Writing Metal's compressed file containers is not implemented: a context cannot be made, which the
// declared nullability of MTLIOCreateCompressionContext() allows.
MTL_EXTERN size_t MTLIOCompressionContextDefaultChunkSize(void)
{
	return 65536;
}

MTL_EXTERN MTLIOCompressionContext MTLIOCreateCompressionContext(const char* path, MTLIOCompressionMethod type, size_t chunkSize)
{
	return NULL;
}

MTL_EXTERN void MTLIOCompressionContextAppendData(MTLIOCompressionContext context, const void* data, size_t size)
{
}

MTL_EXTERN MTLIOCompressionStatus MTLIOFlushAndDestroyCompressionContext(MTLIOCompressionContext context)
{
	return MTLIOCompressionStatusError;
}
