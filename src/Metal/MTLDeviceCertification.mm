// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLDeviceCertification.h>

// Values observed black-box via clean-room probes p-mtlcert and r1 (values.tsv).
MTL_EXPORT MTL_EXTERN NSDeviceCertification const NSDeviceCertificationiPhonePerformanceGaming = 1;

MTL_EXPORT MTL_EXTERN NSProcessPerformanceProfile const NSProcessPerformanceProfileDefault = 0;
MTL_EXPORT MTL_EXTERN NSProcessPerformanceProfile const NSProcessPerformanceProfileSustained = 1;

MTL_EXPORT MTL_EXTERN NSNotificationName const NSProcessInfoPerformanceProfileDidChangeNotification = @"com.apple.system.performance_profile_changed";

@implementation NSProcessInfo (NSDeviceCertification)

- (BOOL)isDeviceCertifiedFor: (NSDeviceCertification)performanceTier
{
	(void)performanceTier;
	return NO;
}

- (BOOL)hasPerformanceProfile: (NSProcessPerformanceProfile)performanceProfile
{
	return performanceProfile == NSProcessPerformanceProfileDefault;
}

@end
