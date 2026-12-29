// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#ifndef _METAL_MTLDEVICEINTERNAL_H_
#define _METAL_MTLDEVICEINTERNAL_H_

#import <Metal/MTLDevice.h>

#if DARLING_METAL_ENABLED
#include <indium/indium.hpp>

class MTLCompilationTasks;
#endif

void MTLDeviceDestroyAll(void);
MTL_EXTERN MTL_EXPORT id<MTLDevice> MTLCopyDeviceForRegistryID(uint64_t registryID) NS_RETURNS_RETAINED;

@interface MTLDeviceInternal : NSObject <MTLDevice>

#if DARLING_METAL_ENABLED
@property(readonly) std::shared_ptr<Indium::Device> device;
- (MTLCompilationTasks&)compilationTasks;

- (instancetype)initWithDevice: (std::shared_ptr<Indium::Device>)device;

- (void)stopPolling;

// the platform identity settings that override what the device reports
- (void)setReportedName: (NSString*)name;
- (void)setReportedWorkingSetSize: (uint64_t)size;
- (void)setReportedUnifiedMemory: (BOOL)unifiedMemory;

- (void)waitUntilPollingIsStopped;

// creates a library from a metallib in memory, reporting failures in `error`
- (id<MTLLibrary>)newLibraryWithBytes: (const void*)bytes
                               length: (size_t)length
                                error: (NSError**)error;

- (NSUInteger)maxCustomSamplePositions;
#endif

@end

#endif // _METAL_MTLDEVICEINTERNAL_H_
