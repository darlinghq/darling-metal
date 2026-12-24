// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef _METAL_MTLFUNCTIONHANDLE_H_
#define _METAL_MTLFUNCTIONHANDLE_H_

#import <Foundation/Foundation.h>

#import <Metal/MTLDefines.h>
#import <Metal/MTLLibrary.h>
#import <Metal/MTLTypes.h>

METAL_DECLARATIONS_BEGIN

@protocol MTLDevice;

/**
 * A visible function as a pipeline calls it through a function table: what -[MTLVisibleFunctionTable setFunction:atIndex:]
 * takes. A pipeline gives one for each function it links (-[MTLComputePipelineState functionHandleWithFunction:]).
 */
@protocol MTLFunctionHandle <NSObject>

@property(readonly) MTLFunctionType functionType;
@property(readonly) NSString* name;
@property(readonly) id<MTLDevice> device;
@property(readonly) MTLResourceID gpuResourceID;

@end

METAL_DECLARATIONS_END

#endif // _METAL_MTLFUNCTIONHANDLE_H_
