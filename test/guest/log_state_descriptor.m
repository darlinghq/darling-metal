// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0
// CFLAGS: -fno-objc-arc -framework Foundation -framework Metal -Wno-deprecated-declarations -Wno-nullability-completeness
//
// Verifies MTLLogStateDescriptor defaults, copy semantics, value-based
// isEqual:/hash, and MTLLogStateErrorDomain.

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void)
{
	@autoreleasepool {
		CHECK(MTLLogStateErrorDomain != nil);
		CHECK([MTLLogStateErrorDomain isEqualToString: @"MTLLogStateErrorDomain"]);

		MTLLogStateDescriptor* d1 = [[MTLLogStateDescriptor alloc] init];
		MTLLogStateDescriptor* d2 = [[MTLLogStateDescriptor alloc] init];
		CHECK(d1 != nil && d2 != nil);

		CHECK(d1.level == MTLLogLevelDebug);
		CHECK(d1.bufferSize == 1048576);

		CHECK([d1 isEqual: d1] == YES);
		CHECK([d1 isEqual: nil] == NO);
		CHECK([d1 isEqual: @"x"] == NO);
		CHECK([d1 isEqual: d2] == YES);
		CHECK([d2 isEqual: d1] == YES);
		CHECK([d1 hash] == [d2 hash]);

		d2.bufferSize = 2048;
		CHECK([d1 isEqual: d2] == NO);
		CHECK([d2 isEqual: d1] == NO);
		CHECK([d1 hash] != [d2 hash]);

		d2.level = MTLLogLevelError;
		MTLLogStateDescriptor* copy = [d2 copy];
		CHECK(copy != nil);
		CHECK(copy != d2);
		CHECK(copy.level == MTLLogLevelError);
		CHECK(copy.bufferSize == 2048);
		CHECK([copy isEqual: d2] == YES);
		CHECK([d2 isEqual: copy] == YES);
		CHECK([copy hash] == [d2 hash]);

		copy.level = MTLLogLevelDebug;
		CHECK(d2.level == MTLLogLevelError);
		CHECK(copy.level == MTLLogLevelDebug);
		CHECK([copy isEqual: d2] == NO);
		CHECK([d2 isEqual: copy] == NO);
		CHECK([copy hash] != [d2 hash]);

		copy.level = MTLLogLevelError;
		CHECK([copy isEqual: d2] == YES);
		CHECK([copy hash] == [d2 hash]);

		copy.bufferSize = 4096;
		CHECK(d2.bufferSize == 2048);
		CHECK(copy.bufferSize == 4096);
		CHECK([copy isEqual: d2] == NO);
		CHECK([d2 isEqual: copy] == NO);
		CHECK([copy hash] != [d2 hash]);

		[copy release];
		[d2 release];
		[d1 release];

		if (failures != 0) {
			printf("%d failure(s)\n", failures);
			return 1;
		}
		printf("PASS\n");
		return 0;
	}
}
