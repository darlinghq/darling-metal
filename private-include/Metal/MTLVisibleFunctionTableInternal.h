// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef _METAL_MTLVISIBLEFUNCTIONTABLEINTERNAL_H_
#define _METAL_MTLVISIBLEFUNCTIONTABLEINTERNAL_H_

#import <Metal/MTLVisibleFunctionTable.h>
#import <Metal/MTLLinkedFunctions.h>
#import <Metal/MTLBufferInternal.h>

#if DARLING_METAL_ENABLED
#include <indium/indium.hpp>
#endif

@interface MTLFunctionHandleInternal : NSObject <MTLFunctionHandle>

#if DARLING_METAL_ENABLED
@property(readonly) std::shared_ptr<Indium::FunctionHandle> handle;

- (instancetype)initWithHandle: (std::shared_ptr<Indium::FunctionHandle>)handle
                        device: (id<MTLDevice>)device;
#endif

@end

// A table is the buffer of its entries (Indium::VisibleFunctionTable::buffer), so the encoders bind it, and
// useResource: makes it resident, like any buffer.
@interface MTLVisibleFunctionTableInternal : MTLBufferInternal <MTLVisibleFunctionTable>

#if DARLING_METAL_ENABLED
- (instancetype)initWithTable: (std::shared_ptr<Indium::VisibleFunctionTable>)table
                       device: (id<MTLDevice>)device;
#endif

@end

#if DARLING_METAL_ENABLED
// The Indium form of `linkedFunctions`, or null when it names no function.
std::shared_ptr<Indium::LinkedFunctions> MTLLinkedFunctionsToIndium(MTLLinkedFunctions* linkedFunctions);
#endif

#endif // _METAL_MTLVISIBLEFUNCTIONTABLEINTERNAL_H_
