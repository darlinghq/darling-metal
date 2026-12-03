// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0
//
// Copyright (C) 2026 Lubos Dolezel
// Every Metal device is in the IORegistry under its registryID, with the PCI ids Vulkan reports, the way Dawn finds them
// (src/dawn/native/metal/PhysicalDeviceMTL.mm, GetDeviceIORegistryPCIInfo): IORegistryEntryIDMatching([device registryID]),
// IOServiceGetMatchingService, then IORegistryEntrySearchCFProperty (kIOServicePlane, recursively and through the parents)
// for the "vendor-id" and "device-id" data. Dawn falls back to looking for a vendor name (AMD, Apple, Radeon, Intel,
// Geforce, Quadro) in the device name only when that fails, so a GPU with another name (a Qualcomm Adreno) needs the
// registry entry. The test checks, for every device:
//   - the entry exists, is an IOAccelerator and has the registry ID the device reports;
//   - "vendor-id" and "device-id" are 4 bytes of data;
//   - two devices have two different registry IDs.
// The ids must be the ones Vulkan reports: pass the vendorID and deviceID of the default device in hex (as vulkaninfo
// prints them) to compare. It also prints whether Dawn's name fallback would have found a vendor for the device name,
// which is what the registry entry makes unnecessary.
// Usage: device_registry_entry [vendorID deviceID]. Exits 77 when there is no Metal device.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <IOKit/IOKitLib.h>
#include <stdlib.h>
#include <string.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

// the data of a property of an entry as the number the 4 little-endian bytes make, or -1
static long long pciProperty(io_service_t entry, const char* key) {
	CFStringRef name = CFStringCreateWithCString(NULL, key, kCFStringEncodingUTF8);
	CFTypeRef value = IORegistryEntrySearchCFProperty(entry, kIOServicePlane, name, NULL, kIORegistryIterateRecursively | kIORegistryIterateParents);
	CFRelease(name);
	long long result = -1;
	if (value && CFGetTypeID(value) == CFDataGetTypeID() && CFDataGetLength(value) == 4) {
		uint32_t number;
		CFDataGetBytes(value, CFRangeMake(0, 4), (UInt8*)&number);
		result = number;
	}
	if (value) {
		CFRelease(value);
	}
	return result;
}

static BOOL dawnNameFallbackFindsVendor(NSString* name) {
	for (NSString* vendor in @[@"AMD", @"Apple", @"Radeon", @"Intel", @"Geforce", @"Quadro"]) {
		if ([name rangeOfString:vendor].location != NSNotFound) {
			return YES;
		}
	}
	return NO;
}

int main(int argc, char** argv) {
	@autoreleasepool {
		NSArray<id<MTLDevice>>* devices = MTLCopyAllDevices();
		if (devices.count == 0) { printf("SKIP no Metal device\n"); return 77; }
		id<MTLDevice> defaultDevice = MTLCreateSystemDefaultDevice();

		NSMutableSet* seenIDs = [NSMutableSet set];
		for (id<MTLDevice> device in devices) {
			uint64_t registryID = device.registryID;
			io_service_t entry = IOServiceGetMatchingService(kIOMasterPortDefault, IORegistryEntryIDMatching(registryID));
			printf("device \"%s\" registryID 0x%llx: ", device.name.UTF8String, registryID);
			CHECK(entry != IO_OBJECT_NULL);
			if (entry == IO_OBJECT_NULL) {
				continue;
			}
			uint64_t entryID = 0;
			CHECK(IORegistryEntryGetRegistryEntryID(entry, &entryID) == KERN_SUCCESS && entryID == registryID);
			CHECK(IOObjectConformsTo(entry, "IOAccelerator"));

			long long vendor = pciProperty(entry, "vendor-id");
			long long deviceID = pciProperty(entry, "device-id");
			CHECK(vendor >= 0 && deviceID >= 0);
			printf("vendor-id 0x%llx device-id 0x%llx, Dawn's name fallback %s\n", vendor, deviceID,
			       dawnNameFallbackFindsVendor(device.name) ? "finds a vendor" : "FINDS NO VENDOR (the registry entry is what Dawn needs)");

			CHECK(![seenIDs containsObject:@(registryID)]);
			[seenIDs addObject:@(registryID)];

			if (argc == 3 && device == defaultDevice) {
				CHECK(vendor == (long long)strtoull(argv[1], NULL, 16));
				CHECK(deviceID == (long long)strtoull(argv[2], NULL, 16));
				printf("  compared with Vulkan's vendorID %s deviceID %s\n", argv[1], argv[2]);
			}
			IOObjectRelease(entry);
		}
		CHECK(seenIDs.count == devices.count);

		if (failures) { printf("FAILED (%d)\n", failures); return 1; }
		printf("PASS\n");
		return 0;
	}
}
