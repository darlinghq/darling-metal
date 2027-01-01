// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLEventInternal.h>
#import <Metal/MTLTypesInternal.h>
#import <Metal/stubs.h>

#import <Foundation/NSXPCCoder.h>
#include <sys/fileport.h>
#include <unistd.h>
#include <xpc/xpc.h>
#include <xpc/private/mach_send.h>

// The key of a handle's port in an NSXPCCoder.
static NSString* const MTLSharedEventPortKey = @"eventPort";

@implementation MTLSharedEventListener

@synthesize dispatchQueue = _dispatchQueue;

- (instancetype)init
{
	// QUIRK: a listener made with -init, and the shared listener, notify on a serial queue of their own that is
	// labelled "MTLSharedEventListener", not on the main queue (each listener gets a queue of its own). Not
	// documented. Evidence: black-box observation on macOS 27.0.1 arm64 (tier 2), reproduced by the test below.
	// Without it a notification would wait for a main run loop an application may not run.
	// Test: the section "the default queues of listeners" of test/guest/events_fences.m.
	dispatch_queue_t queue = dispatch_queue_create("MTLSharedEventListener", DISPATCH_QUEUE_SERIAL);
	self = [self initWithDispatchQueue: queue];
	dispatch_release(queue);
	return self;
}

- (instancetype)initWithDispatchQueue: (dispatch_queue_t)dispatchQueue
{
	self = [super init];
	if (self != nil) {
		_dispatchQueue = dispatchQueue;
		dispatch_retain(_dispatchQueue);
	}
	return self;
}

+ (MTLSharedEventListener*)sharedListener
{
	static MTLSharedEventListener* shared = nil;
	static dispatch_once_t once;

	dispatch_once(&once, ^{
		shared = [[MTLSharedEventListener alloc] init];
	});

	return shared;
}

- (void)dealloc
{
	if (_dispatchQueue) {
		dispatch_release(_dispatchQueue);
	}
	[super dealloc];
}

@end

@implementation MTLSharedEventHandle

#if DARLING_METAL_ENABLED

{
	std::shared_ptr<Indium::SharedEventHandle> _handle;
	// the event of a handle that was made from a port, which has no _handle; -1 otherwise
	int _descriptor;
}

// The label is nil, as for a handle on macOS 27.0.1 (observed with the public API).
@synthesize label = _label;

+ (BOOL)supportsSecureCoding
{
	return YES;
}

- (instancetype)initWithHandle: (std::shared_ptr<Indium::SharedEventHandle>)handle
{
	self = [super init];
	if (self != nil) {
		_handle = handle;
		_descriptor = -1;
	}
	return self;
}

- (std::shared_ptr<Indium::SharedEventHandle>)indiumHandle
{
	return _handle;
}

// an own descriptor of the event, from the handle or from the port; Example (#bybylang): fn descriptor() { handle ? handle.export() : dup(fd) }
- (int)copyEventDescriptor
{
	return _handle ? _handle->exportDescriptor() : dup(_descriptor);
}

// keeps the descriptor that the port holds; Example (#bybylang): fn init(port) { fd = fileport_to_fd(port); fd < 0 ? nil : self }
- (instancetype)initWithEventPort: (mach_port_t)port
{
	self = [super init];
	if (self != nil) {
		_descriptor = MACH_PORT_VALID(port) ? fileport_makefd(port) : -1;
		if (_descriptor < 0) {
			[self release];
			return nil;
		}
	}
	return self;
}

// wraps the descriptor in a Mach port; Example (#bybylang): fn port() { fd = descriptor(); p = fd_to_fileport(fd); close(fd); p }
- (mach_port_t)copyEventPort
{
	int descriptor = [self copyEventDescriptor];
	if (descriptor < 0) {
		return MACH_PORT_NULL;
	}
	fileport_t port = MACH_PORT_NULL;
	if (fileport_makeport(descriptor, &port) != 0) {
		port = MACH_PORT_NULL;
	}
	close(descriptor);
	return port;
}

// macOS accepts only an NSXPCCoder here and raises for any other coder: a port cannot be archived.
- (void)encodeWithCoder: (NSCoder*)coder
{
	// only XPC can carry a port; Example (#bybylang): fn encode(coder) { check coder is XPC; coder["eventPort"] = mach_send(port()) }
	if (![coder isKindOfClass: [NSXPCCoder class]]) {
		[NSException raise: NSInvalidArgumentException format: @"MTLSharedEventHandle can only be encoded for an NSXPCConnection"];
	}
	mach_port_t port = [self copyEventPort];
	if (port == MACH_PORT_NULL) {
		[NSException raise: NSInvalidArgumentException format: @"The Metal device cannot share this event with other processes"];
	}
	xpc_object_t object = xpc_mach_send_create(port);
	[(NSXPCCoder*)coder encodeXPCObject: object forKey: MTLSharedEventPortKey];
	xpc_release(object);
	mach_port_deallocate(mach_task_self(), port);
}

- (instancetype)initWithCoder: (NSCoder*)coder
{
	// reads the port back and drops the extra right; Example (#bybylang): fn decode(coder) { p = coder["eventPort"].copy_right(); self.init(p); release(p) }
	xpc_object_t object = [coder isKindOfClass: [NSXPCCoder class]] ?
		[(NSXPCCoder*)coder decodeXPCObjectOfType: XPC_TYPE_MACH_SEND forKey: MTLSharedEventPortKey] : NULL;
	mach_port_t port = object ? xpc_mach_send_copy_right(object) : MACH_PORT_NULL;
	self = [self initWithEventPort: port];
	if (port != MACH_PORT_NULL) {
		mach_port_deallocate(mach_task_self(), port);
	}
	return self;
}

- (void)dealloc
{
	if (_descriptor >= 0) {
		close(_descriptor);
	}
	[_label release];
	[super dealloc];
}

#else

@dynamic label;

+ (BOOL)supportsSecureCoding
{
	return YES;
}

- (void)encodeWithCoder: (NSCoder*)coder
{
}

- (instancetype)initWithCoder: (NSCoder*)coder
{
	[self release];
	return nil;
}

MTL_UNSUPPORTED_CLASS

#endif

@end

@implementation MTLSharedEventInternal

#if DARLING_METAL_ENABLED

{
	std::shared_ptr<Indium::SharedEvent> _event;
}

@synthesize label = _label;

// What Indium calls when the value is reached, which is on its event loop thread: the notification block is
// passed on to the listener's queue. It holds what it needs until it has been called.
struct MTLSharedEventNotification {
	MTLSharedEventNotificationBlock block;
	id<MTLSharedEvent> event;
	dispatch_queue_t queue;
	uint64_t value;

	MTLSharedEventNotification(MTLSharedEventNotificationBlock theBlock, id<MTLSharedEvent> theEvent, dispatch_queue_t theQueue, uint64_t theValue):
		block([theBlock copy]),
		event([theEvent retain]),
		queue(theQueue),
		value(theValue)
		{
			dispatch_retain(queue);
		};

	MTLSharedEventNotification(const MTLSharedEventNotification& other):
		block([other.block copy]),
		event([other.event retain]),
		queue(other.queue),
		value(other.value)
		{
			dispatch_retain(queue);
		};

	MTLSharedEventNotification& operator=(const MTLSharedEventNotification&) = delete;

	~MTLSharedEventNotification() {
		[block release];
		[event release];
		dispatch_release(queue);
	};

	void operator()() const {
		// the block copies what it captures, so the notification itself can go away
		id<MTLSharedEvent> theEvent = event;
		MTLSharedEventNotificationBlock theBlock = block;
		uint64_t theValue = value;
		dispatch_async(queue, ^{
			theBlock(theEvent, theValue);
		});
	};
};

- (instancetype)initWithEvent: (std::shared_ptr<Indium::SharedEvent>)event
{
	self = [super init];
	if (self != nil) {
		_event = event;
	}
	return self;
}

// A shared event can be used across devices, so it has none, as Apple's MTLEvent.h says and as on macOS 27.
- (id<MTLDevice>)device
{
	return nil;
}

- (std::shared_ptr<Indium::SharedEvent>)indiumSharedEvent
{
	return _event;
}

- (void)dealloc
{
	[_label release];
	[super dealloc];
}

- (uint64_t)signaledValue
{
	return _event->signaledValue();
}

- (void)setSignaledValue: (uint64_t)value
{
	_event->setSignaledValue(value);
}

- (void)notifyListener: (MTLSharedEventListener*)listener
               atValue: (uint64_t)value
                 block: (MTLSharedEventNotificationBlock)block
{
	if (!listener) {
		listener = [MTLSharedEventListener sharedListener];
	}
	// the block gets the value it was registered for, however far the event has gone since
	_event->notify(value, MTLSharedEventNotification(block, self, listener.dispatchQueue, value));
}

- (MTLSharedEventHandle*)newSharedEventHandle
{
	return [[MTLSharedEventHandle alloc] initWithHandle: _event->newSharedEventHandle()];
}

- (BOOL)waitUntilSignaledValue: (uint64_t)value
                     timeoutMS: (uint64_t)milliseconds
{
	return _event->waitUntilSignaledValue(value, milliseconds);
}

#else

@dynamic device;
@dynamic label;
@dynamic signaledValue;

MTL_UNSUPPORTED_CLASS

#endif

@end
