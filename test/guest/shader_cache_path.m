// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0
// QUIRK test: MTLGetShaderCachePath(), which Metal exports without declaring it publicly.
//
// Every expectation was observed on macOS 15.8.4 (24H322), Apple M1, both natively (arm64) and
// under Rosetta (x86_64), by calling the function through dlsym; the two runs agree.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

extern NSString* MTLGetShaderCachePath(void);

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static void shaderCacheChecks(void) {
	NSString* path = MTLGetShaderCachePath();
	char directory[1024];
	size_t length = confstr(_CS_DARWIN_USER_CACHE_DIR, directory, sizeof(directory));
	CHECK(length > 0);
	if (length > 0) {
		NSString* expected = [NSString stringWithFormat: @"%s/com.apple.metal", directory];
		CHECK([path isEqualToString: expected]);
	}
	CHECK(MTLGetShaderCachePath() == path);
}

int main(void) {
	@autoreleasepool {
		shaderCacheChecks();
		if (failures != 0) {
			printf("%d failure(s)\n", failures);
			return 1;
		}
		printf("PASS\n");
		return 0;
	}
}
