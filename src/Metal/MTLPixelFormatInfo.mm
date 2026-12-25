// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLPixelFormatInfo.h>
#import <Metal/MTLDeviceInternal.h>
#include <stdlib.h>

// QUIRK: MTLPixelFormatGetName(), MTLPixelFormatGetInfo() and MTLPixelFormatGetInfoForDevice() are
// exported by Metal but not declared in any public header. Their signatures and results come from
// black-box observation of macOS 15.8.4 (24H322) on an Apple M1, calling every MTLPixelFormat value
// from 0 to 1023 natively (arm64) and under Rosetta (x86_64); both runs agree on every field.
// Evidence tier 2 (reproducible observation). Test: test/guest/pixel_format_info.m.
//
// What was observed:
// - MTLPixelFormatGetName() returns a C string, "MTLPixelFormat<name>", and "MTLPixelFormatInvalid"
//   for any value that is not a format.
// - MTLPixelFormatGetInfo() returns a 56-byte record by value (indirect result on both
//   architectures). The table below holds its contents for each format. Any other value gives the
//   record of MTLPixelFormatInvalid: its name and zeros.
// - MTLPixelFormatGetInfoForDevice() takes the device first. For a format the device supports it
//   returns the same record plus device capability flags, with the low three bits of traitFlags
//   cleared and, for a format that is not compressed, elementSize, blockHeight and blockDepth filled
//   from the "device" columns below. For a format the device does not support it returns the record of
//   MTLPixelFormatInvalid. The capability bits were identified by comparing them, format by format, with
//   the pixel format capabilities Apple publishes in the Metal feature set tables (e.g. integer formats
//   lack Filter, Blend and Resolve; B5G6R5Unorm lacks Write; compressed formats have only Filter).
//
// The device columns of Depth24Unorm_Stencil8 and X24_Stencil8 could not be observed, because the M1
// supports neither format. They are inferred (tier 5) from the rule every observed depth/stencil format
// follows: the unpacked size equals the packed size, and the element size is that of the largest aspect.

namespace {

struct PixelFormatEntry {
	NSUInteger format;
	const char* name;
	uint16_t flags;
	uint8_t typeFlags;
	uint8_t traitFlags;
	uint64_t layoutClass;
	uint64_t bytesPerBlock;
	uint8_t blockWidth;
	uint64_t blockHeight;
	uint64_t blockDepth;
	// filled in for a device, for a format that is not compressed
	uint8_t deviceElementSize;
	uint64_t deviceUnpackedSize;
};

// sorted by format
const PixelFormatEntry kPixelFormats[] = {
	{1, "MTLPixelFormatA8Unorm", 0x0001, 0x03, 0x04, 1, 1, 1, 0, 0, 1, 1},
	{10, "MTLPixelFormatR8Unorm", 0x0001, 0x03, 0x07, 1, 1, 1, 0, 0, 1, 1},
	{11, "MTLPixelFormatR8Unorm_sRGB", 0x0801, 0x03, 0x07, 1, 1, 1, 0, 0, 1, 1},
	{12, "MTLPixelFormatR8Snorm", 0x0001, 0x03, 0x04, 1, 1, 1, 0, 0, 1, 1},
	{13, "MTLPixelFormatR8Uint", 0x0001, 0x28, 0x04, 1, 1, 1, 0, 0, 1, 1},
	{14, "MTLPixelFormatR8Sint", 0x0001, 0x14, 0x04, 1, 1, 1, 0, 0, 1, 1},
	{20, "MTLPixelFormatR16Unorm", 0x0001, 0x03, 0x07, 2, 2, 1, 0, 0, 2, 2},
	{22, "MTLPixelFormatR16Snorm", 0x0001, 0x03, 0x07, 2, 2, 1, 0, 0, 2, 2},
	{23, "MTLPixelFormatR16Uint", 0x0001, 0x28, 0x07, 2, 2, 1, 0, 0, 2, 2},
	{24, "MTLPixelFormatR16Sint", 0x0001, 0x14, 0x07, 2, 2, 1, 0, 0, 2, 2},
	{25, "MTLPixelFormatR16Float", 0x0001, 0x03, 0x07, 2, 2, 1, 0, 0, 2, 2},
	{26, "MTLPixelFormatR16Bfloat", 0x0001, 0x03, 0x00, 2, 2, 1, 0, 0, 0, 0},
	{30, "MTLPixelFormatRG8Unorm", 0x0001, 0x03, 0x05, 2, 2, 2, 0, 0, 1, 2},
	{31, "MTLPixelFormatRG8Unorm_sRGB", 0x0801, 0x03, 0x05, 2, 2, 2, 0, 0, 1, 2},
	{32, "MTLPixelFormatRG8Snorm", 0x0001, 0x03, 0x05, 2, 2, 2, 0, 0, 1, 2},
	{33, "MTLPixelFormatRG8Uint", 0x0001, 0x28, 0x05, 2, 2, 2, 0, 0, 1, 2},
	{34, "MTLPixelFormatRG8Sint", 0x0001, 0x14, 0x05, 2, 2, 2, 0, 0, 1, 2},
	{40, "MTLPixelFormatB5G6R5Unorm", 0x0001, 0x03, 0x00, 2, 2, 3, 0, 0, 2, 6},
	{41, "MTLPixelFormatA1BGR5Unorm", 0x0001, 0x03, 0x00, 2, 2, 4, 0, 0, 2, 8},
	{42, "MTLPixelFormatABGR4Unorm", 0x0001, 0x03, 0x00, 2, 2, 4, 0, 0, 2, 8},
	{43, "MTLPixelFormatBGR5A1Unorm", 0x0001, 0x03, 0x00, 2, 2, 4, 0, 0, 2, 8},
	{44, "MTLPixelFormatBGRA4Unorm", 0x0001, 0x03, 0x00, 2, 2, 4, 0, 0, 2, 8},
	{53, "MTLPixelFormatR32Uint", 0x0001, 0x08, 0x04, 3, 4, 1, 0, 0, 4, 4},
	{54, "MTLPixelFormatR32Sint", 0x0001, 0x04, 0x04, 3, 4, 1, 0, 0, 4, 4},
	{55, "MTLPixelFormatR32Float", 0x0001, 0x03, 0x04, 3, 4, 1, 0, 0, 4, 4},
	{60, "MTLPixelFormatRG16Unorm", 0x0001, 0x03, 0x07, 3, 4, 2, 0, 0, 2, 4},
	{62, "MTLPixelFormatRG16Snorm", 0x0001, 0x03, 0x07, 3, 4, 2, 0, 0, 2, 4},
	{63, "MTLPixelFormatRG16Uint", 0x0001, 0x28, 0x07, 3, 4, 2, 0, 0, 2, 4},
	{64, "MTLPixelFormatRG16Sint", 0x0001, 0x14, 0x07, 3, 4, 2, 0, 0, 2, 4},
	{65, "MTLPixelFormatRG16Float", 0x0001, 0x03, 0x07, 3, 4, 2, 0, 0, 2, 4},
	{66, "MTLPixelFormatRG16Bfloat", 0x0001, 0x03, 0x00, 3, 4, 2, 0, 0, 0, 0},
	{70, "MTLPixelFormatRGBA8Unorm", 0x0001, 0x03, 0x07, 3, 4, 4, 0, 0, 1, 4},
	{71, "MTLPixelFormatRGBA8Unorm_sRGB", 0x0801, 0x03, 0x07, 3, 4, 4, 0, 0, 1, 4},
	{72, "MTLPixelFormatRGBA8Snorm", 0x0001, 0x03, 0x07, 3, 4, 4, 0, 0, 1, 4},
	{73, "MTLPixelFormatRGBA8Uint", 0x0001, 0x28, 0x07, 3, 4, 4, 0, 0, 1, 4},
	{74, "MTLPixelFormatRGBA8Sint", 0x0001, 0x14, 0x07, 3, 4, 4, 0, 0, 1, 4},
	{80, "MTLPixelFormatBGRA8Unorm", 0x0001, 0x03, 0x07, 3, 4, 4, 0, 0, 1, 4},
	{81, "MTLPixelFormatBGRA8Unorm_sRGB", 0x0801, 0x03, 0x07, 3, 4, 4, 0, 0, 1, 4},
	{84, "MTLPixelFormatARGB8Unorm", 0x0001, 0x03, 0x00, 3, 4, 4, 0, 0, 1, 4},
	{85, "MTLPixelFormatARGB8Unorm_sRGB", 0x0801, 0x03, 0x00, 3, 4, 4, 0, 0, 1, 4},
	{90, "MTLPixelFormatRGB10A2Unorm", 0x0001, 0x03, 0x07, 3, 4, 4, 0, 0, 4, 4},
	{91, "MTLPixelFormatRGB10A2Uint", 0x0001, 0x28, 0x07, 3, 4, 4, 0, 0, 2, 8},
	{92, "MTLPixelFormatRG11B10Float", 0x0001, 0x03, 0x00, 3, 4, 3, 0, 0, 4, 4},
	{93, "MTLPixelFormatRGB9E5Float", 0x8001, 0x03, 0x00, 3, 4, 3, 0, 0, 4, 4},
	{94, "MTLPixelFormatBGR10A2Unorm", 0x0001, 0x03, 0x07, 3, 4, 4, 0, 0, 4, 4},
	{103, "MTLPixelFormatRG32Uint", 0x0001, 0x08, 0x24, 4, 8, 2, 0, 0, 4, 8},
	{104, "MTLPixelFormatRG32Sint", 0x0001, 0x04, 0x04, 4, 8, 2, 0, 0, 4, 8},
	{105, "MTLPixelFormatRG32Float", 0x0001, 0x03, 0x04, 4, 8, 2, 0, 0, 4, 8},
	{110, "MTLPixelFormatRGBA16Unorm", 0x0001, 0x03, 0x07, 4, 8, 4, 0, 0, 2, 8},
	{112, "MTLPixelFormatRGBA16Snorm", 0x0001, 0x03, 0x07, 4, 8, 4, 0, 0, 2, 8},
	{113, "MTLPixelFormatRGBA16Uint", 0x0001, 0x28, 0x07, 4, 8, 4, 0, 0, 2, 8},
	{114, "MTLPixelFormatRGBA16Sint", 0x0001, 0x14, 0x07, 4, 8, 4, 0, 0, 2, 8},
	{115, "MTLPixelFormatRGBA16Float", 0x0001, 0x03, 0x07, 4, 8, 4, 0, 0, 2, 8},
	{116, "MTLPixelFormatRGBA16Bfloat", 0x0001, 0x03, 0x00, 4, 8, 4, 0, 0, 0, 0},
	{123, "MTLPixelFormatRGBA32Uint", 0x0001, 0x08, 0x04, 5, 16, 4, 0, 0, 4, 16},
	{124, "MTLPixelFormatRGBA32Sint", 0x0001, 0x04, 0x04, 5, 16, 4, 0, 0, 4, 16},
	{125, "MTLPixelFormatRGBA32Float", 0x0001, 0x03, 0x04, 5, 16, 4, 0, 0, 4, 16},
	{130, "MTLPixelFormatBC1_RGBA", 0x0401, 0x43, 0x00, 6, 8, 4, 4, 1, 0, 0},
	{131, "MTLPixelFormatBC1_RGBA_sRGB", 0x0c01, 0x43, 0x00, 6, 8, 4, 4, 1, 0, 0},
	{132, "MTLPixelFormatBC2_RGBA", 0x0401, 0x43, 0x00, 7, 16, 4, 4, 1, 0, 0},
	{133, "MTLPixelFormatBC2_RGBA_sRGB", 0x0c01, 0x43, 0x00, 7, 16, 4, 4, 1, 0, 0},
	{134, "MTLPixelFormatBC3_RGBA", 0x0401, 0x43, 0x00, 8, 16, 4, 4, 1, 0, 0},
	{135, "MTLPixelFormatBC3_RGBA_sRGB", 0x0c01, 0x43, 0x00, 8, 16, 4, 4, 1, 0, 0},
	{140, "MTLPixelFormatBC4_RUnorm", 0x0401, 0x43, 0x00, 9, 8, 4, 4, 1, 0, 0},
	{141, "MTLPixelFormatBC4_RSnorm", 0x0c01, 0x43, 0x00, 9, 8, 4, 4, 1, 0, 0},
	{142, "MTLPixelFormatBC5_RGUnorm", 0x0401, 0x43, 0x00, 10, 16, 4, 4, 1, 0, 0},
	{143, "MTLPixelFormatBC5_RGSnorm", 0x0c01, 0x43, 0x00, 10, 16, 4, 4, 1, 0, 0},
	{150, "MTLPixelFormatBC6H_RGBFloat", 0x0401, 0x43, 0x00, 11, 16, 4, 4, 1, 0, 0},
	{151, "MTLPixelFormatBC6H_RGBUfloat", 0x0401, 0x43, 0x00, 11, 16, 4, 4, 1, 0, 0},
	{152, "MTLPixelFormatBC7_RGBAUnorm", 0x0401, 0x43, 0x00, 12, 16, 4, 4, 1, 0, 0},
	{153, "MTLPixelFormatBC7_RGBAUnorm_sRGB", 0x0c01, 0x43, 0x00, 12, 16, 4, 4, 1, 0, 0},
	{160, "MTLPixelFormatPVRTC_RGB_2BPP", 0x2401, 0x03, 0x00, 13, 8, 8, 4, 1, 0, 0},
	{161, "MTLPixelFormatPVRTC_RGB_2BPP_sRGB", 0x2c01, 0x03, 0x00, 13, 8, 8, 4, 1, 0, 0},
	{162, "MTLPixelFormatPVRTC_RGB_4BPP", 0x2401, 0x03, 0x00, 14, 8, 4, 4, 1, 0, 0},
	{163, "MTLPixelFormatPVRTC_RGB_4BPP_sRGB", 0x2c01, 0x03, 0x00, 14, 8, 4, 4, 1, 0, 0},
	{164, "MTLPixelFormatPVRTC_RGBA_2BPP", 0x2401, 0x03, 0x00, 15, 8, 8, 4, 1, 0, 0},
	{165, "MTLPixelFormatPVRTC_RGBA_2BPP_sRGB", 0x2c01, 0x03, 0x00, 15, 8, 8, 4, 1, 0, 0},
	{166, "MTLPixelFormatPVRTC_RGBA_4BPP", 0x2401, 0x03, 0x00, 16, 8, 4, 4, 1, 0, 0},
	{167, "MTLPixelFormatPVRTC_RGBA_4BPP_sRGB", 0x2c01, 0x03, 0x00, 16, 8, 4, 4, 1, 0, 0},
	{170, "MTLPixelFormatEAC_R11Unorm", 0x0401, 0x03, 0x00, 17, 8, 4, 4, 1, 0, 0},
	{172, "MTLPixelFormatEAC_R11Snorm", 0x0401, 0x03, 0x00, 17, 8, 4, 4, 1, 0, 0},
	{174, "MTLPixelFormatEAC_RG11Unorm", 0x0401, 0x03, 0x00, 18, 16, 4, 4, 1, 0, 0},
	{176, "MTLPixelFormatEAC_RG11Snorm", 0x0401, 0x03, 0x00, 18, 16, 4, 4, 1, 0, 0},
	{178, "MTLPixelFormatEAC_RGBA8", 0x0401, 0x03, 0x00, 19, 16, 4, 4, 1, 0, 0},
	{179, "MTLPixelFormatEAC_RGBA8_sRGB", 0x0c01, 0x03, 0x00, 19, 16, 4, 4, 1, 0, 0},
	{180, "MTLPixelFormatETC2_RGB8", 0x0401, 0x03, 0x00, 20, 8, 4, 4, 1, 0, 0},
	{181, "MTLPixelFormatETC2_RGB8_sRGB", 0x0c01, 0x03, 0x00, 20, 8, 4, 4, 1, 0, 0},
	{182, "MTLPixelFormatETC2_RGB8A1", 0x0401, 0x03, 0x00, 21, 8, 4, 4, 1, 0, 0},
	{183, "MTLPixelFormatETC2_RGB8A1_sRGB", 0x0c01, 0x03, 0x00, 21, 8, 4, 4, 1, 0, 0},
	{185, "MTLPixelFormatASTC_4x2_sRGB", 0x1c01, 0x03, 0x00, 22, 16, 4, 2, 1, 0, 0},
	{186, "MTLPixelFormatASTC_4x4_sRGB", 0x1c01, 0x03, 0x00, 23, 16, 4, 4, 1, 0, 0},
	{187, "MTLPixelFormatASTC_5x4_sRGB", 0x1c01, 0x03, 0x00, 24, 16, 5, 4, 1, 0, 0},
	{188, "MTLPixelFormatASTC_5x5_sRGB", 0x1c01, 0x03, 0x00, 25, 16, 5, 5, 1, 0, 0},
	{189, "MTLPixelFormatASTC_6x5_sRGB", 0x1c01, 0x03, 0x00, 26, 16, 6, 5, 1, 0, 0},
	{190, "MTLPixelFormatASTC_6x6_sRGB", 0x1c01, 0x03, 0x00, 27, 16, 6, 6, 1, 0, 0},
	{191, "MTLPixelFormatASTC_8x4_sRGB", 0x1c01, 0x03, 0x00, 28, 16, 8, 4, 1, 0, 0},
	{192, "MTLPixelFormatASTC_8x5_sRGB", 0x1c01, 0x03, 0x00, 29, 16, 8, 5, 1, 0, 0},
	{193, "MTLPixelFormatASTC_8x6_sRGB", 0x1c01, 0x03, 0x00, 30, 16, 8, 6, 1, 0, 0},
	{194, "MTLPixelFormatASTC_8x8_sRGB", 0x1c01, 0x03, 0x00, 31, 16, 8, 8, 1, 0, 0},
	{195, "MTLPixelFormatASTC_10x5_sRGB", 0x1c01, 0x03, 0x00, 32, 16, 10, 5, 1, 0, 0},
	{196, "MTLPixelFormatASTC_10x6_sRGB", 0x1c01, 0x03, 0x00, 33, 16, 10, 6, 1, 0, 0},
	{197, "MTLPixelFormatASTC_10x8_sRGB", 0x1c01, 0x03, 0x00, 34, 16, 10, 8, 1, 0, 0},
	{198, "MTLPixelFormatASTC_10x10_sRGB", 0x1c01, 0x03, 0x00, 35, 16, 10, 10, 1, 0, 0},
	{199, "MTLPixelFormatASTC_12x10_sRGB", 0x1c01, 0x03, 0x00, 36, 16, 12, 10, 1, 0, 0},
	{200, "MTLPixelFormatASTC_12x12_sRGB", 0x1c01, 0x03, 0x00, 37, 16, 12, 12, 1, 0, 0},
	{203, "MTLPixelFormatASTC_4x2_LDR", 0x1401, 0x03, 0x00, 22, 16, 4, 2, 1, 0, 0},
	{204, "MTLPixelFormatASTC_4x4_LDR", 0x1401, 0x03, 0x00, 23, 16, 4, 4, 1, 0, 0},
	{205, "MTLPixelFormatASTC_5x4_LDR", 0x1401, 0x03, 0x00, 24, 16, 5, 4, 1, 0, 0},
	{206, "MTLPixelFormatASTC_5x5_LDR", 0x1401, 0x03, 0x00, 25, 16, 5, 5, 1, 0, 0},
	{207, "MTLPixelFormatASTC_6x5_LDR", 0x1401, 0x03, 0x00, 26, 16, 6, 5, 1, 0, 0},
	{208, "MTLPixelFormatASTC_6x6_LDR", 0x1401, 0x03, 0x00, 27, 16, 6, 6, 1, 0, 0},
	{209, "MTLPixelFormatASTC_8x4_LDR", 0x1401, 0x03, 0x00, 28, 16, 8, 4, 1, 0, 0},
	{210, "MTLPixelFormatASTC_8x5_LDR", 0x1401, 0x03, 0x00, 29, 16, 8, 5, 1, 0, 0},
	{211, "MTLPixelFormatASTC_8x6_LDR", 0x1401, 0x03, 0x00, 30, 16, 8, 6, 1, 0, 0},
	{212, "MTLPixelFormatASTC_8x8_LDR", 0x1401, 0x03, 0x00, 31, 16, 8, 8, 1, 0, 0},
	{213, "MTLPixelFormatASTC_10x5_LDR", 0x1401, 0x03, 0x00, 32, 16, 10, 5, 1, 0, 0},
	{214, "MTLPixelFormatASTC_10x6_LDR", 0x1401, 0x03, 0x00, 33, 16, 10, 6, 1, 0, 0},
	{215, "MTLPixelFormatASTC_10x8_LDR", 0x1401, 0x03, 0x00, 34, 16, 10, 8, 1, 0, 0},
	{216, "MTLPixelFormatASTC_10x10_LDR", 0x1401, 0x03, 0x00, 35, 16, 10, 10, 1, 0, 0},
	{217, "MTLPixelFormatASTC_12x10_LDR", 0x1401, 0x03, 0x00, 36, 16, 12, 10, 1, 0, 0},
	{218, "MTLPixelFormatASTC_12x12_LDR", 0x1401, 0x03, 0x00, 37, 16, 12, 12, 1, 0, 0},
	{221, "MTLPixelFormatASTC_4x2_HDR", 0x1401, 0x03, 0x00, 22, 16, 4, 2, 1, 0, 0},
	{222, "MTLPixelFormatASTC_4x4_HDR", 0x1401, 0x03, 0x00, 23, 16, 4, 4, 1, 0, 0},
	{223, "MTLPixelFormatASTC_5x4_HDR", 0x1401, 0x03, 0x00, 24, 16, 5, 4, 1, 0, 0},
	{224, "MTLPixelFormatASTC_5x5_HDR", 0x1401, 0x03, 0x00, 25, 16, 5, 5, 1, 0, 0},
	{225, "MTLPixelFormatASTC_6x5_HDR", 0x1401, 0x03, 0x00, 26, 16, 6, 5, 1, 0, 0},
	{226, "MTLPixelFormatASTC_6x6_HDR", 0x1401, 0x03, 0x00, 27, 16, 6, 6, 1, 0, 0},
	{227, "MTLPixelFormatASTC_8x4_HDR", 0x1401, 0x03, 0x00, 28, 16, 8, 4, 1, 0, 0},
	{228, "MTLPixelFormatASTC_8x5_HDR", 0x1401, 0x03, 0x00, 29, 16, 8, 5, 1, 0, 0},
	{229, "MTLPixelFormatASTC_8x6_HDR", 0x1401, 0x03, 0x00, 30, 16, 8, 6, 1, 0, 0},
	{230, "MTLPixelFormatASTC_8x8_HDR", 0x1401, 0x03, 0x00, 31, 16, 8, 8, 1, 0, 0},
	{231, "MTLPixelFormatASTC_10x5_HDR", 0x1401, 0x03, 0x00, 32, 16, 10, 5, 1, 0, 0},
	{232, "MTLPixelFormatASTC_10x6_HDR", 0x1401, 0x03, 0x00, 33, 16, 10, 6, 1, 0, 0},
	{233, "MTLPixelFormatASTC_10x8_HDR", 0x1401, 0x03, 0x00, 34, 16, 10, 8, 1, 0, 0},
	{234, "MTLPixelFormatASTC_10x10_HDR", 0x1401, 0x03, 0x00, 35, 16, 10, 10, 1, 0, 0},
	{235, "MTLPixelFormatASTC_12x10_HDR", 0x1401, 0x03, 0x00, 36, 16, 12, 10, 1, 0, 0},
	{236, "MTLPixelFormatASTC_12x12_HDR", 0x1401, 0x03, 0x00, 37, 16, 12, 12, 1, 0, 0},
	{240, "MTLPixelFormatGBGR422", 0x4401, 0x03, 0x00, 0, 4, 2, 1, 1, 0, 0},
	{241, "MTLPixelFormatBGRG422", 0x4401, 0x03, 0x00, 0, 4, 2, 1, 1, 0, 0},
	{250, "MTLPixelFormatDepth16Unorm", 0x0001, 0x03, 0x00, 0, 2, 1, 0, 0, 2, 2},
	{252, "MTLPixelFormatDepth32Float", 0x0001, 0x03, 0x00, 0, 4, 1, 0, 0, 4, 4},
	{253, "MTLPixelFormatStencil8", 0x0001, 0x28, 0x00, 0, 1, 1, 0, 0, 1, 1},
	{255, "MTLPixelFormatDepth24Unorm_Stencil8", 0x0001, 0x03, 0x00, 38, 4, 2, 0, 0, 4, 4}, // inferred, see above
	{260, "MTLPixelFormatDepth32Float_Stencil8", 0x0001, 0x83, 0x00, 39, 8, 2, 0, 0, 4, 8},
	{261, "MTLPixelFormatX32_Stencil8", 0x0001, 0xa8, 0x00, 39, 1, 1, 0, 0, 1, 1},
	{262, "MTLPixelFormatX24_Stencil8", 0x0001, 0x28, 0x00, 38, 1, 1, 0, 0, 1, 1}, // inferred, see above
	{300, "MTLPixelFormatRGBX8Unorm", 0x0001, 0x03, 0x00, 3, 4, 4, 0, 0, 1, 3},
	{301, "MTLPixelFormatRGBX8Unorm_sRGB", 0x0801, 0x03, 0x00, 3, 4, 4, 0, 0, 1, 3},
	{302, "MTLPixelFormatRGBX8Snorm", 0x0001, 0x03, 0x00, 3, 4, 4, 0, 0, 1, 3},
	{303, "MTLPixelFormatRGBX8Uint", 0x0001, 0x28, 0x00, 3, 4, 4, 0, 0, 1, 3},
	{304, "MTLPixelFormatRGBX8Sint", 0x0001, 0x14, 0x00, 3, 4, 4, 0, 0, 1, 3},
	{313, "MTLPixelFormatRGBX16Uint", 0x0001, 0x28, 0x00, 4, 8, 4, 0, 0, 2, 6},
	{314, "MTLPixelFormatRGBX16Sint", 0x0001, 0x14, 0x00, 4, 8, 4, 0, 0, 2, 6},
	{315, "MTLPixelFormatRGBX16Float", 0x0001, 0x03, 0x00, 4, 8, 4, 0, 0, 2, 6},
	{323, "MTLPixelFormatRGBX32Uint", 0x0001, 0x08, 0x00, 5, 16, 4, 0, 0, 4, 12},
	{324, "MTLPixelFormatRGBX32Sint", 0x0001, 0x04, 0x00, 5, 16, 4, 0, 0, 4, 12},
	{325, "MTLPixelFormatRGBX32Float", 0x0001, 0x03, 0x00, 5, 16, 4, 0, 0, 4, 12},
	{500, "MTLPixelFormatYCBCR8_420_2P", 0x0001, 0x83, 0x07, 43, 1, 3, 0, 0, 2, 6},
	{501, "MTLPixelFormatYCBCR8_422_1P", 0x0001, 0x03, 0x00, 44, 1, 3, 0, 0, 2, 6},
	{502, "MTLPixelFormatYCBCR8_422_2P", 0x0001, 0x83, 0x07, 45, 1, 3, 0, 0, 2, 6},
	{503, "MTLPixelFormatYCBCR8_444_2P", 0x0001, 0x83, 0x07, 46, 1, 3, 0, 0, 2, 6},
	{504, "MTLPixelFormatYCBCR10_444_1P", 0x0001, 0x03, 0x07, 47, 2, 3, 0, 0, 2, 6},
	{505, "MTLPixelFormatYCBCR10_420_2P", 0x0001, 0x83, 0x07, 48, 2, 3, 0, 0, 2, 6},
	{506, "MTLPixelFormatYCBCR10_422_2P", 0x0001, 0x83, 0x07, 49, 2, 3, 0, 0, 2, 6},
	{507, "MTLPixelFormatYCBCR10_444_2P", 0x0001, 0x83, 0x07, 50, 2, 3, 0, 0, 2, 6},
	{508, "MTLPixelFormatYCBCR10_420_2P_PACKED", 0x0001, 0x83, 0x07, 51, 1, 3, 0, 0, 2, 8},
	{509, "MTLPixelFormatYCBCR10_422_2P_PACKED", 0x0001, 0x83, 0x07, 52, 1, 3, 0, 0, 2, 8},
	{510, "MTLPixelFormatYCBCR10_444_2P_PACKED", 0x0001, 0x83, 0x07, 53, 1, 3, 0, 0, 2, 8},
	{520, "MTLPixelFormatYCBCR8_420_2P_sRGB", 0x0801, 0x83, 0x07, 43, 1, 3, 0, 0, 2, 6},
	{521, "MTLPixelFormatYCBCR8_422_1P_sRGB", 0x0801, 0x03, 0x00, 44, 1, 3, 0, 0, 2, 6},
	{522, "MTLPixelFormatYCBCR8_422_2P_sRGB", 0x0801, 0x83, 0x07, 45, 1, 3, 0, 0, 2, 6},
	{523, "MTLPixelFormatYCBCR8_444_2P_sRGB", 0x0801, 0x83, 0x07, 46, 1, 3, 0, 0, 2, 6},
	{524, "MTLPixelFormatYCBCR10_444_1P_sRGB", 0x0801, 0x03, 0x07, 47, 2, 3, 0, 0, 2, 6},
	{525, "MTLPixelFormatYCBCR10_420_2P_sRGB", 0x0801, 0x83, 0x07, 48, 2, 3, 0, 0, 2, 6},
	{526, "MTLPixelFormatYCBCR10_422_2P_sRGB", 0x0801, 0x83, 0x07, 49, 2, 3, 0, 0, 2, 6},
	{527, "MTLPixelFormatYCBCR10_444_2P_sRGB", 0x0801, 0x83, 0x07, 50, 2, 3, 0, 0, 2, 6},
	{528, "MTLPixelFormatYCBCR10_420_2P_PACKED_sRGB", 0x0801, 0x83, 0x07, 51, 1, 3, 0, 0, 2, 8},
	{529, "MTLPixelFormatYCBCR10_422_2P_PACKED_sRGB", 0x0801, 0x83, 0x07, 52, 1, 3, 0, 0, 2, 8},
	{530, "MTLPixelFormatYCBCR10_444_2P_PACKED_sRGB", 0x0801, 0x83, 0x07, 53, 1, 3, 0, 0, 2, 8},
	{540, "MTLPixelFormatRGB8_420_2P", 0x0001, 0x83, 0x07, 0, 1, 3, 0, 0, 2, 6},
	{541, "MTLPixelFormatRGB8_422_2P", 0x0001, 0x83, 0x07, 0, 1, 3, 0, 0, 2, 6},
	{542, "MTLPixelFormatRGB8_444_2P", 0x0001, 0x83, 0x07, 0, 1, 3, 0, 0, 2, 6},
	{543, "MTLPixelFormatRGB10_420_2P", 0x0001, 0x83, 0x07, 0, 2, 3, 0, 0, 2, 6},
	{544, "MTLPixelFormatRGB10_422_2P", 0x0001, 0x83, 0x07, 0, 2, 3, 0, 0, 2, 6},
	{545, "MTLPixelFormatRGB10_444_2P", 0x0001, 0x83, 0x07, 0, 2, 3, 0, 0, 2, 6},
	{546, "MTLPixelFormatRGB10_420_2P_PACKED", 0x0001, 0x83, 0x07, 0, 1, 3, 0, 0, 2, 8},
	{547, "MTLPixelFormatRGB10_422_2P_PACKED", 0x0001, 0x83, 0x07, 0, 1, 3, 0, 0, 2, 8},
	{548, "MTLPixelFormatRGB10_444_2P_PACKED", 0x0001, 0x83, 0x07, 0, 1, 3, 0, 0, 2, 8},
	{550, "MTLPixelFormatRGB10A8_2P_XR10", 0x0001, 0x83, 0x07, 42, 2, 4, 0, 0, 2, 8},
	{551, "MTLPixelFormatRGB10A8_2P_XR10_sRGB", 0x0801, 0x83, 0x07, 42, 2, 4, 0, 0, 2, 8},
	{552, "MTLPixelFormatBGRA10_XR", 0x0001, 0x03, 0x07, 40, 8, 4, 0, 0, 2, 8},
	{553, "MTLPixelFormatBGRA10_XR_sRGB", 0x0801, 0x03, 0x07, 40, 8, 4, 0, 0, 2, 8},
	{554, "MTLPixelFormatBGR10_XR", 0x0001, 0x03, 0x07, 41, 4, 3, 0, 0, 2, 6},
	{555, "MTLPixelFormatBGR10_XR_sRGB", 0x0801, 0x03, 0x07, 41, 4, 3, 0, 0, 2, 6},
	{556, "MTLPixelFormatRGBA16Float_XR", 0x0001, 0x03, 0x00, 4, 8, 4, 0, 0, 2, 8},
	{560, "MTLPixelFormatYCBCRA8_444_1P", 0x0001, 0x03, 0x07, 0, 4, 4, 0, 0, 2, 8},
	{562, "MTLPixelFormatYCBCR8_422_1P_REV", 0x0001, 0x03, 0x07, 0, 1, 3, 0, 0, 2, 6},
	{563, "MTLPixelFormatYCBCR10_444_1P_PQ", 0x0001, 0x03, 0x0f, 0, 2, 3, 0, 0, 2, 6},
	{564, "MTLPixelFormatYCBCR10_420_2P_PQ", 0x0001, 0x83, 0x0f, 0, 2, 3, 0, 0, 2, 6},
	{565, "MTLPixelFormatYCBCR10_422_2P_PQ", 0x0001, 0x83, 0x0f, 0, 2, 3, 0, 0, 2, 6},
	{566, "MTLPixelFormatYCBCR10_444_2P_PQ", 0x0001, 0x83, 0x0f, 0, 2, 3, 0, 0, 2, 6},
	{567, "MTLPixelFormatYCBCR10_420_2P_PACKED_PQ", 0x0001, 0x83, 0x0f, 0, 1, 3, 0, 0, 2, 6},
	{568, "MTLPixelFormatYCBCR10_422_2P_PACKED_PQ", 0x0001, 0x83, 0x0f, 0, 1, 3, 0, 0, 2, 6},
	{569, "MTLPixelFormatYCBCR10_444_2P_PACKED_PQ", 0x0001, 0x83, 0x0f, 0, 1, 3, 0, 0, 2, 6},
	{570, "MTLPixelFormatYCBCR12_420_2P", 0x0001, 0x83, 0x07, 0, 2, 3, 0, 0, 2, 6},
	{571, "MTLPixelFormatYCBCR12_422_2P", 0x0001, 0x83, 0x07, 0, 2, 3, 0, 0, 2, 6},
	{572, "MTLPixelFormatYCBCR12_444_2P", 0x0001, 0x83, 0x07, 0, 2, 3, 0, 0, 2, 6},
	{573, "MTLPixelFormatYCBCR12_420_2P_PQ", 0x0001, 0x83, 0x0f, 0, 2, 3, 0, 0, 2, 6},
	{574, "MTLPixelFormatYCBCR12_422_2P_PQ", 0x0001, 0x83, 0x0f, 0, 2, 3, 0, 0, 2, 6},
	{575, "MTLPixelFormatYCBCR12_444_2P_PQ", 0x0001, 0x83, 0x0f, 0, 2, 3, 0, 0, 2, 6},
	{576, "MTLPixelFormatR10Unorm_X6", 0x0001, 0x03, 0x07, 54, 2, 1, 0, 0, 2, 2},
	{577, "MTLPixelFormatR10Unorm_X6_sRGB", 0x0801, 0x03, 0x07, 54, 2, 1, 0, 0, 2, 2},
	{578, "MTLPixelFormatRG10Unorm_X12", 0x0001, 0x03, 0x03, 55, 4, 2, 0, 0, 2, 4},
	{579, "MTLPixelFormatRG10Unorm_X12_sRGB", 0x0801, 0x03, 0x03, 55, 4, 2, 0, 0, 2, 4},
	{580, "MTLPixelFormatYCBCR12_420_2P_PACKED", 0x0001, 0x83, 0x07, 0, 2, 3, 0, 0, 1, 2},
	{581, "MTLPixelFormatYCBCR12_422_2P_PACKED", 0x0001, 0x83, 0x07, 0, 2, 3, 0, 0, 1, 2},
	{582, "MTLPixelFormatYCBCR12_444_2P_PACKED", 0x0001, 0x83, 0x07, 0, 2, 3, 0, 0, 1, 2},
	{583, "MTLPixelFormatYCBCR12_420_2P_PACKED_PQ", 0x0001, 0x83, 0x0f, 0, 2, 3, 0, 0, 1, 2},
	{584, "MTLPixelFormatYCBCR12_422_2P_PACKED_PQ", 0x0001, 0x83, 0x0f, 0, 2, 3, 0, 0, 1, 2},
	{585, "MTLPixelFormatYCBCR12_444_2P_PACKED_PQ", 0x0001, 0x83, 0x0f, 0, 2, 3, 0, 0, 1, 2},
	{586, "MTLPixelFormatRGB10A2Unorm_sRGB", 0x0801, 0x03, 0x00, 3, 4, 4, 0, 0, 2, 8},
	{587, "MTLPixelFormatRGB10A2Unorm_PQ", 0x0001, 0x03, 0x08, 3, 4, 4, 0, 0, 2, 8},
	{588, "MTLPixelFormatR10Unorm_PACKED", 0x0001, 0x03, 0x07, 0, 1, 1, 0, 0, 2, 2},
	{589, "MTLPixelFormatRG10Unorm_PACKED", 0x0001, 0x03, 0x03, 0, 2, 2, 0, 0, 2, 4},
	{590, "MTLPixelFormatYCBCR10_444_1P_XR", 0x0001, 0x03, 0x07, 0, 2, 3, 0, 0, 1, 2},
	{591, "MTLPixelFormatYCBCR10_420_2P_XR", 0x0001, 0x83, 0x07, 0, 2, 3, 0, 0, 1, 2},
	{592, "MTLPixelFormatYCBCR10_422_2P_XR", 0x0001, 0x83, 0x07, 0, 2, 3, 0, 0, 1, 2},
	{593, "MTLPixelFormatYCBCR10_444_2P_XR", 0x0001, 0x83, 0x07, 0, 2, 3, 0, 0, 1, 2},
	{594, "MTLPixelFormatYCBCR10_420_2P_PACKED_XR", 0x0001, 0x83, 0x07, 0, 1, 3, 0, 0, 1, 1},
	{595, "MTLPixelFormatYCBCR10_422_2P_PACKED_XR", 0x0001, 0x83, 0x07, 0, 1, 3, 0, 0, 1, 1},
	{596, "MTLPixelFormatYCBCR10_444_2P_PACKED_XR", 0x0001, 0x83, 0x07, 0, 1, 3, 0, 0, 1, 1},
	{597, "MTLPixelFormatYCBCR12_420_2P_XR", 0x0001, 0x83, 0x07, 0, 2, 3, 0, 0, 1, 2},
	{598, "MTLPixelFormatYCBCR12_422_2P_XR", 0x0001, 0x83, 0x07, 0, 2, 3, 0, 0, 1, 2},
	{599, "MTLPixelFormatYCBCR12_444_2P_XR", 0x0001, 0x83, 0x07, 0, 2, 3, 0, 0, 1, 2},
	{600, "MTLPixelFormatYCBCR12_420_2P_PACKED_XR", 0x0001, 0x83, 0x07, 0, 2, 3, 0, 0, 1, 2},
	{601, "MTLPixelFormatYCBCR12_422_2P_PACKED_XR", 0x0001, 0x83, 0x07, 0, 2, 3, 0, 0, 1, 2},
	{602, "MTLPixelFormatYCBCR12_444_2P_PACKED_XR", 0x0001, 0x83, 0x07, 0, 2, 3, 0, 0, 1, 2},
	{603, "MTLPixelFormatR12Unorm_X4", 0x0001, 0x03, 0x07, 56, 2, 1, 0, 0, 2, 2},
	{604, "MTLPixelFormatR12Unorm_X4_PQ", 0x0001, 0x03, 0x0f, 56, 2, 1, 0, 0, 2, 2},
	{605, "MTLPixelFormatRG12Unorm_X8", 0x0001, 0x03, 0x07, 0, 4, 2, 0, 0, 2, 4},
	{606, "MTLPixelFormatR10Unorm_X6_PQ", 0x0001, 0x03, 0x0f, 54, 2, 1, 0, 0, 2, 2},
	{607, "MTLPixelFormatYCBCR10_444_1P_HLG", 0x0001, 0x03, 0x17, 0, 2, 3, 0, 0, 0, 0},
	{608, "MTLPixelFormatYCBCR10_420_2P_HLG", 0x0001, 0x83, 0x17, 0, 2, 3, 0, 0, 0, 0},
	{609, "MTLPixelFormatYCBCR10_422_2P_HLG", 0x0001, 0x83, 0x17, 0, 2, 3, 0, 0, 0, 0},
	{610, "MTLPixelFormatYCBCR10_444_2P_HLG", 0x0001, 0x83, 0x17, 0, 2, 3, 0, 0, 0, 0},
	{611, "MTLPixelFormatYCBCR10_420_2P_PACKED_HLG", 0x0001, 0x83, 0x17, 0, 1, 3, 0, 0, 0, 0},
	{612, "MTLPixelFormatYCBCR10_422_2P_PACKED_HLG", 0x0001, 0x83, 0x17, 0, 1, 3, 0, 0, 0, 0},
	{613, "MTLPixelFormatYCBCR10_444_2P_PACKED_HLG", 0x0001, 0x83, 0x17, 0, 1, 3, 0, 0, 0, 0},
	{615, "MTLPixelFormatYCBCR12_420_2P_HLG", 0x0001, 0x83, 0x17, 0, 2, 3, 0, 0, 0, 0},
	{616, "MTLPixelFormatYCBCR12_422_2P_HLG", 0x0001, 0x83, 0x17, 0, 2, 3, 0, 0, 0, 0},
	{617, "MTLPixelFormatYCBCR12_444_2P_HLG", 0x0001, 0x83, 0x17, 0, 2, 3, 0, 0, 0, 0},
	{618, "MTLPixelFormatYCBCR12_420_2P_PACKED_HLG", 0x0001, 0x83, 0x17, 0, 2, 3, 0, 0, 0, 0},
	{619, "MTLPixelFormatYCBCR12_422_2P_PACKED_HLG", 0x0001, 0x83, 0x17, 0, 2, 3, 0, 0, 0, 0},
	{620, "MTLPixelFormatYCBCR12_444_2P_PACKED_HLG", 0x0001, 0x83, 0x17, 0, 2, 3, 0, 0, 0, 0},
	{621, "MTLPixelFormatR10Unorm_X6_HLG", 0x0001, 0x03, 0x17, 0, 2, 1, 0, 0, 0, 0},
	{622, "MTLPixelFormatR12Unorm_X4_HLG", 0x0001, 0x03, 0x17, 0, 2, 1, 0, 0, 0, 0},
	{623, "MTLPixelFormatRGB10A2Unorm_HLG", 0x0001, 0x03, 0x10, 3, 4, 4, 0, 0, 0, 0},
	{624, "MTLPixelFormatRGB10A8_2P", 0x0001, 0x83, 0x07, 42, 2, 4, 0, 0, 0, 0},
	{625, "MTLPixelFormatRGB10A8_2P_sRGB", 0x0801, 0x83, 0x07, 42, 2, 4, 0, 0, 0, 0},
	{626, "MTLPixelFormatRGB10A8_2P_PQ", 0x0001, 0x83, 0x0f, 42, 2, 4, 0, 0, 0, 0},
	{627, "MTLPixelFormatRGB10A8_2P_HLG", 0x0001, 0x83, 0x17, 42, 2, 4, 0, 0, 0, 0},
	{628, "MTLPixelFormatBGR10A2Unorm_sRGB", 0x0801, 0x03, 0x00, 3, 4, 4, 0, 0, 2, 8},
	{629, "MTLPixelFormatBGR10A2Unorm_PQ", 0x0001, 0x03, 0x08, 3, 4, 4, 0, 0, 2, 8},
	{630, "MTLPixelFormatBGRA10Uint_PACKED", 0x0001, 0x28, 0x03, 0, 8, 4, 0, 0, 0, 0},
	{631, "MTLPixelFormatBGRA10_XR_PACKED", 0x0001, 0x03, 0x03, 0, 8, 4, 0, 0, 0, 0},
	{632, "MTLPixelFormatBGRA10_XR_PACKED_sRGB", 0x0801, 0x03, 0x03, 0, 8, 4, 0, 0, 0, 0},
	{633, "MTLPixelFormatBGRA10Unorm_PACKED", 0x0001, 0x03, 0x03, 0, 8, 4, 0, 0, 0, 0},
	{634, "MTLPixelFormatBGRA10Unorm_PACKED_sRGB", 0x0801, 0x03, 0x03, 0, 8, 4, 0, 0, 0, 0},
	{635, "MTLPixelFormatBGRA10Unorm_PACKED_HLG", 0x0001, 0x03, 0x13, 0, 8, 4, 0, 0, 0, 0},
	{636, "MTLPixelFormatBGRA10Unorm_PACKED_PQ", 0x0001, 0x03, 0x0b, 0, 8, 4, 0, 0, 0, 0},
	{637, "MTLPixelFormatBGRA10Uint", 0x0001, 0x28, 0x03, 40, 8, 4, 0, 0, 0, 0},
	{638, "MTLPixelFormatBGRA10Unorm", 0x0001, 0x03, 0x03, 40, 8, 4, 0, 0, 0, 0},
	{639, "MTLPixelFormatBGRA10Unorm_sRGB", 0x0801, 0x03, 0x03, 40, 8, 4, 0, 0, 0, 0},
	{640, "MTLPixelFormatBGRA10Unorm_HLG", 0x0001, 0x03, 0x13, 40, 8, 4, 0, 0, 0, 0},
	{641, "MTLPixelFormatBGRA10Unorm_PQ", 0x0001, 0x03, 0x0b, 40, 8, 4, 0, 0, 0, 0},
	{642, "MTLPixelFormatR10Uint_X6", 0x0001, 0x28, 0x07, 54, 2, 1, 0, 0, 0, 0},
	{643, "MTLPixelFormatR10Uint_PACKED", 0x0001, 0x28, 0x07, 0, 1, 1, 0, 0, 0, 0},
	{644, "MTLPixelFormatRG10Uint_X12", 0x0001, 0x28, 0x03, 55, 4, 2, 0, 0, 0, 0},
	{645, "MTLPixelFormatRG10Uint_PACKED", 0x0001, 0x28, 0x03, 0, 2, 2, 0, 0, 0, 0},
};

const char* const kInvalidName = "MTLPixelFormatInvalid";

constexpr uint16_t kDeviceFlags = MTLPixelFormatInfoFlagWrite | MTLPixelFormatInfoFlagFilter | MTLPixelFormatInfoFlagBlend
	| MTLPixelFormatInfoFlagColor | MTLPixelFormatInfoFlagDepth | MTLPixelFormatInfoFlagStencil | MTLPixelFormatInfoFlagResolve
	| MTLPixelFormatInfoFlagMSAA | MTLPixelFormatInfoFlagDepthAndStencil;
constexpr uint8_t kDeviceClearedTraitFlags = 0x07;

// the observed layout; 32-bit slices (which have no Metal device) lay the record out naturally
#if __LP64__
static_assert(sizeof(MTLPixelFormatInfo) == 56, "MTLPixelFormatInfo is 56 bytes");
static_assert(offsetof(MTLPixelFormatInfo, flags) == 8, "flags at 8");
static_assert(offsetof(MTLPixelFormatInfo, layoutClass) == 16, "layoutClass at 16");
static_assert(offsetof(MTLPixelFormatInfo, bytesPerBlock) == 24, "bytesPerBlock at 24");
static_assert(offsetof(MTLPixelFormatInfo, blockWidth) == 32, "blockWidth at 32");
static_assert(offsetof(MTLPixelFormatInfo, elementSize) == 33, "elementSize at 33");
static_assert(offsetof(MTLPixelFormatInfo, blockHeight) == 40, "blockHeight at 40");
static_assert(offsetof(MTLPixelFormatInfo, blockDepth) == 48, "blockDepth at 48");
#endif

int compareEntry(const void* key, const void* element)
{
	NSUInteger format = *static_cast<const NSUInteger*>(key);
	NSUInteger other = static_cast<const PixelFormatEntry*>(element)->format;
	return format < other ? -1 : (format > other ? 1 : 0);
}

const PixelFormatEntry* findEntry(MTLPixelFormat pixelFormat)
{
	NSUInteger key = pixelFormat;
	return static_cast<const PixelFormatEntry*>(bsearch(&key, kPixelFormats, sizeof(kPixelFormats) / sizeof(*kPixelFormats),
		sizeof(*kPixelFormats), compareEntry));
}

MTLPixelFormatInfo invalidInfo(void)
{
	MTLPixelFormatInfo info = {};
	info.name = kInvalidName;
	return info;
}

MTLPixelFormatInfo infoFromEntry(const PixelFormatEntry* entry)
{
	MTLPixelFormatInfo info = {};
	info.name = entry->name;
	info.flags = entry->flags;
	info.typeFlags = entry->typeFlags;
	info.traitFlags = entry->traitFlags;
	info.layoutClass = entry->layoutClass;
	info.bytesPerBlock = entry->bytesPerBlock;
	info.blockWidth = entry->blockWidth;
	info.blockHeight = entry->blockHeight;
	info.blockDepth = entry->blockDepth;
	return info;
}

#if DARLING_METAL_ENABLED
// The capability flags for what the device can do with the format.
uint16_t deviceFlags(MTLDeviceInternal* device, MTLPixelFormat pixelFormat)
{
	Indium::PixelFormatCapability capabilities = device.device->pixelFormatCapabilities(static_cast<Indium::PixelFormat>(pixelFormat));
	if (!capabilities) {
		return 0;
	}
	struct {
		Indium::PixelFormatCapability capability;
		uint16_t flag;
	} const mapping[] = {
		{Indium::PixelFormatCapability::Write, MTLPixelFormatInfoFlagWrite},
		{Indium::PixelFormatCapability::Filter, MTLPixelFormatInfoFlagFilter},
		{Indium::PixelFormatCapability::Blend, MTLPixelFormatInfoFlagBlend},
		{Indium::PixelFormatCapability::Color, MTLPixelFormatInfoFlagColor},
		{Indium::PixelFormatCapability::Depth, MTLPixelFormatInfoFlagDepth},
		{Indium::PixelFormatCapability::Stencil, MTLPixelFormatInfoFlagStencil},
		{Indium::PixelFormatCapability::Resolve, MTLPixelFormatInfoFlagResolve},
		{Indium::PixelFormatCapability::MSAA, MTLPixelFormatInfoFlagMSAA},
	};
	uint16_t flags = 0;
	for (const auto& entry: mapping) {
		if (!!(capabilities & entry.capability)) {
			flags |= entry.flag;
		}
	}
	if ((flags & MTLPixelFormatInfoFlagDepth) && (flags & MTLPixelFormatInfoFlagStencil)) {
		flags |= MTLPixelFormatInfoFlagDepthAndStencil;
	}
	// supported, even if the device can do nothing beyond sampling it
	return flags | MTLPixelFormatInfoFlagValid;
}
#endif

}

const char* MTLPixelFormatGetName(MTLPixelFormat pixelFormat)
{
	const PixelFormatEntry* entry = findEntry(pixelFormat);
	return entry != NULL ? entry->name : kInvalidName;
}

MTLPixelFormatInfo MTLPixelFormatGetInfo(MTLPixelFormat pixelFormat)
{
	const PixelFormatEntry* entry = findEntry(pixelFormat);
	return entry != NULL ? infoFromEntry(entry) : invalidInfo();
}

MTLPixelFormatInfo MTLPixelFormatGetInfoForDevice(id<MTLDevice> device, MTLPixelFormat pixelFormat)
{
	const PixelFormatEntry* entry = findEntry(pixelFormat);
	if (entry == NULL) {
		return invalidInfo();
	}

	uint16_t flags = 0;
#if DARLING_METAL_ENABLED
	if ([(id)device isKindOfClass: [MTLDeviceInternal class]]) {
		flags = deviceFlags((MTLDeviceInternal*)device, pixelFormat);
	}
#endif
	if (flags == 0) {
		// the device cannot create textures of the format (or there is no device to ask)
		return invalidInfo();
	}

	MTLPixelFormatInfo info = infoFromEntry(entry);
	info.flags = (info.flags & ~kDeviceFlags) | (flags & kDeviceFlags);
	info.traitFlags &= ~kDeviceClearedTraitFlags;
	if ((info.flags & MTLPixelFormatInfoFlagCompressed) == 0) {
		info.elementSize = entry->deviceElementSize;
		info.blockHeight = entry->deviceUnpackedSize;
		info.blockDepth = entry->deviceUnpackedSize;
	}
	return info;
}
