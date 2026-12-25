// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0
// QUIRK test: MTLDataTypeString() and MTLDataTypeGetAlignment(), which Metal exports without declaring it publicly.
//
// Every expectation was observed on macOS 15.8.4 (24H322), Apple M1, both natively (arm64) and
// under Rosetta (x86_64), by calling the function through dlsym; the two runs agree.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

extern NSString* MTLDataTypeString(NSUInteger dataType);
extern NSUInteger MTLDataTypeGetAlignment(NSUInteger dataType);

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static void dataTypeChecks(void) {
	CHECK([MTLDataTypeString(MTLDataTypeNone) isEqualToString: @"MTLDataTypeNone"]);
	CHECK([MTLDataTypeString(MTLDataTypeFloat4) isEqualToString: @"MTLDataTypeFloat4"]);
	CHECK([MTLDataTypeString(MTLDataTypePointer) isEqualToString: @"MTLDataTypePointer"]);
	CHECK([MTLDataTypeString(57) isEqualToString: @"Unknown"]);
	CHECK([MTLDataTypeString(61) isEqualToString: @"Unknown"]);
	CHECK([MTLDataTypeString(135) isEqualToString: @"MTLDataTypeBFloat4x4"]);
	CHECK([MTLDataTypeString(136) isEqualToString: @"Unknown"]);
	CHECK([MTLDataTypeString(100000) isEqualToString: @"Unknown"]);

	CHECK(MTLDataTypeGetAlignment(MTLDataTypeStruct) == 0);
	CHECK(MTLDataTypeGetAlignment(MTLDataTypeFloat) == 4);
	CHECK(MTLDataTypeGetAlignment(MTLDataTypeFloat3) == 16);
	CHECK(MTLDataTypeGetAlignment(MTLDataTypeFloat2x2) == 8);
	CHECK(MTLDataTypeGetAlignment(MTLDataTypeHalf3) == 8);
	CHECK(MTLDataTypeGetAlignment(MTLDataTypeChar3) == 4);
	CHECK(MTLDataTypeGetAlignment(MTLDataTypeBool) == 1);
	CHECK(MTLDataTypeGetAlignment(MTLDataTypeTexture) == 8);
	CHECK(MTLDataTypeGetAlignment(MTLDataTypeLong3) == 32);
	CHECK(MTLDataTypeGetAlignment(MTLDataTypeR8Unorm) == 0);
	CHECK(MTLDataTypeGetAlignment(89) == 0); // double
	CHECK(MTLDataTypeGetAlignment(100000) == 0);
}

int main(void) {
	@autoreleasepool {
		dataTypeChecks();
		if (failures != 0) {
			printf("%d failure(s)\n", failures);
			return 1;
		}
		printf("PASS\n");
		return 0;
	}
}
