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
#include "mtl_sim_recorded.h"

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

typedef bool (*init_fn)(xpc_connection_t);

// Returns the object reference of a new-object reply: the first eight bytes of its replyData, or 0.
static uint64_t replyReference(xpc_object_t reply) {
	size_t length = 0;
	const uint8_t* bytes = reply ? xpc_dictionary_get_data(reply, "replyData", &length) : NULL;
	uint64_t reference = 0;
	for (size_t index = 0; bytes && length >= 8 && index < 8; index++) {
		reference |= (uint64_t)bytes[index] << (8 * index);
	}
	return reference;
}

static uint64_t createFunction(xpc_connection_t connection, dispatch_queue_t queue, const unsigned char* metallib,
	unsigned int length);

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

static uint64_t createFunction(xpc_connection_t connection, dispatch_queue_t queue, const unsigned char* metallib,
	unsigned int length) {
	const uint32_t command[] = {15, 20, 0, 0, 0};
	xpc_object_t request = xpc_dictionary_create(NULL, NULL, 0);
	xpc_dictionary_set_uint64(request, "messageType", 15);
	xpc_dictionary_set_data(request, "command", command, sizeof(command));
	xpc_dictionary_set_data(request, "functionIR", metallib, length);
	xpc_object_t reply = sendRequest(connection, queue, request);
	uint64_t reference = replyReference(reply);
	if (reply) {
		xpc_release(reply);
	}
	xpc_release(request);
	return reference;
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
			// The reply's version is the serializer format the client writes. macOS 26 hosts answer 10, and the
			// iOS 26.5 simulated device only sends pipeline records to a host that does.
			CHECK(xpc_dictionary_get_uint64(handshakeReply, "version") == 10);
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

		// A version-10 client sends only the maximum count and takes the queue's reference from the reply.
		uint64_t allocatedQueues[2] = {0, 0};
		for (int index = 0; index < 2; index++) {
			xpc_object_t allocatedQueue = xpc_dictionary_create(NULL, NULL, 0);
			xpc_dictionary_set_uint64(allocatedQueue, "messageType", 7);
			xpc_dictionary_set_uint64(allocatedQueue, "maxCommandBufferCount", 19);
			xpc_object_t allocatedReply = sendRequest(resourceClient, queue, allocatedQueue);
			CHECK(allocatedReply != NULL);
			if (allocatedReply) {
				CHECK(xpc_dictionary_get_string(allocatedReply, "error") == NULL);
				CHECK(xpc_dictionary_get_value(allocatedReply, "commandQueueRef") != NULL);
				allocatedQueues[index] = xpc_dictionary_get_uint64(allocatedReply, "commandQueueRef");
				xpc_release(allocatedReply);
			}
			xpc_release(allocatedQueue);
		}
		CHECK(allocatedQueues[0] != allocatedQueues[1]);

		// Message 12 is a synchronous operation on the main connection. Operation 37, sent while the device is
		// created, is answered with 32 zero bytes of replyData.
		const uint32_t operation37[] = {37, 12, 0};
		xpc_object_t operationRequest = xpc_dictionary_create(NULL, NULL, 0);
		xpc_dictionary_set_uint64(operationRequest, "messageType", 12);
		xpc_dictionary_set_data(operationRequest, "command", operation37, sizeof(operation37));
		xpc_object_t operationReply = sendRequest(servedClient, queue, operationRequest);
		CHECK(operationReply != NULL);
		if (operationReply) {
			size_t replyLength = 0;
			const uint8_t* replyBytes = xpc_dictionary_get_data(operationReply, "replyData", &replyLength);
			CHECK(replyBytes != NULL && replyLength == 32);
			bool zero = replyBytes != NULL;
			for (size_t index = 0; replyBytes && index < replyLength; index++) {
				zero = zero && replyBytes[index] == 0;
			}
			CHECK(zero);
			xpc_release(operationReply);
		}
		xpc_release(operationRequest);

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
			// A version-10 client sends bufferIndex 0; the host names the buffer in bufferRef.
			uint64_t allocatedBuffers[2] = {0, 0};
			for (int index = 0; index < 2; index++) {
				xpc_dictionary_set_uint64(bufferRequest, "bufferIndex", 0);
				xpc_object_t allocatedReply = sendRequest(resourceClient, queue, bufferRequest);
				CHECK(allocatedReply != NULL);
				if (allocatedReply) {
					CHECK(xpc_dictionary_get_string(allocatedReply, "error") == NULL);
					allocatedBuffers[index] = xpc_dictionary_get_uint64(allocatedReply, "bufferRef");
					xpc_release(allocatedReply);
				}
			}
			CHECK(allocatedBuffers[0] != 0 && allocatedBuffers[1] != 0 && allocatedBuffers[0] != allocatedBuffers[1]);
			xpc_release(bufferRequest);
			xpc_release(sharedMemory);
			munmap(bufferBytes, 4096);
		}

		// Message 8's descriptor bytes are taken from the controlled 7x5 RGBA8 shared texture sample.
		const uint8_t textureCommand[] = {
			1,0,0,0, 44,0,0,0, 0,0,0,0, 0x42,3,70,0,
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
			// The reply names the new texture in the first eight bytes of replyData.
			CHECK(replyReference(textureReply) != 0);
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
		// A version-10 client numbers its first object 0, so reference 0 is valid.
		const uint32_t functionCommand[] = {15, 20, 0, 0, 0};
		xpc_object_t functionRequest = xpc_dictionary_create(NULL, NULL, 0);
		xpc_dictionary_set_uint64(functionRequest, "messageType", 15);
		xpc_dictionary_set_data(functionRequest, "command", functionCommand, sizeof(functionCommand));
		xpc_dictionary_set_data(functionRequest, "functionIR", pipeline_cache_compute_metallib,
			pipeline_cache_compute_metallib_len);
		xpc_object_t functionReply = sendRequest(resourceClient, queue, functionRequest);
		CHECK(functionReply != NULL);
		if (functionReply) {
			CHECK(xpc_dictionary_get_string(functionReply, "error") == NULL);
			CHECK(replyReference(functionReply) != 0);
			xpc_release(functionReply);
		}
		xpc_release(functionRequest);

		// The simulated device's own containers for the sample's vertex, fragment and kernel functions.
		uint64_t vertexRef = createFunction(resourceClient, queue, sim_vertex_main_metallib, sim_vertex_main_metallib_len);
		uint64_t fragmentRef = createFunction(resourceClient, queue, sim_fragment_main_metallib,
			sim_fragment_main_metallib_len);
		uint64_t kernelRef = createFunction(resourceClient, queue, sim_compute_main_metallib,
			sim_compute_main_metallib_len);
		CHECK(vertexRef != 0 && fragmentRef != 0 && kernelRef != 0);
		CHECK(vertexRef != fragmentRef && fragmentRef != kernelRef && vertexRef != kernelRef);

		// Operation 11 on the compiler connection creates a compute pipeline from a descriptor whose only entry
		// (key 0) is the kernel's reference. The reply carries the new reference and the pipeline's limits.
		xpc_connection_t compilerClient = xpc_connection_create_from_endpoint(servedEndpoint);
		xpc_connection_set_event_handler(compilerClient, ^(xpc_object_t event) {});
		xpc_connection_resume(compilerClient);
		xpc_object_t compilerHandshake = xpc_dictionary_create(NULL, NULL, 0);
		xpc_dictionary_set_uint64(compilerHandshake, "messageType", 0);
		xpc_dictionary_set_uint64(compilerHandshake, "connectionType", 2);
		xpc_dictionary_set_uint64(compilerHandshake, "processRef", processRef);
		xpc_dictionary_set_uint64(compilerHandshake, "version", 1);
		xpc_object_t compilerReply = sendRequest(compilerClient, queue, compilerHandshake);
		CHECK(compilerReply != NULL);
		if (compilerReply) {
			xpc_release(compilerReply);
		}
		xpc_release(compilerHandshake);

		uint8_t computeCommand[24] = {11,0,0,0, 24,0,0,0, 0,0,0,0, 7,0,0,0, 1, 0,4, 0,0,0,0, 0};
		memcpy(computeCommand + 19, &kernelRef, 4);
		xpc_object_t computeRequest = xpc_dictionary_create(NULL, NULL, 0);
		xpc_dictionary_set_uint64(computeRequest, "messageType", 12);
		xpc_dictionary_set_data(computeRequest, "command", computeCommand, sizeof(computeCommand));
		xpc_object_t computeReply = sendRequest(compilerClient, queue, computeRequest);
		CHECK(computeReply != NULL);
		if (computeReply) {
			size_t length = 0;
			const uint8_t* info = xpc_dictionary_get_data(computeReply, "replyData", &length);
			CHECK(replyReference(computeReply) != 0);
			CHECK(info != NULL && length >= 22);
			if (info && length >= 22) {
				uint16_t maxThreads = (uint16_t)(info[8] | (info[9] << 8));
				uint32_t width = (uint32_t)info[10] | ((uint32_t)info[11] << 8) | ((uint32_t)info[12] << 16) |
					((uint32_t)info[13] << 24);
				CHECK(maxThreads >= 8);
				CHECK(width != 0);
			}
			xpc_release(computeReply);
		}
		xpc_release(computeRequest);

		// A compute descriptor that names an object that is not a function creates nothing.
		uint8_t badComputeCommand[24];
		memcpy(badComputeCommand, computeCommand, sizeof(badComputeCommand));
		uint32_t missing = 0x7fffffff;
		memcpy(badComputeCommand + 19, &missing, 4);
		xpc_object_t badComputeRequest = xpc_dictionary_create(NULL, NULL, 0);
		xpc_dictionary_set_uint64(badComputeRequest, "messageType", 12);
		xpc_dictionary_set_data(badComputeRequest, "command", badComputeCommand, sizeof(badComputeCommand));
		xpc_object_t badComputeReply = sendRequest(compilerClient, queue, badComputeRequest);
		CHECK(badComputeReply != NULL);
		if (badComputeReply) {
			CHECK(replyReference(badComputeReply) == 0);
			xpc_release(badComputeReply);
		}
		xpc_release(badComputeRequest);

		// Operation 14 creates a render pipeline. This is the sample's record: entries for the label offset (0),
		// the color attachment table offset (8), the vertex (1) and fragment (2) function references, the label,
		// and a table with one attachment record (index 0, pixel format 80 = BGRA8Unorm).
		uint8_t renderCommand[88] = {
			14,0,0,0, 88,0,0,0, 0,0,0,0, 69,0,0,0,
			4, 0,4,25,0,0,0, 8,4,48,0,0,0, 1,4,0,0,0,0, 2,4,0,0,0,0,
			'c','o','n','t','r','o','l','l','e','d','-','r','e','n','d','e','r','-','A',0, 0,0,0,
			1,0,0,0, 8,0,0,0, 2, 0,4,0,0,0,0, 1,4,80,0,0,0, 0,0,0
		};
		memcpy(renderCommand + 16 + 15, &vertexRef, 4);
		memcpy(renderCommand + 16 + 21, &fragmentRef, 4);
		xpc_object_t renderRequest = xpc_dictionary_create(NULL, NULL, 0);
		xpc_dictionary_set_uint64(renderRequest, "messageType", 12);
		xpc_dictionary_set_data(renderRequest, "command", renderCommand, sizeof(renderCommand));
		xpc_object_t renderReply = sendRequest(compilerClient, queue, renderRequest);
		CHECK(renderReply != NULL);
		if (renderReply) {
			CHECK(replyReference(renderReply) != 0);
			xpc_release(renderReply);
		}
		xpc_release(renderRequest);
		xpc_connection_cancel(compilerClient);

		xpc_connection_cancel(resourceClient);
		xpc_connection_cancel(servedClient);
		xpc_connection_cancel(served);
	}
	printf("%s\n", failures ? "FAILED" : "PASSED");
	return failures ? 1 : 0;
}
