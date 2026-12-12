// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
//
// Regression test: Metal exports string constants that the public SDK headers declare and that
// Xcode-era clients import. Without them the executable does not link or load (missing symbol).
// Expected values were observed at runtime by printing each constant on macOS's own Metal in a test guest.
// Build as a Darwin executable linked against CoreFoundation, Foundation and Metal, then run inside Darling.

#import <Foundation/Foundation.h>
#include <stdio.h>

static int failures;

extern NSString *const MTLCommandBufferEncoderInfoErrorKey;

static void checkValue(const char *name, NSString *actual, NSString *expected)
{
	if (![actual isEqualToString: expected]) {
		printf("FAIL %s\n", name);
		failures++;
	}
}

int main(void)
{
	@autoreleasepool {
		checkValue("MTLCommandBufferEncoderInfoErrorKey", MTLCommandBufferEncoderInfoErrorKey, @"MTLCommandBufferEncoderInfoErrorKey");
	}
	printf(failures ? "FAILED\n" : "PASSED\n");
	return failures != 0;
}
