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
#include <sys/mman.h>

enum { kDeserializerVersion = 10 };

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
	uint64_t _nextCommandQueueRef;
	uint64_t _nextObjectRef;
}
- (instancetype)initWithProcessRef: (uint64_t)processRef;
- (id<MTLDevice>)device;
- (uint64_t)processRef;
- (BOOL)createCommandQueueWithReference: (uint64_t)reference maxCommandBufferCount: (NSUInteger)count;
- (uint64_t)allocateCommandQueueReference;
- (BOOL)createBufferWithReference: (uint64_t)reference length: (NSUInteger)length
	options: (MTLResourceOptions)options sharedMemory: (xpc_object_t)sharedMemory;
- (uint64_t)objectReferenceForRequested: (uint64_t)requested;
- (uint64_t)createTextureFromCommand: (const void*)bytes length: (size_t)length
	iosurface: (IOSurfaceRef)surface;
- (uint64_t)createFunctionFromCommand: (const void*)command commandLength: (size_t)commandLength
	metallib: (const void*)metallib metallibLength: (size_t)metallibLength;
- (uint64_t)createComputePipelineFromDescriptor: (const uint8_t*)descriptor length: (size_t)length
	pipeline: (id<MTLComputePipelineState>*)pipeline;
- (uint64_t)createRenderPipelineFromDescriptor: (const uint8_t*)descriptor length: (size_t)length;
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

- (uint64_t)allocateCommandQueueReference {
	return ++_nextCommandQueueRef;
}

// A client that speaks serializer version 10 leaves the reference in its records zero and takes the one the host
// returns in the reply. A nonzero reference in a record is the client's own and is kept.
- (uint64_t)objectReferenceForRequested: (uint64_t)requested {
	return requested ? requested : ++_nextObjectRef;
}

- (BOOL)createCommandQueueWithReference: (uint64_t)reference maxCommandBufferCount: (NSUInteger)count {
	if (!_device || count == 0) {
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

static uint64_t readUnsigned(const uint8_t* bytes, uint8_t length) {
	uint64_t value = 0;
	for (uint8_t index = 0; index < length && index < 8; index++) {
		value |= (uint64_t)bytes[index] << (8 * index);
	}
	return value;
}

// A serialized pipeline descriptor starts with a one-byte entry count. Each entry is a one-byte key, a one-byte
// value length and the little-endian value. Entries hold only fields that differ from their defaults; offsets in
// them are relative to the start of the descriptor. Returns NO for a truncated descriptor or when the block does.
static BOOL forEachDescriptorEntry(const uint8_t* bytes, size_t length,
	BOOL (^block)(uint8_t key, const uint8_t* value, uint8_t valueLength)) {
	if (!bytes || length < 1) {
		return NO;
	}
	size_t offset = 1;
	for (uint8_t index = 0; index < bytes[0]; index++) {
		if (length - offset < 2 || length - offset - 2 < bytes[offset + 1]) {
			return NO;
		}
		if (!block(bytes[offset], bytes + offset + 2, bytes[offset + 1])) {
			return NO;
		}
		offset += 2 + bytes[offset + 1];
	}
	return YES;
}

- (BOOL)createBufferWithReference: (uint64_t)reference length: (NSUInteger)length
	options: (MTLResourceOptions)options sharedMemory: (xpc_object_t)sharedMemory {
	if (!_device || length == 0 || !sharedMemory || xpc_get_type(sharedMemory) != XPC_TYPE_SHMEM) {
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
			munmap(pointer, mappedLength);
			xpc_release(sharedMemory);
		}];
	if (!buffer) {
		munmap(mapping, mappedLength);
		xpc_release(sharedMemory);
		return NO;
	}
	[_objects setObject: buffer forKey: [NSNumber numberWithUnsignedLongLong: reference]];
	[buffer release];
	return YES;
}

- (uint64_t)createTextureFromCommand: (const void*)untypedBytes length: (size_t)length
	iosurface: (IOSurfaceRef)surface {
	const uint8_t* bytes = untypedBytes;
	size_t expectedLength = surface ? 48 : 44;
	// An IOSurface-backed texture record is operation 12 from a client that speaks serializer version 1 and
	// operation 47 from one that speaks version 10; the fields are the same.
	uint32_t operation = bytes && length >= 4 ? readU32(bytes) : 0;
	BOOL knownOperation = surface ? (operation == 12 || operation == 47) : operation == 1;
	if (!_device || !bytes || length != expectedLength || !knownOperation ||
		readU32(bytes + 4) != expectedLength) {
		return 0;
	}
	uint32_t packed = readU32(bytes + 12);
	uint32_t mipAndSamples = readU32(bytes + 28);
	if ((packed & 0xf) != MTLTextureType2D || readU32(bytes + 16) == 0 ||
		readU32(bytes + 20) == 0 || readU32(bytes + 24) == 0 || (mipAndSamples & 0xffff) == 0 ||
		(mipAndSamples >> 16) == 0 || readU32(bytes + 32) == 0) {
		return 0;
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
		return 0;
	}
	uint64_t reference = [self objectReferenceForRequested: readU32(bytes + 8)];
	[_objects setObject: texture forKey: [NSNumber numberWithUnsignedLongLong: reference]];
	[texture release];
	return reference;
}

- (uint64_t)createFunctionFromCommand: (const void*)untypedCommand commandLength: (size_t)commandLength
	metallib: (const void*)untypedMetallib metallibLength: (size_t)metallibLength {
	const uint8_t* command = untypedCommand;
	const uint8_t* metallib = untypedMetallib;
	if (!_device || !command || commandLength != 20 || readU32(command) != 15 || readU32(command + 4) != 20 ||
		!metallib || metallibLength < 32 || memcmp(metallib, "MTLB", 4) != 0) {
		return 0;
	}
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
	if (!functionName) {
		return 0;
	}
	void* copiedMetallib = malloc(metallibLength);
	if (!copiedMetallib) {
		return 0;
	}
	memcpy(copiedMetallib, metallib, metallibLength);
	dispatch_data_t data = dispatch_data_create(copiedMetallib, metallibLength, NULL, DISPATCH_DATA_DESTRUCTOR_FREE);
	id<MTLLibrary> library = [_device newLibraryWithData: data error: nil];
	dispatch_release(data);
	if (!library) {
		return 0;
	}
	NSString* name = [NSString stringWithUTF8String: functionName];
	id<MTLFunction> function = [library newFunctionWithName: name];
	[library release];
	if (!function) {
		return 0;
	}
	uint64_t reference = [self objectReferenceForRequested: readU32(command + 8)];
	[_objects setObject: function forKey: [NSNumber numberWithUnsignedLongLong: reference]];
	[function release];
	return reference;
}

- (id)objectForReference: (uint64_t)reference {
	return [_objects objectForKey: [NSNumber numberWithUnsignedLongLong: reference]];
}

- (uint64_t)createComputePipelineFromDescriptor: (const uint8_t*)descriptor length: (size_t)length
	pipeline: (id<MTLComputePipelineState>*)result {
	__block id<MTLFunction> function = nil;
	BOOL valid = forEachDescriptorEntry(descriptor, length, ^(uint8_t key, const uint8_t* value, uint8_t valueLength) {
		if (key == 0) {
			id object = [self objectForReference: readUnsigned(value, valueLength)];
			if (![object conformsToProtocol: @protocol(MTLFunction)]) {
				return NO;
			}
			function = object;
		}
		return YES;
	});
	if (!_device || !valid || !function) {
		return 0;
	}
	id<MTLComputePipelineState> pipeline = [_device newComputePipelineStateWithFunction: function error: nil];
	if (!pipeline) {
		return 0;
	}
	uint64_t reference = [self objectReferenceForRequested: 0];
	[_objects setObject: pipeline forKey: [NSNumber numberWithUnsignedLongLong: reference]];
	*result = pipeline;
	[pipeline release];
	return reference;
}

static BOOL applyColorAttachment(MTLRenderPipelineDescriptor* pipeline, const uint8_t* record, size_t length) {
	__block NSUInteger index = 0;
	MTLRenderPipelineColorAttachmentDescriptor* attachment =
		[[[MTLRenderPipelineColorAttachmentDescriptor alloc] init] autorelease];
	BOOL valid = forEachDescriptorEntry(record, length, ^(uint8_t key, const uint8_t* value, uint8_t valueLength) {
		uint64_t number = readUnsigned(value, valueLength);
		switch (key) {
			case 0: index = (NSUInteger)number; break;
			case 1: attachment.pixelFormat = (MTLPixelFormat)number; break;
			case 2: attachment.blendingEnabled = number != 0; break;
			case 3: attachment.sourceRGBBlendFactor = (MTLBlendFactor)number; break;
			case 4: attachment.destinationRGBBlendFactor = (MTLBlendFactor)number; break;
			case 5: attachment.rgbBlendOperation = (MTLBlendOperation)number; break;
			case 6: attachment.sourceAlphaBlendFactor = (MTLBlendFactor)number; break;
			case 7: attachment.destinationAlphaBlendFactor = (MTLBlendFactor)number; break;
			case 8: attachment.alphaBlendOperation = (MTLBlendOperation)number; break;
			case 9: attachment.writeMask = (MTLColorWriteMask)number; break;
			default: break;
		}
		return YES;
	});
	if (!valid || index >= 8) {
		return NO;
	}
	[pipeline.colorAttachments setObject: attachment atIndexedSubscript: index];
	return YES;
}

- (uint64_t)createRenderPipelineFromDescriptor: (const uint8_t*)descriptor length: (size_t)length {
	MTLRenderPipelineDescriptor* pipelineDescriptor = [[[MTLRenderPipelineDescriptor alloc] init] autorelease];
	__block BOOL resolved = YES;
	BOOL valid = forEachDescriptorEntry(descriptor, length, ^(uint8_t key, const uint8_t* value, uint8_t valueLength) {
		uint64_t number = readUnsigned(value, valueLength);
		switch (key) {
			case 0: {
				// The label is a NUL-terminated string at the given offset of the descriptor.
				if (number >= length || !memchr(descriptor + number, 0, length - (size_t)number)) {
					return NO;
				}
				pipelineDescriptor.label = [NSString stringWithUTF8String: (const char*)descriptor + number];
				break;
			}
			case 1:
			case 2: {
				id function = [self objectForReference: number];
				if (![function conformsToProtocol: @protocol(MTLFunction)]) {
					resolved = NO;
					return NO;
				}
				if (key == 1) {
					pipelineDescriptor.vertexFunction = function;
				} else {
					pipelineDescriptor.fragmentFunction = function;
				}
				break;
			}
			case 4:
				pipelineDescriptor.rasterSampleCount = (NSUInteger)number;
				break;
			case 8: {
				// The color attachments are a 32-bit count followed by the offset of each attachment's entries,
				// relative to the start of this table.
				if (number > length || length - (size_t)number < 4) {
					return NO;
				}
				const uint8_t* table = descriptor + number;
				size_t tableLength = length - (size_t)number;
				uint32_t count = readU32(table);
				if (count > 8 || tableLength < 4 + 4 * (size_t)count) {
					return NO;
				}
				for (uint32_t index = 0; index < count; index++) {
					uint32_t offset = readU32(table + 4 + 4 * index);
					if (offset >= tableLength || !applyColorAttachment(pipelineDescriptor, table + offset,
						tableLength - offset)) {
						return NO;
					}
				}
				break;
			}
			case 9:
				pipelineDescriptor.depthAttachmentPixelFormat = (MTLPixelFormat)number;
				break;
			default:
				break;
		}
		return YES;
	});
	if (!_device || !valid || !resolved || !pipelineDescriptor.vertexFunction) {
		return 0;
	}
	id<MTLRenderPipelineState> pipeline = [_device newRenderPipelineStateWithDescriptor: pipelineDescriptor
		error: nil];
	if (!pipeline) {
		return 0;
	}
	uint64_t reference = [self objectReferenceForRequested: 0];
	[_objects setObject: pipeline forKey: [NSNumber numberWithUnsignedLongLong: reference]];
	[pipeline release];
	return reference;
}

- (void)deleteObjectFromCommand: (const void*)untypedBytes length: (size_t)length {
	const uint8_t* bytes = untypedBytes;
	if (!bytes || length != 12 || readU32(bytes + 4) != 12) {
		return;
	}
	uint32_t operation = readU32(bytes);
	NSNumber* reference = [NSNumber numberWithUnsignedLongLong: readU32(bytes + 8)];
	// Observed lifetime records: 1000 buffer, 1005 function, 1006 compute pipeline, 1008 command queue. Every
	// object except a queue lives in the one object registry, so other 1000-series records remove from it too.
	if (operation == 1008) {
		[_commandQueues removeObjectForKey: reference];
	} else if (operation >= 1000 && operation < 1100) {
		[_objects removeObjectForKey: reference];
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

// A version-10 client reads the reference of a new object from the first eight bytes of the reply's replyData.
// A reply without replyData makes the client's object creation return nil.
static void setReplyReference(xpc_object_t reply, uint64_t reference, const void* extra, size_t extraLength) {
	if (!reply) {
		return;
	}
	uint8_t bytes[64] = {0};
	for (int index = 0; index < 8; index++) {
		bytes[index] = (uint8_t)(reference >> (8 * index));
	}
	if (extraLength > sizeof(bytes) - 8) {
		extraLength = sizeof(bytes) - 8;
	}
	if (extra && extraLength) {
		memcpy(bytes + 8, extra, extraLength);
	}
	xpc_dictionary_set_data(reply, "replyData", bytes, 8 + extraLength);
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
	// The value is the MetalSerializer format the client must write. The iOS 26.5 simulated device sends the
	// pipeline and later object records only to a host that reports version 10; macOS 26 hosts report 10 for every
	// requested handshake version.
	xpc_dictionary_set_uint64(reply, "version", kDeserializerVersion);
	xpc_dictionary_set_uint64(reply, "processRef", [context processRef]);
	xpc_dictionary_set_uint64(reply, "registryID", [[context device] registryID]);
	// Profile zero is the conservative baseline understood by the simulated client. More capable profiles must only
	// be advertised after every operation associated with them can be replayed.
	xpc_dictionary_set_uint64(reply, "hostFeatureProfile", 0);
}

static MTLSimApplicationContext* contextForConnection(xpc_connection_t connection);

static void handleOperationWithReply(xpc_connection_t connection, xpc_object_t request, xpc_object_t reply) {
	xpc_object_t command = xpc_dictionary_get_value(request, "command");
	if (!reply || !contextForConnection(connection) || !command || xpc_get_type(command) != XPC_TYPE_DATA ||
		xpc_data_get_length(command) < 12) {
		return;
	}
	const uint8_t* bytes = xpc_data_get_bytes_ptr(command);
	if (readU32(bytes + 4) != xpc_data_get_length(command)) {
		return;
	}
	MTLSimApplicationContext* context = contextForConnection(connection);
	// Operations that create objects carry a 16-byte header (operation, record length, a zero word and the length
	// of the serialized descriptor that follows).
	const uint8_t* descriptor = bytes + 16;
	size_t descriptorLength = xpc_data_get_length(command) >= 16 &&
		readU32(bytes + 12) <= xpc_data_get_length(command) - 16 ? readU32(bytes + 12) : 0;
	switch (readU32(bytes)) {
		case 11: {
			id<MTLComputePipelineState> pipeline = nil;
			uint64_t reference = descriptorLength ? [context createComputePipelineFromDescriptor: descriptor
				length: descriptorLength pipeline: &pipeline] : 0;
			if (reference) {
				// The reference is followed by the pipeline's limits, packed: a 16-bit
				// maxTotalThreadsPerThreadgroup, a 32-bit threadExecutionWidth and a 64-bit
				// staticThreadgroupMemoryLength.
				uint8_t info[14];
				uint16_t maxThreads = (uint16_t)MIN([pipeline maxTotalThreadsPerThreadgroup], (NSUInteger)UINT16_MAX);
				uint32_t width = (uint32_t)[pipeline threadExecutionWidth];
				uint64_t staticMemory = [pipeline staticThreadgroupMemoryLength];
				memcpy(info, &maxThreads, 2);
				memcpy(info + 2, &width, 4);
				memcpy(info + 6, &staticMemory, 8);
				setReplyReference(reply, reference, info, sizeof(info));
			}
			break;
		}
		case 14: {
			uint64_t reference = descriptorLength ?
				[context createRenderPipelineFromDescriptor: descriptor length: descriptorLength] : 0;
			if (reference) {
				setReplyReference(reply, reference, NULL, 0);
			}
			break;
		}
		case 37: {
			// Sent once on the main connection when a version-10 client creates its device. A macOS 26 host
			// answers the 12-byte record with 32 zero bytes.
			uint8_t zeros[32] = {0};
			xpc_dictionary_set_data(reply, "replyData", zeros, sizeof(zeros));
			break;
		}
		default:
			break;
	}
}

static void handleCommandQueue(xpc_connection_t connection, xpc_object_t request, xpc_object_t reply) {
	MTLSimApplicationContext* context = [connectionContexts() objectForKey: connectionKey(connection)];
	// A client that speaks deserializer version 1 names the queue itself. A version-10 client sends only the
	// maximum count and uses the reference returned in the reply for the queue's later requests.
	uint64_t reference = 0;
	if (xpc_dictionary_get_value(request, "commandQueueRef")) {
		reference = xpc_dictionary_get_uint64(request, "commandQueueRef");
	} else if (context) {
		reference = [context allocateCommandQueueReference];
	}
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
	// A version-10 client sends bufferIndex 0 and takes the reference from bufferRef in the reply.
	uint64_t reference = context ?
		[context objectReferenceForRequested: xpc_dictionary_get_uint64(request, "bufferIndex")] : 0;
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
	uint64_t reference = context && commandBytes && (!usesIOSurface || surface) ?
		[context createTextureFromCommand: commandBytes length: commandLength iosurface: surface] : 0;
	if (surface) {
		CFRelease(surface);
	}
	if (reference) {
		setReplyReference(reply, reference, NULL, 0);
	} else {
		setError(reply, "failed to create texture");
	}
}

static void handleFunction(xpc_connection_t connection, xpc_object_t request, xpc_object_t reply) {
	MTLSimApplicationContext* context = contextForConnection(connection);
	xpc_object_t command = xpc_dictionary_get_value(request, "command");
	xpc_object_t functionIR = xpc_dictionary_get_value(request, "functionIR");
	uint64_t reference = 0;
	if (context && command && xpc_get_type(command) == XPC_TYPE_DATA && functionIR &&
		xpc_get_type(functionIR) == XPC_TYPE_DATA) {
		reference = [context createFunctionFromCommand: xpc_data_get_bytes_ptr(command)
			commandLength: xpc_data_get_length(command) metallib: xpc_data_get_bytes_ptr(functionIR)
			metallibLength: xpc_data_get_length(functionIR)];
	}
	if (reference) {
		setReplyReference(reply, reference, NULL, 0);
	} else {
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
		case 12:
			handleOperationWithReply(connection, request, reply);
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
