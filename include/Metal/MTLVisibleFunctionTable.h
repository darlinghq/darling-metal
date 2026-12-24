// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#ifndef _METAL_MTLVISIBLEFUNCTIONTABLE_H_
#define _METAL_MTLVISIBLEFUNCTIONTABLE_H_

#import <Foundation/Foundation.h>

#import <Metal/MTLDefines.h>

METAL_DECLARATIONS_BEGIN

/* Says how many functions a visible function table holds. No pipeline state here makes such a table. */
MTL_EXPORT
@interface MTLVisibleFunctionTableDescriptor : NSObject <NSCopying>

+ (MTLVisibleFunctionTableDescriptor*)visibleFunctionTableDescriptor;

@property(nonatomic) NSUInteger functionCount;

@end

METAL_DECLARATIONS_END

#endif // _METAL_MTLVISIBLEFUNCTIONTABLE_H_
