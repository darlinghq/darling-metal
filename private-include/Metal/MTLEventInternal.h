// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef _METAL_MTLEVENTINTERNAL_H_
#define _METAL_MTLEVENTINTERNAL_H_

#import <Metal/MTLEvent.h>
#import <Metal/MTLDevice.h>
#import <mach/mach.h>

#if DARLING_METAL_ENABLED
#include <indium/indium.hpp>
#endif

METAL_DECLARATIONS_BEGIN

// private export
MTL_EXPORT
@interface MTLEventInternal : NSObject <MTLEvent>

#if DARLING_METAL_ENABLED
- (instancetype)initWithEvent: (std::shared_ptr<Indium::Event>)event
                       device: (id<MTLDevice>)device;
- (std::shared_ptr<Indium::Event>)indiumEvent;
#endif

@end

// private export
MTL_EXPORT
@interface MTLSharedEventInternal : NSObject <MTLSharedEvent>

#if DARLING_METAL_ENABLED
- (instancetype)initWithEvent: (std::shared_ptr<Indium::SharedEvent>)event;
- (std::shared_ptr<Indium::SharedEvent>)indiumSharedEvent;
#endif

@end

#if DARLING_METAL_ENABLED
@interface MTLSharedEventHandle (Internal)

- (instancetype)initWithHandle: (std::shared_ptr<Indium::SharedEventHandle>)handle;
// Empty for a handle that was made from a port.
- (std::shared_ptr<Indium::SharedEventHandle>)indiumHandle;
// A file descriptor for Indium::Device::newSharedEventWithDescriptor(), which the caller owns, or -1.
- (int)copyEventDescriptor;

@end
#endif

// How a handle travels to another process: as a send right to a port that holds the descriptor of its event.
@interface MTLSharedEventHandle (EventPort)

// A handle for the event of a port from -copyEventPort, possibly of another process; nil for anything else.
- (instancetype)initWithEventPort: (mach_port_t)port;
// A send right that the caller owns, or MACH_PORT_NULL if the event cannot be shared with other processes.
- (mach_port_t)copyEventPort;

@end

METAL_DECLARATIONS_END

#if DARLING_METAL_ENABLED
// The Indium event behind an event of either kind, without a message send. Empty for nil and for objects this
// framework did not create.
std::shared_ptr<Indium::Event> MTLEventGetIndium(id<MTLEvent> object);
#endif

#endif // _METAL_MTLEVENTINTERNAL_H_
