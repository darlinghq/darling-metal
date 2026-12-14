// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

int main(void)
{
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (!device)
			return 77;

		NSString* source = @"#include <metal_stdlib>\n"
			"static int add_one(int n) { return n + 1; }\n"
			"kernel void first(device int* out [[buffer(0)]]) { out[0] = add_one(41); }\n"
			"kernel void second(device int* out [[buffer(0)]]) { out[0] = 17; }\n";
		NSError* error = nil;
		id<MTLLibrary> library = [device newLibraryWithSource:source options:nil error:&error];
		if (!library) {
			NSLog(@"FAIL library: %@", error);
			return 1;
		}
		NSArray<NSString*>* names = library.functionNames;
		NSSet<NSString*>* expected = [NSSet setWithArray:@[@"first", @"second"]];
		if (names.count != expected.count || ![[NSSet setWithArray:names] isEqualToSet:expected]) {
			NSLog(@"FAIL unexpected library names: %@", names);
			return 1;
		}
		for (NSString* name in names) {
			id<MTLFunction> function = [library newFunctionWithName:name];
			if (!function || ![function.name isEqualToString:name]) {
				NSLog(@"FAIL could not resolve %@", name);
				return 1;
			}
			[function release];
		}
		[library release];
		puts("PASS both public library entry points are enumerated and resolve by name");
		return 0;
	}
}
