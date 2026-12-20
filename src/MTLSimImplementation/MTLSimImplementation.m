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
#import <IOSurface/IOSurfaceAPI.h>
#import <Metal/Metal.h>
#import <xpc/xpc.h>
#include <dispatch/dispatch.h>
#include <stdlib.h>
#include <string.h>

@interface NSObject (MTLSimLibraryData)
- (id<MTLLibrary>)newLibraryWithData: (dispatch_data_t)data error: (NSError**)error;
@end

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
	NSMutableDictionary* _objects;
	uint64_t _processRef;
}
- (instancetype)initWithProcessRef: (uint64_t)processRef;
- (id<MTLDevice>)device;
- (uint64_t)processRef;
- (BOOL)createCommandQueueWithReference: (uint64_t)reference maxCommandBufferCount: (NSUInteger)count;
- (BOOL)createBufferWithReference: (uint64_t)reference length: (NSUInteger)length
	options: (MTLResourceOptions)options sharedMemory: (xpc_object_t)sharedMemory;
- (BOOL)createTextureFromCommand: (const void*)bytes length: (size_t)length
	iosurface: (IOSurfaceRef)surface;
- (BOOL)createFunctionFromCommand: (const void*)command commandLength: (size_t)commandLength
	metallib: (const void*)metallib metallibLength: (size_t)metallibLength;
- (void)deleteObjectFromCommand: (const void*)bytes length: (size_t)length;
@end

@implementation MTLSimApplicationContext
- (instancetype)initWithProcessRef: (uint64_t)processRef {
	self = [super init];
	if (self) {
		_device = [MTLCreateSystemDefaultDevice() retain];
		_commandQueues = [[NSMutableDictionary alloc] init];
		_objects = [[NSMutableDictionary alloc] init];
		_processRef = processRef;
	}
	return self;
}

- (void)dealloc {
	[_commandQueues release];
	[_objects release];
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

static uint32_t readU32(const uint8_t* bytes) {
	return (uint32_t)bytes[0] | ((uint32_t)bytes[1] << 8) | ((uint32_t)bytes[2] << 16) |
		((uint32_t)bytes[3] << 24);
}

- (BOOL)createBufferWithReference: (uint64_t)reference length: (NSUInteger)length
	options: (MTLResourceOptions)options sharedMemory: (xpc_object_t)sharedMemory {
	if (!_device || reference == 0 || length == 0 || !sharedMemory || xpc_get_type(sharedMemory) != XPC_TYPE_SHMEM) {
		return NO;
	}
	void* mapping = NULL;
	size_t mappedLength = xpc_shmem_map(sharedMemory, &mapping);
	if (!mapping || mappedLength < length) {
		return NO;
	}
	xpc_retain(sharedMemory);
	id<MTLBuffer> buffer = [_device newBufferWithBytesNoCopy: mapping length: length options: options
		deallocator: ^(void* pointer, NSUInteger deallocatedLength) {
			xpc_release(sharedMemory);
		}];
	if (!buffer) {
		xpc_release(sharedMemory);
		return NO;
	}
	[_objects setObject: buffer forKey: [NSNumber numberWithUnsignedLongLong: reference]];
	[buffer release];
	return YES;
}

- (BOOL)createTextureFromCommand: (const void*)untypedBytes length: (size_t)length
	iosurface: (IOSurfaceRef)surface {
	const uint8_t* bytes = untypedBytes;
	size_t expectedLength = surface ? 48 : 44;
	uint32_t expectedOperation = surface ? 12 : 1;
	if (!_device || !bytes || length != expectedLength || readU32(bytes) != expectedOperation ||
		readU32(bytes + 4) != expectedLength) {
		return NO;
	}
	uint64_t reference = readU32(bytes + 8);
	uint32_t packed = readU32(bytes + 12);
	uint32_t mipAndSamples = readU32(bytes + 28);
	if (reference == 0 || (packed & 0xf) != MTLTextureType2D || readU32(bytes + 16) == 0 ||
		readU32(bytes + 20) == 0 || readU32(bytes + 24) == 0 || (mipAndSamples & 0xffff) == 0 ||
		(mipAndSamples >> 16) == 0 || readU32(bytes + 32) == 0) {
		return NO;
	}
	MTLTextureDescriptor* descriptor = [[[MTLTextureDescriptor alloc] init] autorelease];
	descriptor.textureType = MTLTextureType2D;
	descriptor.pixelFormat = (MTLPixelFormat)((packed >> 16) & 0xffff);
	descriptor.width = readU32(bytes + 16);
	descriptor.height = readU32(bytes + 20);
	descriptor.depth = readU32(bytes + 24);
	descriptor.mipmapLevelCount = mipAndSamples & 0xffff;
	descriptor.sampleCount = mipAndSamples >> 16;
	descriptor.arrayLength = readU32(bytes + 32);
	descriptor.storageMode = MTLStorageModeShared;
	descriptor.usage = (MTLTextureUsage)((packed >> 8) & 0xff);
	id<MTLTexture> texture = surface ?
		[_device newTextureWithDescriptor: descriptor iosurface: surface plane: readU32(bytes + 36)] :
		[_device newTextureWithDescriptor: descriptor];
	if (!texture) {
		return NO;
	}
	[_objects setObject: texture forKey: [NSNumber numberWithUnsignedLongLong: reference]];
	[texture release];
	return YES;
}

- (BOOL)createFunctionFromCommand: (const void*)untypedCommand commandLength: (size_t)commandLength
	metallib: (const void*)untypedMetallib metallibLength: (size_t)metallibLength {
	const uint8_t* command = untypedCommand;
	const uint8_t* metallib = untypedMetallib;
	if (!_device || !command || commandLength != 20 || readU32(command) != 15 || readU32(command + 4) != 20 ||
		!metallib || metallibLength < 32 || memcmp(metallib, "MTLB", 4) != 0) {
		return NO;
	}
	uint64_t reference = readU32(command + 8);
	const char* functionName = NULL;
	uint16_t nameLength = 0;
	for (size_t offset = 0; offset + 6 <= metallibLength; offset++) {
		if (memcmp(metallib + offset, "NAME", 4) == 0) {
			nameLength = metallib[offset + 4] | ((uint16_t)metallib[offset + 5] << 8);
			if (nameLength > 1 && offset + 6 + nameLength <= metallibLength &&
				metallib[offset + 6 + nameLength - 1] == 0) {
				functionName = (const char*)(metallib + offset + 6);
				break;
			}
		}
	}
	if (reference == 0 || !functionName) {
		return NO;
	}
	void* copiedMetallib = malloc(metallibLength);
	if (!copiedMetallib) {
		return NO;
	}
	memcpy(copiedMetallib, metallib, metallibLength);
	dispatch_data_t data = dispatch_data_create(copiedMetallib, metallibLength, NULL, DISPATCH_DATA_DESTRUCTOR_FREE);
	id<MTLLibrary> library = [(id)_device newLibraryWithData: data error: nil];
	dispatch_release(data);
	if (!library) {
		return NO;
	}
	NSString* name = [NSString stringWithUTF8String: functionName];
	id<MTLFunction> function = [library newFunctionWithName: name];
	[library release];
	if (!function) {
		return NO;
	}
	[_objects setObject: function forKey: [NSNumber numberWithUnsignedLongLong: reference]];
	[function release];
	return YES;
}

- (void)deleteObjectFromCommand: (const void*)untypedBytes length: (size_t)length {
	const uint8_t* bytes = untypedBytes;
	if (!bytes || length != 12 || readU32(bytes + 4) != 12) {
		return;
	}
	uint32_t operation = readU32(bytes);
	NSNumber* reference = [NSNumber numberWithUnsignedLongLong: readU32(bytes + 8)];
	if (operation == 1000) {
		[_objects removeObjectForKey: reference];
	} else if (operation == 1008) {
		[_commandQueues removeObjectForKey: reference];
	}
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

static MTLSimApplicationContext* contextForConnection(xpc_connection_t connection) {
	return [connectionContexts() objectForKey: connectionKey(connection)];
}

static void handleBuffer(xpc_connection_t connection, xpc_object_t request, xpc_object_t reply) {
	MTLSimApplicationContext* context = contextForConnection(connection);
	uint64_t reference = xpc_dictionary_get_uint64(request, "bufferIndex");
	uint64_t length = xpc_dictionary_get_uint64(request, "length");
	uint64_t options = xpc_dictionary_get_uint64(request, "options");
	xpc_object_t sharedMemory = xpc_dictionary_get_value(request, "sharedMem");
	if (!context || length > NSUIntegerMax || options > NSUIntegerMax ||
		![context createBufferWithReference: reference length: (NSUInteger)length
		options: (MTLResourceOptions)options sharedMemory: sharedMemory]) {
		setError(reply, "failed to allocate buffer");
		return;
	}
	if (reply) {
		xpc_dictionary_set_uint64(reply, "bufferRef", reference);
	}
}

static void handleTexture(xpc_connection_t connection, xpc_object_t request, xpc_object_t reply, BOOL usesIOSurface) {
	MTLSimApplicationContext* context = contextForConnection(connection);
	xpc_object_t command = xpc_dictionary_get_value(request, "command");
	size_t commandLength = command && xpc_get_type(command) == XPC_TYPE_DATA ? xpc_data_get_length(command) : 0;
	const uint8_t* commandBytes = commandLength ? xpc_data_get_bytes_ptr(command) : NULL;
	// Other message-8 object commands use different records. Keep the stage-2 empty-reply behaviour until each one
	// has controlled samples of its own; reporting a false failure makes existing Simulator clients regress.
	if (!usesIOSurface && (!commandBytes || commandLength < 4 || readU32(commandBytes) != 1)) {
		return;
	}
	IOSurfaceRef surface = NULL;
	if (usesIOSurface) {
		xpc_object_t object = xpc_dictionary_get_value(request, "iosurface");
		if (object) {
			surface = IOSurfaceLookupFromXPCObject(object);
		}
	}
	BOOL success = context && commandBytes && (!usesIOSurface || surface) &&
		[context createTextureFromCommand: commandBytes length: commandLength iosurface: surface];
	if (surface) {
		CFRelease(surface);
	}
	if (!success) {
		setError(reply, "failed to create texture");
	}
}

static void handleFunction(xpc_connection_t connection, xpc_object_t request, xpc_object_t reply) {
	MTLSimApplicationContext* context = contextForConnection(connection);
	xpc_object_t command = xpc_dictionary_get_value(request, "command");
	xpc_object_t functionIR = xpc_dictionary_get_value(request, "functionIR");
	if (!context || !command || xpc_get_type(command) != XPC_TYPE_DATA || !functionIR ||
		xpc_get_type(functionIR) != XPC_TYPE_DATA || ![context createFunctionFromCommand:
		xpc_data_get_bytes_ptr(command) commandLength: xpc_data_get_length(command)
		metallib: xpc_data_get_bytes_ptr(functionIR) metallibLength: xpc_data_get_length(functionIR)]) {
		setError(reply, "failed to create function");
	}
}

static void handleDelete(xpc_connection_t connection, xpc_object_t request) {
	MTLSimApplicationContext* context = contextForConnection(connection);
	xpc_object_t command = xpc_dictionary_get_value(request, "command");
	if (context && command && xpc_get_type(command) == XPC_TYPE_DATA) {
		[context deleteObjectFromCommand: xpc_data_get_bytes_ptr(command) length: xpc_data_get_length(command)];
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
		case 1:
			handleBuffer(connection, request, reply);
			break;
		case 8:
			handleTexture(connection, request, reply, NO);
			break;
		case 13:
			handleTexture(connection, request, reply, YES);
			break;
		case 14:
			handleDelete(connection, request);
			break;
		case 15:
			handleFunction(connection, request, reply);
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
