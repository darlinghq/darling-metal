// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#ifndef _METAL_MTLLINKEDFUNCTIONS_H_
#define _METAL_MTLLINKEDFUNCTIONS_H_

#import <Foundation/Foundation.h>

#import <Metal/MTLDefines.h>

@protocol MTLFunction;
@protocol MTLBinaryFunction;

/**
 * Names the visible functions a pipeline links, and in what groups.
 *
 * Four stored arrays and a dictionary, each returned unchanged. A compute pipeline
 * links visible functions of any library made from a Metal library; a render
 * pipeline only those of its stage function's own library. The groups are passed
 * on, but they do not change what a call can reach.
 */

METAL_DECLARATIONS_BEGIN

MTL_EXPORT
@interface MTLLinkedFunctions : NSObject <NSCopying>

+ (MTLLinkedFunctions*)linkedFunctions;

@property(nullable, nonatomic, retain) NSArray<id<MTLFunction>>* functions;
@property(nullable, nonatomic, retain) NSArray* privateFunctions;
@property(nullable, nonatomic, retain) NSDictionary<NSString*, NSArray<id<MTLFunction>>*>* groups;
@property(nullable, nonatomic, retain) NSArray<id<MTLBinaryFunction>>* binaryFunctions;

@end

METAL_DECLARATIONS_END

#endif // _METAL_MTLLINKEDFUNCTIONS_H_
