// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Metal/Metal.h>
#include <assert.h>
#include <dlfcn.h>
#include <stdio.h>

typedef id<MTLDevice> (*RegistryLookup)(uint64_t);

int main(void)
{
	@autoreleasepool {
		RegistryLookup lookup = (RegistryLookup)dlsym(RTLD_DEFAULT, "MTLCopyDeviceForRegistryID");
		assert(lookup != NULL);
		assert(lookup(0) == nil);

		NSArray<id<MTLDevice>>* devices = MTLCopyAllDevices();
		NSMutableSet<NSNumber*>* identifiers = [NSMutableSet set];
		for (id<MTLDevice> device in devices) {
			uint64_t identifier = device.registryID;
			assert(identifier != 0 && ![identifiers containsObject:@(identifier)]);
			[identifiers addObject:@(identifier)];

			NSUInteger retains = [device retainCount];
			id<MTLDevice> found = lookup(identifier);
			assert(found == device && found.registryID == identifier);
			assert([device retainCount] == retains + 1);
			[found release];
			assert([device retainCount] == retains);
		}

		uint64_t unknown = UINT64_MAX;
		while ([identifiers containsObject:@(unknown)]) {
			--unknown;
		}
		assert(lookup(unknown) == nil);
		NSUInteger deviceCount = devices.count;
		[devices release];
		printf("PASS Metal registry lookup for %lu device(s) and unknown identifiers\n",
		       (unsigned long)deviceCount);
	}
	return 0;
}
