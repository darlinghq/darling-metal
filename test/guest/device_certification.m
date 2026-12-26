// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0
// CFLAGS: -fno-objc-arc -framework Foundation -framework Metal -Wno-deprecated-declarations -Wno-nullability-completeness
//
// Verifies the MTLDeviceCertification constants and NSProcessInfo
// (NSDeviceCertification) category methods. Expected values match
// clean-room probes p-mtlcert and r1 (values.tsv).

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void)
{
	@autoreleasepool {
		CHECK(NSDeviceCertificationiPhonePerformanceGaming == 1);
		CHECK(NSProcessPerformanceProfileDefault == 0);
		CHECK(NSProcessPerformanceProfileSustained == 1);
		CHECK(NSProcessInfoPerformanceProfileDidChangeNotification != nil);
		CHECK([NSProcessInfoPerformanceProfileDidChangeNotification isEqualToString: @"com.apple.system.performance_profile_changed"]);

		NSProcessInfo* pi = [NSProcessInfo processInfo];
		CHECK(pi != nil);
		CHECK([pi respondsToSelector: @selector(isDeviceCertifiedFor:)]);
		CHECK([pi respondsToSelector: @selector(hasPerformanceProfile:)]);

		CHECK([pi isDeviceCertifiedFor: NSDeviceCertificationiPhonePerformanceGaming] == NO);
		CHECK([pi isDeviceCertifiedFor: (NSDeviceCertification)0] == NO);
		CHECK([pi isDeviceCertifiedFor: (NSDeviceCertification)2] == NO);
		CHECK([pi isDeviceCertifiedFor: (NSDeviceCertification)-1] == NO);
		CHECK([pi isDeviceCertifiedFor: (NSDeviceCertification)999] == NO);

		CHECK([pi hasPerformanceProfile: NSProcessPerformanceProfileDefault] == YES);
		CHECK([pi hasPerformanceProfile: NSProcessPerformanceProfileSustained] == NO);
		CHECK([pi hasPerformanceProfile: (NSProcessPerformanceProfile)2] == NO);
		CHECK([pi hasPerformanceProfile: (NSProcessPerformanceProfile)-1] == NO);
		CHECK([pi hasPerformanceProfile: (NSProcessPerformanceProfile)999] == NO);

		if (failures != 0) {
			printf("%d failure(s)\n", failures);
			return 1;
		}
		printf("PASS\n");
		return 0;
	}
}
