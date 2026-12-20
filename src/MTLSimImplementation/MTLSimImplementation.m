// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
//
// MTLSimImplementation is the host side of the iOS Simulator's Metal driver. The Simulator's render host loads
// this framework from the path it is given with the device's registration data and calls its single entry point,
// init_with_xpc_connection, with the connection that carries the simulated device's Metal traffic.
//
// This implementation takes ownership of the connection, keeps it alive until the peer goes away and answers
// every request that expects a reply with an empty reply, so that no caller waits for a reply that never comes.
// It does not execute Metal work yet: that needs the MetalSerializer wire format on top of Metal.framework.

#import <Foundation/Foundation.h>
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

// Serves one connection: a request that expects a reply gets an empty one. A connection that is a listener (the
// render host may hand over the connection that its clients connect to, not one of their peers) delivers each
// client as a connection object, which is served in the same way.
static void serveConnection(xpc_connection_t connection) {
	dispatch_queue_t queue = connectionQueue();
	NSMutableSet* served = servedConnections();
	// A peer of a listener is served from the connection queue, so this cannot wait for that queue.
	@synchronized(served) {
		[served addObject: (id)connection];
	}

	xpc_connection_set_target_queue(connection, queue);
	xpc_connection_set_event_handler(connection, ^(xpc_object_t event) {
		xpc_type_t type = xpc_get_type(event);
		if (type == XPC_TYPE_ERROR) {
			if (event == XPC_ERROR_CONNECTION_INVALID) {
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
		if (reply) {
			xpc_connection_send_message(connection, reply);
			xpc_release(reply);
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
