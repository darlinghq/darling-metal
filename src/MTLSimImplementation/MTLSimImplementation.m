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
#import <xpc/private.h>
#include <dispatch/dispatch.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <objc/runtime.h>
#include <Metal/MTLPixelFormatInfo.h>
#include <mach/mach.h>

// From Metal's MTLEventInternal.h, which is C++: a handle as a send right that other processes can use.
@interface MTLSharedEventHandle (EventPort)
- (instancetype)initWithEventPort: (mach_port_t)port;
- (mach_port_t)copyEventPort;
@end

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
	id<MTLFence> _fence;
}
- (instancetype)initWithProcessRef: (uint64_t)processRef;
- (id<MTLDevice>)device;
- (uint64_t)processRef;
- (BOOL)createCommandQueueWithReference: (uint64_t)reference maxCommandBufferCount: (NSUInteger)count;
- (uint64_t)allocateCommandQueueReference;
- (id<MTLCommandQueue>)commandQueueForReference: (uint64_t)reference;
- (id)objectForReference: (uint64_t)reference;
- (id<MTLFence>)fenceForReference: (uint64_t)reference;
- (id<MTLSharedEvent>)eventForReference: (uint64_t)reference;
- (BOOL)createBufferWithReference: (uint64_t)reference length: (NSUInteger)length
	options: (MTLResourceOptions)options sharedMemory: (xpc_object_t)sharedMemory;
- (uint64_t)objectReferenceForRequested: (uint64_t)requested;
- (uint64_t)createTextureFromCommand: (const void*)bytes length: (size_t)length
	iosurface: (IOSurfaceRef)surface;
- (uint64_t)createHeapFromCommand: (const uint8_t*)bytes length: (size_t)length;
- (uint64_t)createHeapBufferFromCommand: (const uint8_t*)bytes length: (size_t)length;
- (uint64_t)createHeapTextureFromCommand: (const uint8_t*)bytes length: (size_t)length;
- (id<MTLHeap>)heapForReference: (uint64_t)reference;
- (uint64_t)addObject: (id)object requestedReference: (uint64_t)requested;
- (uint64_t)createSharedTextureFromCommand: (const uint8_t*)bytes length: (size_t)length surface: (IOSurfaceRef*)result;
- (uint64_t)createSamplerFromCommand: (const void*)bytes length: (size_t)length;
- (uint64_t)createDepthStencilStateFromCommand: (const void*)bytes length: (size_t)length;
- (uint64_t)createTextureViewFromCommand: (const void*)bytes length: (size_t)length;
- (uint64_t)createFunctionFromCommand: (const void*)command commandLength: (size_t)commandLength
	metallib: (const void*)metallib metallibLength: (size_t)metallibLength;
- (uint64_t)createComputePipelineFromDescriptor: (const uint8_t*)descriptor length: (size_t)length
	pipeline: (id<MTLComputePipelineState>*)pipeline error: (NSError**)error;
- (uint64_t)createRenderPipelineFromDescriptor: (const uint8_t*)descriptor length: (size_t)length
	error: (NSError**)error;
- (void)deleteObjectFromCommand: (const void*)bytes length: (size_t)length;
@end

// The key of the surface that an entry of sharedTextures() keeps alive.
static const char kSharedTextureSurface;

// The shared textures that a surface only names, by its ID, without keeping them. Used on connectionQueue() only; Example (#bybylang): fn shared_textures() { static weak_map }
static NSMapTable* sharedTextures(void) {
	static NSMapTable* textures;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		textures = [[NSMapTable strongToWeakObjectsMapTable] retain];
	});
	return textures;
}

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
	[_fence release];
	[_device release];
	[super dealloc];
}

- (id<MTLDevice>)device {
	return _device;
}

- (uint64_t)processRef {
	return _processRef;
}

- (id<MTLCommandQueue>)commandQueueForReference: (uint64_t)reference {
	return [_commandQueues objectForKey: [NSNumber numberWithUnsignedLongLong: reference]];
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

// Reads a 64-bit little-endian number; Example (#bybylang): fn read_u64(b) { read_u32(b) | read_u32(b[4..]) << 32 }
static uint64_t readU64(const uint8_t* bytes) {
	return (uint64_t)readU32(bytes) | ((uint64_t)readU32(bytes + 4) << 32);
}

static uint64_t readUnsigned(const uint8_t* bytes, uint8_t length) {
	uint64_t value = 0;
	for (uint8_t index = 0; index < length && index < 8; index++) {
		value |= (uint64_t)bytes[index] << (8 * index);
	}
	return value;
}

// Reads the 24 bytes that describe a texture (see PROTOCOL.md), nil if they make no sense; Example (#bybylang): fn texture_of(f) { Texture(type: f[0] & 15, usage: f[0] >> 8 & 255, format: f[0] >> 16, size: f[1..4]) }
static MTLTextureDescriptor* textureDescriptorFromFields(const uint8_t* fields) {
	uint32_t packed = readU32(fields);
	uint32_t mipAndSamples = readU32(fields + 16);
	uint32_t arrayAndOptions = readU32(fields + 20);
	MTLTextureType type = (MTLTextureType)(packed & 0xf);
	if (type > MTLTextureTypeTextureBuffer || readU32(fields + 4) == 0 || readU32(fields + 8) == 0 || readU32(fields + 12) == 0 ||
		(mipAndSamples & 0xffff) == 0 || (mipAndSamples >> 16) == 0 || (arrayAndOptions & 0xffff) == 0) {
		return nil;
	}
	MTLTextureDescriptor* descriptor = [[[MTLTextureDescriptor alloc] init] autorelease];
	descriptor.textureType = type;
	descriptor.pixelFormat = (MTLPixelFormat)(packed >> 16);
	descriptor.usage = (MTLTextureUsage)((packed >> 8) & 0xff);
	descriptor.width = readU32(fields + 4);
	descriptor.height = readU32(fields + 8);
	descriptor.depth = readU32(fields + 12);
	descriptor.mipmapLevelCount = mipAndSamples & 0xffff;
	descriptor.sampleCount = mipAndSamples >> 16;
	descriptor.arrayLength = arrayAndOptions & 0xffff;
	descriptor.resourceOptions = (MTLResourceOptions)(arrayAndOptions >> 16);
	return descriptor;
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
	if (!_device || length == 0) {
		return NO;
	}
	// A private buffer has no CPU-visible storage, so the client sends no shared memory for it: only the host has
	// its memory.
	if (!sharedMemory && ((options >> MTLResourceStorageModeShift) & 0xf) == MTLStorageModePrivate) {
		id<MTLBuffer> buffer = [_device newBufferWithLength: length options: options];
		if (!buffer) {
			return NO;
		}
		[_objects setObject: buffer forKey: [NSNumber numberWithUnsignedLongLong: reference]];
		[buffer release];
		return YES;
	}
	if (!sharedMemory || xpc_get_type(sharedMemory) != XPC_TYPE_SHMEM) {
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
	id<MTLTexture> shared = surface && length == expectedLength ?
		[sharedTextures() objectForKey: @(IOSurfaceGetID(surface))] : nil;
	if (shared) {
		return [self addObject: shared requestedReference: readU32(bytes + 8)];
	}
	BOOL knownOperation = surface ? (operation == 12 || operation == 47) : operation == 1;
	if (!_device || !bytes || length != expectedLength || !knownOperation ||
		readU32(bytes + 4) != expectedLength) {
		return 0;
	}
	MTLTextureDescriptor* descriptor = textureDescriptorFromFields(bytes + 12);
	// A surface backs 2D textures only. A texture buffer is made from a buffer or a heap, not with this record: the CPU
	// access messages cannot reach its texels.
	if (!descriptor || descriptor.textureType == MTLTextureTypeTextureBuffer ||
		(surface && descriptor.textureType != MTLTextureType2D)) {
		return 0;
	}
	// Every texture is made shared here, whatever the record's resource options say, which the CPU access messages need
	// and a client of a private texture cannot tell. Multisample textures are the exception: they have no CPU access
	// and are only made private.
	descriptor.storageMode = descriptor.textureType == MTLTextureType2DMultisample ||
		descriptor.textureType == MTLTextureType2DMultisampleArray ? MTLStorageModePrivate : MTLStorageModeShared;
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

// Makes the texture of an operation 42 record and the surface that names it in every process; Example (#bybylang): fn new_shared_texture(r) { d = description(r[12..]); s = surface(d.width, d.height, d.format); t = d.levels == 1 ? device.texture(d, s) : device.texture(d); shared[s.id] = t; (add(t, r[8]), s) }
- (uint64_t)createSharedTextureFromCommand: (const uint8_t*)bytes length: (size_t)length surface: (IOSurfaceRef*)result {
	MTLTextureDescriptor* descriptor = _device && length == 44 ? textureDescriptorFromFields(bytes + 12) : nil;
	if (!descriptor || descriptor.textureType == MTLTextureTypeTextureBuffer) {
		return 0;
	}
	MTLPixelFormatInfo format = MTLPixelFormatGetInfo(descriptor.pixelFormat);
	BOOL plain = descriptor.textureType == MTLTextureType2D && descriptor.mipmapLevelCount == 1 &&
		descriptor.sampleCount == 1 && !(format.flags & MTLPixelFormatInfoFlagCompressed);
	// A surface has the texels of a plain texture, and any process can use them. It only names other textures, whose
	// levels, slices or blocks it cannot hold: those are found by the surface's ID, in this process.
	NSDictionary* properties = @{
		(id)kIOSurfaceWidth: @(plain ? descriptor.width : 1),
		(id)kIOSurfaceHeight: @(plain ? descriptor.height : 1),
		(id)kIOSurfaceBytesPerElement: @(plain ? format.bytesPerBlock : 4)
	};
	IOSurfaceRef surface = IOSurfaceCreate((CFDictionaryRef)properties);
	if (!surface) {
		return 0;
	}
	id<MTLTexture> texture = plain ? [_device newTextureWithDescriptor: descriptor iosurface: surface plane: 0] :
		[_device newTextureWithDescriptor: descriptor];
	if (!texture) {
		CFRelease(surface);
		return 0;
	}
	if (!plain) {
		// The surface lives as long as the texture, so that its ID is not given to another one.
		objc_setAssociatedObject(texture, &kSharedTextureSurface, (id)surface, OBJC_ASSOCIATION_RETAIN);
		[sharedTextures() setObject: texture forKey: @(IOSurfaceGetID(surface))];
	}
	*result = surface;
	return [self addObject: [texture autorelease] requestedReference: readU32(bytes + 8)];
}

// Makes the heap of an operation 20 record and returns its reference; Example (#bybylang): fn new_heap(r) { add(device.heap(size: u64(r[12]), options: r[20] & 0xffff, type: r[20] >> 16), r[8]) }
- (uint64_t)createHeapFromCommand: (const uint8_t*)bytes length: (size_t)length {
	if (!_device || length != 24) {
		return 0;
	}
	MTLHeapDescriptor* descriptor = [[[MTLHeapDescriptor alloc] init] autorelease];
	descriptor.size = (NSUInteger)readUnsigned(bytes + 12, 8);
	descriptor.resourceOptions = (MTLResourceOptions)(readU32(bytes + 20) & 0xffff);
	descriptor.type = (MTLHeapType)(readU32(bytes + 20) >> 16);
	return [self addObject: [[_device newHeapWithDescriptor: descriptor] autorelease]
		requestedReference: readU32(bytes + 8)];
}

// Makes a buffer in a heap from an operation 24 record, at an offset in a placement heap; Example (#bybylang): fn new_heap_buffer(r) { add(heap(r[12]).buffer(u64(r[16]), r[32] & 0xffff, offset: u64(r[24])), r[8]) }
- (uint64_t)createHeapBufferFromCommand: (const uint8_t*)bytes length: (size_t)length {
	id<MTLHeap> heap = length == 40 ? [self heapForReference: readU32(bytes + 12)] : nil;
	NSUInteger bufferLength = heap ? (NSUInteger)readUnsigned(bytes + 16, 8) : 0;
	MTLResourceOptions options = heap ? (MTLResourceOptions)(readU32(bytes + 32) & 0xffff) : 0;
	if (!heap) {
		return 0;
	}
	id<MTLBuffer> buffer = readU32(bytes + 32) >> 16 ?
		[heap newBufferWithLength: bufferLength options: options offset: (NSUInteger)readUnsigned(bytes + 24, 8)] :
		[heap newBufferWithLength: bufferLength options: options];
	return [self addObject: [buffer autorelease] requestedReference: readU32(bytes + 8)];
}

// Makes a texture in a heap from an operation 21 record, at an offset in a placement heap; Example (#bybylang): fn new_heap_texture(r) { add(heap(r[12]).texture(texture_of(r[16..]), offset: u64(r[52])), r[8]) }
- (uint64_t)createHeapTextureFromCommand: (const uint8_t*)bytes length: (size_t)length {
	id<MTLHeap> heap = length == 60 ? [self heapForReference: readU32(bytes + 12)] : nil;
	MTLTextureDescriptor* descriptor = heap ? textureDescriptorFromFields(bytes + 16) : nil;
	if (!descriptor) {
		return 0;
	}
	id<MTLTexture> texture = readU32(bytes + 48) ?
		[heap newTextureWithDescriptor: descriptor offset: (NSUInteger)readUnsigned(bytes + 52, 8)] :
		[heap newTextureWithDescriptor: descriptor];
	return [self addObject: [texture autorelease] requestedReference: readU32(bytes + 8)];
}

// The heap that a reference names, nil for anything else; Example (#bybylang): fn heap(ref) { o = objects[ref]; o is Heap ? o : nil }
- (id<MTLHeap>)heapForReference: (uint64_t)reference {
	id heap = [self objectForReference: reference];
	return [heap conformsToProtocol: @protocol(MTLHeap)] ? heap : nil;
}

// Keeps an object under the requested reference or a new one, and returns it; 0 for nil; Example (#bybylang): fn add(o, want) { if !o { return 0 }; ref = want || next(); objects[ref] = o; ref }
- (uint64_t)addObject: (id)object requestedReference: (uint64_t)requested {
	if (!object) {
		return 0;
	}
	uint64_t reference = [self objectReferenceForRequested: requested];
	[_objects setObject: object forKey: [NSNumber numberWithUnsignedLongLong: reference]];
	return reference;
}

// A sampler record is operation 3: the requested reference at 8, the descriptor's enumerations and flags packed into
// the word at 12, supportArgumentBuffers at 16 and the two level-of-detail clamps at 20 and 24.
- (uint64_t)createSamplerFromCommand: (const void*)untypedBytes length: (size_t)length {
	const uint8_t* bytes = untypedBytes;
	if (!_device || !bytes || length != 36 || readU32(bytes) != 3 || readU32(bytes + 4) != 36) {
		return 0;
	}
	uint32_t packed = readU32(bytes + 12);
	float lodMinClamp, lodMaxClamp;
	memcpy(&lodMinClamp, bytes + 20, 4);
	memcpy(&lodMaxClamp, bytes + 24, 4);
	MTLSamplerDescriptor* descriptor = [[[MTLSamplerDescriptor alloc] init] autorelease];
	descriptor.minFilter = (MTLSamplerMinMagFilter)(packed & 3);
	descriptor.magFilter = (MTLSamplerMinMagFilter)((packed >> 2) & 3);
	descriptor.compareFunction = (MTLCompareFunction)((packed >> 5) & 7);
	descriptor.sAddressMode = (MTLSamplerAddressMode)((packed >> 8) & 7);
	descriptor.tAddressMode = (MTLSamplerAddressMode)((packed >> 12) & 7);
	descriptor.rAddressMode = (MTLSamplerAddressMode)((packed >> 16) & 7);
	descriptor.borderColor = (MTLSamplerBorderColor)((packed >> 20) & 3);
	descriptor.mipFilter = (MTLSamplerMipFilter)((packed >> 24) & 3);
	descriptor.maxAnisotropy = (packed >> 26) & 31;
	descriptor.normalizedCoordinates = (packed >> 31) != 0;
	descriptor.supportArgumentBuffers = (readU32(bytes + 16) & 1) != 0;
	descriptor.lodMinClamp = lodMinClamp;
	descriptor.lodMaxClamp = lodMaxClamp;
	id<MTLSamplerState> sampler = [_device newSamplerStateWithDescriptor: descriptor];
	if (!sampler) {
		return 0;
	}
	uint64_t reference = [self objectReferenceForRequested: readU32(bytes + 8)];
	[_objects setObject: sampler forKey: [NSNumber numberWithUnsignedLongLong: reference]];
	[sampler release];
	return reference;
}

// A face's stencil test, packed into the word at `packed`: the compare function in bits 0-2, then the stencil failure,
// depth failure and depth-stencil pass operations in three bits each; the read and write masks follow at +4 and +8.
static MTLStencilDescriptor* stencilDescriptorFromRecord(const uint8_t* bytes) {
	uint32_t packed = readU32(bytes);
	MTLStencilDescriptor* stencil = [[[MTLStencilDescriptor alloc] init] autorelease];
	stencil.stencilCompareFunction = (MTLCompareFunction)(packed & 7);
	stencil.stencilFailureOperation = (MTLStencilOperation)((packed >> 3) & 7);
	stencil.depthFailureOperation = (MTLStencilOperation)((packed >> 6) & 7);
	stencil.depthStencilPassOperation = (MTLStencilOperation)((packed >> 9) & 7);
	stencil.readMask = readU32(bytes + 4);
	stencil.writeMask = readU32(bytes + 8);
	return stencil;
}

// A depth-stencil state record is operation 4, 40 bytes: the requested reference at 8, then a word at 12 with the
// depth compare function in bits 0-2, depthWriteEnabled in bit 3 and whether the front (bit 4) and back (bit 5) face
// stencil descriptors are set. The front face stencil follows at 16 and the back face one at 28 (see
// stencilDescriptorFromRecord). A face whose bit is clear keeps the descriptor's default.
- (uint64_t)createDepthStencilStateFromCommand: (const void*)untypedBytes length: (size_t)length {
	const uint8_t* bytes = untypedBytes;
	if (!_device || !bytes || length != 40 || readU32(bytes) != 4 || readU32(bytes + 4) != 40) {
		return 0;
	}
	uint32_t flags = readU32(bytes + 12);
	MTLDepthStencilDescriptor* descriptor = [[[MTLDepthStencilDescriptor alloc] init] autorelease];
	descriptor.depthCompareFunction = (MTLCompareFunction)(flags & 7);
	descriptor.depthWriteEnabled = (flags & 8) != 0;
	if (flags & 0x10) {
		descriptor.frontFaceStencil = stencilDescriptorFromRecord(bytes + 16);
	}
	if (flags & 0x20) {
		descriptor.backFaceStencil = stencilDescriptorFromRecord(bytes + 28);
	}
	id<MTLDepthStencilState> state = [_device newDepthStencilStateWithDescriptor: descriptor];
	if (!state) {
		return 0;
	}
	uint64_t reference = [self objectReferenceForRequested: readU32(bytes + 8)];
	[_objects setObject: state forKey: [NSNumber numberWithUnsignedLongLong: reference]];
	[state release];
	return reference;
}

// A texture view is made by message 12 with one of three records, each with the requested reference at 8 and the
// base texture's reference at 12:
// - operation 7, 20 bytes: newTextureViewWithPixelFormat:, the pixel format at 16;
// - operation 8, 52 bytes: newTextureViewWithPixelFormat:textureType:levels:slices:, the pixel format in the low and
//   the texture type in the high half of the word at 16, then the level range (location and length) and the slice
//   range as 64-bit values from 20;
// - operation 27, 56 bytes: the same with swizzle:, the red, green, blue and alpha channels in the bytes at 52.
- (uint64_t)createTextureViewFromCommand: (const void*)untypedBytes length: (size_t)length {
	const uint8_t* bytes = untypedBytes;
	uint32_t operation = bytes && length >= 8 ? readU32(bytes) : 0;
	size_t expectedLength = operation == 7 ? 20 : operation == 8 ? 52 : operation == 27 ? 56 : 0;
	if (!expectedLength || length != expectedLength || readU32(bytes + 4) != expectedLength) {
		return 0;
	}
	id base = [self objectForReference: readU32(bytes + 12)];
	if (![base conformsToProtocol: @protocol(MTLTexture)]) {
		return 0;
	}
	id<MTLTexture> texture = base;
	uint32_t format = readU32(bytes + 16);
	id<MTLTexture> view;
	if (operation == 7) {
		view = [texture newTextureViewWithPixelFormat: (MTLPixelFormat)format];
	} else {
		uint64_t levelLocation = readUnsigned(bytes + 20, 8), levelLength = readUnsigned(bytes + 28, 8);
		uint64_t sliceLocation = readUnsigned(bytes + 36, 8), sliceLength = readUnsigned(bytes + 44, 8);
		if (levelLength == 0 || sliceLength == 0 || levelLocation + levelLength > [texture mipmapLevelCount] ||
			levelLocation + levelLength < levelLocation || sliceLocation + sliceLength < sliceLocation) {
			return 0;
		}
		MTLPixelFormat pixelFormat = (MTLPixelFormat)(format & 0xffff);
		MTLTextureType type = (MTLTextureType)(format >> 16);
		NSRange levels = NSMakeRange((NSUInteger)levelLocation, (NSUInteger)levelLength);
		NSRange slices = NSMakeRange((NSUInteger)sliceLocation, (NSUInteger)sliceLength);
		if (operation == 8) {
			view = [texture newTextureViewWithPixelFormat: pixelFormat textureType: type levels: levels slices: slices];
		} else {
			if (bytes[52] > MTLTextureSwizzleAlpha || bytes[53] > MTLTextureSwizzleAlpha ||
				bytes[54] > MTLTextureSwizzleAlpha || bytes[55] > MTLTextureSwizzleAlpha) {
				return 0;
			}
			MTLTextureSwizzleChannels swizzle = MTLTextureSwizzleChannelsMake((MTLTextureSwizzle)bytes[52],
				(MTLTextureSwizzle)bytes[53], (MTLTextureSwizzle)bytes[54], (MTLTextureSwizzle)bytes[55]);
			view = [texture newTextureViewWithPixelFormat: pixelFormat textureType: type levels: levels slices: slices
				swizzle: swizzle];
		}
	}
	if (!view) {
		return 0;
	}
	uint64_t reference = [self objectReferenceForRequested: readU32(bytes + 8)];
	[_objects setObject: view forKey: [NSNumber numberWithUnsignedLongLong: reference]];
	[view release];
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
	NSError* error = nil;
	id<MTLLibrary> library = [_device newLibraryWithData: data error: &error];
	dispatch_release(data);
	uint64_t reference = [self objectReferenceForRequested: readU32(command + 8)];
	if (!library) {
		// The device has made its function object before it asks for this, and Metal reports a function that the GPU's
		// compiler refuses when a pipeline is made from it. So the reference stands for the reason until then.
		if (!error) {
			return 0;
		}
		[_objects setObject: error forKey: [NSNumber numberWithUnsignedLongLong: reference]];
		return reference;
	}
	NSString* name = [NSString stringWithUTF8String: functionName];
	id<MTLFunction> function = [library newFunctionWithName: name];
	[library release];
	if (!function) {
		return 0;
	}
	[_objects setObject: function forKey: [NSNumber numberWithUnsignedLongLong: reference]];
	[function release];
	return reference;
}

// The function with this reference, or nil and the reason why it couldn't be made.
- (id<MTLFunction>)functionForReference: (uint64_t)reference error: (NSError**)error {
	id object = [self objectForReference: reference];
	if ([object isKindOfClass: [NSError class]]) {
		*error = object;
	}
	return [object conformsToProtocol: @protocol(MTLFunction)] ? object : nil;
}

- (id)objectForReference: (uint64_t)reference {
	return [_objects objectForKey: [NSNumber numberWithUnsignedLongLong: reference]];
}

// The fence that a command names; clients whose newFence got no reference send 0 and share one fence; Example (#bybylang): fn fence(ref) { ref ? objects[ref] : shared_fence }
- (id<MTLFence>)fenceForReference: (uint64_t)reference {
	if (reference) {
		id fence = [self objectForReference: reference];
		return [fence conformsToProtocol: @protocol(MTLFence)] ? fence : nil;
	}
	if (!_fence) {
		_fence = [_device newFence];
	}
	return _fence;
}

// The event that a reference names, nil for anything else; Example (#bybylang): fn event(ref) { o = objects[ref]; o is Event ? o : nil }
- (id<MTLSharedEvent>)eventForReference: (uint64_t)reference {
	id event = [self objectForReference: reference];
	return [event conformsToProtocol: @protocol(MTLSharedEvent)] ? event : nil;
}

- (uint64_t)createComputePipelineFromDescriptor: (const uint8_t*)descriptor length: (size_t)length
	pipeline: (id<MTLComputePipelineState>*)result error: (NSError**)error {
	__block id<MTLFunction> function = nil;
	BOOL valid = forEachDescriptorEntry(descriptor, length, ^(uint8_t key, const uint8_t* value, uint8_t valueLength) {
		if (key == 0) {
			function = [self functionForReference: readUnsigned(value, valueLength) error: error];
			return (BOOL)(function != nil);
		}
		return YES;
	});
	if (!_device || !valid || !function) {
		return 0;
	}
	id<MTLComputePipelineState> pipeline = [_device newComputePipelineStateWithFunction: function error: error];
	if (!pipeline) {
		return 0;
	}
	uint64_t reference = [self objectReferenceForRequested: 0];
	[_objects setObject: pipeline forKey: [NSNumber numberWithUnsignedLongLong: reference]];
	*result = pipeline;
	[pipeline release];
	return reference;
}

// Calls block with the entries of each record of a table: a 32-bit count followed by the offset of each record,
// relative to the start of the table.
static BOOL forEachTableRecord(const uint8_t* table, size_t length, uint32_t limit,
	BOOL (^block)(const uint8_t* record, size_t recordLength)) {
	if (length < 4) {
		return NO;
	}
	uint32_t count = readU32(table);
	if (count > limit || length < 4 + 4 * (size_t)count) {
		return NO;
	}
	for (uint32_t index = 0; index < count; index++) {
		uint32_t offset = readU32(table + 4 + 4 * index);
		if (offset >= length || !block(table + offset, length - offset)) {
			return NO;
		}
	}
	return YES;
}

// An attribute record holds the index (key 0), format (1), offset (2) and buffer index (3); a layout record the
// buffer index (0), step function (1), step rate (2) and stride (3). Values that are left at their default are not
// sent, except the format.
static BOOL applyVertexRecord(MTLVertexDescriptor* vertex, BOOL layout, const uint8_t* record, size_t length) {
	// by key; a struct, as a block cannot capture an array
	__block struct {
		uint64_t key[4];
	} values = {{0, layout ? MTLVertexStepFunctionPerVertex : MTLVertexFormatInvalid, layout ? 1 : 0, 0}};
	BOOL valid = forEachDescriptorEntry(record, length, ^(uint8_t key, const uint8_t* value, uint8_t valueLength) {
		if (key < 4) {
			values.key[key] = readUnsigned(value, valueLength);
		}
		return YES;
	});
	if (!valid || values.key[0] >= 31) {
		return NO;
	}
	if (layout) {
		MTLVertexBufferLayoutDescriptor* descriptor = vertex.layouts[(NSUInteger)values.key[0]];
		descriptor.stepFunction = (MTLVertexStepFunction)values.key[1];
		descriptor.stepRate = (NSUInteger)values.key[2];
		descriptor.stride = (NSUInteger)values.key[3];
	} else {
		MTLVertexAttributeDescriptor* descriptor = vertex.attributes[(NSUInteger)values.key[0]];
		descriptor.format = (MTLVertexFormat)values.key[1];
		descriptor.offset = (NSUInteger)values.key[2];
		descriptor.bufferIndex = (NSUInteger)values.key[3];
	}
	return YES;
}

// The vertex descriptor is a list of entries with the offsets of its attribute table (key 0) and layout table
// (key 1), relative to its start.
static BOOL applyVertexDescriptor(MTLRenderPipelineDescriptor* pipeline, const uint8_t* record, size_t length) {
	MTLVertexDescriptor* vertex = [MTLVertexDescriptor vertexDescriptor];
	BOOL valid = forEachDescriptorEntry(record, length, ^(uint8_t key, const uint8_t* value, uint8_t valueLength) {
		if (key > 1) {
			return YES;
		}
		uint64_t offset = readUnsigned(value, valueLength);
		if (offset > length) {
			return NO;
		}
		return forEachTableRecord(record + offset, length - (size_t)offset, 31,
			^(const uint8_t* entries, size_t entriesLength) {
				return applyVertexRecord(vertex, key == 1, entries, entriesLength);
			});
	});
	if (valid) {
		pipeline.vertexDescriptor = vertex;
	}
	return valid;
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

- (uint64_t)createRenderPipelineFromDescriptor: (const uint8_t*)descriptor length: (size_t)length
	error: (NSError**)error {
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
				id<MTLFunction> function = [self functionForReference: number error: error];
				if (!function) {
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
			case 3:
				if (number > length || !applyVertexDescriptor(pipelineDescriptor, descriptor + number,
					length - (size_t)number)) {
					return NO;
				}
				break;
			case 4:
				pipelineDescriptor.rasterSampleCount = (NSUInteger)number;
				break;
			case 8:
				// the color attachments' records
				if (number > length || !forEachTableRecord(descriptor + number, length - (size_t)number, 8,
					^(const uint8_t* record, size_t recordLength) {
						return applyColorAttachment(pipelineDescriptor, record, recordLength);
					})) {
					return NO;
				}
				break;
			case 9:
				pipelineDescriptor.depthAttachmentPixelFormat = (MTLPixelFormat)number;
				break;
			case 10:
				pipelineDescriptor.stencilAttachmentPixelFormat = (MTLPixelFormat)number;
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
		error: error];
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

// The reply for a pipeline that can't be created. The simulated device makes an NSError of it and calls the completion
// handler of an asynchronous request, which it doesn't do for an empty reply. The format is what the macOS 27.3 host
// sends: a zero word, the word 1 and the NUL-terminated reason, padded to a multiple of four bytes.
static void setPipelineError(xpc_object_t reply, NSError* error) {
	NSString* reason = [error localizedDescription] ?: @"The pipeline state could not be created";
	NSMutableData* data = [NSMutableData dataWithBytes: "\0\0\0\0\1\0\0\0" length: 8];
	[data appendBytes: [reason UTF8String] length: strlen([reason UTF8String]) + 1];
	[data setLength: ([data length] + 3) & ~(NSUInteger)3];
	xpc_dictionary_set_data(reply, "replyData", [data bytes], [data length]);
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

// Answers with up to four 64-bit little-endian numbers; Example (#bybylang): reply["replyData"] = bytes(numbers)
static void setReplyNumbers(xpc_object_t reply, const uint64_t* numbers, size_t count) {
	uint8_t data[32];
	for (size_t index = 0; index < 8 * count; index++) {
		data[index] = (uint8_t)(numbers[index / 8] >> (8 * (index % 8)));
	}
	xpc_dictionary_set_data(reply, "replyData", data, 8 * count);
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
			NSError* error = nil;
			uint64_t reference = descriptorLength ? [context createComputePipelineFromDescriptor: descriptor
				length: descriptorLength pipeline: &pipeline error: &error] : 0;
			if (!reference) {
				setPipelineError(reply, error);
			} else {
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
			NSError* error = nil;
			uint64_t reference = descriptorLength ?
				[context createRenderPipelineFromDescriptor: descriptor length: descriptorLength error: &error] : 0;
			if (reference) {
				setReplyReference(reply, reference, NULL, 0);
			} else {
				setPipelineError(reply, error);
			}
			break;
		}
		case 7:
		case 8:
		case 27: {
			uint64_t reference = [context createTextureViewFromCommand: bytes length: xpc_data_get_length(command)];
			if (reference) {
				setReplyReference(reply, reference, NULL, 0);
			}
			break;
		}
		case 13:
		case 28: {
			// newFence (13), newEvent and newSharedEvent (28 for both): the requested reference at 8.
			if (xpc_data_get_length(command) == 12) {
				id object = readU32(bytes) == 13 ? [[context device] newFence] : [[context device] newSharedEvent];
				uint64_t reference = [context addObject: [object autorelease] requestedReference: readU32(bytes + 8)];
				if (reference) {
					setReplyReference(reply, reference, NULL, 0);
				}
			}
			break;
		}
		case 20:
		case 21:
		case 24: {
			size_t length = xpc_data_get_length(command);
			uint64_t reference = readU32(bytes) == 20 ? [context createHeapFromCommand: bytes length: length] :
				readU32(bytes) == 21 ? [context createHeapTextureFromCommand: bytes length: length] :
				[context createHeapBufferFromCommand: bytes length: length];
			if (reference) {
				setReplyReference(reply, reference, NULL, 0);
			}
			break;
		}
		case 22: {
			// heapTextureSizeAndAlignWithDescriptor: the texture's description is at 8; the reply is the 64-bit size
			// and alignment. A client divides by the alignment, so an empty reply, which it reads as zeros, stops it.
			MTLTextureDescriptor* texture = xpc_data_get_length(command) == 40 ?
				textureDescriptorFromFields(bytes + 8) : nil;
			if (texture) {
				MTLSizeAndAlign needed = [[context device] heapTextureSizeAndAlignWithDescriptor: texture];
				setReplyNumbers(reply, (uint64_t[]){needed.size, needed.align}, 2);
			}
			break;
		}
		case 23: {
			// heapBufferSizeAndAlignWithLength:options: the 64-bit length at 8 and the options at 16; the reply is as above.
			if (xpc_data_get_length(command) == 20) {
				MTLSizeAndAlign needed = [[context device]
					heapBufferSizeAndAlignWithLength: (NSUInteger)readUnsigned(bytes + 8, 8)
					options: (MTLResourceOptions)readU32(bytes + 16)];
				setReplyNumbers(reply, (uint64_t[]){needed.size, needed.align}, 2);
			}
			break;
		}
		case 31: {
			// The size, currentAllocatedSize and usedSize of the heap at 8.
			id<MTLHeap> heap = [context heapForReference: readU32(bytes + 8)];
			if (heap) {
				setReplyNumbers(reply, (uint64_t[]){[heap size], [heap currentAllocatedSize], [heap usedSize]}, 3);
			}
			break;
		}
		case 32: {
			// maxAvailableSizeWithAlignment: of the heap at 8 for the 64-bit alignment at 12.
			id<MTLHeap> heap = xpc_data_get_length(command) == 20 ? [context heapForReference: readU32(bytes + 8)] : nil;
			if (heap) {
				setReplyNumbers(reply, (uint64_t[]){[heap maxAvailableSizeWithAlignment:
					(NSUInteger)readUnsigned(bytes + 12, 8)]}, 1);
			}
			break;
		}
		case 30: {
			// setSignaledValue: of the event at 8 with the 64-bit value at 12.
			if (xpc_data_get_length(command) == 20) {
				[[context eventForReference: readU32(bytes + 8)] setSignaledValue: readU64(bytes + 12)];
			}
			break;
		}
		case 41: {
			// signaledValue of the event at 8.
			id<MTLSharedEvent> event = [context eventForReference: readU32(bytes + 8)];
			if (event) {
				setReplyNumbers(reply, (uint64_t[]){[event signaledValue]}, 1);
			}
			break;
		}
		case 33: {
			// minimumLinearTextureAlignmentForPixelFormat: the record holds the pixel format at 8 and the client
			// reads the alignment from the first eight bytes of replyData.
			setReplyNumbers(reply, (uint64_t[]){[[context device] minimumLinearTextureAlignmentForPixelFormat:
				(MTLPixelFormat)readU32(bytes + 8)]}, 1);
			break;
		}
		case 38: {
			// MTLBuffer.gpuAddress: the record holds the buffer reference at 8 and the client reads the address
			// from the first eight bytes of replyData. Shaders read the addresses that clients store in buffers
			// as pointers, so it is the host buffer's own address.
			id buffer = [context objectForReference: readU32(bytes + 8)];
			if ([buffer conformsToProtocol: @protocol(MTLBuffer)]) {
				setReplyNumbers(reply, (uint64_t[]){[(id<MTLBuffer>)buffer gpuAddress]}, 1);
			}
			break;
		}
		case 37: {
			// Sent once on the main connection when a version-10 client creates its device: the limits of the host's
			// device, which the client reports as its own up to the limits of its feature profile.
			MTLSize threads = [[context device] maxThreadsPerThreadgroup];
			setReplyNumbers(reply, (uint64_t[]){threads.width, threads.height, threads.depth,
				[[context device] maxThreadgroupMemoryLength]}, 4);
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
	if (!usesIOSurface && commandBytes && commandLength >= 4 && readU32(commandBytes) == 3) {
		uint64_t samplerReference = [context createSamplerFromCommand: commandBytes length: commandLength];
		if (samplerReference) {
			setReplyReference(reply, samplerReference, NULL, 0);
		} else {
			setError(reply, "failed to create sampler");
		}
		return;
	}
	if (!usesIOSurface && commandBytes && commandLength >= 4 && readU32(commandBytes) == 4) {
		uint64_t stateReference = [context createDepthStencilStateFromCommand: commandBytes length: commandLength];
		if (stateReference) {
			setReplyReference(reply, stateReference, NULL, 0);
		} else {
			setError(reply, "failed to create depth-stencil state");
		}
		return;
	}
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


// Command buffer submission (message 6). The request names the queue and the client's command buffer and carries
// one data object per encoder segment. Each segment starts with its byte length and its encoder kind; the commands
// that follow each start with a 32-bit opcode and their own byte length, header included. Layouts were recorded
// from the iOS 26.5 simulated device; see PROTOCOL.md.
enum {
	kSegmentRender = 0,
	kSegmentCompute = 1,
	kSegmentBlit = 2,
	kSegmentEvent = 3,
};

enum {
	// A draw comes in a short form with 16-bit values and a long form with 64-bit ones; the client picks by the
	// size of the values.
	kRenderDrawPrimitivesLong = 0x00,
	kRenderDrawPrimitives16 = 0x01,
	kRenderDrawPrimitives = 0x02,
	kRenderDrawInstanced16 = 0x03,
	kRenderDrawBaseInstance = 0x04,
	kRenderDrawBaseInstance16 = 0x05,
	kRenderDrawIndexedLong = 0x06,
	kRenderDrawIndexed16 = 0x07,
	kRenderDrawIndexedInstanced = 0x08,
	kRenderDrawIndexedInstanced16 = 0x09,
	kRenderDrawIndexedBase = 0x1c,
	kRenderDrawIndexedBase16 = 0x1d,
	kRenderMemoryBarrierResources = 0x16,
	kRenderMemoryBarrier = 0x17,
	kRenderUpdateFence = 0x18,
	kRenderWaitForFence = 0x19,
	kRenderDrawIndirect = 0x10,
	kRenderDrawIndexedIndirect = 0x11,
	kRenderPassDescriptor = 0x1a,
	kRenderSetBlendColor = 0x65,
	kRenderSetColorStoreAction = 0x66,
	kRenderSetColorStoreActionOptions = 0x67,
	kRenderSetDepthStencilState = 0x68,
	kRenderSetDepthStoreAction = 0x69,
	kRenderSetDepthStoreActionOptions = 0x6a,
	kRenderSetCullMode = 0x6b,
	kRenderSetDepthBias = 0x6c,
	kRenderSetDepthClipMode = 0x6d,
	kRenderSetFragmentBuffers = 0x6e,
	kRenderSetFragmentBufferOffset = 0x6f,
	kRenderSetFragmentSamplers = 0x70,
	kRenderSetFragmentClampedSamplers = 0x71,
	kRenderSetFragmentTextures = 0x72,
	kRenderSetVertexSamplers = 0x7f,
	kRenderSetVertexClampedSamplers = 0x80,
	kRenderSetPipelineState = 0x74,
	kRenderSetFrontFacingWinding = 0x73,
	kRenderSetScissorRect = 0x75,
	kRenderSetScissorRects = 0x76,
	kRenderSetStencilReferenceValues = 0x77,
	kRenderSetStencilStoreAction = 0x78,
	kRenderSetStencilStoreActionOptions = 0x79,
	kRenderSetTriangleFillMode = 0x7c,
	kRenderSetVertexBuffers = 0x7d,
	kRenderSetVertexBufferOffset = 0x7e,
	kRenderSetVertexTextures = 0x81,
	kRenderSetViewport = 0x82,
	kRenderSetViewports = 0x83,
	kRenderUseResources = 0x89,
	kComputeDispatchThreadgroups = 0xc8,
	kComputeDispatchThreads = 0xca,
	kComputeSetBuffers = 0xcb,
	kComputeSetSamplers = 0xcc,
	kComputeSetTextures = 0xce,
	kComputeSetPipelineState = 0xd0,
	kComputeSetThreadgroupMemoryLength = 0xd3,
	kComputeUpdateFence = 0xd4,
	kComputeWaitForFence = 0xd5,
	kBlitCopyBufferToTexture = 0x12c,
	kBlitCopyBufferToBuffer = 0x12d,
	kBlitCopyTextureToBuffer = 0x12e,
	kBlitCopyTextureRegion = 0x12f,
	kBlitFillBuffer = 0x132,
	kBlitGenerateMipmaps = 0x133,
	kBlitOptimizeForGPU = 0x135,
	kBlitOptimizeLevelForCPU = 0x136,
	kBlitUpdateFence = 0x13c,
	kBlitWaitForFence = 0x13d,
	kBlitCopyTextureLevels = 0x13e,
	kEventWait = 0x190,
	kEventSignal = 0x191,
};

static double readDouble(const uint8_t* bytes) {
	double value;
	memcpy(&value, bytes, sizeof(value));
	return value;
}

// Fills one attachment of a render pass from its serialized form: the texture reference at +0, the mipmap level at
// +8, the 16-bit load and store actions at +20 and +22.
static BOOL applyPassAttachment(MTLSimApplicationContext* context, MTLRenderPassAttachmentDescriptor* attachment,
	const uint8_t* bytes) {
	uint32_t reference = readU32(bytes);
	if (reference) {
		id texture = [context objectForReference: reference];
		if (![texture conformsToProtocol: @protocol(MTLTexture)]) {
			return NO;
		}
		attachment.texture = texture;
	}
	attachment.level = readU32(bytes + 8);
	attachment.loadAction = (MTLLoadAction)(bytes[20] | (bytes[21] << 8));
	attachment.storeAction = (MTLStoreAction)(bytes[22] | (bytes[23] << 8));
	return YES;
}

// A color attachment that resolves its samples has the reference of the single-sample destination at +4. A
// destination that cannot take them fails the pass here, as Indium has no way to report it.
static BOOL applyResolveTexture(MTLSimApplicationContext* context, MTLRenderPassColorAttachmentDescriptor* attachment,
	const uint8_t* bytes) {
	if (attachment.storeAction != MTLStoreActionMultisampleResolve &&
		attachment.storeAction != MTLStoreActionStoreAndMultisampleResolve) {
		return YES;
	}
	id<MTLTexture> source = attachment.texture;
	id<MTLTexture> resolve = [context objectForReference: readU32(bytes + 4)];
	if (![resolve conformsToProtocol: @protocol(MTLTexture)] || source.sampleCount <= 1 || resolve.sampleCount != 1 ||
		resolve.pixelFormat != source.pixelFormat || resolve.width != source.width || resolve.height != source.height) {
		return NO;
	}
	attachment.resolveTexture = resolve;
	return YES;
}

// The render pass record: the depth attachment at 0 (clear depth, a double, at +28), the stencil attachment at 40
// (clear value at +28), eight 60-byte color attachments from 76 (clear color, four doubles, at +28) and the render
// target width and height at 568 and 576.
static MTLRenderPassDescriptor* decodeRenderPass(MTLSimApplicationContext* context, const uint8_t* bytes,
	size_t length) {
	if (length < 584) {
		return nil;
	}
	MTLRenderPassDescriptor* pass = [MTLRenderPassDescriptor renderPassDescriptor];
	if (!applyPassAttachment(context, pass.depthAttachment, bytes) ||
		!applyPassAttachment(context, pass.stencilAttachment, bytes + 40)) {
		return nil;
	}
	pass.depthAttachment.clearDepth = readDouble(bytes + 28);
	pass.stencilAttachment.clearStencil = readU32(bytes + 68);
	for (NSUInteger index = 0; index < 8; index++) {
		const uint8_t* record = bytes + 76 + 60 * index;
		MTLRenderPassColorAttachmentDescriptor* attachment = pass.colorAttachments[index];
		if (!applyPassAttachment(context, attachment, record) || !applyResolveTexture(context, attachment, record)) {
			return nil;
		}
		attachment.clearColor = MTLClearColorMake(readDouble(record + 28), readDouble(record + 36),
			readDouble(record + 44), readDouble(record + 52));
	}
	pass.renderTargetWidth = readU32(bytes + 568);
	pass.renderTargetHeight = readU32(bytes + 576);
	return pass;
}

// A buffer binding command: the first slot, the count, then the buffer references (32-bit) and offsets (64-bit).
typedef void (^BufferBinder)(id<MTLBuffer> buffer, NSUInteger offset, NSUInteger index);

static BOOL bindBuffers(MTLSimApplicationContext* context, const uint8_t* payload, size_t length, BufferBinder bind) {
	if (length < 8) {
		return NO;
	}
	// The first index and the count, then a packed 12-byte record per buffer: the 32-bit reference and the 64-bit
	// offset.
	uint32_t first = readU32(payload), count = readU32(payload + 4);
	if (count > 31 || length < 8 + 12 * (size_t)count) {
		return NO;
	}
	for (uint32_t index = 0; index < count; index++) {
		uint32_t reference = readU32(payload + 8 + 12 * index);
		uint64_t offset = readU64(payload + 8 + 12 * index + 4);
		id buffer = reference ? [context objectForReference: reference] : nil;
		if (reference && ![buffer conformsToProtocol: @protocol(MTLBuffer)]) {
			return NO;
		}
		bind(buffer, (NSUInteger)offset, first + index);
	}
	return YES;
}

static uint16_t readU16(const uint8_t* bytes) {
	return (uint16_t)(bytes[0] | (bytes[1] << 8));
}

static float readFloat(const uint8_t* bytes) {
	float value;
	memcpy(&value, bytes, sizeof(value));
	return value;
}

// A list of 32-bit resource references, as in useResources and memoryBarrierWithResources. Fails for a reference that
// names no buffer or texture.
static BOOL readResources(MTLSimApplicationContext* context, const uint8_t* references, uint32_t count,
	id<MTLResource>* resources) {
	for (uint32_t index = 0; index < count; index++) {
		id resource = [context objectForReference: readU32(references + 4 * index)];
		if (![resource conformsToProtocol: @protocol(MTLBuffer)] &&
			![resource conformsToProtocol: @protocol(MTLTexture)]) {
			return NO;
		}
		resources[index] = resource;
	}
	return YES;
}

// The host's render encoders order the vertex or fragment stage of earlier draws before the same or a later stage of
// later draws; they cannot order later vertex work after earlier fragment work inside a pass, and they reject an empty
// scope or stage set. A barrier they would reject fails the command buffer.
static BOOL renderBarrierSupported(NSUInteger scope, NSUInteger after, NSUInteger before) {
	const NSUInteger stages = MTLRenderStageVertex | MTLRenderStageFragment;
	const NSUInteger scopes = MTLBarrierScopeBuffers | MTLBarrierScopeTextures | MTLBarrierScopeRenderTargets;
	return scope && !(scope & ~scopes) && after && before && !(after & ~stages) && !(before & ~stages) &&
		!((after & MTLRenderStageFragment) && (before & MTLRenderStageVertex));
}

// Every indexed draw starts with the 16-bit primitive type and index type and the 32-bit reference of the index
// buffer.
static BOOL encodeIndexedDraw(MTLSimApplicationContext* context, id<MTLRenderCommandEncoder> encoder,
	const uint8_t* payload, uint64_t indexCount, uint64_t offset, uint64_t instanceCount, int64_t baseVertex,
	uint64_t baseInstance) {
	id buffer = [context objectForReference: readU32(payload + 4)];
	if (![buffer conformsToProtocol: @protocol(MTLBuffer)]) {
		return NO;
	}
	[encoder drawIndexedPrimitives: (MTLPrimitiveType)readU16(payload) indexCount: (NSUInteger)indexCount
		indexType: (MTLIndexType)readU16(payload + 2) indexBuffer: buffer indexBufferOffset: (NSUInteger)offset
		instanceCount: (NSUInteger)instanceCount baseVertex: (NSInteger)baseVertex
		baseInstance: (NSUInteger)baseInstance];
	return YES;
}

// A texture binding command: the first slot, the count, then the texture references (32-bit).
static BOOL bindTextures(MTLSimApplicationContext* context, const uint8_t* payload, size_t length,
	void (^bind)(id<MTLTexture> texture, NSUInteger index)) {
	if (length < 8) {
		return NO;
	}
	uint32_t first = readU32(payload), count = readU32(payload + 4);
	if (count > 31 || length < 8 + 4 * (size_t)count) {
		return NO;
	}
	for (uint32_t index = 0; index < count; index++) {
		uint32_t reference = readU32(payload + 8 + 4 * index);
		id texture = reference ? [context objectForReference: reference] : nil;
		if (reference && ![texture conformsToProtocol: @protocol(MTLTexture)]) {
			return NO;
		}
		bind(texture, first + index);
	}
	return YES;
}

// Sampler bindings: the first index, the count and the references.
static BOOL bindSamplers(MTLSimApplicationContext* context, const uint8_t* payload, size_t length,
	void (^bind)(id<MTLSamplerState> sampler, NSUInteger index)) {
	if (length < 8) {
		return NO;
	}
	uint32_t first = readU32(payload), count = readU32(payload + 4);
	if (count > 16 || length < 8 + 4 * (size_t)count) {
		return NO;
	}
	for (uint32_t index = 0; index < count; index++) {
		uint32_t reference = readU32(payload + 8 + 4 * index);
		id sampler = reference ? [context objectForReference: reference] : nil;
		if (reference && ![sampler conformsToProtocol: @protocol(MTLSamplerState)]) {
			return NO;
		}
		bind(sampler, first + index);
	}
	return YES;
}

// Sampler bindings with level-of-detail clamps: the first index, the count and, for each sampler, its reference and
// the minimum and maximum clamp.
static BOOL bindClampedSamplers(MTLSimApplicationContext* context, const uint8_t* payload, size_t length,
	void (^bind)(id<MTLSamplerState> sampler, float lodMinClamp, float lodMaxClamp, NSUInteger index)) {
	if (length < 8) {
		return NO;
	}
	uint32_t first = readU32(payload), count = readU32(payload + 4);
	if (count > 16 || length < 8 + 12 * (size_t)count) {
		return NO;
	}
	for (uint32_t index = 0; index < count; index++) {
		const uint8_t* entry = payload + 8 + 12 * index;
		uint32_t reference = readU32(entry);
		float clamps[2];
		memcpy(clamps, entry + 4, 8);
		id sampler = reference ? [context objectForReference: reference] : nil;
		if (reference && ![sampler conformsToProtocol: @protocol(MTLSamplerState)]) {
			return NO;
		}
		bind(sampler, clamps[0], clamps[1], first + index);
	}
	return YES;
}

// A command carries its length, so one that is not known is left out and the rest of the command buffer still runs:
// failing the whole buffer would also lose work that has nothing to do with it. Each opcode is reported once.
// `consequence` says what else is left out because of it.
static void skipUnknownCommand(uint32_t opcode, const char* consequence) {
	static NSMutableSet* reported;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ reported = [[NSMutableSet alloc] init]; });
	@synchronized(reported) {
		NSNumber* key = [NSNumber numberWithUnsignedInt: opcode];
		if (![reported containsObject: key]) {
			[reported addObject: key];
			NSLog(@"MTLSimImplementation: unknown command 0x%x is skipped%s", opcode, consequence);
		}
	}
}

static BOOL encodeRenderSegment(MTLSimApplicationContext* context, id<MTLCommandBuffer> commandBuffer,
	const uint8_t* bytes, size_t length) {
	id<MTLRenderCommandEncoder> encoder = nil;
	BOOL valid = YES;
	for (size_t offset = 8; valid && offset < length;) {
		uint32_t opcode = readU32(bytes + offset), size = readU32(bytes + offset + 4);
		if (size < 8 || size > length - offset) {
			valid = NO;
			break;
		}
		const uint8_t* payload = bytes + offset + 8;
		size_t payloadLength = size - 8;
		offset += size;
		if (opcode == kRenderPassDescriptor) {
			MTLRenderPassDescriptor* pass = encoder ? nil : decodeRenderPass(context, payload, payloadLength);
			encoder = pass ? [commandBuffer renderCommandEncoderWithDescriptor: pass] : nil;
			valid = encoder != nil;
			continue;
		}
		if (!encoder) {
			valid = NO;
			break;
		}
		switch (opcode) {
			case kRenderSetPipelineState: {
				id pipeline = payloadLength >= 4 ? [context objectForReference: readU32(payload)] : nil;
				valid = [pipeline conformsToProtocol: @protocol(MTLRenderPipelineState)];
				if (valid) {
					[encoder setRenderPipelineState: pipeline];
				}
				break;
			}
			case kRenderSetVertexBuffers:
				valid = bindBuffers(context, payload, payloadLength, ^(id<MTLBuffer> buffer, NSUInteger at, NSUInteger index) {
					[encoder setVertexBuffer: buffer offset: at atIndex: index];
				});
				break;
			case kRenderSetFragmentBuffers:
				valid = bindBuffers(context, payload, payloadLength, ^(id<MTLBuffer> buffer, NSUInteger at, NSUInteger index) {
					[encoder setFragmentBuffer: buffer offset: at atIndex: index];
				});
				break;
			case kRenderSetFragmentSamplers:
				valid = bindSamplers(context, payload, payloadLength, ^(id<MTLSamplerState> sampler, NSUInteger index) {
					[encoder setFragmentSamplerState: sampler atIndex: index];
				});
				break;
			case kRenderSetFragmentClampedSamplers:
				valid = bindClampedSamplers(context, payload, payloadLength,
					^(id<MTLSamplerState> sampler, float lodMinClamp, float lodMaxClamp, NSUInteger index) {
						[encoder setFragmentSamplerState: sampler lodMinClamp: lodMinClamp lodMaxClamp: lodMaxClamp
							atIndex: index];
					});
				break;
			case kRenderSetVertexSamplers:
				valid = bindSamplers(context, payload, payloadLength, ^(id<MTLSamplerState> sampler, NSUInteger index) {
					[encoder setVertexSamplerState: sampler atIndex: index];
				});
				break;
			case kRenderSetVertexClampedSamplers:
				valid = bindClampedSamplers(context, payload, payloadLength,
					^(id<MTLSamplerState> sampler, float lodMinClamp, float lodMaxClamp, NSUInteger index) {
						[encoder setVertexSamplerState: sampler lodMinClamp: lodMinClamp lodMaxClamp: lodMaxClamp
							atIndex: index];
					});
				break;
			case kRenderSetFragmentTextures:
				valid = bindTextures(context, payload, payloadLength, ^(id<MTLTexture> texture, NSUInteger index) {
					[encoder setFragmentTexture: texture atIndex: index];
				});
				break;
			case kRenderSetVertexTextures:
				valid = bindTextures(context, payload, payloadLength, ^(id<MTLTexture> texture, NSUInteger index) {
					[encoder setVertexTexture: texture atIndex: index];
				});
				break;
			case kRenderSetVertexBufferOffset:
			case kRenderSetFragmentBufferOffset:
				// the 32-bit index, then the 64-bit offset
				valid = payloadLength >= 12 && readU32(payload) < 31;
				if (!valid) {
					break;
				}
				if (opcode == kRenderSetVertexBufferOffset) {
					[encoder setVertexBufferOffset: (NSUInteger)readU64(payload + 4) atIndex: readU32(payload)];
				} else {
					[encoder setFragmentBufferOffset: (NSUInteger)readU64(payload + 4) atIndex: readU32(payload)];
				}
				break;
			case kRenderSetBlendColor:
				valid = payloadLength >= 16;
				if (valid) {
					[encoder setBlendColorRed: readFloat(payload) green: readFloat(payload + 4)
						blue: readFloat(payload + 8) alpha: readFloat(payload + 12)];
				}
				break;
			case kRenderSetDepthBias:
				valid = payloadLength >= 12;
				if (valid) {
					[encoder setDepthBias: readFloat(payload) slopeScale: readFloat(payload + 4)
						clamp: readFloat(payload + 8)];
				}
				break;
			case kRenderSetDepthClipMode:
				valid = payloadLength >= 8;
				if (valid) {
					[encoder setDepthClipMode: (MTLDepthClipMode)readU64(payload)];
				}
				break;
			case kRenderSetFrontFacingWinding:
				valid = payloadLength >= 8;
				if (valid) {
					[encoder setFrontFacingWinding: (MTLWinding)readU64(payload)];
				}
				break;
			case kRenderSetTriangleFillMode:
				valid = payloadLength >= 8;
				if (valid) {
					[encoder setTriangleFillMode: (MTLTriangleFillMode)readU64(payload)];
				}
				break;
			case kRenderSetStencilReferenceValues:
				// the front and back reference values
				valid = payloadLength >= 8;
				if (valid) {
					[encoder setStencilFrontReferenceValue: readU32(payload) backReferenceValue: readU32(payload + 4)];
				}
				break;
			case kRenderSetViewport: {
				valid = payloadLength >= 48;
				if (valid) {
					MTLViewport viewport = {readDouble(payload), readDouble(payload + 8), readDouble(payload + 16),
						readDouble(payload + 24), readDouble(payload + 32), readDouble(payload + 40)};
					[encoder setViewport: viewport];
				}
				break;
			}
			case kRenderSetViewports: {
				// the count, then six doubles per viewport, as in kRenderSetViewport
				uint32_t count = payloadLength >= 4 ? readU32(payload) : 0;
				valid = count >= 1 && count <= 16 && payloadLength >= 4 + 48 * (size_t)count;
				if (valid) {
					MTLViewport viewports[16];
					for (uint32_t index = 0; index < count; index++) {
						const uint8_t* record = payload + 4 + 48 * index;
						viewports[index] = (MTLViewport){readDouble(record), readDouble(record + 8),
							readDouble(record + 16), readDouble(record + 24), readDouble(record + 32),
							readDouble(record + 40)};
					}
					[encoder setViewports: viewports count: count];
				}
				break;
			}
			case kRenderSetScissorRects: {
				// a 64-bit count, then four 64-bit values per rectangle, as in kRenderSetScissorRect
				uint64_t count = payloadLength >= 8 ? readU64(payload) : 0;
				valid = count >= 1 && count <= 16 && payloadLength >= 8 + 32 * (size_t)count;
				if (valid) {
					MTLScissorRect rects[16];
					for (uint64_t index = 0; index < count; index++) {
						const uint8_t* record = payload + 8 + 32 * index;
						rects[index] = (MTLScissorRect){(NSUInteger)readU64(record), (NSUInteger)readU64(record + 8),
							(NSUInteger)readU64(record + 16), (NSUInteger)readU64(record + 24)};
					}
					[encoder setScissorRects: rects count: (NSUInteger)count];
				}
				break;
			}
			case kRenderUseResources: {
				// the count, the 16-bit usage and 16-bit stages, then the resource references
				uint32_t count = payloadLength >= 8 ? readU32(payload) : 0;
				id<MTLResource> resources[64];
				valid = count >= 1 && count <= 64 && payloadLength >= 8 + 4 * (size_t)count &&
					readResources(context, payload + 8, count, resources);
				if (valid) {
					[encoder useResources: resources count: count usage: (MTLResourceUsage)readU16(payload + 4)
						stages: (MTLRenderStages)readU16(payload + 6)];
				}
				break;
			}
			case kRenderMemoryBarrier:
				// the 16-bit scope, then the stages after and before, a byte each
				valid = payloadLength >= 4 && renderBarrierSupported(readU16(payload), payload[2], payload[3]);
				if (valid) {
					[encoder memoryBarrierWithScope: (MTLBarrierScope)readU16(payload)
						afterStages: (MTLRenderStages)payload[2] beforeStages: (MTLRenderStages)payload[3]];
				}
				break;
			case kRenderMemoryBarrierResources: {
				// the count, the 16-bit stages after and before, then the resource references
				uint32_t count = payloadLength >= 8 ? readU32(payload) : 0;
				id<MTLResource> resources[64];
				valid = count >= 1 && count <= 64 && payloadLength >= 8 + 4 * (size_t)count &&
					renderBarrierSupported(MTLBarrierScopeBuffers, readU16(payload + 4), readU16(payload + 6)) &&
					readResources(context, payload + 8, count, resources);
				if (valid) {
					[encoder memoryBarrierWithResources: resources count: count
						afterStages: (MTLRenderStages)readU16(payload + 4)
						beforeStages: (MTLRenderStages)readU16(payload + 6)];
				}
				break;
			}
			case kRenderUpdateFence:
			case kRenderWaitForFence: {
				// the 32-bit fence reference, then the stages
				id<MTLFence> fence = payloadLength >= 8 ? [context fenceForReference: readU32(payload)] : nil;
				valid = fence != nil;
				if (valid && opcode == kRenderUpdateFence) {
					[encoder updateFence: fence afterStages: (MTLRenderStages)readU32(payload + 4)];
				} else if (valid) {
					[encoder waitForFence: fence beforeStages: (MTLRenderStages)readU32(payload + 4)];
				}
				break;
			}
			case kRenderSetColorStoreAction:
				// the action, then the attachment index
				valid = payloadLength >= 8 && readU32(payload + 4) < 8;
				if (valid) {
					[encoder setColorStoreAction: (MTLStoreAction)readU32(payload) atIndex: readU32(payload + 4)];
				}
				break;
			case kRenderSetColorStoreActionOptions:
				// the 64-bit options, then the attachment index
				valid = payloadLength >= 12 && readU32(payload + 8) < 8;
				if (valid) {
					[encoder setColorStoreActionOptions: (MTLStoreActionOptions)readU64(payload)
						atIndex: readU32(payload + 8)];
				}
				break;
			case kRenderSetDepthStoreAction:
				valid = payloadLength >= 4;
				if (valid) {
					[encoder setDepthStoreAction: (MTLStoreAction)readU32(payload)];
				}
				break;
			case kRenderSetStencilStoreAction:
				valid = payloadLength >= 4;
				if (valid) {
					[encoder setStencilStoreAction: (MTLStoreAction)readU32(payload)];
				}
				break;
			case kRenderSetDepthStoreActionOptions:
				valid = payloadLength >= 8;
				if (valid) {
					[encoder setDepthStoreActionOptions: (MTLStoreActionOptions)readU64(payload)];
				}
				break;
			case kRenderSetStencilStoreActionOptions:
				valid = payloadLength >= 8;
				if (valid) {
					[encoder setStencilStoreActionOptions: (MTLStoreActionOptions)readU64(payload)];
				}
				break;
			case kRenderSetScissorRect: {
				valid = payloadLength >= 32;
				if (valid) {
					MTLScissorRect rect = {(NSUInteger)readU64(payload), (NSUInteger)readU64(payload + 8),
						(NSUInteger)readU64(payload + 16), (NSUInteger)readU64(payload + 24)};
					[encoder setScissorRect: rect];
				}
				break;
			}
			case kRenderSetDepthStencilState: {
				// the state's 32-bit reference; 0 is nil (the default state)
				valid = payloadLength >= 4;
				uint32_t reference = valid ? readU32(payload) : 0;
				id state = reference ? [context objectForReference: reference] : nil;
				valid = valid && (!reference || [state conformsToProtocol: @protocol(MTLDepthStencilState)]);
				if (valid) {
					[encoder setDepthStencilState: state];
				}
				break;
			}
			case kRenderSetCullMode:
				valid = payloadLength >= 4;
				if (valid) {
					[encoder setCullMode: (MTLCullMode)readU32(payload)];
				}
				break;
			case kRenderDrawPrimitives16:
				// the primitive type, then 16-bit vertex start and count
				valid = payloadLength >= 8;
				if (valid) {
					[encoder drawPrimitives: (MTLPrimitiveType)readU32(payload)
						vertexStart: payload[4] | (payload[5] << 8) vertexCount: payload[6] | (payload[7] << 8)];
				}
				break;
			case kRenderDrawPrimitivesLong:
				// the primitive type, then 64-bit vertex start and count
				valid = payloadLength >= 20;
				if (valid) {
					[encoder drawPrimitives: (MTLPrimitiveType)readU32(payload)
						vertexStart: (NSUInteger)readU64(payload + 4) vertexCount: (NSUInteger)readU64(payload + 12)];
				}
				break;
			case kRenderDrawInstanced16:
				// 16-bit vertex start, vertex count, instance count and primitive type
				valid = payloadLength >= 8;
				if (valid) {
					[encoder drawPrimitives: (MTLPrimitiveType)readU16(payload + 6) vertexStart: readU16(payload)
						vertexCount: readU16(payload + 2) instanceCount: readU16(payload + 4)];
				}
				break;
			case kRenderDrawBaseInstance16:
				// 16-bit vertex start, vertex count, instance count and base instance, then the primitive type
				valid = payloadLength >= 12;
				if (valid) {
					[encoder drawPrimitives: (MTLPrimitiveType)readU32(payload + 8) vertexStart: readU16(payload)
						vertexCount: readU16(payload + 2) instanceCount: readU16(payload + 4)
						baseInstance: readU16(payload + 6)];
				}
				break;
			case kRenderDrawBaseInstance:
				// 64-bit vertex start, vertex count, instance count and base instance, then the primitive type
				valid = payloadLength >= 34;
				if (valid) {
					[encoder drawPrimitives: (MTLPrimitiveType)readU16(payload + 32)
						vertexStart: (NSUInteger)readU64(payload) vertexCount: (NSUInteger)readU64(payload + 8)
						instanceCount: (NSUInteger)readU64(payload + 16)
						baseInstance: (NSUInteger)readU64(payload + 24)];
				}
				break;
			case kRenderDrawIndexed16:
				// after the common fields, 16-bit index count and offset
				valid = payloadLength >= 12 && encodeIndexedDraw(context, encoder, payload, readU16(payload + 8),
					readU16(payload + 10), 1, 0, 0);
				break;
			case kRenderDrawIndexedLong:
				// 64-bit index count and offset
				valid = payloadLength >= 24 && encodeIndexedDraw(context, encoder, payload, readU64(payload + 8),
					readU64(payload + 16), 1, 0, 0);
				break;
			case kRenderDrawIndexedInstanced16:
				// 16-bit index count, offset and instance count
				valid = payloadLength >= 14 && encodeIndexedDraw(context, encoder, payload, readU16(payload + 8),
					readU16(payload + 10), readU16(payload + 12), 0, 0);
				break;
			case kRenderDrawIndexedInstanced:
				// 64-bit index count, offset and instance count
				valid = payloadLength >= 32 && encodeIndexedDraw(context, encoder, payload, readU64(payload + 8),
					readU64(payload + 16), readU64(payload + 24), 0, 0);
				break;
			case kRenderDrawIndexedBase16:
				// 16-bit offset, index count, instance count, signed base vertex and base instance
				valid = payloadLength >= 18 && encodeIndexedDraw(context, encoder, payload, readU16(payload + 10),
					readU16(payload + 8), readU16(payload + 12), (int16_t)readU16(payload + 14), readU16(payload + 16));
				break;
			case kRenderDrawIndexedBase:
				// 64-bit offset, index count, instance count, signed base vertex and base instance
				valid = payloadLength >= 48 && encodeIndexedDraw(context, encoder, payload, readU64(payload + 16),
					readU64(payload + 8), readU64(payload + 24), (int64_t)readU64(payload + 32),
					readU64(payload + 40));
				break;
			case kRenderDrawPrimitives:
				// 64-bit vertex start, vertex count and instance count, then the primitive type
				valid = payloadLength >= 28;
				if (valid) {
					[encoder drawPrimitives: (MTLPrimitiveType)readU32(payload + 24)
						vertexStart: (NSUInteger)readU64(payload) vertexCount: (NSUInteger)readU64(payload + 8)
						instanceCount: (NSUInteger)readU64(payload + 16)];
				}
				break;
			case kRenderDrawIndirect:
			case kRenderDrawIndexedIndirect:
				// these draw, and the replay has no indirect draws yet
				valid = NO;
				break;
			default:
				skipUnknownCommand(opcode, "");
				break;
		}
	}
	if (encoder) {
		[encoder endEncoding];
	}
	return valid && encoder != nil;
}

static BOOL encodeComputeSegment(MTLSimApplicationContext* context, id<MTLCommandBuffer> commandBuffer,
	const uint8_t* bytes, size_t length) {
	id<MTLComputeCommandEncoder> encoder = [commandBuffer computeCommandEncoder];
	BOOL valid = encoder != nil;
	// A kernel may use what an unknown command would have set as an address or as the bound of a loop, and one that
	// runs off its data takes the device with it. So the encoder's dispatches after such a command are left out.
	BOOL stateIsKnown = YES;
	for (size_t offset = 8; valid && offset < length;) {
		uint32_t opcode = readU32(bytes + offset), size = readU32(bytes + offset + 4);
		if (size < 8 || size > length - offset) {
			valid = NO;
			break;
		}
		const uint8_t* payload = bytes + offset + 8;
		size_t payloadLength = size - 8;
		offset += size;
		switch (opcode) {
			case kComputeUpdateFence:
			case kComputeWaitForFence: {
				// the 32-bit fence reference
				id<MTLFence> fence = payloadLength >= 4 ? [context fenceForReference: readU32(payload)] : nil;
				valid = fence != nil;
				if (valid && opcode == kComputeUpdateFence) {
					[encoder updateFence: fence];
				} else if (valid) {
					[encoder waitForFence: fence];
				}
				break;
			}
			case kComputeSetPipelineState: {
				id pipeline = payloadLength >= 4 ? [context objectForReference: readU32(payload)] : nil;
				valid = [pipeline conformsToProtocol: @protocol(MTLComputePipelineState)];
				if (valid) {
					[encoder setComputePipelineState: pipeline];
				}
				break;
			}
			case kComputeSetBuffers:
				valid = bindBuffers(context, payload, payloadLength, ^(id<MTLBuffer> buffer, NSUInteger at, NSUInteger index) {
					[encoder setBuffer: buffer offset: at atIndex: index];
				});
				break;
			case kComputeSetSamplers:
				valid = bindSamplers(context, payload, payloadLength, ^(id<MTLSamplerState> sampler, NSUInteger index) {
					[encoder setSamplerState: sampler atIndex: index];
				});
				break;
			case kComputeSetTextures:
				valid = bindTextures(context, payload, payloadLength, ^(id<MTLTexture> texture, NSUInteger index) {
					[encoder setTexture: texture atIndex: index];
				});
				break;
			case kComputeDispatchThreadgroups:
				// the threadgroup count, then the threadgroup size, as 64-bit values
				valid = payloadLength >= 48;
				if (valid && stateIsKnown) {
					[encoder dispatchThreadgroups: MTLSizeMake((NSUInteger)readU64(payload),
						(NSUInteger)readU64(payload + 8), (NSUInteger)readU64(payload + 16))
						threadsPerThreadgroup: MTLSizeMake((NSUInteger)readU64(payload + 24),
						(NSUInteger)readU64(payload + 32), (NSUInteger)readU64(payload + 40))];
				}
				break;
			case kComputeDispatchThreads:
				// the grid size, then the threadgroup size, as 64-bit values
				valid = payloadLength >= 48;
				if (valid && stateIsKnown) {
					[encoder dispatchThreads: MTLSizeMake((NSUInteger)readU64(payload), (NSUInteger)readU64(payload + 8),
						(NSUInteger)readU64(payload + 16))
						threadsPerThreadgroup: MTLSizeMake((NSUInteger)readU64(payload + 24),
						(NSUInteger)readU64(payload + 32), (NSUInteger)readU64(payload + 40))];
				}
				break;
			case kComputeSetThreadgroupMemoryLength: {
				// the 64-bit length, then the 32-bit index in the threadgroup memory argument table (31 entries)
				valid = payloadLength >= 12 && readU32(payload + 8) < 31;
				if (valid) {
					[encoder setThreadgroupMemoryLength: (NSUInteger)readU64(payload) atIndex: readU32(payload + 8)];
				}
				break;
			}
			default:
				skipUnknownCommand(opcode, ", and so are the dispatches after it");
				stateIsKnown = NO;
				break;
		}
	}
	[encoder endEncoding];
	return valid;
}

static id textureForReference(MTLSimApplicationContext* context, uint32_t reference) {
	id object = [context objectForReference: reference];
	return [object conformsToProtocol: @protocol(MTLTexture)] ? object : nil;
}

static id bufferForReference(MTLSimApplicationContext* context, uint32_t reference) {
	id object = [context objectForReference: reference];
	return [object conformsToProtocol: @protocol(MTLBuffer)] ? object : nil;
}

static MTLSize readSize(const uint8_t* bytes) {
	return MTLSizeMake((NSUInteger)readU64(bytes), (NSUInteger)readU64(bytes + 8), (NSUInteger)readU64(bytes + 16));
}

static MTLOrigin readOrigin(const uint8_t* bytes) {
	return MTLOriginMake((NSUInteger)readU64(bytes), (NSUInteger)readU64(bytes + 8), (NSUInteger)readU64(bytes + 16));
}

static BOOL encodeBlitSegment(MTLSimApplicationContext* context, id<MTLCommandBuffer> commandBuffer,
	const uint8_t* bytes, size_t length) {
	id<MTLBlitCommandEncoder> encoder = [commandBuffer blitCommandEncoder];
	BOOL valid = encoder != nil;
	for (size_t offset = 8; valid && offset < length;) {
		uint32_t opcode = readU32(bytes + offset), size = readU32(bytes + offset + 4);
		if (size < 8 || size > length - offset) {
			valid = NO;
			break;
		}
		const uint8_t* payload = bytes + offset + 8;
		size_t payloadLength = size - 8;
		offset += size;
		switch (opcode) {
			case kBlitUpdateFence:
			case kBlitWaitForFence: {
				// the 32-bit fence reference
				id<MTLFence> fence = payloadLength >= 4 ? [context fenceForReference: readU32(payload)] : nil;
				valid = fence != nil;
				if (valid && opcode == kBlitUpdateFence) {
					[encoder updateFence: fence];
				} else if (valid) {
					[encoder waitForFence: fence];
				}
				break;
			}
			case kBlitCopyBufferToBuffer: {
				// 32-bit source and destination references, then 64-bit source offset, destination offset and size
				valid = payloadLength >= 32;
				id source = valid ? [context objectForReference: readU32(payload)] : nil;
				id destination = valid ? [context objectForReference: readU32(payload + 4)] : nil;
				valid = [source conformsToProtocol: @protocol(MTLBuffer)] &&
					[destination conformsToProtocol: @protocol(MTLBuffer)];
				if (valid) {
					[encoder copyFromBuffer: source sourceOffset: (NSUInteger)readU64(payload + 8) toBuffer: destination
						destinationOffset: (NSUInteger)readU64(payload + 16) size: (NSUInteger)readU64(payload + 24)];
				}
				break;
			}
			case kBlitCopyBufferToTexture: {
				// buffer and texture references, offset, bytes per row and per image, size, origin, then 16-bit
				// slice and level and 32-bit options
				valid = payloadLength >= 88;
				id source = valid ? bufferForReference(context, readU32(payload)) : nil;
				id destination = valid ? textureForReference(context, readU32(payload + 4)) : nil;
				valid = source && destination;
				if (valid) {
					[encoder copyFromBuffer: source sourceOffset: (NSUInteger)readU64(payload + 8)
						sourceBytesPerRow: (NSUInteger)readU64(payload + 16)
						sourceBytesPerImage: (NSUInteger)readU64(payload + 24) sourceSize: readSize(payload + 32)
						toTexture: destination destinationSlice: readU16(payload + 80)
						destinationLevel: readU16(payload + 82) destinationOrigin: readOrigin(payload + 56)
						options: (MTLBlitOption)readU32(payload + 84)];
				}
				break;
			}
			case kBlitCopyTextureToBuffer: {
				// texture and buffer references, origin, size, offset, bytes per row and per image, then 16-bit slice
				// and level and 32-bit options
				valid = payloadLength >= 88;
				id source = valid ? textureForReference(context, readU32(payload)) : nil;
				id destination = valid ? bufferForReference(context, readU32(payload + 4)) : nil;
				valid = source && destination;
				if (valid) {
					[encoder copyFromTexture: source sourceSlice: readU16(payload + 80)
						sourceLevel: readU16(payload + 82) sourceOrigin: readOrigin(payload + 8)
						sourceSize: readSize(payload + 32) toBuffer: destination
						destinationOffset: (NSUInteger)readU64(payload + 56)
						destinationBytesPerRow: (NSUInteger)readU64(payload + 64)
						destinationBytesPerImage: (NSUInteger)readU64(payload + 72)
						options: (MTLBlitOption)readU32(payload + 84)];
				}
				break;
			}
			case kBlitCopyTextureRegion: {
				// texture references, source origin, size, destination origin, then 16-bit source slice and level and
				// destination slice and level
				valid = payloadLength >= 88;
				id source = valid ? textureForReference(context, readU32(payload)) : nil;
				id destination = valid ? textureForReference(context, readU32(payload + 4)) : nil;
				valid = source && destination;
				if (valid) {
					[encoder copyFromTexture: source sourceSlice: readU16(payload + 80)
						sourceLevel: readU16(payload + 82) sourceOrigin: readOrigin(payload + 8)
						sourceSize: readSize(payload + 32) toTexture: destination
						destinationSlice: readU16(payload + 84) destinationLevel: readU16(payload + 86)
						destinationOrigin: readOrigin(payload + 56)];
				}
				break;
			}
			case kBlitCopyTextureLevels: {
				// texture references, 16-bit source slice and level, destination slice and level, slice and level count
				valid = payloadLength >= 20;
				id source = valid ? textureForReference(context, readU32(payload)) : nil;
				id destination = valid ? textureForReference(context, readU32(payload + 4)) : nil;
				valid = source && destination;
				if (valid) {
					[encoder copyFromTexture: source sourceSlice: readU16(payload + 8)
						sourceLevel: readU16(payload + 10) toTexture: destination
						destinationSlice: readU16(payload + 12) destinationLevel: readU16(payload + 14)
						sliceCount: readU16(payload + 16) levelCount: readU16(payload + 18)];
				}
				break;
			}
			case kBlitGenerateMipmaps: {
				valid = payloadLength >= 4;
				id texture = valid ? textureForReference(context, readU32(payload)) : nil;
				valid = texture != nil;
				if (valid) {
					[encoder generateMipmapsForTexture: texture];
				}
				break;
			}
			case kBlitFillBuffer: {
				// buffer reference, 64-bit offset and length, the byte value
				valid = payloadLength >= 21;
				id buffer = valid ? bufferForReference(context, readU32(payload)) : nil;
				valid = buffer != nil;
				if (valid) {
					[encoder fillBuffer: buffer range: NSMakeRange((NSUInteger)readU64(payload + 4),
						(NSUInteger)readU64(payload + 12)) value: payload[20]];
				}
				break;
			}
			case kBlitOptimizeForGPU:
			case kBlitOptimizeLevelForCPU:
				// hints about a texture's layout; nothing to replay
				valid = payloadLength >= 4 && textureForReference(context, readU32(payload)) != nil;
				break;
			default:
				skipUnknownCommand(opcode, "");
				break;
		}
	}
	[encoder endEncoding];
	return valid;
}

static void sendCompletion(xpc_connection_t connection, uint64_t commandBufferRef, id<MTLCommandBuffer> commandBuffer,
	BOOL decoded) {
	MTLCommandBufferStatus status = decoded && commandBuffer ? [commandBuffer status] : MTLCommandBufferStatusError;
	uint64_t error = status == MTLCommandBufferStatusError ?
		(decoded && commandBuffer && [commandBuffer error] ? (uint64_t)[[commandBuffer error] code] :
		MTLCommandBufferErrorInternal) : 0;
	xpc_object_t scheduled = xpc_dictionary_create(NULL, NULL, 0);
	xpc_dictionary_set_uint64(scheduled, "messageType", 100);
	xpc_dictionary_set_uint64(scheduled, "commandBufferRef", commandBufferRef);
	xpc_connection_send_message(connection, scheduled);
	xpc_release(scheduled);

	xpc_object_t completed = xpc_dictionary_create(NULL, NULL, 0);
	xpc_dictionary_set_uint64(completed, "messageType", 101);
	xpc_dictionary_set_uint64(completed, "commandBufferRef", commandBufferRef);
	xpc_dictionary_set_double(completed, "startTime", decoded && commandBuffer ? [commandBuffer GPUStartTime] : 0);
	xpc_dictionary_set_double(completed, "endTime", decoded && commandBuffer ? [commandBuffer GPUEndTime] : 0);
	xpc_dictionary_set_uint64(completed, "status", status);
	xpc_dictionary_set_uint64(completed, "error", error);
	xpc_connection_send_message(connection, completed);
	xpc_release(completed);
}

// Encodes the signal and wait commands of a segment of events, NO if it has something else; Example (#bybylang): fn encode_events(seg) { for c in seg { c.op == SIGNAL ? signal(event(c[8]), u64(c[12])) : wait(event(c[8]), u64(c[12])) } }
static BOOL encodeEventSegment(MTLSimApplicationContext* context, id<MTLCommandBuffer> commandBuffer,
	const uint8_t* bytes, size_t length) {
	for (size_t offset = 8; offset < length;) {
		size_t remaining = length - offset;
		uint32_t opcode = remaining >= 8 ? readU32(bytes + offset) : 0;
		uint32_t size = remaining >= 8 ? readU32(bytes + offset + 4) : 0;
		if (size != 20 || size > remaining || (opcode != kEventSignal && opcode != kEventWait)) {
			return NO;
		}
		id<MTLSharedEvent> event = [context eventForReference: readU32(bytes + offset + 8)];
		if (!event) {
			return NO;
		}
		if (opcode == kEventSignal) {
			[commandBuffer encodeSignalEvent: event value: readU64(bytes + offset + 12)];
		} else {
			[commandBuffer encodeWaitForEvent: event value: readU64(bytes + offset + 12)];
		}
		offset += size;
	}
	return YES;
}

static void handleSubmission(xpc_connection_t connection, xpc_object_t request) {
	MTLSimApplicationContext* context = contextForConnection(connection);
	uint64_t commandBufferRef = xpc_dictionary_get_uint64(request, "commandBufferRef");
	xpc_object_t segments = xpc_dictionary_get_value(request, "segments");
	id<MTLCommandQueue> queue = context ? [context commandQueueForReference:
		xpc_dictionary_get_uint64(request, "commandQueue")] : nil;
	id<MTLCommandBuffer> commandBuffer = [queue commandBuffer];
	BOOL decoded = commandBuffer && segments && xpc_get_type(segments) == XPC_TYPE_ARRAY;
	for (size_t index = 0; decoded && index < xpc_array_get_count(segments); index++) {
		xpc_object_t segment = xpc_array_get_value(segments, index);
		const uint8_t* bytes = xpc_get_type(segment) == XPC_TYPE_DATA ? xpc_data_get_bytes_ptr(segment) : NULL;
		size_t available = bytes ? xpc_data_get_length(segment) : 0;
		// The data object is the client's whole segment buffer; the segment's own length says how much is used.
		size_t length = available >= 8 ? readU32(bytes) : 0;
		if (length < 8 || length > available) {
			decoded = NO;
			break;
		}
		switch (readU32(bytes + 4)) {
			case kSegmentRender:
				decoded = encodeRenderSegment(context, commandBuffer, bytes, length);
				break;
			case kSegmentCompute:
				decoded = encodeComputeSegment(context, commandBuffer, bytes, length);
				break;
			case kSegmentBlit:
				decoded = encodeBlitSegment(context, commandBuffer, bytes, length);
				break;
			case kSegmentEvent:
				decoded = encodeEventSegment(context, commandBuffer, bytes, length);
				break;
			default:
				decoded = NO;
				break;
		}
	}
	if (!decoded) {
		sendCompletion(connection, commandBufferRef, nil, NO);
		return;
	}
	xpc_retain(connection);
	[commandBuffer addCompletedHandler: ^(id<MTLCommandBuffer> completed) {
		sendCompletion(connection, commandBufferRef, completed, YES);
		xpc_release(connection);
	}];
	[commandBuffer commit];
}

// Texture region records (messages 9 and 10): the operation and record length, the 32-bit texture reference at 8,
// the region origin and size as 64-bit values from 12, then the 64-bit mipmap level (60), slice (68), bytes per
// row (76) and bytes per image (84, 0 for a 2D region). A replaceRegion record (operation 2) carries the pixels from
// 92. A getBytes record (operation 5) has the number of bytes to write into the request's shared memory at 92.
static id<MTLTexture> textureForRegionRecord(MTLSimApplicationContext* context, const uint8_t* bytes,
	MTLRegion* region, NSUInteger* level, NSUInteger* slice, NSUInteger* bytesPerRow) {
	id texture = [context objectForReference: readU32(bytes + 8)];
	if (![texture conformsToProtocol: @protocol(MTLTexture)]) {
		return nil;
	}
	*region = MTLRegionMake3D((NSUInteger)readU64(bytes + 12), (NSUInteger)readU64(bytes + 20),
		(NSUInteger)readU64(bytes + 28), (NSUInteger)readU64(bytes + 36), (NSUInteger)readU64(bytes + 44),
		(NSUInteger)readU64(bytes + 52));
	*level = (NSUInteger)readU64(bytes + 60);
	*slice = (NSUInteger)readU64(bytes + 68);
	*bytesPerRow = (NSUInteger)readU64(bytes + 76);
	if (region->size.width == 0 || region->size.height == 0 || region->size.depth == 0 || *bytesPerRow == 0 ||
		region->size.height > SIZE_MAX / *bytesPerRow / region->size.depth) {
		return nil;
	}
	return texture;
}

static void handleReplaceRegion(xpc_connection_t connection, xpc_object_t request, xpc_object_t reply) {
	MTLSimApplicationContext* context = contextForConnection(connection);
	size_t length = 0;
	const uint8_t* bytes = xpc_dictionary_get_data(request, "command", &length);
	MTLRegion region;
	NSUInteger level, slice, bytesPerRow;
	id<MTLTexture> texture = context && bytes && length >= 92 && readU32(bytes) == 2 && readU32(bytes + 4) == length ?
		textureForRegionRecord(context, bytes, &region, &level, &slice, &bytesPerRow) : nil;
	uint64_t rowsBytes = texture ? (uint64_t)bytesPerRow * region.size.height : 0;
	uint64_t bytesPerImage = texture ? readU64(bytes + 84) : 0;
	if (bytesPerImage == 0 && region.size.depth == 1) {
		bytesPerImage = rowsBytes;
	}
	// The pixels end with the last row of the last image, which is not padded to the bytes per row: a 450x450 BGRA
	// upload with 1808 bytes per row was 92 + 449 * 1808 + 1800 bytes. They are copied into whole rows when short.
	uint64_t available = length - 92;
	uint64_t whole = texture && bytesPerImage >= rowsBytes && region.size.depth <= UINT64_MAX / bytesPerImage ?
		bytesPerImage * region.size.depth : 0;
	if (!texture || whole == 0 || whole > SIZE_MAX || available + bytesPerRow <= whole) {
		setError(reply, "failed to replace texture region");
		return;
	}
	const uint8_t* pixels = bytes + 92;
	uint8_t* padded = NULL;
	if (available < whole) {
		padded = calloc(1, (size_t)whole);
		if (!padded) {
			setError(reply, "failed to replace texture region");
			return;
		}
		memcpy(padded, pixels, (size_t)available);
		pixels = padded;
	}
	[texture replaceRegion: region mipmapLevel: level slice: slice withBytes: pixels bytesPerRow: bytesPerRow
		bytesPerImage: (NSUInteger)bytesPerImage];
	free(padded);
}

static void handleGetBytes(xpc_connection_t connection, xpc_object_t request, xpc_object_t reply) {
	MTLSimApplicationContext* context = contextForConnection(connection);
	size_t length = 0;
	const uint8_t* bytes = xpc_dictionary_get_data(request, "command", &length);
	xpc_object_t sharedMemory = xpc_dictionary_get_value(request, "sharedMem");
	MTLRegion region;
	NSUInteger level, slice, bytesPerRow;
	id<MTLTexture> texture = context && bytes && length >= 100 && readU32(bytes) == 5 && readU32(bytes + 4) == length &&
		sharedMemory && xpc_get_type(sharedMemory) == XPC_TYPE_SHMEM ?
		textureForRegionRecord(context, bytes, &region, &level, &slice, &bytesPerRow) : nil;
	void* mapping = NULL;
	size_t mappedLength = texture ? xpc_shmem_map(sharedMemory, &mapping) : 0;
	uint64_t bytesPerImage = texture ? readU64(bytes + 84) : 0;
	uint64_t wanted = texture ? readU64(bytes + 92) : 0;
	// The client asks only for the bytes it keeps: the last row of the last image is not padded to the bytes per
	// row (a 1x1 RGBA16Float read with 64 bytes per row asked for 8 bytes). Such a read goes through a buffer of
	// whole rows.
	uint64_t needed = texture ? (uint64_t)bytesPerRow * region.size.height * region.size.depth : 0;
	if (!texture || !mapping || wanted > mappedLength || wanted == 0 || needed - bytesPerRow >= wanted) {
		if (mapping) {
			munmap(mapping, mappedLength);
		}
		setError(reply, "failed to read texture region");
		return;
	}
	void* rows = needed > wanted ? malloc((size_t)needed) : mapping;
	if (!rows) {
		munmap(mapping, mappedLength);
		setError(reply, "failed to read texture region");
		return;
	}
	[texture getBytes: rows bytesPerRow: bytesPerRow bytesPerImage: (NSUInteger)bytesPerImage fromRegion: region
		mipmapLevel: level slice: slice];
	if (rows != mapping) {
		memcpy(mapping, rows, (size_t)wanted);
		free(rows);
	}
	munmap(mapping, mappedLength);
}

// newSharedEventHandle (message 17): the reply has a port for the event named by eventRef; Example (#bybylang): fn event_port(q, r) { r.eventPort = event(q.eventRef).handle().port() ?? error }
static void handleEventHandle(xpc_connection_t connection, xpc_object_t request, xpc_object_t reply) {
	id<MTLSharedEvent> event = [contextForConnection(connection) eventForReference:
		xpc_dictionary_get_uint64(request, "eventRef")];
	MTLSharedEventHandle* handle = [[event newSharedEventHandle] autorelease];
	mach_port_t port = reply && handle ? [handle copyEventPort] : MACH_PORT_NULL;
	if (port == MACH_PORT_NULL) {
		setError(reply, "failed to share event");
		return;
	}
	xpc_dictionary_set_mach_send(reply, "eventPort", port);
	mach_port_deallocate(mach_task_self(), port);
}

// newSharedEventWithHandle: (message 18): the event of a port from a message 17 reply, perhaps of another render host; Example (#bybylang): fn event_from_port(q, r) { r.replyData = add(device.event(handle(q.eventPort)), q.command[8]) ?? error }
static void handleEventWithHandle(xpc_connection_t connection, xpc_object_t request, xpc_object_t reply) {
	MTLSimApplicationContext* context = contextForConnection(connection);
	size_t length = 0;
	const uint8_t* bytes = xpc_dictionary_get_data(request, "command", &length);
	mach_port_t port = xpc_dictionary_copy_mach_send(request, "eventPort");
	MTLSharedEventHandle* handle = [[[MTLSharedEventHandle alloc] initWithEventPort: port] autorelease];
	if (port != MACH_PORT_NULL) {
		mach_port_deallocate(mach_task_self(), port);
	}
	id<MTLSharedEvent> event = handle && bytes && length == 12 && readU32(bytes) == 40 ?
		[[[context device] newSharedEventWithHandle: handle] autorelease] : nil;
	uint64_t reference = [context addObject: event requestedReference: event ? readU32(bytes + 8) : 0];
	if (reference) {
		setReplyReference(reply, reference, NULL, 0);
	} else {
		setError(reply, "failed to open shared event");
	}
}

// newSharedTextureWithDescriptor: (message 19): the texture's reference and the surface that other processes find it by; Example (#bybylang): fn shared_texture(q, r) { (t, s) = new_shared_texture(q.command); r.replyData = t; r.iosurfaceXPCObject = s.xpc() }
static void handleSharedTexture(xpc_connection_t connection, xpc_object_t request, xpc_object_t reply) {
	size_t length = 0;
	const uint8_t* bytes = xpc_dictionary_get_data(request, "command", &length);
	IOSurfaceRef surface = NULL;
	uint64_t reference = reply && bytes && length >= 4 && readU32(bytes) == 42 ?
		[contextForConnection(connection) createSharedTextureFromCommand: bytes length: length surface: &surface] : 0;
	xpc_object_t object = reference ? IOSurfaceCreateXPCObject(surface) : NULL;
	if (object) {
		setReplyReference(reply, reference, NULL, 0);
		xpc_dictionary_set_value(reply, "iosurfaceXPCObject", object);
		xpc_release(object);
	} else {
		setError(reply, "failed to create shared texture");
	}
	if (surface) {
		CFRelease(surface);
	}
}

// waitUntilSignaledValue:timeoutMS: (message 51): replies from another thread once the event has the value or the time is over, as the signal may come in on connectionQueue(); Example (#bybylang): fn wait(q, r) { c = q.command; spawn { r.replyData = event(c[8]).wait(u64(c[12]), u64(c[20])); send(r) } }
static void handleEventWait(xpc_connection_t connection, xpc_object_t request, xpc_object_t reply) {
	size_t length = 0;
	const uint8_t* bytes = xpc_dictionary_get_data(request, "command", &length);
	id<MTLSharedEvent> event = bytes && length == 28 && readU32(bytes) == 45 ?
		[contextForConnection(connection) eventForReference: readU32(bytes + 8)] : nil;
	uint64_t value = event ? readU64(bytes + 12) : 0;
	uint64_t milliseconds = event ? readU64(bytes + 20) : 0;
	xpc_retain(connection);
	xpc_retain(reply);
	// The block retains the event.
	dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
		BOOL reached = [event waitUntilSignaledValue: value timeoutMS: milliseconds];
		setReplyNumbers(reply, (uint64_t[]){reached}, 1);
		xpc_connection_send_message(connection, reply);
		xpc_release(reply);
		xpc_release(connection);
	});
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
		case 6:
			handleSubmission(connection, request);
			break;
		case 9:
			handleReplaceRegion(connection, request, reply);
			break;
		case 10:
			handleGetBytes(connection, request, reply);
			break;
		case 17:
			handleEventHandle(connection, request, reply);
			break;
		case 18:
			handleEventWithHandle(connection, request, reply);
			break;
		case 19:
			handleSharedTexture(connection, request, reply);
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
			if (reply && xpc_dictionary_get_uint64(event, "messageType") == 51) {
				handleEventWait(connection, event, reply);
				xpc_release(reply);
				return;
			}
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
