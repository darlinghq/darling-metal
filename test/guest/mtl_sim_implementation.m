// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
// The iOS Simulator's render host loads MTLSimImplementation.framework from the private frameworks directory and
// calls its one exported entry point, init_with_xpc_connection, with the connection that carries the simulated
// device's Metal traffic. The framework has to exist, export exactly that function, take over a peer connection
// or a listener, and answer a request that expects a reply (also from a client of the listener), so that the caller
// does not wait for a reply forever. The entry
// point rejects a NULL argument and an object that is not a connection.
#import <Foundation/Foundation.h>
#import <xpc/xpc.h>
#include <dispatch/dispatch.h>
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include "pipeline_cache_compute_metallib.h"

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

typedef bool (*init_fn)(xpc_connection_t);

static xpc_object_t sendRequest(xpc_connection_t connection, dispatch_queue_t queue, xpc_object_t request) {
	dispatch_semaphore_t replied = dispatch_semaphore_create(0);
	__block xpc_object_t result = NULL;
	xpc_connection_send_message_with_reply(connection, request, queue, ^(xpc_object_t reply) {
		result = xpc_retain(reply);
		dispatch_semaphore_signal(replied);
	});
	if (dispatch_semaphore_wait(replied, dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_SEC)) != 0) {
		return NULL;
	}
	return result;
}

int main(void) {
	setbuf(stdout, NULL);
	@autoreleasepool {
		void* handle = dlopen("/System/Library/PrivateFrameworks/MTLSimImplementation.framework/Versions/A/MTLSimImplementation", RTLD_NOW);
		CHECK(handle != NULL);
		if (!handle) {
			printf("dlopen: %s\n", dlerror());
			printf("FAILED\n");
			return 1;
		}
		init_fn init = (init_fn)dlsym(handle, "init_with_xpc_connection");
		CHECK(init != NULL);
		if (!init) {
			printf("FAILED\n");
			return 1;
		}

		// Arguments that are not connections are rejected.
		CHECK(!init(NULL));
		xpc_object_t notAConnection = xpc_dictionary_create(NULL, NULL, 0);
		CHECK(!init((xpc_connection_t)notAConnection));
		xpc_release(notAConnection);

		// An anonymous listener hands the client's peer to init_with_xpc_connection.
		dispatch_queue_t queue = dispatch_queue_create("test", DISPATCH_QUEUE_SERIAL);
		xpc_connection_t listener = xpc_connection_create(NULL, queue);
		__block bool initResult = false;
		dispatch_semaphore_t accepted = dispatch_semaphore_create(0);
		xpc_connection_set_event_handler(listener, ^(xpc_object_t event) {
			if (xpc_get_type(event) == XPC_TYPE_CONNECTION) {
				initResult = init((xpc_connection_t)event);
				dispatch_semaphore_signal(accepted);
			}
		});
		xpc_connection_resume(listener);

		xpc_endpoint_t endpoint = xpc_endpoint_create(listener);
		xpc_connection_t client = xpc_connection_create_from_endpoint(endpoint);
		xpc_connection_set_event_handler(client, ^(xpc_object_t event) {});
		xpc_connection_resume(client);

		xpc_object_t request = xpc_dictionary_create(NULL, NULL, 0);
		xpc_dictionary_set_string(request, "ping", "1");
		dispatch_semaphore_t replied = dispatch_semaphore_create(0);
		__block bool gotReply = false;
		xpc_connection_send_message_with_reply(client, request, queue, ^(xpc_object_t reply) {
			gotReply = xpc_get_type(reply) == XPC_TYPE_DICTIONARY;
			dispatch_semaphore_signal(replied);
		});
		CHECK(dispatch_semaphore_wait(accepted, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) == 0);
		CHECK(initResult);
		CHECK(dispatch_semaphore_wait(replied, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) == 0);
		CHECK(gotReply);
		xpc_release(request);

		xpc_connection_cancel(client);
		xpc_connection_cancel(listener);

		// A listener that is handed over itself serves the clients that connect to it.
		xpc_connection_t served = xpc_connection_create(NULL, queue);
		CHECK(init(served));
		xpc_endpoint_t servedEndpoint = xpc_endpoint_create(served);
		xpc_connection_t servedClient = xpc_connection_create_from_endpoint(servedEndpoint);
		xpc_connection_set_event_handler(servedClient, ^(xpc_object_t event) {});
		xpc_connection_resume(servedClient);
		xpc_object_t servedRequest = xpc_dictionary_create(NULL, NULL, 0);
		xpc_dictionary_set_string(servedRequest, "ping", "1");
		dispatch_semaphore_t servedReplied = dispatch_semaphore_create(0);
		__block bool servedGotReply = false;
		xpc_connection_send_message_with_reply(servedClient, servedRequest, queue, ^(xpc_object_t reply) {
			servedGotReply = xpc_get_type(reply) == XPC_TYPE_DICTIONARY;
			dispatch_semaphore_signal(servedReplied);
		});
		CHECK(dispatch_semaphore_wait(servedReplied, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) == 0);
		CHECK(servedGotReply);
		xpc_release(servedRequest);

		// These keys and values are emitted by the iOS 26.5 simulated device. The host reply identifies the real
		// Metal device and gives subsequent resource requests a stable process reference.
		xpc_object_t handshake = xpc_dictionary_create(NULL, NULL, 0);
		xpc_dictionary_set_uint64(handshake, "messageType", 0);
		xpc_dictionary_set_uint64(handshake, "connectionType", 0);
		xpc_dictionary_set_uint64(handshake, "processRef", 0);
		xpc_dictionary_set_uint64(handshake, "version", 1);
		xpc_object_t handshakeReply = sendRequest(servedClient, queue, handshake);
		uint64_t processRef = 0;
		uint64_t registryID = 0;
		CHECK(handshakeReply != NULL);
		if (handshakeReply) {
			CHECK(xpc_get_type(handshakeReply) == XPC_TYPE_DICTIONARY);
			CHECK(xpc_dictionary_get_uint64(handshakeReply, "version") == 1);
			processRef = xpc_dictionary_get_uint64(handshakeReply, "processRef");
			registryID = xpc_dictionary_get_uint64(handshakeReply, "registryID");
			CHECK(processRef != 0);
			CHECK(registryID != 0);
			xpc_release(handshakeReply);
		}
		xpc_release(handshake);

		// The resource connection presents the process reference returned to the main connection and must resolve to
		// the same application context and Metal device.
		xpc_connection_t resourceClient = xpc_connection_create_from_endpoint(servedEndpoint);
		xpc_connection_set_event_handler(resourceClient, ^(xpc_object_t event) {});
		xpc_connection_resume(resourceClient);
		xpc_object_t resourceHandshake = xpc_dictionary_create(NULL, NULL, 0);
		xpc_dictionary_set_uint64(resourceHandshake, "messageType", 0);
		xpc_dictionary_set_uint64(resourceHandshake, "connectionType", 1);
		xpc_dictionary_set_uint64(resourceHandshake, "processRef", processRef);
		xpc_dictionary_set_uint64(resourceHandshake, "version", 1);
		xpc_object_t resourceReply = sendRequest(resourceClient, queue, resourceHandshake);
		CHECK(resourceReply != NULL);
		if (resourceReply) {
			CHECK(xpc_dictionary_get_uint64(resourceReply, "processRef") == processRef);
			CHECK(xpc_dictionary_get_uint64(resourceReply, "registryID") == registryID);
			xpc_release(resourceReply);
		}
		xpc_release(resourceHandshake);

		// Queue creation is the next observed operation. Echoing the client reference confirms that the queue was
		// registered successfully instead of merely receiving the old catch-all empty reply.
		xpc_object_t queueRequest = xpc_dictionary_create(NULL, NULL, 0);
		xpc_dictionary_set_uint64(queueRequest, "messageType", 7);
		xpc_dictionary_set_uint64(queueRequest, "commandQueueRef", 41);
		xpc_dictionary_set_uint64(queueRequest, "maxCommandBufferCount", 64);
		xpc_object_t queueReply = sendRequest(resourceClient, queue, queueRequest);
		CHECK(queueReply != NULL);
		if (queueReply) {
			CHECK(xpc_get_type(queueReply) == XPC_TYPE_DICTIONARY);
			CHECK(xpc_dictionary_get_uint64(queueReply, "commandQueueRef") == 41);
			CHECK(xpc_dictionary_get_string(queueReply, "error") == NULL);
			xpc_release(queueReply);
		}
		xpc_release(queueRequest);

		// Message 1 maps the client-owned pages into a host buffer and reports the same client reference.
		void* bufferBytes = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0);
		CHECK(bufferBytes != MAP_FAILED);
		if (bufferBytes != MAP_FAILED) {
			memset(bufferBytes, 0x5a, 257);
			xpc_object_t sharedMemory = xpc_shmem_create(bufferBytes, 4096);
			xpc_object_t bufferRequest = xpc_dictionary_create(NULL, NULL, 0);
			xpc_dictionary_set_uint64(bufferRequest, "messageType", 1);
			xpc_dictionary_set_uint64(bufferRequest, "bufferIndex", 52);
			xpc_dictionary_set_uint64(bufferRequest, "length", 257);
			xpc_dictionary_set_uint64(bufferRequest, "options", 0);
			xpc_dictionary_set_value(bufferRequest, "sharedMem", sharedMemory);
			xpc_object_t bufferReply = sendRequest(resourceClient, queue, bufferRequest);
			CHECK(bufferReply != NULL);
			if (bufferReply) {
				CHECK(xpc_dictionary_get_uint64(bufferReply, "bufferRef") == 52);
				CHECK(xpc_dictionary_get_string(bufferReply, "error") == NULL);
				xpc_release(bufferReply);
			}
			xpc_release(bufferRequest);
			xpc_release(sharedMemory);
			munmap(bufferBytes, 4096);
		}

		// Message 8's descriptor bytes are taken from the controlled 7x5 RGBA8 shared texture sample.
		const uint8_t textureCommand[] = {
			1,0,0,0, 44,0,0,0, 53,0,0,0, 0x42,3,70,0,
			7,0,0,0, 5,0,0,0, 1,0,0,0, 1,0,1,0,
			1,0,0,0, 0,0,0,0, 0,0,0,0
		};
		xpc_object_t textureRequest = xpc_dictionary_create(NULL, NULL, 0);
		xpc_dictionary_set_uint64(textureRequest, "messageType", 8);
		xpc_dictionary_set_data(textureRequest, "command", textureCommand, sizeof(textureCommand));
		xpc_object_t textureReply = sendRequest(resourceClient, queue, textureRequest);
		CHECK(textureReply != NULL);
		if (textureReply) {
			CHECK(xpc_dictionary_get_string(textureReply, "error") == NULL);
			xpc_release(textureReply);
		}
		xpc_release(textureRequest);

		// Truncated object records are rejected instead of being read past their XPC data.
		xpc_object_t badTexture = xpc_dictionary_create(NULL, NULL, 0);
		xpc_dictionary_set_uint64(badTexture, "messageType", 8);
		xpc_dictionary_set_data(badTexture, "command", textureCommand, 12);
		xpc_object_t badTextureReply = sendRequest(resourceClient, queue, badTexture);
		CHECK(badTextureReply != NULL);
		if (badTextureReply) {
			CHECK(xpc_dictionary_get_string(badTextureReply, "error") != NULL);
			xpc_release(badTextureReply);
		}
		xpc_release(badTexture);

		// Message 15 carries a complete MTLB container and an observed 20-byte create-function record. The bridge
		// must use Metal's data-library API with its error parameter and register the named function.
		const uint32_t functionCommand[] = {15, 20, 75, 0, 0};
		xpc_object_t functionRequest = xpc_dictionary_create(NULL, NULL, 0);
		xpc_dictionary_set_uint64(functionRequest, "messageType", 15);
		xpc_dictionary_set_data(functionRequest, "command", functionCommand, sizeof(functionCommand));
		xpc_dictionary_set_data(functionRequest, "functionIR", pipeline_cache_compute_metallib,
			pipeline_cache_compute_metallib_len);
		xpc_object_t functionReply = sendRequest(resourceClient, queue, functionRequest);
		CHECK(functionReply != NULL);
		if (functionReply) {
			CHECK(xpc_dictionary_get_string(functionReply, "error") == NULL);
			xpc_release(functionReply);
		}
		xpc_release(functionRequest);

		xpc_connection_cancel(resourceClient);
		xpc_connection_cancel(servedClient);
		xpc_connection_cancel(served);
	}
	printf("%s\n", failures ? "FAILED" : "PASSED");
	return failures ? 1 : 0;
}
