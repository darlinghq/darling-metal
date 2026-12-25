// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#ifndef _METAL_MTLPIXELFORMATINFO_H_
#define _METAL_MTLPIXELFORMATINFO_H_

// MTLPixelFormatGetName(), MTLPixelFormatGetInfo() and MTLPixelFormatGetInfoForDevice() are
// exported by Metal without a declaration in its public headers. The signature and results come from
// black-box observation of macOS 15.8.4 on arm64 and on x86_64 (Rosetta), which agree; see the
// implementation for details.

#import <Foundation/Foundation.h>
#import <Metal/MTLDefines.h>
#import <Metal/MTLDevice.h>
#import <Metal/MTLPixelFormat.h>
#include <stdint.h>

// MTLPixelFormatInfo flags. The device-dependent ones are only reported by
// MTLPixelFormatGetInfoForDevice().
enum {
	MTLPixelFormatInfoFlagValid = 1 << 0,
	MTLPixelFormatInfoFlagWrite = 1 << 1, // device-dependent
	MTLPixelFormatInfoFlagFilter = 1 << 2, // device-dependent
	MTLPixelFormatInfoFlagBlend = 1 << 3, // device-dependent
	MTLPixelFormatInfoFlagColor = 1 << 4, // device-dependent
	MTLPixelFormatInfoFlagDepth = 1 << 5, // device-dependent
	MTLPixelFormatInfoFlagStencil = 1 << 6, // device-dependent
	MTLPixelFormatInfoFlagResolve = 1 << 7, // device-dependent
	MTLPixelFormatInfoFlagMSAA = 1 << 8, // device-dependent
	MTLPixelFormatInfoFlagDepthAndStencil = 1 << 9, // device-dependent
	MTLPixelFormatInfoFlagCompressed = 1 << 10,
	MTLPixelFormatInfoFlagSRGB = 1 << 11,
	MTLPixelFormatInfoFlagASTC = 1 << 12,
	MTLPixelFormatInfoFlagPVRTC = 1 << 13,
	MTLPixelFormatInfoFlagSubsampled = 1 << 14,
	MTLPixelFormatInfoFlagSharedExponent = 1 << 15,
};

// The record returned by value. Its layout is part of the ABI (56 bytes, the same on every 64-bit
// architecture); the field names are ours.
typedef struct MTLPixelFormatInfo {
	// the format's name, as MTLPixelFormatGetName() returns it
	const char* name;
	// MTLPixelFormatInfoFlag* bits
	uint16_t flags;
	// how the components are interpreted (normalized/float, signed or unsigned integer, ...)
	uint8_t typeFlags;
	// further format traits; MTLPixelFormatGetInfoForDevice() clears the low three bits
	uint8_t traitFlags;
	// an identifier shared by formats with the same component layout
	uint64_t layoutClass;
	// bytes per pixel, or per block of a compressed format
	uint64_t bytesPerBlock;
	// block width of a compressed format, otherwise the number of components
	uint8_t blockWidth;
	// MTLPixelFormatGetInfoForDevice() only: bytes per component element of a format that is not compressed
	uint8_t elementSize;
	// block height and depth of a compressed format; MTLPixelFormatGetInfoForDevice() reports the
	// unpacked pixel size in both for a format that is not compressed
	uint64_t blockHeight;
	uint64_t blockDepth;
} MTLPixelFormatInfo;

MTL_EXTERN MTL_EXPORT const char* MTLPixelFormatGetName(MTLPixelFormat pixelFormat);
MTL_EXTERN MTL_EXPORT MTLPixelFormatInfo MTLPixelFormatGetInfo(MTLPixelFormat pixelFormat);
MTL_EXTERN MTL_EXPORT MTLPixelFormatInfo MTLPixelFormatGetInfoForDevice(id<MTLDevice> device, MTLPixelFormat pixelFormat);

#endif // _METAL_MTLPIXELFORMATINFO_H_
