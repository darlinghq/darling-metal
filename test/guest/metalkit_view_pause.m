// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0
//
// An MTKView can be paused and run again, have its frame rate changed while it is paused, and be released while it is
// paused. Needs neither a window nor a Metal device.
#import <AppKit/AppKit.h>
#import <MetalKit/MetalKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c, ...) do { if (!(c)) { printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); failures++; } } while (0)

int main(void) {
	setbuf(stdout, NULL);
	for (int i = 0; i < 50; i++) {
		@autoreleasepool {
			MTKView *view = [[MTKView alloc] initWithFrame:NSMakeRect(0, 0, 50, 60) device:nil];
			view.paused = YES;
			view.preferredFramesPerSecond = 30;
			CHECK(view.paused && view.preferredFramesPerSecond == 30, "a paused view takes another frame rate");
			view.paused = NO;
			CHECK(!view.paused, "it runs again");
			view.paused = YES;
			[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.001]];
			[view release];
		}
	}
	if (failures == 0)
		printf("PASS\n");
	return failures ? 1 : 0;
}
