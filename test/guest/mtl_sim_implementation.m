// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
// The iOS Simulator's render host loads MTLSimImplementation.framework from the private frameworks directory and
// calls its one exported entry point, init_with_xpc_connection, with the connection that carries the simulated
// device's Metal traffic. The framework has to exist, export exactly that function, take over a peer connection
// or a listener, and answer a request that expects a reply (also from a client of the listener), so that the caller
// does not wait for a reply forever. The entry
// point rejects a NULL argument and an object that is not a connection.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <xpc/xpc.h>
#include <dispatch/dispatch.h>
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include "pipeline_cache_compute_metallib.h"
#include "mtl_sim_recorded.h"
#include "vertex_attributes_metallib.h"
#include "sim_threadgroup_metallib.h"

// From libxpc's private header: ports in dictionaries.
void xpc_dictionary_set_mach_send(xpc_object_t dictionary, const char* key, mach_port_t port);
mach_port_t xpc_dictionary_copy_mach_send(xpc_object_t dictionary, const char* key);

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


// Sends a message 12 record, reads the 64-bit numbers of its reply and returns how many, -1 for an error; Example (#bybylang): fn ask(c, record) { r = send(c, 12, record); r.error ? -1 : u64s(r.replyData) }
static int operationNumbers(xpc_connection_t connection, dispatch_queue_t queue, const void* command, size_t length,
	uint64_t numbers[4]) {
	memset(numbers, 0, 4 * sizeof(uint64_t));
	xpc_object_t request = xpc_dictionary_create(NULL, NULL, 0);
	xpc_dictionary_set_uint64(request, "messageType", 12);
	xpc_dictionary_set_data(request, "command", command, length);
	xpc_object_t reply = sendRequest(connection, queue, request);
	int count = -1;
	if (reply && xpc_get_type(reply) == XPC_TYPE_DICTIONARY && !xpc_dictionary_get_string(reply, "error")) {
		size_t replyLength = 0;
		const uint8_t* bytes = xpc_dictionary_get_data(reply, "replyData", &replyLength);
		count = bytes ? (int)(replyLength / 8) : 0;
		for (size_t index = 0; bytes && index < replyLength && index < 32; index++) {
			numbers[index / 8] |= (uint64_t)bytes[index] << (8 * (index % 8));
		}
	}
	if (reply) {
		xpc_release(reply);
	}
	xpc_release(request);
	return count;
}

// The limits (operation 37) and the texture alignment (33) are those of the device; Example (#bybylang): fn check_device() { check(ask([37, 12, 0]) == device.limits); check(ask([33, 12, BGRA8]) == device.alignment(BGRA8)) }
static void checkDeviceQuestions(xpc_connection_t connection, dispatch_queue_t queue) {
	id<MTLDevice> device = MTLCreateSystemDefaultDevice();
	uint64_t numbers[4];
	const uint32_t limits[] = {37, 12, 0};
	MTLSize threads = [device maxThreadsPerThreadgroup];
	CHECK(operationNumbers(connection, queue, limits, sizeof(limits), numbers) == 4);
	CHECK(numbers[0] != 0 && numbers[0] == threads.width && numbers[1] == threads.height && numbers[2] == threads.depth);
	CHECK(numbers[3] != 0 && numbers[3] == [device maxThreadgroupMemoryLength]);
	const uint32_t alignment[] = {33, 12, MTLPixelFormatBGRA8Unorm};
	CHECK(operationNumbers(connection, queue, alignment, sizeof(alignment), numbers) == 1);
	CHECK(numbers[0] != 0 && numbers[0] == [device minimumLinearTextureAlignmentForPixelFormat: MTLPixelFormatBGRA8Unorm]);
	[device release];
}

// Sizes for heaps (operations 22 and 23), heaps of both types (20), their numbers (31, 32) and resources in them (21, 24); Example (#bybylang): fn check_heaps() { h = new_heap(1 MB); b = h.buffer(5000); t = h.texture(64, 64); check(h.used == size(b) + size(t)) }
static void checkHeaps(xpc_connection_t connection, dispatch_queue_t queue) {
	uint64_t numbers[4];
	// A 64x64 BGRA8Unorm texture to read and render to: type 2, usage 5, then the dimensions, 1 level and 1 sample,
	// 1 slice with options 0x120.
	const uint32_t description[] = {2 | 5 << 8 | 80 << 16, 64, 64, 1, 1 | 1 << 16, 1 | 0x120 << 16};
	const uint32_t texelDescription[] = {9 | 1 << 8 | 53 << 16, 1000, 1, 1, 1 | 1 << 16, 1 | 0x120 << 16};

	uint32_t textureQuestion[] = {22, 40, 0, 0, 0, 0, 0, 0, 0, 0};
	memcpy(textureQuestion + 2, description, sizeof(description));
	CHECK(operationNumbers(connection, queue, textureQuestion, sizeof(textureQuestion), numbers) == 2);
	uint64_t textureSize = numbers[0], textureAlign = numbers[1];
	CHECK(textureSize >= 64 * 64 * 4 && textureAlign != 0 && (textureAlign & (textureAlign - 1)) == 0);
	memcpy(textureQuestion + 2, texelDescription, sizeof(texelDescription));
	CHECK(operationNumbers(connection, queue, textureQuestion, sizeof(textureQuestion), numbers) == 2);
	uint64_t texelSize = numbers[0];
	CHECK(texelSize >= 4000 && numbers[1] != 0);
	const uint32_t bufferQuestion[] = {23, 20, 5000, 0, 0x120};
	CHECK(operationNumbers(connection, queue, bufferQuestion, sizeof(bufferQuestion), numbers) == 2);
	uint64_t bufferSize = numbers[0], bufferAlign = numbers[1];
	CHECK(bufferSize >= 5000 && bufferAlign != 0 && (bufferAlign & (bufferAlign - 1)) == 0);

	for (uint32_t placed = 0; placed < 2; placed++) {
		const uint32_t newHeap[] = {20, 24, 0, 1 << 20, 0, 0x120 | placed << 16};
		CHECK(operationNumbers(connection, queue, newHeap, sizeof(newHeap), numbers) >= 1);
		uint32_t heap = (uint32_t)numbers[0];
		CHECK(heap != 0);
		const uint32_t heapNumbers[] = {31, 12, heap};
		CHECK(operationNumbers(connection, queue, heapNumbers, sizeof(heapNumbers), numbers) == 3);
		CHECK(numbers[0] >= 1 << 20 && numbers[1] == numbers[0] && numbers[2] == 0);

		uint32_t newBuffer[] = {24, 40, 0, heap, 5000, 0, 0, 0, 0x120 | placed << 16, 0};
		CHECK(operationNumbers(connection, queue, newBuffer, sizeof(newBuffer), numbers) >= 1);
		uint32_t buffer = (uint32_t)numbers[0];
		CHECK(buffer != 0 && buffer != heap);
		// In the placement heap the texture is half a megabyte further than the buffer.
		uint32_t newTexture[15] = {21, 60, 0, heap};
		memcpy(newTexture + 4, description, sizeof(description));
		newTexture[12] = placed;
		newTexture[13] = placed ? 1 << 19 : 0;
		CHECK(operationNumbers(connection, queue, newTexture, sizeof(newTexture), numbers) >= 1);
		uint32_t texture = (uint32_t)numbers[0];
		CHECK(texture != 0 && texture != buffer && texture != heap);
		if (!placed) {
			memcpy(newTexture + 4, texelDescription, sizeof(texelDescription));
			CHECK(operationNumbers(connection, queue, newTexture, sizeof(newTexture), numbers) >= 1);
			CHECK(numbers[0] != 0);
			CHECK(operationNumbers(connection, queue, heapNumbers, sizeof(heapNumbers), numbers) == 3);
			uint64_t size = numbers[0];
			CHECK(numbers[2] == bufferSize + textureSize + texelSize);
			const uint32_t available[] = {32, 20, heap, 1, 0};
			CHECK(operationNumbers(connection, queue, available, sizeof(available), numbers) == 1);
			CHECK(numbers[0] != 0 && numbers[0] < size);
			// A heap that is full makes nothing, and so does something that is no heap.
			newBuffer[4] = 1 << 21;
			CHECK(operationNumbers(connection, queue, newBuffer, sizeof(newBuffer), numbers) <= 0 || numbers[0] == 0);
			newBuffer[4] = 16;
			newBuffer[3] = buffer;
			CHECK(operationNumbers(connection, queue, newBuffer, sizeof(newBuffer), numbers) <= 0 || numbers[0] == 0);
		}
	}
}

// Sends a pipeline operation that must fail and returns the reason that the reply gives, or NULL if the reply has another
// format than the one of the macOS host: a zero word, the word 1 and a string that is padded to a multiple of four bytes.
static char* failedPipelineReason(xpc_connection_t connection, dispatch_queue_t queue, const void* command, size_t length) {
	xpc_object_t request = xpc_dictionary_create(NULL, NULL, 0);
	xpc_dictionary_set_uint64(request, "messageType", 12);
	xpc_dictionary_set_data(request, "command", command, length);
	xpc_object_t reply = sendRequest(connection, queue, request);
	xpc_release(request);
	const uint32_t failed[] = {0, 1};
	size_t replyLength = 0;
	const char* bytes = reply ? xpc_dictionary_get_data(reply, "replyData", &replyLength) : NULL;
	char* reason = NULL;
	if (bytes && replyLength >= 12 && replyLength % 4 == 0 && memcmp(bytes, failed, 8) == 0 && bytes[8] != 0 &&
		memchr(bytes + 8, 0, replyLength - 8)) {
		reason = strdup(bytes + 8);
	}
	if (reply) {
		xpc_release(reply);
	}
	return reason;
}

static uint64_t createSharedBuffer(xpc_connection_t connection, dispatch_queue_t queue, void* pages, uint64_t length) {
	xpc_object_t sharedMemory = xpc_shmem_create(pages, 4096);
	xpc_object_t request = xpc_dictionary_create(NULL, NULL, 0);
	xpc_dictionary_set_uint64(request, "messageType", 1);
	xpc_dictionary_set_uint64(request, "bufferIndex", 0);
	xpc_dictionary_set_uint64(request, "length", length);
	xpc_dictionary_set_uint64(request, "options", 0);
	xpc_dictionary_set_value(request, "sharedMem", sharedMemory);
	xpc_object_t reply = sendRequest(connection, queue, request);
	uint64_t reference = reply && !xpc_dictionary_get_string(reply, "error") ?
		xpc_dictionary_get_uint64(reply, "bufferRef") : 0;
	if (reply) {
		xpc_release(reply);
	}
	xpc_release(request);
	xpc_release(sharedMemory);
	return reference;
}

static void patchReference(unsigned char* bytes, size_t offset, uint64_t reference) {
	uint32_t value = (uint32_t)reference;
	memcpy(bytes + offset, &value, 4);
}

// One render command: the opcode, the size of the whole command and its payload.
typedef struct {
	uint32_t opcode;
	uint32_t length;
	uint8_t payload[96];
} RenderCommand;

static RenderCommand command(uint32_t opcode, const void* payload, uint32_t length) {
	RenderCommand result = {opcode, length, {0}};
	memcpy(result.payload, payload, length);
	return result;
}

#define COMMAND(opcode, type, ...) ({ type values_[] = {__VA_ARGS__}; command(opcode, values_, sizeof(values_)); })

// Submits one segment, whose first word is set to its length, waits for message 101 and copies the 16x8 target into
// pixels. Takes ownership of buffer. Returns the command buffer status.
static uint64_t submitSegment(xpc_connection_t mainClient, xpc_connection_t resourceClient, dispatch_queue_t queue,
	dispatch_semaphore_t completed, const uint64_t* completedStatus, uint64_t queueRef, uint64_t texture,
	unsigned char* buffer, size_t length, uint8_t* pixels) {
	uint32_t used = (uint32_t)length;
	memcpy(buffer, &used, 4);
	xpc_object_t segments = xpc_array_create(NULL, 0);
	xpc_array_append_value(segments, xpc_data_create(buffer, 65536));
	free(buffer);
	xpc_object_t submission = xpc_dictionary_create(NULL, NULL, 0);
	xpc_dictionary_set_uint64(submission, "messageType", 6);
	xpc_dictionary_set_uint64(submission, "commandQueue", queueRef);
	xpc_dictionary_set_uint64(submission, "commandBufferRef", 78);
	xpc_dictionary_set_value(submission, "segments", segments);
	xpc_connection_send_message(mainClient, submission);
	xpc_release(submission);
	xpc_release(segments);
	if (dispatch_semaphore_wait(completed, dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC)) != 0) {
		return 0;
	}

	uint8_t readCommand[100] = {5,0,0,0, 100,0,0,0};
	uint64_t fields[] = {0, 0, 0, 16, 8, 1, 0, 0, 64, 0, 512};
	patchReference(readCommand, 8, texture);
	memcpy(readCommand + 12, fields, sizeof(fields));
	memset(pixels, 0xee, 512);
	xpc_object_t pixelMemory = xpc_shmem_create(pixels, 4096);
	xpc_object_t readRequest = xpc_dictionary_create(NULL, NULL, 0);
	xpc_dictionary_set_uint64(readRequest, "messageType", 10);
	xpc_dictionary_set_data(readRequest, "command", readCommand, sizeof(readCommand));
	xpc_dictionary_set_value(readRequest, "sharedMem", pixelMemory);
	xpc_object_t readReply = sendRequest(resourceClient, queue, readRequest);
	CHECK(readReply != NULL && xpc_dictionary_get_string(readReply, "error") == NULL);
	if (readReply) {
		xpc_release(readReply);
	}
	xpc_release(readRequest);
	xpc_release(pixelMemory);
	return *completedStatus;
}

// Submits one render segment made of the recorded pass (which clears the target to green), the recorded pipeline and
// the given commands, waits for message 101 and copies the target into pixels. Returns the command buffer status.
static uint64_t submitRender(xpc_connection_t mainClient, xpc_connection_t resourceClient, dispatch_queue_t queue,
	dispatch_semaphore_t completed, const uint64_t* completedStatus, uint64_t queueRef, uint64_t texture,
	uint64_t pipeline, const RenderCommand* commands, size_t count, uint8_t* pixels) {
	unsigned char* buffer = calloc(1, 65536);
	memcpy(buffer, sim_render_segment, 600);
	patchReference(buffer, 92, texture);
	size_t length = 600;
	RenderCommand setPipeline = COMMAND(0x74, uint32_t, (uint32_t)pipeline);
	for (size_t index = 0; index <= count; index++) {
		const RenderCommand* next = index == 0 ? &setPipeline : &commands[index - 1];
		uint32_t header[] = {next->opcode, 8 + next->length};
		memcpy(buffer + length, header, sizeof(header));
		memcpy(buffer + length + 8, next->payload, next->length);
		length += 8 + next->length;
	}
	return submitSegment(mainClient, resourceClient, queue, completed, completedStatus, queueRef, texture, buffer,
		length, pixels);
}

// Whether all 16x8 BGRA pixels have the given color.
static bool filled(const uint8_t* pixels, uint8_t blue, uint8_t green, uint8_t red) {
	bool result = true;
	for (int index = 0; index < 16 * 8; index++) {
		const uint8_t* pixel = pixels + index * 4;
		result &= pixel[0] == blue && pixel[1] == green && pixel[2] == red && pixel[3] == 255;
	}
	return result;
}

// The draw, buffer offset and render state commands, in the layouts observed from the simulated device. The pipeline's
// triangle covers the target in magenta and takes its three vertices from the vertex index, so an indexed draw shows
// whether the indices it read were right: the first three are degenerate and leave the clear color.
static void checkRenderCommands(xpc_connection_t mainClient, xpc_connection_t resourceClient, dispatch_queue_t queue,
	dispatch_semaphore_t completed, const uint64_t* completedStatus, uint64_t queueRef, uint64_t texture,
	uint64_t pipeline, uint8_t* pixels) {
	uint32_t* shortPages = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0);
	uint32_t* longPages = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0);
	CHECK(shortPages != MAP_FAILED && longPages != MAP_FAILED);
	if (shortPages == MAP_FAILED || longPages == MAP_FAILED) {
		return;
	}
	const uint16_t shortIndices[] = {0, 0, 0, 0, 1, 2};
	const uint32_t longIndices[] = {0, 0, 0, 0, 1, 2};
	memcpy(shortPages, shortIndices, sizeof(shortIndices));
	memcpy(longPages, longIndices, sizeof(longIndices));
	uint32_t shortRef = (uint32_t)createSharedBuffer(resourceClient, queue, shortPages, 32);
	uint32_t longRef = (uint32_t)createSharedBuffer(resourceClient, queue, longPages, 32);
	CHECK(shortRef != 0 && longRef != 0);

#define SUBMIT(...) ({ RenderCommand commands_[] = {__VA_ARGS__}; submitRender(mainClient, resourceClient, queue, \
	completed, completedStatus, queueRef, texture, pipeline, commands_, sizeof(commands_) / sizeof(commands_[0]), pixels); })
#define DRAWS(...) do { CHECK(SUBMIT(__VA_ARGS__) == 4); CHECK(filled(pixels, 255, 0, 255)); } while (0)
#define DRAWS_NOTHING(...) do { CHECK(SUBMIT(__VA_ARGS__) == 4); CHECK(filled(pixels, 0, 255, 0)); } while (0)

	// triangle list is primitive type 3; the 16-bit index type is 0, the 32-bit one 1
	const uint32_t shortType = 3, longType = 3 | (1 << 16);
	// drawPrimitives: long, 16-bit instanced, 16-bit and 64-bit with a base instance
	DRAWS(command(0x00, (const uint8_t[]) {3,0,0,0, 0,0,0,0,0,0,0,0, 3,0,0,0,0,0,0,0}, 20));
	DRAWS(COMMAND(0x03, uint16_t, 0, 3, 1, 3));
	DRAWS(COMMAND(0x05, uint16_t, 0, 3, 1, 0, 3, 0));
	DRAWS(command(0x04, (const uint8_t[]) {0,0,0,0,0,0,0,0, 3,0,0,0,0,0,0,0, 1,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,
		3,0,0,0}, 36));
	// indexed: short forms (index count, offset[, instance count])
	DRAWS(COMMAND(0x07, uint32_t, shortType, shortRef, 3 | (6 << 16)));
	DRAWS_NOTHING(COMMAND(0x07, uint32_t, shortType, shortRef, 3));
	DRAWS(COMMAND(0x07, uint32_t, longType, longRef, 3 | (12 << 16)));
	DRAWS(COMMAND(0x09, uint32_t, shortType, shortRef, 3 | (6 << 16), 1));
	// indexed with 64-bit values: count then offset
	DRAWS(command(0x06, (const uint64_t[]) {shortType | ((uint64_t)shortRef << 32), 3, 6}, 24));
	DRAWS(command(0x08, (const uint64_t[]) {shortType | ((uint64_t)shortRef << 32), 3, 6, 1}, 32));
	// indexed with a base vertex: offset, count, instance count, base vertex, base instance. A negative base vertex
	// applies to the indices 1, 2, 3 read from a 32-bit buffer.
	DRAWS(command(0x1d, (const uint16_t[]) {3, 0, (uint16_t)shortRef, (uint16_t)(shortRef >> 16), 6, 3, 1, 0, 0, 0}, 20));
	DRAWS(command(0x1c, (const uint64_t[]) {shortType | ((uint64_t)shortRef << 32), 6, 3, 1, 0, 0}, 48));
	memcpy(longPages, (const uint32_t[]) {1, 2, 3}, 12);
	DRAWS(command(0x1d, (const uint16_t[]) {3, 1, (uint16_t)longRef, (uint16_t)(longRef >> 16), 0, 3, 1, 0xffff, 0, 0}, 20));
	// buffer offsets after a binding, and the render state commands
	DRAWS(COMMAND(0x7d, uint32_t, 2, 1, shortRef, 0, 0), COMMAND(0x7e, uint32_t, 2, 4, 0),
		COMMAND(0x6e, uint32_t, 2, 1, shortRef, 0, 0), COMMAND(0x6f, uint32_t, 2, 4, 0),
		COMMAND(0x65, float, 0.25f, 0.5f, 0.75f, 1.0f), COMMAND(0x6c, float, 0.0f, 0.0f, 0.0f),
		COMMAND(0x6d, uint64_t, 0), COMMAND(0x73, uint64_t, 0), COMMAND(0x7c, uint64_t, 0),
		COMMAND(0x77, uint32_t, 0, 0), COMMAND(0x81, uint32_t, 0, 1, 0), COMMAND(0x01, uint16_t, 3, 0, 0, 3));
	// two buffers bound by one command: a packed record (reference, offset) each
	{
		uint8_t twoBuffers[32] = {0};
		uint32_t first = 1, two = 2;
		uint64_t offset = 16;
		memcpy(twoBuffers, &first, 4);
		memcpy(twoBuffers + 4, &two, 4);
		memcpy(twoBuffers + 8, &shortRef, 4);
		memcpy(twoBuffers + 12, &offset, 8);
		memcpy(twoBuffers + 20, &longRef, 4);
		memcpy(twoBuffers + 24, &offset, 8);
		DRAWS(command(0x7d, twoBuffers, 32), command(0x6e, twoBuffers, 32), COMMAND(0x01, uint16_t, 3, 0, 0, 3));
		// a record whose reference names no buffer fails the command buffer, wherever it is in the list
		uint32_t missing = 0x7ffffffe;
		memcpy(twoBuffers + 20, &missing, 4);
		CHECK(SUBMIT(command(0x7d, twoBuffers, 32)) == 5);
	}
	// setViewports with one viewport covering the target, and with a count that does not fit the payload
	{
		uint8_t viewports[52] = {0};
		uint32_t one = 1;
		const double viewport[6] = {0, 0, 16, 8, 0, 1};
		memcpy(viewports, &one, 4);
		memcpy(viewports + 4, viewport, sizeof(viewport));
		DRAWS(command(0x83, viewports, 52), COMMAND(0x01, uint16_t, 3, 0, 0, 3));
		uint32_t two = 2;
		memcpy(viewports, &two, 4);
		CHECK(SUBMIT(command(0x83, viewports, 52)) == 5);
	}
	// encoder state that changes nothing visible here: resource residency (count, 16-bit usage and stages, then the
	// references), memory barriers (16-bit scope and a byte per stage set; with resources: count, 16-bit stages, then
	// the references), fences (0, then the stages) and the store actions and options of the attachments
	DRAWS(COMMAND(0x89, uint32_t, 2, 1 | (3 << 16), shortRef, longRef), COMMAND(0x17, uint8_t, 1, 0, 1, 2),
		COMMAND(0x16, uint32_t, 2, 1 | (2 << 16), shortRef, longRef), COMMAND(0x18, uint32_t, 0, 2),
		COMMAND(0x19, uint32_t, 0, 1), COMMAND(0x66, uint32_t, 1, 0), COMMAND(0x67, uint32_t, 0, 0, 0),
		COMMAND(0x69, uint32_t, 0, 0), COMMAND(0x6a, uint64_t, 0), COMMAND(0x78, uint32_t, 0, 0),
		COMMAND(0x79, uint64_t, 0), COMMAND(0x01, uint16_t, 3, 0, 0, 3));
	// a fence update in one command buffer, then a wait for it in the next
	DRAWS(COMMAND(0x01, uint16_t, 3, 0, 0, 3), COMMAND(0x18, uint32_t, 0, 2));
	DRAWS(COMMAND(0x19, uint32_t, 0, 1), COMMAND(0x01, uint16_t, 3, 0, 0, 3));
	// setScissorRects: a 64-bit count, then x, y, width and height as 64-bit values; the first rectangle applies to
	// viewport 0
	DRAWS(command(0x76, (const uint64_t[]) {2, 0, 0, 16, 8, 0, 0, 1, 1}, 72), COMMAND(0x01, uint16_t, 3, 0, 0, 3));
	// one rectangle over the right half: the left half keeps the clear color
	CHECK(SUBMIT(command(0x76, (const uint64_t[]) {1, 8, 0, 8, 8}, 40), COMMAND(0x01, uint16_t, 3, 0, 0, 3)) == 4);
	CHECK(pixels[0] == 0 && pixels[1] == 255 && pixels[2] == 0 && pixels[15 * 4] == 255 && pixels[15 * 4 + 1] == 0 &&
		pixels[15 * 4 + 2] == 255);
	CHECK(SUBMIT(command(0x76, (const uint64_t[]) {2, 0, 0, 16, 8}, 40)) == 5);
	// a resource reference that names nothing, a barrier from the fragment stage to the vertex stage (which the host
	// cannot order inside a pass) and a store action for an attachment index past the last fail the command buffer
	CHECK(SUBMIT(COMMAND(0x89, uint32_t, 2, 1 | (1 << 16), shortRef, 0x7ffffffe)) == 5);
	CHECK(SUBMIT(COMMAND(0x17, uint8_t, 2, 0, 2, 1)) == 5);
	CHECK(SUBMIT(COMMAND(0x66, uint32_t, 1, 8)) == 5);
	// an index buffer reference that names no buffer, and an indirect draw, which is not replayed, fail the command
	// buffer
	CHECK(SUBMIT(COMMAND(0x07, uint32_t, shortType, 0x7fffffff, 3)) == 5);
	CHECK(SUBMIT(command(0x10, (const uint32_t[]) {0, 0, shortRef, 3}, 16)) == 5);
	// an unknown opcode is skipped by its length, and the draw after it still runs
	DRAWS(COMMAND(0x42, uint32_t, 0), COMMAND(0x01, uint16_t, 3, 0, 0, 3));
#undef DRAWS_NOTHING
#undef DRAWS
#undef SUBMIT
}

// A vertex descriptor, as the simulated device sends it: attribute 0 float4 at offset 0, attribute 3 uint2 at 16 and
// attribute 5 float at 24, all in buffer 0 with a stride of 32. Its record is appended to the render pipeline's
// descriptor under key 3. Returns the pipeline reference.
static uint64_t createInputPipeline(xpc_connection_t compilerClient, dispatch_queue_t queue, uint64_t vertexRef,
	uint64_t fragmentRef) {
	uint8_t descriptor[256] = {4, 1,4,0,0,0,0, 2,4,0,0,0,0, 3,4,28,0,0,0, 8,4,0,0,0,0};
	memcpy(descriptor + 3, &vertexRef, 4);
	memcpy(descriptor + 9, &fragmentRef, 4);
	size_t length = 28;
	// the vertex descriptor, with the attribute table and layout table offsets filled in
	uint8_t vertex[128] = {0};
	size_t vertexLength = 0;
	const uint8_t head[] = {2, 0,4,16,0,0,0, 1,4,0,0,0,0, 0,0,0};
	memcpy(vertex, head, sizeof(head));
	vertexLength = sizeof(head);
	const uint32_t attributeKeys[3][3] = {{0, 31, 0}, {3, 37, 16}, {5, 28, 24}};
	size_t attributeTable = vertexLength;
	uint32_t count = 3;
	memcpy(vertex + attributeTable, &count, 4);
	size_t at = attributeTable + 16;
	for (int index = 0; index < 3; index++) {
		uint32_t offset = (uint32_t)(at - attributeTable);
		memcpy(vertex + attributeTable + 4 + 4 * index, &offset, 4);
		vertex[at++] = 3;
		for (int key = 0; key < 3; key++) {
			vertex[at++] = (uint8_t)key;
			vertex[at++] = 4;
			memcpy(vertex + at, &attributeKeys[index][key], 4);
			at += 4;
		}
	}
	size_t layoutTable = at;
	uint32_t layoutOffset = (uint32_t)layoutTable;
	memcpy(vertex + 9, &layoutOffset, 4);
	count = 1;
	memcpy(vertex + layoutTable, &count, 4);
	uint32_t recordOffset = 8;
	memcpy(vertex + layoutTable + 4, &recordOffset, 4);
	const uint8_t layout[] = {2, 0,4,0,0,0,0, 3,4,32,0,0,0};
	memcpy(vertex + layoutTable + 8, layout, sizeof(layout));
	vertexLength = layoutTable + 8 + sizeof(layout);
	memcpy(descriptor + length, vertex, vertexLength);
	length += vertexLength;
	uint32_t colorOffset = (uint32_t)length;
	memcpy(descriptor + 21, &colorOffset, 4);
	// one color attachment: index 0, BGRA8Unorm
	const uint8_t color[] = {1,0,0,0, 8,0,0,0, 2, 0,4,0,0,0,0, 1,4,80,0,0,0};
	memcpy(descriptor + length, color, sizeof(color));
	length += sizeof(color);

	uint8_t request_[16 + sizeof(descriptor)] = {14,0,0,0};
	uint32_t recordLength = 16 + (uint32_t)length, descriptorLength = (uint32_t)length;
	memcpy(request_ + 4, &recordLength, 4);
	memcpy(request_ + 12, &descriptorLength, 4);
	memcpy(request_ + 16, descriptor, length);
	xpc_object_t request = xpc_dictionary_create(NULL, NULL, 0);
	xpc_dictionary_set_uint64(request, "messageType", 12);
	xpc_dictionary_set_data(request, "command", request_, recordLength);
	xpc_object_t reply = sendRequest(compilerClient, queue, request);
	uint64_t reference = replyReference(reply);
	if (reply) {
		xpc_release(reply);
	}
	xpc_release(request);
	return reference;
}

// A pipeline whose vertex function reads its position from a buffer through a vertex descriptor. The three positions
// cover the target only if they are read with the descriptor's offset and stride; the recorded fragment function
// draws them magenta.
static void checkVertexDescriptor(xpc_connection_t mainClient, xpc_connection_t resourceClient,
	xpc_connection_t compilerClient, dispatch_queue_t queue, dispatch_semaphore_t completed,
	const uint64_t* completedStatus, uint64_t queueRef, uint64_t texture, uint8_t* pixels) {
	uint64_t vertexRef = createFunction(resourceClient, queue, vertex_attributes_metallib,
		sizeof(vertex_attributes_metallib));
	uint64_t fragmentRef = createFunction(resourceClient, queue, sim_fragment_main_metallib,
		sim_fragment_main_metallib_len);
	CHECK(vertexRef != 0 && fragmentRef != 0);
	uint64_t pipeline = createInputPipeline(compilerClient, queue, vertexRef, fragmentRef);
	CHECK(pipeline != 0);

	float* vertices = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0);
	CHECK(vertices != MAP_FAILED);
	if (vertices == MAP_FAILED) {
		return;
	}
	const float corners[3][2] = {{-1, -1}, {3, -1}, {-1, 3}};
	for (int index = 0; index < 3; index++) {
		float* vertex = vertices + 8 * index;
		vertex[0] = corners[index][0];
		vertex[1] = corners[index][1];
		vertex[2] = 0.5f;
		vertex[3] = 1;
	}
	uint32_t buffer = (uint32_t)createSharedBuffer(resourceClient, queue, vertices, 96);
	CHECK(buffer != 0);
	RenderCommand commands[] = {COMMAND(0x7d, uint32_t, 0, 1, buffer, 0, 0), COMMAND(0x01, uint16_t, 3, 0, 0, 3)};
	CHECK(submitRender(mainClient, resourceClient, queue, completed, completedStatus, queueRef, texture, pipeline,
		commands, 2, pixels) == 4);
	CHECK(filled(pixels, 255, 0, 255));
}

// A blit segment of the given commands.
static uint64_t submitBlit(xpc_connection_t mainClient, xpc_connection_t resourceClient, dispatch_queue_t queue,
	dispatch_semaphore_t completed, const uint64_t* completedStatus, uint64_t queueRef, uint64_t texture,
	const RenderCommand* commands, size_t count, uint8_t* pixels) {
	unsigned char* buffer = calloc(1, 65536);
	buffer[4] = 2;
	size_t length = 8;
	for (size_t index = 0; index < count; index++) {
		uint32_t header[] = {commands[index].opcode, 8 + commands[index].length};
		memcpy(buffer + length, header, sizeof(header));
		memcpy(buffer + length + 8, commands[index].payload, commands[index].length);
		length += 8 + commands[index].length;
	}
	return submitSegment(mainClient, resourceClient, queue, completed, completedStatus, queueRef, texture, buffer,
		length, pixels);
}

// The blit commands with a buffer or a texture on one side: two references, seven 64-bit values (offsets, row and
// image sizes, a size or an origin, in the command's order), two more 64-bit values and the slices, levels and options.
static RenderCommand blit(uint32_t opcode, uint32_t source, uint32_t destination, const uint64_t values[9],
	uint32_t first, uint32_t second) {
	uint8_t payload[88];
	memcpy(payload, &source, 4);
	memcpy(payload + 4, &destination, 4);
	memcpy(payload + 8, values, 72);
	memcpy(payload + 80, &first, 4);
	memcpy(payload + 84, &second, 4);
	return command(opcode, payload, sizeof(payload));
}

static uint64_t createObject(xpc_connection_t resourceClient, dispatch_queue_t queue, const void* record,
	size_t length) {
	xpc_object_t request = xpc_dictionary_create(NULL, NULL, 0);
	xpc_dictionary_set_uint64(request, "messageType", 8);
	xpc_dictionary_set_data(request, "command", record, length);
	xpc_object_t reply = sendRequest(resourceClient, queue, request);
	uint64_t reference = replyReference(reply);
	if (reply) {
		xpc_release(reply);
	}
	xpc_release(request);
	return reference;
}

// A render pipeline whose descriptor has the stencil attachment's pixel format (key 10) as Stencil8, with the
// magenta triangle's functions and one BGRA8Unorm color attachment.
static uint64_t createStencilPipeline(xpc_connection_t resourceClient, xpc_connection_t compilerClient,
	dispatch_queue_t queue) {
	uint64_t vertexRef = createFunction(resourceClient, queue, sim_vertex_main_metallib, sim_vertex_main_metallib_len);
	uint64_t fragmentRef = createFunction(resourceClient, queue, sim_fragment_main_metallib,
		sim_fragment_main_metallib_len);
	if (!vertexRef || !fragmentRef) {
		return 0;
	}
	uint8_t command[16 + 52] = {14,0,0,0, 68,0,0,0, 0,0,0,0, 49,0,0,0,
		4, 1,4,0,0,0,0, 2,4,0,0,0,0, 8,4,28,0,0,0, 10,4,253,0,0,0, 0,0,0,
		1,0,0,0, 8,0,0,0, 2, 0,4,0,0,0,0, 1,4,80,0,0,0, 0,0,0};
	memcpy(command + 16 + 3, &vertexRef, 4);
	memcpy(command + 16 + 9, &fragmentRef, 4);
	xpc_object_t request = xpc_dictionary_create(NULL, NULL, 0);
	xpc_dictionary_set_uint64(request, "messageType", 12);
	xpc_dictionary_set_data(request, "command", command, sizeof(command));
	xpc_object_t reply = sendRequest(compilerClient, queue, request);
	uint64_t reference = replyReference(reply);
	if (reply) {
		xpc_release(reply);
	}
	xpc_release(request);
	return reference;
}

// Depth-stencil states (message 8, operation 4) and their binding command (0x68), in the layouts observed from the
// simulated device: the default descriptor, and one with a depth test, depth writes and both faces' stencil tests.
static void checkDepthStencilStates(xpc_connection_t mainClient, xpc_connection_t resourceClient,
	xpc_connection_t compilerClient, dispatch_queue_t queue, dispatch_semaphore_t completed,
	const uint64_t* completedStatus, uint64_t queueRef, uint64_t texture, uint64_t pipeline, uint8_t* pixels) {
	uint8_t record[40] = {4,0,0,0, 40,0,0,0, 0,0,0,0, 7,0,0,0};
	uint32_t standard = (uint32_t)createObject(resourceClient, queue, record, sizeof(record));
	// compare less, writes, front: equal, replace, invert, increment-wrap, masks 0x5a/0xc3; back: not-equal, zero,
	// decrement-clamp, decrement-wrap, masks 0x3c/0x96
	const uint8_t configured[24] = {0x52,0x0d,0,0, 0x5a,0,0,0, 0xc3,0,0,0, 0x0d,0x0f,0,0, 0x3c,0,0,0, 0x96,0,0,0};
	record[12] = 0x39;
	memcpy(record + 16, configured, sizeof(configured));
	uint32_t tested = (uint32_t)createObject(resourceClient, queue, record, sizeof(record));
	CHECK(standard != 0 && tested != 0 && standard != tested);
	// a record of the wrong length
	CHECK(createObject(resourceClient, queue, record, 36) == 0);

	// the target has no depth or stencil attachment, so neither state changes what is drawn
#define SUBMIT(...) ({ RenderCommand commands_[] = {__VA_ARGS__}; submitRender(mainClient, resourceClient, queue, \
	completed, completedStatus, queueRef, texture, pipeline, commands_, sizeof(commands_) / sizeof(commands_[0]), pixels); })
	memset(pixels, 0, 512);
	CHECK(SUBMIT(COMMAND(0x68, uint32_t, tested), COMMAND(0x68, uint32_t, standard), COMMAND(0x01, uint16_t, 3, 0, 0, 3)) == 4);
	CHECK(filled(pixels, 255, 0, 255));
	// nil restores the default state
	CHECK(SUBMIT(COMMAND(0x68, uint32_t, tested), COMMAND(0x68, uint32_t, 0), COMMAND(0x01, uint16_t, 3, 0, 0, 3)) == 4);
	// a reference that is no depth-stencil state
	CHECK(SUBMIT(COMMAND(0x68, uint32_t, (uint32_t)texture)) == 5);
	CHECK(SUBMIT(COMMAND(0x68, uint32_t, 0x7fffffff)) == 5);
#undef SUBMIT

	// a pass with a private Stencil8 attachment (the stencil attachment is at 40 of the pass, 56 of the segment), drawn
	// with a pipeline that declares that format: with the default state the triangle is drawn, with a state whose
	// stencil test never passes on either face nothing is
	uint8_t neverRecord[40] = {4,0,0,0, 40,0,0,0, 0,0,0,0, 0x37,0,0,0, 0,0,0,0, 0xff,0,0,0, 0xff,0,0,0,
		0,0,0,0, 0xff,0,0,0, 0xff,0,0,0};
	uint32_t never = (uint32_t)createObject(resourceClient, queue, neverRecord, sizeof(neverRecord));
	CHECK(never != 0);
	uint8_t stencilRecord[44] = {
		1,0,0,0, 44,0,0,0, 0,0,0,0, 0x42,4,0xfd,0, 16,0,0,0, 8,0,0,0, 1,0,0,0, 1,0,1,0, 1,0,0x20,0
	};
	uint32_t stencil = (uint32_t)createObject(resourceClient, queue, stencilRecord, sizeof(stencilRecord));
	uint64_t stencilPipeline = createStencilPipeline(resourceClient, compilerClient, queue);
	CHECK(stencil != 0 && stencilPipeline != 0);
	for (int rejecting = 0; rejecting <= 1; rejecting++) {
		unsigned char* segment = calloc(1, 65536);
		memcpy(segment, sim_render_segment, 600);
		patchReference(segment, 92, texture);
		patchReference(segment, 56, stencil);
		// clear to 0, do not store
		segment[56 + 20] = 2;
		segment[56 + 22] = 0;
		memset(segment + 56 + 28, 0, 4);
		size_t length = 600;
		RenderCommand commands[] = {COMMAND(0x74, uint32_t, (uint32_t)stencilPipeline),
			COMMAND(0x68, uint32_t, rejecting ? never : standard), COMMAND(0x01, uint16_t, 3, 0, 0, 3)};
		for (size_t index = 0; index < 3; index++) {
			uint32_t header[] = {commands[index].opcode, 8 + commands[index].length};
			memcpy(segment + length, header, sizeof(header));
			memcpy(segment + length + 8, commands[index].payload, commands[index].length);
			length += 8 + commands[index].length;
		}
		memset(pixels, 0, 512);
		CHECK(submitSegment(mainClient, resourceClient, queue, completed, completedStatus, queueRef, texture, segment,
			length, pixels) == 4);
		if (rejecting) {
			CHECK(!filled(pixels, 255, 0, 255));
		} else {
			CHECK(filled(pixels, 255, 0, 255));
		}
	}
}

// Sampler states (message 8, operation 3), their binding commands and the texture blits, in the layouts observed from
// the simulated device.
static void checkSamplersAndBlits(xpc_connection_t mainClient, xpc_connection_t resourceClient, dispatch_queue_t queue,
	dispatch_semaphore_t completed, const uint64_t* completedStatus, uint64_t queueRef, uint64_t texture,
	uint64_t pipeline, uint8_t* pixels) {
	// the default descriptor, then one with linear filters and a nearest mip filter
	uint8_t record[36] = {3,0,0,0, 36,0,0,0, 0,0,0,0, 0,0,0,0x84, 0,0,0,0, 0,0,0,0, 0xff,0xff,0x7f,0x7f};
	uint32_t sampler = (uint32_t)createObject(resourceClient, queue, record, sizeof(record));
	record[12] = 5;
	record[15] = 0x85;
	uint32_t linear = (uint32_t)createObject(resourceClient, queue, record, sizeof(record));
	CHECK(sampler != 0 && linear != 0 && sampler != linear);
	CHECK(createObject(resourceClient, queue, record, 35) == 0);

#define SUBMIT(...) ({ RenderCommand commands_[] = {__VA_ARGS__}; submitRender(mainClient, resourceClient, queue, \
	completed, completedStatus, queueRef, texture, pipeline, commands_, sizeof(commands_) / sizeof(commands_[0]), pixels); })
	const uint32_t one = 0x3f800000, two = 0x40000000;
	CHECK(SUBMIT(COMMAND(0x70, uint32_t, 9, 1, sampler), COMMAND(0x7f, uint32_t, 2, 2, linear, 0),
		COMMAND(0x71, uint32_t, 4, 2, sampler, one, two, linear, 0, one),
		COMMAND(0x80, uint32_t, 3, 1, linear, one, two), COMMAND(0x01, uint16_t, 3, 0, 0, 3)) == 4);
	CHECK(filled(pixels, 255, 0, 255));
	// a reference that is no sampler
	CHECK(SUBMIT(COMMAND(0x70, uint32_t, 0, 1, (uint32_t)texture)) == 5);
	CHECK(SUBMIT(COMMAND(0x71, uint32_t, 0, 1, 0x7fffffff, one, two)) == 5);
#undef SUBMIT

	uint8_t* bytes = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0);
	CHECK(bytes != MAP_FAILED);
	if (bytes == MAP_FAILED) {
		return;
	}
	uint32_t buffer = (uint32_t)createSharedBuffer(resourceClient, queue, bytes, 4096);
	uint8_t textureRecord[44] = {
		1,0,0,0, 44,0,0,0, 0,0,0,0, 0x42,5,80,0, 16,0,0,0, 8,0,0,0, 1,0,0,0, 1,0,1,0, 1,0,0,0
	};
	uint32_t other = (uint32_t)createObject(resourceClient, queue, textureRecord, sizeof(textureRecord));
	textureRecord[28] = 2;
	uint32_t mipmapped = (uint32_t)createObject(resourceClient, queue, textureRecord, sizeof(textureRecord));
	CHECK(buffer != 0 && other != 0 && mipmapped != 0);
	// a private texture: its resource options share a word with the array length
	textureRecord[28] = 1;
	textureRecord[34] = 0x20;
	CHECK(createObject(resourceClient, queue, textureRecord, sizeof(textureRecord)) != 0);
	// 1D, 3D and four-sample textures: the type is the low four bits of the word at 12, the sizes follow at 16, 20
	// and 24, and the sample count is the upper half of the word at 28
	uint8_t oneDimensional[44], volume[44], multisample[44];
	memcpy(oneDimensional, textureRecord, sizeof(textureRecord));
	oneDimensional[34] = 0;
	memcpy(volume, oneDimensional, sizeof(volume));
	memcpy(multisample, textureRecord, sizeof(multisample));
	oneDimensional[12] = 0x40;
	oneDimensional[20] = 1;
	CHECK(createObject(resourceClient, queue, oneDimensional, sizeof(oneDimensional)) != 0);
	volume[12] = 0x47;
	volume[24] = 4;
	CHECK(createObject(resourceClient, queue, volume, sizeof(volume)) != 0);
	multisample[12] = 0x44;
	multisample[30] = 4;
	uint32_t samples = (uint32_t)createObject(resourceClient, queue, multisample, sizeof(multisample));
	CHECK(samples != 0);
	// a pass that clears four samples per pixel to green and resolves them into the target: the resolve destination
	// is at +4 of the color attachment at 92 of the segment, and the store action at +22
	for (int resolve = 1; resolve >= 0; resolve--) {
		unsigned char* segment = calloc(1, 65536);
		memcpy(segment, sim_render_segment, 600);
		patchReference(segment, 92, samples);
		patchReference(segment, 96, resolve ? texture : 0x7fffffff);
		segment[92 + 22] = 2;
		memset(pixels, 0, 512);
		uint64_t status = submitSegment(mainClient, resourceClient, queue, completed, completedStatus, queueRef,
			texture, segment, 600, pixels);
		CHECK(status == (resolve ? 4 : 5));
		if (resolve) {
			CHECK(filled(pixels, 0, 255, 0));
		}
	}
	// there is no texture type 9 here (texture buffers are made from a buffer)
	volume[12] = 0x49;
	CHECK(createObject(resourceClient, queue, volume, sizeof(volume)) == 0);
	const uint32_t target = (uint32_t)texture;

#define BLIT(...) ({ RenderCommand commands_[] = {__VA_ARGS__}; submitBlit(mainClient, resourceClient, queue, completed, \
	completedStatus, queueRef, texture, commands_, sizeof(commands_) / sizeof(commands_[0]), pixels); })
#define FILL(offset, value) COMMAND(0x132, uint32_t, buffer, offset, 0, 512, 0, value)
	// buffer to texture: offset, bytes per row, bytes per image, size, origin
	const uint64_t upload[9] = {0, 64, 512, 16, 8, 1, 0, 0, 0};
	const uint64_t uploadSecond[9] = {2048, 64, 512, 16, 8, 1, 0, 0, 0};
	// texture to buffer: origin, size, offset, bytes per row, bytes per image
	const uint64_t download[9] = {0, 0, 0, 16, 8, 1, 1024, 64, 512};
	CHECK(BLIT(FILL(0, 0x5a), blit(0x12c, buffer, target, upload, 0, 0)) == 4);
	CHECK(pixels[0] == 0x5a && pixels[511] == 0x5a);
	CHECK(BLIT(blit(0x12e, target, buffer, download, 0, 0), COMMAND(0x13e, uint32_t, target, other, 0, 0, 0x00010001),
		COMMAND(0x135, uint32_t, target), COMMAND(0x136, uint32_t, target, 0)) == 4);
	CHECK(bytes[1024] == 0x5a && bytes[1535] == 0x5a && bytes[1536] == 0);
	// a 4x4 region of the copy, placed at (4, 2) over other content: source origin, size, destination origin
	const uint64_t region[9] = {0, 0, 0, 4, 4, 1, 4, 2, 0};
	CHECK(BLIT(FILL(2048, 0x11), blit(0x12c, buffer, target, uploadSecond, 0, 0),
		blit(0x12f, other, target, region, 0, 0)) == 4);
	CHECK(pixels[0] == 0x11 && pixels[2 * 64 + 4 * 4] == 0x5a && pixels[5 * 64 + 7 * 4] == 0x5a &&
		pixels[6 * 64 + 4 * 4] == 0x11);
	// the second level of a mipmapped texture is 8x4
	const uint64_t downloadLevel[9] = {0, 0, 0, 8, 4, 1, 3072, 32, 128};
	CHECK(BLIT(blit(0x12c, buffer, mipmapped, upload, 0, 0), COMMAND(0x133, uint32_t, mipmapped),
		blit(0x12e, mipmapped, buffer, downloadLevel, 1 << 16, 0)) == 4);
	CHECK(bytes[3072] == 0x5a && bytes[3199] == 0x5a);
	CHECK(BLIT(blit(0x12c, buffer, buffer, upload, 0, 0)) == 5);
	CHECK(BLIT(COMMAND(0x133, uint32_t, buffer)) == 5);
#undef BLIT
#undef FILL
}

// A compute encoder binds samplers with command 0xcc (as 0x70 in a render encoder: the first index, the count and the
// references), which Core Image kernels that sample their input send. The segment with the pipeline and the binding
// completes; one that names an object that is no sampler fails the command buffer.
static void checkComputeSamplers(xpc_connection_t mainClient, xpc_connection_t resourceClient, dispatch_queue_t queue,
	dispatch_semaphore_t completed, const uint64_t* completedStatus, uint64_t queueRef, uint64_t texture,
	uint64_t computePipeline, uint8_t* pixels) {
	uint8_t record[36] = {3,0,0,0, 36,0,0,0, 0,0,0,0, 5,0,0,0x85, 0,0,0,0, 0,0,0,0, 0xff,0xff,0x7f,0x7f};
	uint32_t sampler = (uint32_t)createObject(resourceClient, queue, record, sizeof(record));
	CHECK(sampler != 0);
	for (int wrong = 0; wrong <= 1; wrong++) {
		unsigned char* segment = calloc(1, 65536);
		uint32_t words[] = {0, 1, 0xd0, 12, (uint32_t)computePipeline, 0xcc, 20, 0, 1, wrong ? (uint32_t)texture : sampler};
		memcpy(segment, words, sizeof(words));
		CHECK(submitSegment(mainClient, resourceClient, queue, completed, completedStatus, queueRef, texture, segment,
			sizeof(words), pixels) == (wrong ? 5 : 4));
	}
}

// Message 6 replays the recorded command buffer: the host answers on the main connection with message 100, then
// message 101 that carries the command buffer reference and its final status. The GPU results are then visible in
// the client's shared buffer pages and through message 10, which copies a texture region into client memory.
// The GPU address of a buffer, as the client of MTLBuffer.gpuAddress asks for it: message 12 operation 38 with the
// buffer reference at 8. The address is the first eight bytes of replyData; 0 when there is none.
static uint64_t bufferAddress(xpc_connection_t connection, dispatch_queue_t queue, uint64_t buffer) {
	uint32_t record[] = {38, 12, (uint32_t)buffer};
	xpc_object_t request = xpc_dictionary_create(NULL, NULL, 0);
	xpc_dictionary_set_uint64(request, "messageType", 12);
	xpc_dictionary_set_data(request, "command", record, sizeof(record));
	xpc_object_t reply = sendRequest(connection, queue, request);
	size_t length = 0;
	if (reply) {
		xpc_dictionary_get_data(reply, "replyData", &length);
	}
	uint64_t address = length == 8 ? replyReference(reply) : 0;
	if (reply) {
		xpc_release(reply);
	}
	xpc_release(request);
	return address;
}

// A private buffer (MTLResourceStorageModePrivate): the client sends no shared memory for it.
static uint64_t createPrivateBuffer(xpc_connection_t connection, dispatch_queue_t queue, uint64_t length) {
	xpc_object_t request = xpc_dictionary_create(NULL, NULL, 0);
	xpc_dictionary_set_uint64(request, "messageType", 1);
	xpc_dictionary_set_uint64(request, "bufferIndex", 0);
	xpc_dictionary_set_uint64(request, "length", length);
	xpc_dictionary_set_uint64(request, "options", 32);
	xpc_object_t reply = sendRequest(connection, queue, request);
	uint64_t reference = reply && !xpc_dictionary_get_string(reply, "error") ?
		xpc_dictionary_get_uint64(reply, "bufferRef") : 0;
	if (reply) {
		xpc_release(reply);
	}
	xpc_release(request);
	return reference;
}

// Buffer addresses (operation 38) and private buffers. A shader reads the address a client stores in a buffer as a
// pointer, so every buffer has to have its own nonzero address, a private one too. The private buffer has to hold
// what a blit copies into it: the 32 bytes of `input` go through it into a new shared buffer.
static void checkBufferAddresses(xpc_connection_t mainClient, xpc_connection_t resourceClient, dispatch_queue_t queue,
	dispatch_semaphore_t completed, const uint64_t* completedStatus, uint64_t queueRef, uint64_t input,
	uint64_t output, const uint32_t* inputWords) {
	uint64_t inputAddress = bufferAddress(resourceClient, queue, input);
	uint64_t outputAddress = bufferAddress(resourceClient, queue, output);
	CHECK(inputAddress != 0 && outputAddress != 0 && inputAddress != outputAddress);
	// a reference that names no buffer gets no address
	CHECK(bufferAddress(resourceClient, queue, 0xfffff) == 0);

	uint64_t privateBuffer = createPrivateBuffer(resourceClient, queue, 32);
	CHECK(privateBuffer != 0);
	uint64_t privateAddress = privateBuffer ? bufferAddress(resourceClient, queue, privateBuffer) : 0;
	CHECK(privateAddress != 0 && privateAddress != inputAddress && privateAddress != outputAddress);

	uint32_t* page = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0);
	CHECK(page != MAP_FAILED);
	if (!privateBuffer || page == MAP_FAILED) {
		return;
	}
	memset(page, 0xee, 32);
	uint64_t result = createSharedBuffer(resourceClient, queue, page, 32);
	CHECK(result != 0);

	// a blit segment with two buffer-to-buffer copies (0x12d: source and destination references, then the 64-bit
	// source offset, destination offset and size)
	unsigned char* segment = calloc(1, 65536);
	segment[4] = 2;
	size_t length = 8;
	const uint32_t copies[2][2] = {{(uint32_t)input, (uint32_t)privateBuffer}, {(uint32_t)privateBuffer, (uint32_t)result}};
	for (int index = 0; index < 2; index++) {
		uint32_t header[] = {0x12d, 40, copies[index][0], copies[index][1]};
		uint64_t values[] = {0, 0, 32};
		memcpy(segment + length, header, sizeof(header));
		memcpy(segment + length + sizeof(header), values, sizeof(values));
		length += 40;
	}
	uint32_t used = (uint32_t)length;
	memcpy(segment, &used, 4);
	xpc_object_t segments = xpc_array_create(NULL, 0);
	xpc_array_append_value(segments, xpc_data_create(segment, 65536));
	free(segment);
	xpc_object_t submission = xpc_dictionary_create(NULL, NULL, 0);
	xpc_dictionary_set_uint64(submission, "messageType", 6);
	xpc_dictionary_set_uint64(submission, "commandQueue", queueRef);
	xpc_dictionary_set_uint64(submission, "commandBufferRef", 79);
	xpc_dictionary_set_value(submission, "segments", segments);
	xpc_connection_send_message(mainClient, submission);
	xpc_release(submission);
	xpc_release(segments);
	CHECK(dispatch_semaphore_wait(completed, dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC)) == 0);
	CHECK(*completedStatus == 4);
	CHECK(memcmp(page, inputWords, 32) == 0);
}

// setThreadgroupMemoryLength:atIndex: (0xd3: the 64-bit length, then the 32-bit index) sizes the kernel's threadgroup
// memory: each thread reads what the one mirrored in its group of four wrote there. The table of threadgroup memory is not
// the one of buffers: a buffer at the same index stays as it is.
// An unknown compute command leaves out the dispatches after it, not those before it, and the command buffer completes.
static void checkThreadgroupMemory(xpc_connection_t mainClient, xpc_connection_t resourceClient, dispatch_queue_t queue,
	dispatch_semaphore_t completed, const uint64_t* completedStatus, uint64_t queueRef, uint64_t texture,
	uint64_t pipeline, uint8_t* pixels) {
	uint32_t* page = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0);
	CHECK(page != MAP_FAILED);
	if (page == MAP_FAILED) {
		return;
	}
	uint32_t out = (uint32_t)createSharedBuffer(resourceClient, queue, page, 32);
	CHECK(out != 0);
	uint32_t* otherPage = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0);
	CHECK(otherPage != MAP_FAILED);
	if (otherPage == MAP_FAILED) {
		return;
	}
	uint32_t other = (uint32_t)createSharedBuffer(resourceClient, queue, otherPage, 32);
	CHECK(other != 0);
	unsigned char* segment = calloc(1, 65536);
	// the segment header, the pipeline, 16 bytes of threadgroup memory at index 2, buffer 0 at offset 0, another buffer
	// at index 2, and eight threads in groups of four
	uint32_t words[] = {0, 1, 0xd0, 12, (uint32_t)pipeline, 0xd3, 20, 16, 0, 2, 0xcb, 28, 0, 1, out, 0, 0,
		0xcb, 28, 2, 1, other, 0, 0, 0xca, 56, 8, 0, 1, 0, 1, 0, 4, 0, 1, 0, 1, 0};
	memcpy(segment, words, sizeof(words));
	CHECK(submitSegment(mainClient, resourceClient, queue, completed, completedStatus, queueRef, texture, segment,
		sizeof(words), pixels) == 4);
	const uint32_t expected[] = {103, 102, 101, 100, 107, 106, 105, 104};
	CHECK(memcmp(page, expected, sizeof(expected)) == 0);
	const uint32_t untouched[8] = {0};
	CHECK(memcmp(otherPage, untouched, sizeof(untouched)) == 0);

	// four of the threads, an unknown command, and all eight again
	memset(page, 0, 32);
	uint32_t unknown[] = {0, 1, 0xd0, 12, (uint32_t)pipeline, 0xd3, 20, 16, 0, 2, 0xcb, 28, 0, 1, out, 0, 0,
		0xca, 56, 4, 0, 1, 0, 1, 0, 4, 0, 1, 0, 1, 0, 0xff, 16, 1, 2,
		0xca, 56, 8, 0, 1, 0, 1, 0, 4, 0, 1, 0, 1, 0, 0xc8, 56, 2, 0, 1, 0, 1, 0, 4, 0, 1, 0, 1, 0};
	segment = calloc(1, 65536);
	memcpy(segment, unknown, sizeof(unknown));
	CHECK(submitSegment(mainClient, resourceClient, queue, completed, completedStatus, queueRef, texture, segment,
		sizeof(unknown), pixels) == 4);
	const uint32_t firstOnly[] = {103, 102, 101, 100, 0, 0, 0, 0};
	CHECK(memcmp(page, firstOnly, sizeof(firstOnly)) == 0);
}

// Submits segments of 32-bit words, each with its length first, and returns the status of message 101, 0 without one; Example (#bybylang): fn submit(segments) { send(6, segments); wait(101).status }
static uint64_t submitWords(xpc_connection_t mainClient, dispatch_semaphore_t completed, const uint64_t* completedStatus,
	uint64_t queueRef, const uint32_t* const* words, size_t count) {
	xpc_object_t segments = xpc_array_create(NULL, 0);
	for (size_t index = 0; index < count; index++) {
		xpc_object_t segment = xpc_data_create(words[index], words[index][0]);
		xpc_array_append_value(segments, segment);
		xpc_release(segment);
	}
	xpc_object_t submission = xpc_dictionary_create(NULL, NULL, 0);
	xpc_dictionary_set_uint64(submission, "messageType", 6);
	xpc_dictionary_set_uint64(submission, "commandQueue", queueRef);
	xpc_dictionary_set_uint64(submission, "commandBufferRef", 79);
	xpc_dictionary_set_value(submission, "segments", segments);
	xpc_connection_send_message(mainClient, submission);
	xpc_release(submission);
	xpc_release(segments);
	return dispatch_semaphore_wait(completed, dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC)) == 0 ? *completedStatus : 0;
}

// Fences (operation 13) and events (28) are named by reference in the encoders, and events keep a value (30, 41); Example (#bybylang): fn check_events() { set(e, 7); submit([wait(e, 7), signal(e, 8)]); check(value(e) == 8) }
static void checkFencesAndEvents(xpc_connection_t mainClient, dispatch_queue_t queue, dispatch_semaphore_t completed,
	const uint64_t* completedStatus, uint64_t queueRef) {
	uint64_t numbers[4];
	uint32_t references[4] = {0};
	for (int index = 0; index < 4; index++) {
		const uint32_t create[] = {index < 2 ? 13 : 28, 12, 0};
		CHECK(operationNumbers(mainClient, queue, create, sizeof(create), numbers) >= 1);
		references[index] = (uint32_t)numbers[0];
		CHECK(references[index] != 0 && (index == 0 || references[index] != references[index - 1]));
	}
	const uint32_t fence = references[0], otherFence = references[1], event = references[2], otherEvent = references[3];
	const uint32_t value[] = {41, 12, event}, otherValue[] = {41, 12, otherEvent};
	CHECK(operationNumbers(mainClient, queue, value, sizeof(value), numbers) == 1 && numbers[0] == 0);
	const uint32_t setValue[] = {30, 20, event, 7, 1};
	operationNumbers(mainClient, queue, setValue, sizeof(setValue), numbers);
	CHECK(operationNumbers(mainClient, queue, value, sizeof(value), numbers) == 1 && numbers[0] == (1ull << 32 | 7));

	// The command buffer waits for the value that the event has, updates and waits for fences in a blit and a compute
	// encoder and signals both events.
	const uint32_t wait[] = {28, 3, 0x190, 20, event, 7, 1};
	const uint32_t blit[] = {32, 2, 0x13c, 12, fence, 0x13c, 12, otherFence};
	const uint32_t compute[] = {32, 1, 0xd5, 12, fence, 0xd5, 12, otherFence};
	const uint32_t signal[] = {28, 3, 0x191, 20, event, 8, 1};
	const uint32_t otherSignal[] = {28, 3, 0x191, 20, otherEvent, 0x22, 0};
	const uint32_t* const all[] = {wait, blit, compute, signal, otherSignal};
	CHECK(submitWords(mainClient, completed, completedStatus, queueRef, all, 5) == 4);
	CHECK(operationNumbers(mainClient, queue, value, sizeof(value), numbers) == 1 && numbers[0] == (1ull << 32 | 8));
	CHECK(operationNumbers(mainClient, queue, otherValue, sizeof(otherValue), numbers) == 1 && numbers[0] == 0x22);
	const uint32_t computeUpdate[] = {20, 1, 0xd4, 12, fence}, blitWait[] = {20, 2, 0x13d, 12, fence};
	const uint32_t* const swapped[] = {computeUpdate, blitWait};
	CHECK(submitWords(mainClient, completed, completedStatus, queueRef, swapped, 2) == 4);
	// a fence is no event, an event no fence, and a deleted event is gone
	const uint32_t fenceAsEvent[] = {28, 3, 0x191, 20, fence, 1, 0}, eventAsFence[] = {20, 2, 0x13c, 12, event};
	const uint32_t* const first[] = {fenceAsEvent};
	const uint32_t* const second[] = {eventAsFence};
	CHECK(submitWords(mainClient, completed, completedStatus, queueRef, first, 1) == 5);
	CHECK(submitWords(mainClient, completed, completedStatus, queueRef, second, 1) == 5);
	const uint32_t deleteEvent[] = {1013, 12, otherEvent};
	xpc_object_t request = xpc_dictionary_create(NULL, NULL, 0);
	xpc_dictionary_set_uint64(request, "messageType", 14);
	xpc_dictionary_set_data(request, "command", deleteEvent, sizeof(deleteEvent));
	xpc_connection_send_message(mainClient, request);
	xpc_release(request);
	CHECK(operationNumbers(mainClient, queue, otherValue, sizeof(otherValue), numbers) <= 0);
}

// Sends a message with a command record and returns its reply; Example (#bybylang): fn message(c, type, record, port) { send(c, type, command: record, eventPort: port) }
static xpc_object_t sendRecord(xpc_connection_t connection, dispatch_queue_t queue, uint64_t type, const void* command,
	size_t length, mach_port_t port) {
	xpc_object_t request = xpc_dictionary_create(NULL, NULL, 0);
	xpc_dictionary_set_uint64(request, "messageType", type);
	xpc_dictionary_set_data(request, "command", command, length);
	if (port != MACH_PORT_NULL) {
		xpc_dictionary_set_mach_send(request, "eventPort", port);
	}
	xpc_object_t reply = sendRequest(connection, queue, request);
	xpc_release(request);
	return reply;
}

// An event goes to another client as a port (messages 17 and 18), and a client waits for its value (51); Example (#bybylang): fn check_shared_events() { copy = open(port(e)); set(copy, 9); check(value(e) == 9); check(wait(e, 9) && !wait(e, 10)) }
static void checkSharedEvents(xpc_connection_t connection, dispatch_queue_t queue) {
	uint64_t numbers[4];
	const uint32_t create[] = {28, 12, 0};
	CHECK(operationNumbers(connection, queue, create, sizeof(create), numbers) >= 1);
	const uint32_t event = (uint32_t)numbers[0];
	const uint32_t setFive[] = {30, 20, event, 5, 0};
	operationNumbers(connection, queue, setFive, sizeof(setFive), numbers);

	xpc_object_t request = xpc_dictionary_create(NULL, NULL, 0);
	xpc_dictionary_set_uint64(request, "messageType", 17);
	xpc_dictionary_set_uint64(request, "eventRef", event);
	xpc_object_t reply = sendRequest(connection, queue, request);
	mach_port_t port = reply ? xpc_dictionary_copy_mach_send(reply, "eventPort") : MACH_PORT_NULL;
	CHECK(port != MACH_PORT_NULL);
	xpc_dictionary_set_uint64(request, "eventRef", 0x7fffffff);
	xpc_object_t missing = sendRequest(connection, queue, request);
	CHECK(missing && xpc_dictionary_get_string(missing, "error") && !xpc_dictionary_get_value(missing, "eventPort"));

	const uint32_t open[] = {40, 12, 0};
	xpc_object_t opened = sendRecord(connection, queue, 18, open, sizeof(open), port);
	const uint32_t copy = (uint32_t)replyReference(opened);
	CHECK(copy != 0 && copy != event);
	xpc_object_t unopened = sendRecord(connection, queue, 18, open, sizeof(open), MACH_PORT_NULL);
	CHECK(unopened && xpc_dictionary_get_string(unopened, "error") && replyReference(unopened) == 0);

	const uint32_t value[] = {41, 12, event}, copyValue[] = {41, 12, copy};
	CHECK(operationNumbers(connection, queue, copyValue, sizeof(copyValue), numbers) == 1 && numbers[0] == 5);
	// the wait does not hold up the message that ends it
	const uint32_t waitForNine[] = {45, 28, event, 9, 0, 10000, 0};
	request = xpc_dictionary_create(NULL, NULL, 0);
	xpc_dictionary_set_uint64(request, "messageType", 51);
	xpc_dictionary_set_data(request, "command", waitForNine, sizeof(waitForNine));
	dispatch_semaphore_t reached = dispatch_semaphore_create(0);
	__block uint64_t answer = 0;
	xpc_connection_send_message_with_reply(connection, request, queue, ^(xpc_object_t waited) {
		answer = replyReference(waited);
		dispatch_semaphore_signal(reached);
	});
	const uint32_t setNine[] = {30, 20, copy, 9, 0};
	operationNumbers(connection, queue, setNine, sizeof(setNine), numbers);
	CHECK(dispatch_semaphore_wait(reached, dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC)) == 0 && answer == 1);
	CHECK(operationNumbers(connection, queue, value, sizeof(value), numbers) == 1 && numbers[0] == 9);
	const uint32_t waitForTen[] = {45, 28, event, 10, 0, 50, 0};
	xpc_object_t late = sendRecord(connection, queue, 51, waitForTen, sizeof(waitForTen), MACH_PORT_NULL);
	size_t length = 0;
	CHECK(late && xpc_dictionary_get_data(late, "replyData", &length) && length == 8 && replyReference(late) == 0);
}

// A shared texture (message 19) comes with a surface, and the surface makes the same texture for another client (13); Example (#bybylang): fn check_shared_textures() { for levels in [1, 7] { (t, s) = shared_texture(64, 64, levels); u = texture(s); check(texels(u) == texels(t)) } }
static void checkSharedTextures(xpc_connection_t connection, dispatch_queue_t queue) {
	for (uint32_t levels = 1; levels <= 7; levels += 6) {
		// 64x32 RGBA8Unorm, usage 0x11 (to read and make views), 1 sample, 1 slice, private
		const uint32_t record[] = {42, 44, 0, 2 | 0x11 << 8 | 70 << 16, 64, 32, 1, levels | 1 << 16, 1 | 0x20 << 16, 0, 0};
		xpc_object_t reply = sendRecord(connection, queue, 19, record, sizeof(record), MACH_PORT_NULL);
		const uint32_t texture = (uint32_t)replyReference(reply);
		xpc_object_t surface = reply ? xpc_dictionary_get_value(reply, "iosurfaceXPCObject") : NULL;
		CHECK(texture != 0 && surface != NULL);
		if (!surface) {
			continue;
		}
		const uint32_t open[] = {47, 48, 0, record[3], 64, 32, 1, levels | 1 << 16, 1 | 0x20 << 16, 0, 0, 0};
		xpc_object_t request = xpc_dictionary_create(NULL, NULL, 0);
		xpc_dictionary_set_uint64(request, "messageType", 13);
		xpc_dictionary_set_data(request, "command", open, sizeof(open));
		xpc_dictionary_set_value(request, "iosurface", surface);
		const uint32_t copy = (uint32_t)replyReference(sendRequest(connection, queue, request));
		CHECK(copy != 0 && copy != texture);
	}
	// no texture is made from a record of the wrong size
	const uint32_t cut[] = {42, 40, 0, 2 | 0x11 << 8 | 70 << 16, 64, 32, 1, 1 | 1 << 16, 1 | 0x20 << 16, 0};
	xpc_object_t refused = sendRecord(connection, queue, 19, cut, sizeof(cut), MACH_PORT_NULL);
	CHECK(refused && xpc_dictionary_get_string(refused, "error") && replyReference(refused) == 0);
}

static bool checkSubmission(xpc_endpoint_t endpoint, xpc_connection_t resourceClient,
	xpc_connection_t compilerClient, dispatch_queue_t queue,
	uint64_t processRef, uint64_t queueRef, uint64_t renderPipelineRef, uint64_t computePipelineRef,
	uint64_t threadgroupPipelineRef) {
	int before = failures;
	dispatch_semaphore_t completed = dispatch_semaphore_create(0);
	__block uint64_t completedStatus = 0, completedRef = 0;
	__block bool scheduledFirst = false, scheduledSeen = false;
	xpc_connection_t mainClient = xpc_connection_create_from_endpoint(endpoint);
	xpc_connection_set_event_handler(mainClient, ^(xpc_object_t event) {
		if (xpc_get_type(event) != XPC_TYPE_DICTIONARY) {
			return;
		}
		uint64_t type = xpc_dictionary_get_uint64(event, "messageType");
		if (type == 100) {
			scheduledSeen = true;
		} else if (type == 101) {
			scheduledFirst = scheduledSeen;
			completedRef = xpc_dictionary_get_uint64(event, "commandBufferRef");
			completedStatus = xpc_dictionary_get_uint64(event, "status");
			dispatch_semaphore_signal(completed);
		}
	});
	xpc_connection_resume(mainClient);
	xpc_object_t handshake = xpc_dictionary_create(NULL, NULL, 0);
	xpc_dictionary_set_uint64(handshake, "messageType", 0);
	xpc_dictionary_set_uint64(handshake, "connectionType", 0);
	xpc_dictionary_set_uint64(handshake, "processRef", processRef);
	xpc_dictionary_set_uint64(handshake, "version", 1);
	xpc_object_t handshakeReply = sendRequest(mainClient, queue, handshake);
	CHECK(handshakeReply != NULL);
	if (handshakeReply) {
		xpc_release(handshakeReply);
	}
	xpc_release(handshake);

	checkFencesAndEvents(mainClient, queue, completed, &completedStatus, queueRef);

	uint32_t* pages[3];
	for (int index = 0; index < 3; index++) {
		pages[index] = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0);
		CHECK(pages[index] != MAP_FAILED);
		if (pages[index] == MAP_FAILED) {
			return false;
		}
	}
	for (unsigned index = 0; index < 8; index++) {
		pages[0][index] = 0x10203040u + 0x01010101u * index;
	}
	uint64_t input = createSharedBuffer(resourceClient, queue, pages[0], 32);
	uint64_t output = createSharedBuffer(resourceClient, queue, pages[1], 32);
	uint64_t copied = createSharedBuffer(resourceClient, queue, pages[2], 32);
	CHECK(input && output && copied);

	// a 16x8 BGRA8Unorm render target, as the sample creates it
	const uint8_t textureCommand[] = {
		1,0,0,0, 44,0,0,0, 0,0,0,0, 0x42,5,80,0, 16,0,0,0, 8,0,0,0, 1,0,0,0, 1,0,1,0, 1,0,0,0, 0,0,0,0, 0,0,0,0
	};
	xpc_object_t textureRequest = xpc_dictionary_create(NULL, NULL, 0);
	xpc_dictionary_set_uint64(textureRequest, "messageType", 8);
	xpc_dictionary_set_data(textureRequest, "command", textureCommand, sizeof(textureCommand));
	xpc_object_t textureReply = sendRequest(resourceClient, queue, textureRequest);
	uint64_t texture = replyReference(textureReply);
	CHECK(texture != 0);
	if (textureReply) {
		xpc_release(textureReply);
	}
	xpc_release(textureRequest);

	unsigned char render[sizeof(sim_render_segment)], compute[sizeof(sim_compute_segment)];
	unsigned char blit[sizeof(sim_blit_segment)];
	memcpy(render, sim_render_segment, sizeof(render));
	memcpy(compute, sim_compute_segment, sizeof(compute));
	memcpy(blit, sim_blit_segment, sizeof(blit));
	patchReference(render, 92, texture);
	patchReference(render, 608, renderPipelineRef);
	patchReference(compute, 16, computePipelineRef);
	patchReference(compute, 36, input);
	patchReference(compute, 64, output);
	patchReference(blit, 16, output);
	patchReference(blit, 20, copied);

	// The client sends its whole segment buffers; only the length at the start of each segment is used.
	xpc_object_t segments = xpc_array_create(NULL, 0);
	const unsigned char* segmentBytes[] = {render, compute, blit};
	const size_t segmentLengths[] = {sizeof(render), sizeof(compute), sizeof(blit)};
	for (int index = 0; index < 3; index++) {
		unsigned char* buffer = calloc(1, 65536);
		memcpy(buffer, segmentBytes[index], segmentLengths[index]);
		xpc_array_append_value(segments, xpc_data_create(buffer, 65536));
		free(buffer);
	}
	xpc_object_t submission = xpc_dictionary_create(NULL, NULL, 0);
	xpc_dictionary_set_uint64(submission, "messageType", 6);
	xpc_dictionary_set_uint64(submission, "commandQueue", queueRef);
	xpc_dictionary_set_uint64(submission, "commandBufferRef", 77);
	xpc_dictionary_set_value(submission, "segments", segments);
	xpc_connection_send_message(mainClient, submission);
	xpc_release(submission);
	xpc_release(segments);
	CHECK(dispatch_semaphore_wait(completed, dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC)) == 0);
	CHECK(scheduledFirst);
	CHECK(completedRef == 77);
	CHECK(completedStatus == 4); // MTLCommandBufferStatusCompleted

	for (unsigned index = 0; index < 8; index++) {
		uint32_t expected = pages[0][index] ^ 0x5a17c3e9u;
		CHECK(pages[1][index] == expected);
		CHECK(pages[2][index] == expected);
	}

	// getBytes of the whole target into client memory: 64 bytes per row, 512 bytes
	uint8_t readCommand[100] = {5,0,0,0, 100,0,0,0};
	uint64_t fields[] = {0, 0, 0, 16, 8, 1, 0, 0, 64, 0, 512};
	patchReference(readCommand, 8, texture);
	memcpy(readCommand + 12, fields, sizeof(fields));
	uint8_t* pixels = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0);
	CHECK(pixels != MAP_FAILED);
	if (pixels != MAP_FAILED) {
		xpc_object_t pixelMemory = xpc_shmem_create(pixels, 4096);
		xpc_object_t readRequest = xpc_dictionary_create(NULL, NULL, 0);
		xpc_dictionary_set_uint64(readRequest, "messageType", 10);
		xpc_dictionary_set_data(readRequest, "command", readCommand, sizeof(readCommand));
		xpc_dictionary_set_value(readRequest, "sharedMem", pixelMemory);
		xpc_object_t readReply = sendRequest(resourceClient, queue, readRequest);
		CHECK(readReply != NULL && xpc_dictionary_get_string(readReply, "error") == NULL);
		if (readReply) {
			xpc_release(readReply);
		}
		// the triangle covers the target and is magenta; BGRA order
		bool magenta = true;
		for (int index = 0; index < 16 * 8; index++) {
			const uint8_t* pixel = pixels + index * 4;
			magenta &= pixel[0] == 255 && pixel[1] == 0 && pixel[2] == 255 && pixel[3] == 255;
		}
		CHECK(magenta);
		xpc_release(readRequest);
		xpc_release(pixelMemory);

		// replaceRegion (message 9) of 4x2 pixels at (2, 1), laid out as the simulated client sends it: the bytes per
		// image (0 for a 2D region) at 84 and the pixels from 92, with rows of 20 bytes and the last row unpadded.
		// Then read the region back with message 10, at 16 bytes per row.
		uint8_t replaceCommand[92 + 20 + 16] = {2,0,0,0, sizeof(replaceCommand),0,0,0};
		uint64_t replaceFields[] = {2, 1, 0, 4, 2, 1, 0, 0, 20, 0};
		patchReference(replaceCommand, 8, texture);
		memcpy(replaceCommand + 12, replaceFields, sizeof(replaceFields));
		for (int row = 0; row < 2; row++) {
			for (int byte = 0; byte < 16; byte++) {
				replaceCommand[92 + row * 20 + byte] = (uint8_t)(0x40 + row * 16 + byte);
			}
		}
		xpc_object_t replaceRequest = xpc_dictionary_create(NULL, NULL, 0);
		xpc_dictionary_set_uint64(replaceRequest, "messageType", 9);
		xpc_dictionary_set_data(replaceRequest, "command", replaceCommand, sizeof(replaceCommand));
		xpc_object_t replaceReply = sendRequest(resourceClient, queue, replaceRequest);
		CHECK(replaceReply != NULL && xpc_dictionary_get_string(replaceReply, "error") == NULL);
		if (replaceReply) {
			xpc_release(replaceReply);
		}
		xpc_release(replaceRequest);

		uint8_t regionCommand[100] = {5,0,0,0, 100,0,0,0};
		uint64_t regionFields[] = {2, 1, 0, 4, 2, 1, 0, 0, 16, 0, 32};
		patchReference(regionCommand, 8, texture);
		memcpy(regionCommand + 12, regionFields, sizeof(regionFields));
		memset(pixels, 0xee, 4096);
		xpc_object_t regionMemory = xpc_shmem_create(pixels, 4096);
		xpc_object_t regionRequest = xpc_dictionary_create(NULL, NULL, 0);
		xpc_dictionary_set_uint64(regionRequest, "messageType", 10);
		xpc_dictionary_set_data(regionRequest, "command", regionCommand, sizeof(regionCommand));
		xpc_dictionary_set_value(regionRequest, "sharedMem", regionMemory);
		xpc_object_t regionReply = sendRequest(resourceClient, queue, regionRequest);
		CHECK(regionReply != NULL && xpc_dictionary_get_string(regionReply, "error") == NULL);
		if (regionReply) {
			xpc_release(regionReply);
		}
		bool replaced = true;
		for (int byte = 0; byte < 32; byte++) {
			replaced &= pixels[byte] == (uint8_t)(0x40 + byte);
		}
		CHECK(replaced);
		xpc_release(regionRequest);
		xpc_release(regionMemory);
		checkRenderCommands(mainClient, resourceClient, queue, completed, &completedStatus, queueRef, texture,
			renderPipelineRef, pixels);
		checkSamplersAndBlits(mainClient, resourceClient, queue, completed, &completedStatus, queueRef, texture,
			renderPipelineRef, pixels);
		checkComputeSamplers(mainClient, resourceClient, queue, completed, &completedStatus, queueRef, texture,
			computePipelineRef, pixels);
		checkThreadgroupMemory(mainClient, resourceClient, queue, completed, &completedStatus, queueRef, texture,
			threadgroupPipelineRef, pixels);
		checkDepthStencilStates(mainClient, resourceClient, compilerClient, queue, completed, &completedStatus, queueRef,
			texture, renderPipelineRef, pixels);
		checkVertexDescriptor(mainClient, resourceClient, compilerClient, queue, completed, &completedStatus, queueRef,
			texture, pixels);
	}
	checkBufferAddresses(mainClient, resourceClient, queue, completed, &completedStatus, queueRef, input, output,
		pages[0]);
	xpc_connection_cancel(mainClient);
	return failures == before;
}

static uint64_t createTextureView(xpc_connection_t connection, dispatch_queue_t queue, const uint8_t* command,
	size_t length) {
	xpc_object_t request = xpc_dictionary_create(NULL, NULL, 0);
	xpc_dictionary_set_uint64(request, "messageType", 12);
	xpc_dictionary_set_data(request, "command", command, length);
	xpc_object_t reply = sendRequest(connection, queue, request);
	uint64_t reference = replyReference(reply);
	if (reply) {
		xpc_release(reply);
	}
	xpc_release(request);
	return reference;
}

// Texture views (message 12), laid out as the iOS 26.5 simulated device sends them for its newTextureView... calls:
// operation 7 with a pixel format, operation 8 with a pixel format, texture type and level and slice ranges, and
// operation 27 with a swizzle as well. The base texture is the 7x5 RGBA8 texture made above. A pixel written through
// a view must be read back through the base texture.
static void checkTextureViews(xpc_connection_t connection, dispatch_queue_t queue, uint64_t base) {
	// newTextureViewWithPixelFormat: MTLPixelFormatRGBA8Unorm (the base texture's usage has no
	// MTLTextureUsagePixelFormatView, so the view keeps its pixel format)
	uint8_t formatView[20] = {7,0,0,0, 20,0,0,0, 0,0,0,0, 0,0,0,0, 70,0,0,0};
	patchReference(formatView, 12, base);
	CHECK(createTextureView(connection, queue, formatView, sizeof(formatView)) != 0);

	// newTextureViewWithPixelFormat: MTLPixelFormatRGBA8Unorm textureType: MTLTextureType2D levels: {0, 1}
	// slices: {0, 1}
	uint8_t rangeView[52] = {8,0,0,0, 52,0,0,0, 0,0,0,0, 0,0,0,0, 70,0,2,0,
		0,0,0,0,0,0,0,0, 1,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0, 1,0,0,0,0,0,0,0};
	patchReference(rangeView, 12, base);
	uint64_t view = createTextureView(connection, queue, rangeView, sizeof(rangeView));
	CHECK(view != 0);

	// the same with swizzle: {blue, green, red, one}
	uint8_t swizzleView[56];
	memcpy(swizzleView, rangeView, sizeof(rangeView));
	swizzleView[0] = 27;
	swizzleView[4] = 56;
	swizzleView[52] = 4; swizzleView[53] = 3; swizzleView[54] = 2; swizzleView[55] = 1;
	CHECK(createTextureView(connection, queue, swizzleView, sizeof(swizzleView)) != 0);

	// A level range past the base texture's single level, an unknown base texture and a truncated record make no view.
	uint8_t badLevels[52];
	memcpy(badLevels, rangeView, sizeof(rangeView));
	badLevels[20] = 1;
	CHECK(createTextureView(connection, queue, badLevels, sizeof(badLevels)) == 0);
	uint8_t badBase[20];
	memcpy(badBase, formatView, sizeof(formatView));
	patchReference(badBase, 12, 0x7fff0000);
	CHECK(createTextureView(connection, queue, badBase, sizeof(badBase)) == 0);
	uint8_t truncated[16];
	memcpy(truncated, formatView, sizeof(truncated));
	truncated[4] = 16;
	CHECK(createTextureView(connection, queue, truncated, sizeof(truncated)) == 0);
	if (!view) {
		return;
	}

	// replaceRegion (message 9) of one pixel at (3, 2) through the view, then getBytes (message 10) of the same pixel
	// from the base texture
	uint8_t replaceCommand[96] = {2,0,0,0, sizeof(replaceCommand),0,0,0};
	uint64_t replaceFields[] = {3, 2, 0, 1, 1, 1, 0, 0, 4, 0};
	patchReference(replaceCommand, 8, view);
	memcpy(replaceCommand + 12, replaceFields, sizeof(replaceFields));
	const uint8_t pixel[4] = {0x12, 0x34, 0x56, 0x78};
	memcpy(replaceCommand + 92, pixel, sizeof(pixel));
	xpc_object_t replaceRequest = xpc_dictionary_create(NULL, NULL, 0);
	xpc_dictionary_set_uint64(replaceRequest, "messageType", 9);
	xpc_dictionary_set_data(replaceRequest, "command", replaceCommand, sizeof(replaceCommand));
	xpc_object_t replaceReply = sendRequest(connection, queue, replaceRequest);
	CHECK(replaceReply != NULL && xpc_dictionary_get_string(replaceReply, "error") == NULL);
	if (replaceReply) {
		xpc_release(replaceReply);
	}
	xpc_release(replaceRequest);

	uint8_t* pixels = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_ANON | MAP_SHARED, -1, 0);
	CHECK(pixels != MAP_FAILED);
	if (pixels == MAP_FAILED) {
		return;
	}
	memset(pixels, 0xee, 4096);
	uint8_t regionCommand[100] = {5,0,0,0, 100,0,0,0};
	uint64_t regionFields[] = {3, 2, 0, 1, 1, 1, 0, 0, 4, 0, 4};
	patchReference(regionCommand, 8, base);
	memcpy(regionCommand + 12, regionFields, sizeof(regionFields));
	xpc_object_t regionMemory = xpc_shmem_create(pixels, 4096);
	xpc_object_t regionRequest = xpc_dictionary_create(NULL, NULL, 0);
	xpc_dictionary_set_uint64(regionRequest, "messageType", 10);
	xpc_dictionary_set_data(regionRequest, "command", regionCommand, sizeof(regionCommand));
	xpc_dictionary_set_value(regionRequest, "sharedMem", regionMemory);
	xpc_object_t regionReply = sendRequest(connection, queue, regionRequest);
	CHECK(regionReply != NULL && xpc_dictionary_get_string(regionReply, "error") == NULL);
	if (regionReply) {
		xpc_release(regionReply);
	}
	CHECK(memcmp(pixels, pixel, sizeof(pixel)) == 0);
	xpc_release(regionRequest);
	xpc_release(regionMemory);
	munmap(pixels, 4096);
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

		checkDeviceQuestions(servedClient, queue);
		checkHeaps(servedClient, queue);
		checkSharedEvents(servedClient, queue);
		checkSharedTextures(servedClient, queue);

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
			checkTextureViews(resourceClient, queue, replyReference(textureReply));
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

		// A function that can't be translated, here because its bitcode is overwritten, still has a reference. The reply
		// for a pipeline that is made from it says why there is none (below).
		NSMutableData* broken = [NSMutableData dataWithBytes: pipeline_cache_compute_metallib
			length: pipeline_cache_compute_metallib_len];
		uint64_t bitcodeSize = 0;
		memcpy(&bitcodeSize, (const uint8_t*)[broken bytes] + 80, 8);
		CHECK(bitcodeSize > 0 && bitcodeSize < [broken length]);
		[broken resetBytesInRange: NSMakeRange([broken length] - bitcodeSize, bitcodeSize)];
		uint64_t brokenRef = createFunction(resourceClient, queue, [broken bytes], (unsigned int)[broken length]);
		CHECK(brokenRef != 0);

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
		uint64_t computePipelineRef = replyReference(computeReply);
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

		uint64_t threadgroupFunctionRef = createFunction(resourceClient, queue, sim_threadgroup_metallib,
			sim_threadgroup_metallib_len);
		CHECK(threadgroupFunctionRef != 0);
		uint8_t threadgroupCommand[24];
		memcpy(threadgroupCommand, computeCommand, sizeof(threadgroupCommand));
		memcpy(threadgroupCommand + 19, &threadgroupFunctionRef, 4);
		xpc_object_t threadgroupRequest = xpc_dictionary_create(NULL, NULL, 0);
		xpc_dictionary_set_uint64(threadgroupRequest, "messageType", 12);
		xpc_dictionary_set_data(threadgroupRequest, "command", threadgroupCommand, sizeof(threadgroupCommand));
		xpc_object_t threadgroupReply = sendRequest(compilerClient, queue, threadgroupRequest);
		uint64_t threadgroupPipelineRef = replyReference(threadgroupReply);
		CHECK(threadgroupReply != NULL);
		if (threadgroupReply) {
			xpc_release(threadgroupReply);
		}
		xpc_release(threadgroupRequest);

		// No pipeline is made from an object that is not a function, or from the function that can't be translated.
		uint8_t badComputeCommand[24];
		memcpy(badComputeCommand, computeCommand, sizeof(badComputeCommand));
		uint32_t missing = 0x7fffffff;
		memcpy(badComputeCommand + 19, &missing, 4);
		char* missingReason = failedPipelineReason(compilerClient, queue, badComputeCommand, sizeof(badComputeCommand));
		CHECK(missingReason != NULL);
		memcpy(badComputeCommand + 19, &brokenRef, 4);
		char* brokenReason = failedPipelineReason(compilerClient, queue, badComputeCommand, sizeof(badComputeCommand));
		CHECK(brokenReason != NULL && missingReason != NULL && strcmp(brokenReason, missingReason) != 0);
		free(missingReason);
		free(brokenReason);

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
		uint64_t renderPipelineRef = replyReference(renderReply);
		CHECK(renderReply != NULL);
		if (renderReply) {
			CHECK(replyReference(renderReply) != 0);
			xpc_release(renderReply);
		}
		xpc_release(renderRequest);

		memcpy(renderCommand + 16 + 15, &brokenRef, 4);
		char* renderReason = failedPipelineReason(compilerClient, queue, renderCommand, sizeof(renderCommand));
		CHECK(renderReason != NULL);
		free(renderReason);

		CHECK(checkSubmission(servedEndpoint, resourceClient, compilerClient, queue, processRef, 41,
			renderPipelineRef, computePipelineRef, threadgroupPipelineRef));
		xpc_connection_cancel(compilerClient);

		xpc_connection_cancel(resourceClient);
		xpc_connection_cancel(servedClient);
		xpc_connection_cancel(served);
	}
	printf("%s\n", failures ? "FAILED" : "PASSED");
	return failures ? 1 : 0;
}
