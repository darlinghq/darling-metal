// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MTLDeviceStorageCapabilities_h
#define MTLDeviceStorageCapabilities_h

#import <Metal/MTLDevice.h>

@protocol MTLDeviceStorageCapabilities <MTLDevice>
- (BOOL)_supportsShaderByteAddressing;
- (BOOL)_supportsReadWritePixelFormat:(MTLPixelFormat)pixelFormat;
// The first Vulkan feature that the MPS kernels need and the device lacks, or nil
- (NSString *)_missingMPSShaderFeature;
- (BOOL)_supportsFormatlessShaderWrites:(MTLPixelFormat)pixelFormat;
@end

#endif
