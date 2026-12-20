// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
//
// MTLSimImplementation is the host side of the iOS Simulator's Metal driver. The Simulator's render host loads
// this framework from the path it is given with the device's registration data and calls its single entry point,
// init_with_xpc_connection, with the connection that carries the simulated device's Metal traffic.
//
// This implementation takes ownership of the connection and creates the host Metal device and command queues used
// by a simulated process. Serialized object and command-buffer replay still needs the MetalSerializer wire format.

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <xpc/xpc.h>
#include <dispatch/dispatch.h>

static dispatch_queue_t connectionQueue(void) {
	static dispatch_queue_t queue;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		queue = dispatch_queue_create("org.darlinghq.MTLSimImplementation.connection", DISPATCH_QUEUE_SERIAL);
	});
	return queue;
}

// The connections that are being served, retained here until the peer invalidates them.
static NSMutableSet* servedConnections(void) {
	static NSMutableSet* set;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		set = [[NSMutableSet alloc] init];
	});
	return set;
}

@interface MTLSimApplicationContext : NSObject {
	id<MTLDevice> _device;
	NSMutableDictionary* _commandQueues;
	uint64_t _processRef;
}
- (instancetype)initWithProcessRef: (uint64_t)processRef;
- (id<MTLDevice>)device;
- (uint64_t)processRef;
- (BOOL)createCommandQueueWithReference: (uint64_t)reference maxCommandBufferCount: (NSUInteger)count;
@end

@implementation MTLSimApplicationContext
- (instancetype)initWithProcessRef: (uint64_t)processRef {
	self = [super init];
	if (self) {
		_device = [MTLCreateSystemDefaultDevice() retain];
		_commandQueues = [[NSMutableDictionary alloc] init];
		_processRef = processRef;
	}
	return self;
}

- (void)dealloc {
	[_commandQueues release];
	[_device release];
	[super dealloc];
}

- (id<MTLDevice>)device {
	return _device;
}

- (uint64_t)processRef {
	return _processRef;
}

- (BOOL)createCommandQueueWithReference: (uint64_t)reference maxCommandBufferCount: (NSUInteger)count {
	if (!_device || reference == 0 || count == 0) {
		return NO;
	}
	id<MTLCommandQueue> queue = [_device newCommandQueueWithMaxCommandBufferCount: count];
	if (!queue) {
		return NO;
	}
	[_commandQueues setObject: queue forKey: [NSNumber numberWithUnsignedLongLong: reference]];
	[queue release];
	return YES;
}
@end

// These registries are only accessed on connectionQueue(). An application context is shared by the main, resource
// and compiler connections that present the same process reference.
static NSMutableDictionary* applicationContexts(void) {
	static NSMutableDictionary* contexts;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		contexts = [[NSMutableDictionary alloc] init];
	});
	return contexts;
}

static NSMutableDictionary* connectionContexts(void) {
	static NSMutableDictionary* contexts;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		contexts = [[NSMutableDictionary alloc] init];
	});
	return contexts;
}

static NSValue* connectionKey(xpc_connection_t connection) {
	return [NSValue valueWithPointer: connection];
}

static void setError(xpc_object_t reply, const char* message) {
	if (reply) {
		xpc_dictionary_set_string(reply, "error", message);
	}
}

static void handleHandshake(xpc_connection_t connection, xpc_object_t request, xpc_object_t reply) {
	uint64_t version = xpc_dictionary_get_uint64(request, "version");
	uint64_t connectionType = xpc_dictionary_get_uint64(request, "connectionType");
	uint64_t processRef = xpc_dictionary_get_uint64(request, "processRef");
	if (!reply || version != 1 || connectionType > 2) {
		setError(reply, "unsupported connection handshake");
		return;
	}

	NSMutableDictionary* applications = applicationContexts();
	MTLSimApplicationContext* context = nil;
	if (processRef != 0) {
		context = [applications objectForKey: [NSNumber numberWithUnsignedLongLong: processRef]];
	} else {
		static uint64_t nextProcessRef = 1;
		processRef = nextProcessRef++;
		context = [[[MTLSimApplicationContext alloc] initWithProcessRef: processRef] autorelease];
		if ([context device]) {
			[applications setObject: context forKey: [NSNumber numberWithUnsignedLongLong: processRef]];
		}
	}
	if (!context || ![context device]) {
		setError(reply, "failed to create Metal device");
		return;
	}

	[connectionContexts() setObject: context forKey: connectionKey(connection)];
	xpc_dictionary_set_uint64(reply, "version", 1);
	xpc_dictionary_set_uint64(reply, "processRef", [context processRef]);
	xpc_dictionary_set_uint64(reply, "registryID", [[context device] registryID]);
	// Profile zero is the conservative baseline understood by the simulated client. More capable profiles must only
	// be advertised after every operation associated with them can be replayed.
	xpc_dictionary_set_uint64(reply, "hostFeatureProfile", 0);
}

static void handleCommandQueue(xpc_connection_t connection, xpc_object_t request, xpc_object_t reply) {
	MTLSimApplicationContext* context = [connectionContexts() objectForKey: connectionKey(connection)];
	uint64_t reference = xpc_dictionary_get_uint64(request, "commandQueueRef");
	uint64_t count = xpc_dictionary_get_uint64(request, "maxCommandBufferCount");
	if (!context || count > NSUIntegerMax ||
		![context createCommandQueueWithReference: reference maxCommandBufferCount: (NSUInteger)count]) {
		setError(reply, "failed to create command queue");
		return;
	}
	if (reply) {
		xpc_dictionary_set_uint64(reply, "commandQueueRef", reference);
	}
}

static void handleRequest(xpc_connection_t connection, xpc_object_t request, xpc_object_t reply) {
	switch (xpc_dictionary_get_uint64(request, "messageType")) {
		case 0:
			handleHandshake(connection, request, reply);
			break;
		case 7:
			handleCommandQueue(connection, request, reply);
			break;
		default:
			// Preserve the original non-blocking behaviour for serialized operations that are not decoded yet.
			break;
	}
}

// Serves one connection. Supported requests create Metal state and fill their replies; requests that are not decoded
// yet retain the old empty-reply behaviour so their callers do not wait forever. A connection that is a listener (the
// render host may hand over the connection that its clients connect to, not one of their peers) delivers each client
// as a connection object, which is served in the same way.
static void serveConnection(xpc_connection_t connection) {
	dispatch_queue_t queue = connectionQueue();
	NSMutableSet* served = servedConnections();
	// A peer of a listener is served from the connection queue, so this cannot wait for that queue.
	@synchronized(served) {
		[served addObject: (id)connection];
	}

	xpc_connection_set_target_queue(connection, queue);
	xpc_connection_set_event_handler(connection, ^(xpc_object_t event) {
		@autoreleasepool {
			xpc_type_t type = xpc_get_type(event);
			if (type == XPC_TYPE_ERROR) {
				if (event == XPC_ERROR_CONNECTION_INVALID) {
					NSMutableDictionary* connections = connectionContexts();
					MTLSimApplicationContext* context =
						[[connections objectForKey: connectionKey(connection)] retain];
					[connections removeObjectForKey: connectionKey(connection)];
					if (context && ![[connections allValues] containsObject: context]) {
						[applicationContexts() removeObjectForKey:
							[NSNumber numberWithUnsignedLongLong: [context processRef]]];
					}
					[context release];
					@synchronized(served) {
						[served removeObject: (id)connection];
					}
				}
				return;
			}
			if (type == XPC_TYPE_CONNECTION) {
				serveConnection((xpc_connection_t)event);
				return;
			}
			if (type != XPC_TYPE_DICTIONARY) {
				return;
			}
			// NULL for a message that does not expect a reply.
			xpc_object_t reply = xpc_dictionary_create_reply(event);
			handleRequest(connection, event, reply);
			if (reply) {
				xpc_connection_send_message(connection, reply);
				xpc_release(reply);
			}
		}
	});
	xpc_connection_resume(connection);
}

__attribute__((visibility("default")))
bool init_with_xpc_connection(xpc_connection_t connection) {
	if (!connection || xpc_get_type(connection) != XPC_TYPE_CONNECTION) {
		return false;
	}
	serveConnection(connection);
	return true;
}
