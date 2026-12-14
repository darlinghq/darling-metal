// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include "pipeline_cache_compute_metallib.h"

int main(int argc, char **argv)
{
	@autoreleasepool {
		if (argc != 2)
			return 2;
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (!device)
			return 77;

		NSString* directory = [NSString stringWithUTF8String: argv[1]];
		NSString* path = [directory stringByAppendingPathComponent: @"test #1 %.metallib"];
		NSData* data = [NSData dataWithBytes: pipeline_cache_compute_metallib
		                            length: sizeof(pipeline_cache_compute_metallib)];
		if (![data writeToFile: path atomically: YES])
			return 2;
		if (![device respondsToSelector: @selector(newLibraryWithFile:error:)]) {
			puts("FAIL missing newLibraryWithFile:error:");
			return 1;
		}

		NSError* error = nil;
		id<MTLLibrary> library = [device newLibraryWithFile: path error: &error];
		id<MTLFunction> function = [library newFunctionWithName: @"add_arrays"];
		if (!function || error) {
			NSLog(@"FAIL valid metallib: %@", error);
			return 1;
		}
		[function release];
		[library release];

		NSString* missing = [directory stringByAppendingPathComponent: @"missing.metallib"];
		error = nil;
		if ([device newLibraryWithFile: missing error: &error] || !error) {
			puts("FAIL missing metallib");
			return 1;
		}

		NSString* invalid = [directory stringByAppendingPathComponent: @"invalid.metallib"];
		if (![[NSData dataWithBytes: "invalid" length: 7] writeToFile: invalid atomically: YES])
			return 2;
		error = nil;
		if ([device newLibraryWithFile: invalid error: &error] || !error ||
		    [device newLibraryWithFile: missing error: NULL]) {
			puts("FAIL invalid metallib or NULL error pointer");
			return 1;
		}
		puts("PASS newLibraryWithFile:error:");
		return 0;
	}
}
