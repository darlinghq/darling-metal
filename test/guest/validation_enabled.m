// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0
// QUIRK test: MTLValidationEnabled(), which Metal exports without declaring it publicly.
//
// Every expectation was observed on macOS 15.8.4 (24H322), Apple M1, both natively (arm64) and
// under Rosetta (x86_64), by calling the function through dlsym; the two runs agree.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

extern BOOL MTLValidationEnabled(void);

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static void validationChecks(void) {
	unsetenv("MTL_DEBUG_LAYER");
	CHECK(!MTLValidationEnabled());
	setenv("MTL_DEBUG_LAYER", "0", 1);
	CHECK(!MTLValidationEnabled());
	setenv("MTL_DEBUG_LAYER", "1", 1);
	CHECK(MTLValidationEnabled());
	unsetenv("MTL_DEBUG_LAYER");
}

int main(void) {
	@autoreleasepool {
		validationChecks();
		if (failures != 0) {
			printf("%d failure(s)\n", failures);
			return 1;
		}
		printf("PASS\n");
		return 0;
	}
}
