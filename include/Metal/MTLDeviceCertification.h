// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#ifndef _METAL_MTLDEVICECERTIFICATION_H_
#define _METAL_MTLDEVICECERTIFICATION_H_

#import <Foundation/Foundation.h>

#import <Metal/MTLDefines.h>

METAL_DECLARATIONS_BEGIN

typedef NSInteger NSDeviceCertification NS_TYPED_ENUM;
MTL_EXPORT MTL_EXTERN NSDeviceCertification const NSDeviceCertificationiPhonePerformanceGaming;

typedef NSInteger NSProcessPerformanceProfile NS_TYPED_ENUM;
MTL_EXPORT MTL_EXTERN NSProcessPerformanceProfile const NSProcessPerformanceProfileDefault;
MTL_EXPORT MTL_EXTERN NSProcessPerformanceProfile const NSProcessPerformanceProfileSustained;

MTL_EXPORT MTL_EXTERN NSNotificationName const NSProcessInfoPerformanceProfileDidChangeNotification;

@interface NSProcessInfo (NSDeviceCertification)

- (BOOL)isDeviceCertifiedFor: (NSDeviceCertification)performanceTier;
- (BOOL)hasPerformanceProfile: (NSProcessPerformanceProfile)performanceProfile;

@end

METAL_DECLARATIONS_END

#endif // _METAL_MTLDEVICECERTIFICATION_H_
