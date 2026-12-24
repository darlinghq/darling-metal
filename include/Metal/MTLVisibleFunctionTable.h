// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef _METAL_MTLVISIBLEFUNCTIONTABLE_H_
#define _METAL_MTLVISIBLEFUNCTIONTABLE_H_

#import <Foundation/Foundation.h>

#import <Metal/MTLDefines.h>
#import <Metal/MTLResource.h>
#import <Metal/MTLFunctionHandle.h>
#import <Metal/MTLTypes.h>

METAL_DECLARATIONS_BEGIN

/** How many functions a visible function table has. */
MTL_EXPORT
@interface MTLVisibleFunctionTableDescriptor : NSObject <NSCopying>

+ (MTLVisibleFunctionTableDescriptor*)visibleFunctionTableDescriptor;

@property(nonatomic) NSUInteger functionCount;

@end

/**
 * A table of visible functions a function calls through (visible_function_table in the Metal Shading Language),
 * made by a pipeline and bound like a buffer, at the buffer index of the function's table argument. An entry that
 * is not set names no function, and calling it is undefined.
 */
@protocol MTLVisibleFunctionTable <MTLResource>

@property(readonly) MTLResourceID gpuResourceID;

- (void)setFunction: (id<MTLFunctionHandle>)function
            atIndex: (NSUInteger)index;
- (void)setFunctions: (const id<MTLFunctionHandle>*)functions
           withRange: (NSRange)range;

@end

METAL_DECLARATIONS_END

#endif // _METAL_MTLVISIBLEFUNCTIONTABLE_H_
