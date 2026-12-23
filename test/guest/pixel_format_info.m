// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0
// QUIRK test: MTLPixelFormatGetName(), MTLPixelFormatGetInfo() and MTLPixelFormatGetInfoForDevice(), which
// Metal exports without declaring them publicly.
//
// Every expectation was observed on macOS 15.8.4 (24H322), Apple M1, both natively (arm64) and
// under Rosetta (x86_64), by calling the functions through dlsym; the two runs agree.
// The device expectations only check what any device reports (unsupported formats, flags that keep
// their meaning), since the capability flags themselves depend on the GPU.
// Exits 77 for the device checks when there is no Metal device (the other checks still run first).
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
	const char* name;
	uint16_t flags;
	uint8_t typeFlags;
	uint8_t traitFlags;
	uint64_t layoutClass;
	uint64_t bytesPerBlock;
	uint8_t blockWidth;
	uint8_t elementSize;
	uint64_t blockHeight;
	uint64_t blockDepth;
} PixelFormatInfo;

extern const char* MTLPixelFormatGetName(MTLPixelFormat pixelFormat);
extern PixelFormatInfo MTLPixelFormatGetInfo(MTLPixelFormat pixelFormat);
extern PixelFormatInfo MTLPixelFormatGetInfoForDevice(id<MTLDevice> device, MTLPixelFormat pixelFormat);

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static void pixelFormatChecks(void) {
	CHECK(sizeof(PixelFormatInfo) == 56);
	CHECK(strcmp(MTLPixelFormatGetName(MTLPixelFormatRGBA8Unorm), "MTLPixelFormatRGBA8Unorm") == 0);
	CHECK(strcmp(MTLPixelFormatGetName(MTLPixelFormatInvalid), "MTLPixelFormatInvalid") == 0);
	CHECK(strcmp(MTLPixelFormatGetName(2), "MTLPixelFormatInvalid") == 0);
	CHECK(strcmp(MTLPixelFormatGetName(1023), "MTLPixelFormatInvalid") == 0);

	PixelFormatInfo info = MTLPixelFormatGetInfo(MTLPixelFormatRGBA8Unorm);
	CHECK(strcmp(info.name, "MTLPixelFormatRGBA8Unorm") == 0);
	CHECK(info.name == MTLPixelFormatGetName(MTLPixelFormatRGBA8Unorm));
	CHECK(info.flags == 0x0001 && info.typeFlags == 0x03 && info.traitFlags == 0x07);
	CHECK(info.layoutClass == 3 && info.bytesPerBlock == 4 && info.blockWidth == 4);
	CHECK(info.elementSize == 0 && info.blockHeight == 0 && info.blockDepth == 0);

	info = MTLPixelFormatGetInfo(MTLPixelFormatRGBA8Unorm_sRGB);
	CHECK(info.flags == 0x0801);

	info = MTLPixelFormatGetInfo(MTLPixelFormatDepth32Float_Stencil8);
	CHECK(info.flags == 0x0001 && info.typeFlags == 0x83 && info.layoutClass == 39 && info.bytesPerBlock == 8 && info.blockWidth == 2);

	info = MTLPixelFormatGetInfo(MTLPixelFormatBC1_RGBA);
	CHECK(info.flags == 0x0401 && info.typeFlags == 0x43 && info.bytesPerBlock == 8);
	CHECK(info.blockWidth == 4 && info.blockHeight == 4 && info.blockDepth == 1);

	info = MTLPixelFormatGetInfo(MTLPixelFormatASTC_8x5_LDR);
	CHECK(info.flags == 0x1401 && info.bytesPerBlock == 16);
	CHECK(info.blockWidth == 8 && info.blockHeight == 5 && info.blockDepth == 1);

	info = MTLPixelFormatGetInfo(MTLPixelFormatRGB9E5Float);
	CHECK(info.flags == 0x8001);

	info = MTLPixelFormatGetInfo(2);
	CHECK(strcmp(info.name, "MTLPixelFormatInvalid") == 0);
	CHECK(info.flags == 0 && info.bytesPerBlock == 0 && info.blockWidth == 0);
}

static int deviceChecks(void) {
	id<MTLDevice> device = MTLCreateSystemDefaultDevice();
	if (device == nil) {
		return 77;
	}

	// a value that is no format gives the invalid record
	PixelFormatInfo info = MTLPixelFormatGetInfoForDevice(device, 2);
	CHECK(strcmp(info.name, "MTLPixelFormatInvalid") == 0 && info.flags == 0);

	// every Metal device supports RGBA8Unorm as a filterable, blendable color render target
	info = MTLPixelFormatGetInfoForDevice(device, MTLPixelFormatRGBA8Unorm);
	CHECK(strcmp(info.name, "MTLPixelFormatRGBA8Unorm") == 0);
	CHECK((info.flags & 0x001) && (info.flags & 0x004) && (info.flags & 0x008) && (info.flags & 0x010));
	CHECK(info.typeFlags == 0x03 && info.traitFlags == 0x00);
	CHECK(info.layoutClass == 3 && info.bytesPerBlock == 4 && info.blockWidth == 4);
	CHECK(info.elementSize == 1 && info.blockHeight == 4 && info.blockDepth == 4);

	// integer formats never filter, blend or resolve
	info = MTLPixelFormatGetInfoForDevice(device, MTLPixelFormatR32Uint);
	CHECK((info.flags & 0x001) && !(info.flags & (0x004 | 0x008 | 0x080)));

	// depth formats are no color targets and are never written by shaders
	info = MTLPixelFormatGetInfoForDevice(device, MTLPixelFormatDepth32Float);
	CHECK((info.flags & 0x001) && (info.flags & 0x020) && !(info.flags & (0x002 | 0x010)));

	// the device-independent flags are kept
	info = MTLPixelFormatGetInfoForDevice(device, MTLPixelFormatBGRA8Unorm_sRGB);
	CHECK((info.flags & 0x0801) == 0x0801);

	// a format the device cannot create textures of gives the invalid record
	if (!device.depth24Stencil8PixelFormatSupported) {
		info = MTLPixelFormatGetInfoForDevice(device, MTLPixelFormatDepth24Unorm_Stencil8);
		CHECK(strcmp(info.name, "MTLPixelFormatInvalid") == 0 && info.flags == 0);
	}
	return 0;
}

int main(void) {
	@autoreleasepool {
		pixelFormatChecks();
		int deviceResult = deviceChecks();
		if (failures != 0) {
			printf("%d failure(s)\n", failures);
			return 1;
		}
		if (deviceResult == 77) {
			printf("SKIP device checks: no Metal device\n");
			return 77;
		}
		printf("PASS\n");
		return 0;
	}
}
