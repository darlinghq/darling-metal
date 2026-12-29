// Copyright (C) 2026 Lubos Dolezel
// A precompiled library that cannot be read gives no library and an error whose description says more than that, also
// when it is tried again. The error is MTLLibraryErrorCompileFailure, and a correct source compiles afterwards.
// Exits 77 when there is no Metal device.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdio.h>
#include <string.h>

int main(void) {
	int failures = 0;
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (device == nil) {
			return 77;
		}
		// the container is recognized by its first four bytes
		char bytes[4096];
		memset(bytes, 0x5a, sizeof(bytes));
		memcpy(bytes, "MTLB", 4);
		NSString* first = nil;
		for (int i = 0; i < 2; i++) {
			NSError* error = nil;
			dispatch_data_t data = dispatch_data_create(bytes, sizeof(bytes), NULL, DISPATCH_DATA_DESTRUCTOR_DEFAULT);
			id<MTLLibrary> library = [device newLibraryWithData: data error: &error];
			NSString* description = error.localizedDescription;
			printf("%s\n", description.UTF8String ?: "(no error)");
			if (library != nil || description.length == 0 || [description hasSuffix: @"could not be translated"] ||
				![error.domain isEqualToString: MTLLibraryErrorDomain] || error.code != MTLLibraryErrorCompileFailure) {
				printf("FAIL attempt %d\n", i);
				failures++;
			}
			if (first != nil && ![first isEqualToString: description]) {
				printf("FAIL the second attempt gives another reason\n");
				failures++;
			}
			first = [[description copy] autorelease];
			dispatch_release(data);
		}
		NSError* sourceError = nil;
		id<MTLLibrary> sourceLibrary = [device newLibraryWithSource:
			@"kernel void good(device uint* out [[buffer(0)]]) { out[0] = 1; }"
			options: nil error: &sourceError];
		if (sourceLibrary == nil || sourceError != nil) {
			printf("FAIL a correct shader after failures: %s\n",
				sourceError.localizedDescription.UTF8String ?: "(no error)");
			failures++;
		}
		[sourceLibrary release];
	}
	if (failures == 0) {
		printf("PASS\n");
	}
	return failures != 0;
}
