// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <MetalKit/MTKModel.h>
#import <Metal/stubs.h>
#include <stdarg.h>
#include <string.h>

const MTKModelError MTKModelErrorDomain = @"MTKModelErrorDomain";
const MTKModelError MTKModelErrorKey = @"MTKModelErrorKey";

enum {
	kMTKMaxVertexAttributes = 31,
	kMTKMaxVertexBuffers = 31,
};

typedef struct {
	MTLVertexFormat metal;
	MDLVertexFormat modelIO;
} MTKVertexFormatMapping;

static const MTKVertexFormatMapping kMTKVertexFormatMap[] = {
	{ MTLVertexFormatUChar, MDLVertexFormatUChar },
	{ MTLVertexFormatUChar2, MDLVertexFormatUChar2 },
	{ MTLVertexFormatUChar3, MDLVertexFormatUChar3 },
	{ MTLVertexFormatUChar4, MDLVertexFormatUChar4 },

	{ MTLVertexFormatChar, MDLVertexFormatChar },
	{ MTLVertexFormatChar2, MDLVertexFormatChar2 },
	{ MTLVertexFormatChar3, MDLVertexFormatChar3 },
	{ MTLVertexFormatChar4, MDLVertexFormatChar4 },

	{ MTLVertexFormatUCharNormalized, MDLVertexFormatUCharNormalized },
	{ MTLVertexFormatUChar2Normalized, MDLVertexFormatUChar2Normalized },
	{ MTLVertexFormatUChar3Normalized, MDLVertexFormatUChar3Normalized },
	{ MTLVertexFormatUChar4Normalized, MDLVertexFormatUChar4Normalized },

	{ MTLVertexFormatCharNormalized, MDLVertexFormatCharNormalized },
	{ MTLVertexFormatChar2Normalized, MDLVertexFormatChar2Normalized },
	{ MTLVertexFormatChar3Normalized, MDLVertexFormatChar3Normalized },
	{ MTLVertexFormatChar4Normalized, MDLVertexFormatChar4Normalized },

	{ MTLVertexFormatUShort, MDLVertexFormatUShort },
	{ MTLVertexFormatUShort2, MDLVertexFormatUShort2 },
	{ MTLVertexFormatUShort3, MDLVertexFormatUShort3 },
	{ MTLVertexFormatUShort4, MDLVertexFormatUShort4 },

	{ MTLVertexFormatShort, MDLVertexFormatShort },
	{ MTLVertexFormatShort2, MDLVertexFormatShort2 },
	{ MTLVertexFormatShort3, MDLVertexFormatShort3 },
	{ MTLVertexFormatShort4, MDLVertexFormatShort4 },

	{ MTLVertexFormatUShortNormalized, MDLVertexFormatUShortNormalized },
	{ MTLVertexFormatUShort2Normalized, MDLVertexFormatUShort2Normalized },
	{ MTLVertexFormatUShort3Normalized, MDLVertexFormatUShort3Normalized },
	{ MTLVertexFormatUShort4Normalized, MDLVertexFormatUShort4Normalized },

	{ MTLVertexFormatShortNormalized, MDLVertexFormatShortNormalized },
	{ MTLVertexFormatShort2Normalized, MDLVertexFormatShort2Normalized },
	{ MTLVertexFormatShort3Normalized, MDLVertexFormatShort3Normalized },
	{ MTLVertexFormatShort4Normalized, MDLVertexFormatShort4Normalized },

	{ MTLVertexFormatHalf, MDLVertexFormatHalf },
	{ MTLVertexFormatHalf2, MDLVertexFormatHalf2 },
	{ MTLVertexFormatHalf3, MDLVertexFormatHalf3 },
	{ MTLVertexFormatHalf4, MDLVertexFormatHalf4 },

	{ MTLVertexFormatFloat, MDLVertexFormatFloat },
	{ MTLVertexFormatFloat2, MDLVertexFormatFloat2 },
	{ MTLVertexFormatFloat3, MDLVertexFormatFloat3 },
	{ MTLVertexFormatFloat4, MDLVertexFormatFloat4 },

	{ MTLVertexFormatInt, MDLVertexFormatInt },
	{ MTLVertexFormatInt2, MDLVertexFormatInt2 },
	{ MTLVertexFormatInt3, MDLVertexFormatInt3 },
	{ MTLVertexFormatInt4, MDLVertexFormatInt4 },

	{ MTLVertexFormatUInt, MDLVertexFormatUInt },
	{ MTLVertexFormatUInt2, MDLVertexFormatUInt2 },
	{ MTLVertexFormatUInt3, MDLVertexFormatUInt3 },
	{ MTLVertexFormatUInt4, MDLVertexFormatUInt4 },

	{ MTLVertexFormatInt1010102Normalized, MDLVertexFormatInt1010102Normalized },
	{ MTLVertexFormatUInt1010102Normalized, MDLVertexFormatUInt1010102Normalized },
};

__attribute__((visibility("hidden")))
static void MTKModelSetError(NSError** error, NSString* format, ...)
{
	if (error == NULL) {
		return;
	}
	va_list args;
	va_start(args, format);
	NSString* description = [[[NSString alloc] initWithFormat: format arguments: args] autorelease];
	va_end(args);

	*error = [NSError errorWithDomain: MTKModelErrorDomain
	                             code: 0
	                         userInfo: @{
		NSLocalizedDescriptionKey: description,
		MTKModelErrorKey: description,
	}];
}

MDLVertexFormat MTKModelIOVertexFormatFromMetal(MTLVertexFormat vertexFormat)
{
	for (size_t i = 0; i < sizeof(kMTKVertexFormatMap) / sizeof(*kMTKVertexFormatMap); i++) {
		if (kMTKVertexFormatMap[i].metal == vertexFormat) {
			return kMTKVertexFormatMap[i].modelIO;
		}
	}
	return MDLVertexFormatInvalid;
}

MTLVertexFormat MTKMetalVertexFormatFromModelIO(MDLVertexFormat vertexFormat)
{
	for (size_t i = 0; i < sizeof(kMTKVertexFormatMap) / sizeof(*kMTKVertexFormatMap); i++) {
		if (kMTKVertexFormatMap[i].modelIO == vertexFormat) {
			return kMTKVertexFormatMap[i].metal;
		}
	}
	return MTLVertexFormatInvalid;
}

MDLVertexDescriptor* MTKModelIOVertexDescriptorFromMetal(MTLVertexDescriptor* metalDescriptor)
{
	return MTKModelIOVertexDescriptorFromMetalWithError(metalDescriptor, NULL);
}

static MDLVertexDescriptor* MTKCreateEmptyMDLVertexDescriptor(void)
{
	MDLVertexDescriptor* result = [[[MDLVertexDescriptor alloc] init] autorelease];
	NSMutableArray<MDLVertexAttribute*>* mdlAttributes = [NSMutableArray arrayWithCapacity: kMTKMaxVertexAttributes];
	for (NSUInteger i = 0; i < kMTKMaxVertexAttributes; i++) {
		MDLVertexAttribute* mdlAttr = [[MDLVertexAttribute alloc] init];
		mdlAttr.name = @"";
		mdlAttr.format = MDLVertexFormatInvalid;
		mdlAttr.offset = 0;
		mdlAttr.bufferIndex = 0;
		[mdlAttributes addObject: mdlAttr];
		[mdlAttr release];
	}
	NSMutableArray<MDLVertexBufferLayout*>* mdlLayouts = [NSMutableArray arrayWithCapacity: kMTKMaxVertexBuffers];
	for (NSUInteger i = 0; i < kMTKMaxVertexBuffers; i++) {
		MDLVertexBufferLayout* mdlLayout = [[MDLVertexBufferLayout alloc] init];
		mdlLayout.stride = 0;
		[mdlLayouts addObject: mdlLayout];
		[mdlLayout release];
	}
	result.attributes = mdlAttributes;
	result.layouts = mdlLayouts;
	return result;
}

MDLVertexDescriptor* MTKModelIOVertexDescriptorFromMetalWithError(MTLVertexDescriptor* metalDescriptor, NSError** error)
{
	MDLVertexDescriptor* result = MTKCreateEmptyMDLVertexDescriptor();
	if (metalDescriptor == nil) {
		MTKModelSetError(error, @"MTKModelIOVertexDescriptorFromMetal: metalDescriptor is nil");
		return result;
	}

	for (NSUInteger i = 0; i < kMTKMaxVertexAttributes; i++) {
		MTLVertexAttributeDescriptor* attr = metalDescriptor.attributes[i];
		if (attr.format == MTLVertexFormatInvalid) {
			continue;
		}
		if (MTKModelIOVertexFormatFromMetal(attr.format) == MDLVertexFormatInvalid) {
			MTKModelSetError(error, @"MTKModelIOVertexDescriptorFromMetal: unsupported MTLVertexFormat %lu at attribute %lu",
			                 (unsigned long)attr.format, (unsigned long)i);
			return result;
		}
		if (attr.bufferIndex >= kMTKMaxVertexBuffers) {
			MTKModelSetError(error, @"MTKModelIOVertexDescriptorFromMetal: bufferIndex %lu exceeds maximum (%u) at attribute %lu",
			                 (unsigned long)attr.bufferIndex, kMTKMaxVertexBuffers - 1, (unsigned long)i);
			return result;
		}
	}

	NSArray<MDLVertexAttribute*>* mdlAttributes = result.attributes;
	for (NSUInteger i = 0; i < kMTKMaxVertexAttributes; i++) {
		MTLVertexAttributeDescriptor* mtlAttr = metalDescriptor.attributes[i];
		MDLVertexAttribute* mdlAttr = mdlAttributes[i];
		mdlAttr.format = MTKModelIOVertexFormatFromMetal(mtlAttr.format);
		mdlAttr.offset = mtlAttr.offset;
		mdlAttr.bufferIndex = mtlAttr.bufferIndex;
	}

	NSArray<MDLVertexBufferLayout*>* mdlLayouts = result.layouts;
	for (NSUInteger i = 0; i < kMTKMaxVertexBuffers; i++) {
		mdlLayouts[i].stride = metalDescriptor.layouts[i].stride;
	}

	return result;
}

MTLVertexDescriptor* MTKMetalVertexDescriptorFromModelIO(MDLVertexDescriptor* modelIODescriptor)
{
	return MTKMetalVertexDescriptorFromModelIOWithError(modelIODescriptor, NULL);
}

MTLVertexDescriptor* MTKMetalVertexDescriptorFromModelIOWithError(MDLVertexDescriptor* modelIODescriptor, NSError** error)
{
	if (modelIODescriptor == nil) {
		MTKModelSetError(error, @"MTKMetalVertexDescriptorFromModelIO: modelIODescriptor is nil");
		return nil;
	}

	MTLVertexDescriptor* result = [MTLVertexDescriptor vertexDescriptor];

	NSArray<MDLVertexAttribute*>* mdlAttributes = modelIODescriptor.attributes;
	for (NSUInteger i = 0; i < mdlAttributes.count; i++) {
		MDLVertexAttribute* mdlAttr = mdlAttributes[i];
		if (mdlAttr.format == MDLVertexFormatInvalid) {
			continue;
		}
		if (i >= kMTKMaxVertexAttributes) {
			MTKModelSetError(error, @"MTKMetalVertexDescriptorFromModelIO: attribute index %lu exceeds maximum (%u)",
			                 (unsigned long)i, kMTKMaxVertexAttributes - 1);
			return nil;
		}
		if (mdlAttr.bufferIndex >= kMTKMaxVertexBuffers) {
			MTKModelSetError(error, @"MTKMetalVertexDescriptorFromModelIO: bufferIndex %lu exceeds maximum (%u) at attribute %lu",
			                 (unsigned long)mdlAttr.bufferIndex, kMTKMaxVertexBuffers - 1, (unsigned long)i);
			return nil;
		}
		MTLVertexFormat mtlFormat = MTKMetalVertexFormatFromModelIO(mdlAttr.format);
		if (mtlFormat == MTLVertexFormatInvalid) {
			MTKModelSetError(error, @"MTKMetalVertexDescriptorFromModelIO: unsupported MDLVertexFormat 0x%lx at attribute %lu",
			                 (unsigned long)mdlAttr.format, (unsigned long)i);
			return nil;
		}
		MTLVertexAttributeDescriptor* mtlAttr = result.attributes[i];
		mtlAttr.format = mtlFormat;
		mtlAttr.offset = mdlAttr.offset;
		mtlAttr.bufferIndex = mdlAttr.bufferIndex;
	}

	NSArray<MDLVertexBufferLayout*>* mdlLayouts = modelIODescriptor.layouts;
	for (NSUInteger i = 0; i < mdlLayouts.count; i++) {
		MDLVertexBufferLayout* mdlLayout = mdlLayouts[i];
		if (mdlLayout.stride == 0) {
			continue;
		}
		if (i >= kMTKMaxVertexBuffers) {
			MTKModelSetError(error, @"MTKMetalVertexDescriptorFromModelIO: layout index %lu exceeds maximum (%u)",
			                 (unsigned long)i, kMTKMaxVertexBuffers - 1);
			return nil;
		}
		result.layouts[i].stride = mdlLayout.stride;
	}

	return result;
}

#if DARLING_METAL_ENABLED

enum {
	kMTKZoneBufferAlignment = 16,
};

static inline NSUInteger MTKAlignUp(NSUInteger value, NSUInteger alignment)
{
	NSUInteger remainder = value % alignment;
	if (remainder == 0) {
		return value;
	}
	NSUInteger pad = alignment - remainder;
	if (value > NSUIntegerMax - pad) {
		return NSUIntegerMax;
	}
	return value + pad;
}

@interface MDLMeshBufferMap (MTKPrivate)
- (instancetype)initWithBytes: (void*)bytes deallocator: (void (^)(void))deallocator;
- (void*)bytes;
@end

__attribute__((visibility("hidden")))
@interface _MTKMeshBufferMap : MDLMeshBufferMap
- (instancetype)initWithBytes: (void*)bytes deallocator: (void (^)(void))deallocator;
@end

@implementation _MTKMeshBufferMap {
	void* _bytes;
	void (^_deallocator)(void);
}

- (instancetype)initWithBytes: (void*)bytes deallocator: (void (^)(void))deallocator
{
	self = [super init];
	if (self != nil) {
		_bytes = bytes;
		_deallocator = [deallocator copy];
	}
	return self;
}

- (void*)bytes
{
	return _bytes;
}

- (void)dealloc
{
	if (_deallocator != nil) {
		_deallocator();
		[_deallocator release];
	}
	[super dealloc];
}

@end

@interface MTKMeshBuffer ()
- (instancetype)_initWithLength: (NSUInteger)length
                      allocator: (MTKMeshBufferAllocator*)allocator
                           zone: (id<MDLMeshBufferZone>)zone
                         buffer: (id<MTLBuffer>)buffer
                         offset: (NSUInteger)offset
                           type: (MDLMeshBufferType)type;
@end

__attribute__((visibility("hidden")))
@interface _MTKMeshBufferZone : NSObject <MDLMeshBufferZone>
- (instancetype)initWithCapacity: (NSUInteger)capacity allocator: (MTKMeshBufferAllocator*)allocator;
- (MTKMeshBuffer*)allocateBufferWithLength: (NSUInteger)length type: (MDLMeshBufferType)type;
@end

@implementation _MTKMeshBufferZone {
	NSUInteger _capacity;
	NSUInteger _nextOffset;
	MTKMeshBufferAllocator* _allocator;
	id<MTLBuffer> _buffer;
}

@synthesize capacity = _capacity;
@synthesize allocator = _allocator;

- (instancetype)initWithCapacity: (NSUInteger)capacity allocator: (MTKMeshBufferAllocator*)allocator
{
	self = [super init];
	if (self != nil) {
		NSUInteger allocLength = capacity > 0 ? capacity : 1;
		_buffer = [allocator.device newBufferWithLength: allocLength options: MTLResourceStorageModeShared];
		if (_buffer == nil) {
			[self release];
			return nil;
		}
		_capacity = capacity;
		_nextOffset = 0;
		_allocator = [allocator retain];
	}
	return self;
}

- (void)dealloc
{
	[_buffer release];
	[_allocator release];
	[super dealloc];
}

- (MTKMeshBuffer*)allocateBufferWithLength: (NSUInteger)length type: (MDLMeshBufferType)type
{
	@synchronized (self) {
		NSUInteger offset = MTKAlignUp(_nextOffset, kMTKZoneBufferAlignment);
		if (offset == NSUIntegerMax && _nextOffset > NSUIntegerMax - (kMTKZoneBufferAlignment - 1)) {
			return nil;
		}
		if (offset > _capacity || length > _capacity - offset) {
			return nil;
		}
		MTKMeshBuffer* meshBuffer = [[MTKMeshBuffer alloc] _initWithLength: length
		                                                         allocator: _allocator
		                                                              zone: self
		                                                            buffer: _buffer
		                                                            offset: offset
		                                                              type: type];
		if (meshBuffer != nil) {
			_nextOffset = offset + length;
		}
		return meshBuffer;
	}
}

@end

@implementation MTKMeshBufferAllocator {
	id<MTLDevice> _device;
}

@synthesize device = _device;

- (instancetype)init
{
	[self doesNotRecognizeSelector: _cmd];
	[self release];
	return nil;
}

- (instancetype)initWithDevice: (id<MTLDevice>)device
{
	if (device == nil) {
		[self release];
		return nil;
	}
	self = [super init];
	if (self != nil) {
		_device = [device retain];
	}
	return self;
}

- (void)dealloc
{
	[_device release];
	[super dealloc];
}

- (id<MDLMeshBufferZone>)newZone: (NSUInteger)capacity
{
	return [[_MTKMeshBufferZone alloc] initWithCapacity: capacity allocator: self];
}

- (id<MDLMeshBufferZone>)newZoneForBuffersWithSize: (NSArray<NSNumber*>*)sizes
                                           andType: (NSArray<NSNumber*>*)types
{
	if (sizes == nil || types == nil || sizes.count != types.count) {
		return nil;
	}
	NSUInteger total = 0;
	for (NSNumber* sizeNum in sizes) {
		NSUInteger size = sizeNum.unsignedIntegerValue;
		NSUInteger aligned = MTKAlignUp(size, kMTKZoneBufferAlignment);
		if (aligned == NSUIntegerMax && size > NSUIntegerMax - (kMTKZoneBufferAlignment - 1)) {
			return nil;
		}
		if (total > NSUIntegerMax - aligned) {
			return nil;
		}
		total += aligned;
	}
	return [self newZone: total];
}

- (id<MDLMeshBuffer>)newBuffer: (NSUInteger)length type: (MDLMeshBufferType)type
{
	NSUInteger allocLength = length > 0 ? length : 1;
	id<MTLBuffer> mtlBuffer = [_device newBufferWithLength: allocLength options: MTLResourceStorageModeShared];
	if (mtlBuffer == nil) {
		return nil;
	}
	MTKMeshBuffer* meshBuffer = [[MTKMeshBuffer alloc] _initWithLength: length
	                                                         allocator: self
	                                                              zone: nil
	                                                            buffer: mtlBuffer
	                                                            offset: 0
	                                                              type: type];
	[mtlBuffer release];
	return meshBuffer;
}

- (id<MDLMeshBuffer>)newBufferWithData: (NSData*)data type: (MDLMeshBufferType)type
{
	if (data == nil || (data.length > 0 && data.bytes == NULL)) {
		return nil;
	}
	MTKMeshBuffer* meshBuffer = (MTKMeshBuffer*)[self newBuffer: data.length type: type];
	if (meshBuffer != nil && data.length > 0) {
		if ([meshBuffer.buffer contents] == NULL) {
			[meshBuffer release];
			return nil;
		}
		[meshBuffer fillData: data offset: 0];
	}
	return meshBuffer;
}

- (id<MDLMeshBuffer>)newBufferFromZone: (id<MDLMeshBufferZone>)zone
                                length: (NSUInteger)length
                                  type: (MDLMeshBufferType)type
{
	if (zone == nil) {
		return [self newBuffer: length type: type];
	}
	if (![zone isKindOfClass: [_MTKMeshBufferZone class]] || zone.allocator != self) {
		return nil;
	}
	return [(_MTKMeshBufferZone*)zone allocateBufferWithLength: length type: type];
}

- (id<MDLMeshBuffer>)newBufferFromZone: (id<MDLMeshBufferZone>)zone
                                  data: (NSData*)data
                                  type: (MDLMeshBufferType)type
{
	if (data == nil || (data.length > 0 && data.bytes == NULL)) {
		return nil;
	}
	MTKMeshBuffer* meshBuffer = (MTKMeshBuffer*)[self newBufferFromZone: zone length: data.length type: type];
	if (meshBuffer != nil && data.length > 0) {
		if ([meshBuffer.buffer contents] == NULL) {
			[meshBuffer release];
			return nil;
		}
		[meshBuffer fillData: data offset: 0];
	}
	return meshBuffer;
}

@end

@implementation MTKMeshBuffer {
	NSUInteger _length;
	MTKMeshBufferAllocator* _allocator;
	id<MDLMeshBufferZone> _zone;
	id<MTLBuffer> _buffer;
	NSUInteger _offset;
	MDLMeshBufferType _type;
	NSString* _name;
}

@synthesize length = _length;
@synthesize allocator = _allocator;
@synthesize zone = _zone;
@synthesize buffer = _buffer;
@synthesize offset = _offset;
@synthesize type = _type;
@synthesize name = _name;

- (instancetype)init
{
	[self doesNotRecognizeSelector: _cmd];
	[self release];
	return nil;
}

- (instancetype)_initWithLength: (NSUInteger)length
                      allocator: (MTKMeshBufferAllocator*)allocator
                           zone: (id<MDLMeshBufferZone>)zone
                         buffer: (id<MTLBuffer>)buffer
                         offset: (NSUInteger)offset
                           type: (MDLMeshBufferType)type
{
	self = [super init];
	if (self != nil) {
		_length = length;
		_allocator = [allocator retain];
		_zone = [zone retain];
		_buffer = [buffer retain];
		_offset = offset;
		_type = type;
		_name = [@"" copy];
	}
	return self;
}

- (void)dealloc
{
	[_name release];
	[_buffer release];
	[_zone release];
	[_allocator release];
	[super dealloc];
}

- (void)setName: (NSString*)name
{
	if (_name != name) {
		[_name release];
		_name = [(name ?: @"") copy];
	}
}

- (void)fillData: (NSData*)data offset: (NSUInteger)offset
{
	if (data == nil || data.length == 0 || data.bytes == NULL || offset >= _length) {
		return;
	}
	void* base = [_buffer contents];
	if (base == NULL) {
		return;
	}
	NSUInteger available = _length - offset;
	NSUInteger copyLength = data.length < available ? data.length : available;
	memcpy((uint8_t*)base + _offset + offset, data.bytes, copyLength);
}

- (MDLMeshBufferMap*)map
{
	void* base = [_buffer contents];
	void* bytes = base != NULL ? ((uint8_t*)base + _offset) : NULL;
	void (^deallocator)(void) = ^{
		(void)self;
	};
	if ([MDLMeshBufferMap instancesRespondToSelector: @selector(initWithBytes:deallocator:)]) {
		return [[[MDLMeshBufferMap alloc] initWithBytes: bytes deallocator: deallocator] autorelease];
	}
	return [[[_MTKMeshBufferMap alloc] initWithBytes: bytes deallocator: deallocator] autorelease];
}

- (id)copyWithZone: (NSZone*)zone
{
	MTKMeshBuffer* copy = nil;
	if (_zone != nil) {
		copy = (MTKMeshBuffer*)[_allocator newBufferFromZone: _zone length: _length type: _type];
	}
	if (copy == nil) {
		copy = (MTKMeshBuffer*)[_allocator newBuffer: _length type: _type];
	}
	if (copy != nil && _length > 0) {
		void* src = [_buffer contents];
		void* dst = [copy.buffer contents];
		if (src != NULL && dst != NULL) {
			memcpy((uint8_t*)dst + copy.offset, (const uint8_t*)src + _offset, _length);
		}
	}
	if (copy != nil) {
		copy.name = _name;
	}
	return copy;
}

@end

@interface MDLSubmesh (MTKPrivate)
- (nullable instancetype)initWithMDLSubmesh: (MDLSubmesh*)submesh
                                  indexType: (MDLIndexBitDepth)indexType
                               geometryType: (MDLGeometryType)geometryType;
@end

static BOOL MTKPrimitiveTypeFromGeometryType(MDLGeometryType geometryType, MTLPrimitiveType* outType)
{
	switch (geometryType) {
		case MDLGeometryTypePoints:
			*outType = MTLPrimitiveTypePoint;
			return YES;
		case MDLGeometryTypeLines:
			*outType = MTLPrimitiveTypeLine;
			return YES;
		case MDLGeometryTypeTriangles:
			*outType = MTLPrimitiveTypeTriangle;
			return YES;
		case MDLGeometryTypeTriangleStrips:
			*outType = MTLPrimitiveTypeTriangleStrip;
			return YES;
		default:
			return NO;
	}
}

static MTKMeshBuffer* MTKWidenUInt8IndexBuffer(MTKMeshBuffer* srcBuffer, NSUInteger indexCount, NSError** error)
{
	if (indexCount > NSUIntegerMax / sizeof(uint16_t) || srcBuffer.length < indexCount) {
		MTKModelSetError(error, @"MTKSubmesh: invalid 8-bit index count %lu for buffer length %lu",
		                 (unsigned long)indexCount, (unsigned long)srcBuffer.length);
		return nil;
	}
	MTKMeshBuffer* dstBuffer = (MTKMeshBuffer*)[srcBuffer.allocator newBuffer: indexCount * sizeof(uint16_t)
	                                                                     type: MDLMeshBufferTypeIndex];
	if (dstBuffer == nil) {
		MTKModelSetError(error, @"MTKSubmesh: failed to allocate 16-bit index buffer");
		return nil;
	}
	if (indexCount > 0) {
		MDLMeshBufferMap* srcMap = [srcBuffer map];
		MDLMeshBufferMap* dstMap = [dstBuffer map];
		const uint8_t* src = (const uint8_t*)[srcMap bytes];
		uint16_t* dst = (uint16_t*)[dstMap bytes];
		if (src == NULL || dst == NULL) {
			[dstBuffer release];
			MTKModelSetError(error, @"MTKSubmesh: failed to map index buffer for 8-bit widening");
			return nil;
		}
		for (NSUInteger i = 0; i < indexCount; i++) {
			dst[i] = src[i];
		}
	}
	return dstBuffer;
}

@interface MTKSubmesh ()
- (nullable instancetype)_initWithMDLSubmesh: (MDLSubmesh*)mdlSubmesh
                                        mesh: (MTKMesh*)mesh
                                      device: (id<MTLDevice>)device
                                       error: (NSError**)error;
@end

@implementation MTKSubmesh {
	MTLPrimitiveType _primitiveType;
	MTLIndexType _indexType;
	MTKMeshBuffer* _indexBuffer;
	NSUInteger _indexCount;
	MTKMesh* _mesh;
	NSString* _name;
}

@synthesize primitiveType = _primitiveType;
@synthesize indexType = _indexType;
@synthesize indexBuffer = _indexBuffer;
@synthesize indexCount = _indexCount;
@synthesize name = _name;

- (instancetype)init
{
	[self doesNotRecognizeSelector: _cmd];
	[self release];
	return nil;
}

- (nullable instancetype)_initWithMDLSubmesh: (MDLSubmesh*)mdlSubmesh
                                        mesh: (MTKMesh*)mesh
                                      device: (id<MTLDevice>)device
                                       error: (NSError**)error
{
	if (mdlSubmesh == nil) {
		MTKModelSetError(error, @"MTKSubmesh: submesh is nil");
		[self release];
		return nil;
	}
	self = [super init];
	if (self == nil) {
		return nil;
	}

	MDLSubmesh* working = mdlSubmesh;
	if (working.geometryType == MDLGeometryTypeQuads || working.geometryType == MDLGeometryTypeVariableTopology) {
		if (![MDLSubmesh instancesRespondToSelector: @selector(initWithMDLSubmesh:indexType:geometryType:)]) {
			MTKModelSetError(error, @"MTKSubmesh: geometryType %ld requires triangulation", (long)working.geometryType);
			[self release];
			return nil;
		}
		working = [[[MDLSubmesh alloc] initWithMDLSubmesh: working
		                                        indexType: working.indexType
		                                     geometryType: MDLGeometryTypeTriangles] autorelease];
		if (working == nil) {
			MTKModelSetError(error, @"MTKSubmesh: failed to triangulate submesh");
			[self release];
			return nil;
		}
	}

	if (!MTKPrimitiveTypeFromGeometryType(working.geometryType, &_primitiveType)) {
		MTKModelSetError(error, @"MTKSubmesh: unsupported MDLGeometryType %ld", (long)working.geometryType);
		[self release];
		return nil;
	}

	id<MDLMeshBuffer> rawIndexBuffer = working.indexBuffer;
	if (![rawIndexBuffer isKindOfClass: [MTKMeshBuffer class]]) {
		MTKModelSetError(error, @"MTKSubmesh: indexBuffer is not an MTKMeshBuffer");
		[self release];
		return nil;
	}
	MTKMeshBuffer* mtkIndexBuffer = (MTKMeshBuffer*)rawIndexBuffer;
	if (mtkIndexBuffer.buffer.device != device) {
		MTKModelSetError(error, @"MTKSubmesh: indexBuffer belongs to a different MTLDevice");
		[self release];
		return nil;
	}

	NSUInteger elemSize = 0;
	switch (working.indexType) {
		case MDLIndexBitDepthUInt16:
			elemSize = sizeof(uint16_t);
			break;
		case MDLIndexBitDepthUInt32:
			elemSize = sizeof(uint32_t);
			break;
		case MDLIndexBitDepthUInt8:
			elemSize = sizeof(uint8_t);
			break;
		default:
			MTKModelSetError(error, @"MTKSubmesh: unsupported MDLIndexBitDepth %lu", (unsigned long)working.indexType);
			[self release];
			return nil;
	}

	if (working.indexCount > NSUIntegerMax / elemSize || mtkIndexBuffer.length < working.indexCount * elemSize) {
		MTKModelSetError(error, @"MTKSubmesh: indexBuffer length %lu is too small for %lu indices of size %lu",
		                 (unsigned long)mtkIndexBuffer.length, (unsigned long)working.indexCount, (unsigned long)elemSize);
		[self release];
		return nil;
	}

	if (working.indexType == MDLIndexBitDepthUInt16) {
		_indexType = MTLIndexTypeUInt16;
		_indexBuffer = [mtkIndexBuffer retain];
	} else if (working.indexType == MDLIndexBitDepthUInt32) {
		_indexType = MTLIndexTypeUInt32;
		_indexBuffer = [mtkIndexBuffer retain];
	} else {
		_indexType = MTLIndexTypeUInt16;
		_indexBuffer = MTKWidenUInt8IndexBuffer(mtkIndexBuffer, working.indexCount, error);
		if (_indexBuffer == nil) {
			[self release];
			return nil;
		}
	}

	_indexCount = working.indexCount;
	objc_storeWeak(&_mesh, mesh);
	_name = [(working.name ?: @"") copy];
	return self;
}

- (MTKMesh*)mesh
{
	return objc_loadWeak(&_mesh);
}

- (void)setName: (NSString*)name
{
	if (_name != name) {
		[_name release];
		_name = [(name ?: @"") copy];
	}
}

- (void)dealloc
{
	objc_storeWeak(&_mesh, nil);
	[_name release];
	[_indexBuffer release];
	[super dealloc];
}

@end

static BOOL MTKCollectMeshesFromObject(MDLObject* object,
                                       id<MTLDevice> device,
                                       NSMutableArray<MTKMesh*>* mtkMeshes,
                                       NSMutableArray<MDLMesh*>* mdlMeshes,
                                       NSError** error)
{
	if ([object isKindOfClass: [MDLMesh class]]) {
		MDLMesh* mdlMesh = (MDLMesh*)object;
		MTKMesh* mtkMesh = [[MTKMesh alloc] initWithMesh: mdlMesh device: device error: error];
		if (mtkMesh == nil) {
			return NO;
		}
		[mtkMeshes addObject: mtkMesh];
		[mtkMesh release];
		[mdlMeshes addObject: mdlMesh];
	}
	id<MDLObjectContainerComponent> children = object.children;
	if (children != nil) {
		for (MDLObject* child in children.objects) {
			if (!MTKCollectMeshesFromObject(child, device, mtkMeshes, mdlMeshes, error)) {
				return NO;
			}
		}
	}
	return YES;
}

@implementation MTKMesh {
	NSArray<MTKMeshBuffer*>* _vertexBuffers;
	MDLVertexDescriptor* _vertexDescriptor;
	NSArray<MTKSubmesh*>* _submeshes;
	NSUInteger _vertexCount;
	NSString* _name;
}

@synthesize vertexBuffers = _vertexBuffers;
@synthesize vertexDescriptor = _vertexDescriptor;
@synthesize submeshes = _submeshes;
@synthesize vertexCount = _vertexCount;
@synthesize name = _name;

- (instancetype)init
{
	[self doesNotRecognizeSelector: _cmd];
	[self release];
	return nil;
}

- (nullable instancetype)initWithMesh: (MDLMesh*)mesh
                              device: (id<MTLDevice>)device
                               error: (NSError**)error
{
	if (mesh == nil || device == nil) {
		MTKModelSetError(error, @"MTKMesh: mesh and device must be non-nil");
		[self release];
		return nil;
	}
	if (mesh.vertexDescriptor == nil) {
		MTKModelSetError(error, @"MTKMesh: mesh.vertexDescriptor is nil");
		[self release];
		return nil;
	}
	self = [super init];
	if (self == nil) {
		return nil;
	}

	NSMutableArray<MTKMeshBuffer*>* vertexBuffers = [[NSMutableArray alloc] init];
	for (id entry in mesh.vertexBuffers) {
		if (entry != [NSNull null]) {
			if (![entry isKindOfClass: [MTKMeshBuffer class]]) {
				MTKModelSetError(error, @"MTKMesh: vertexBuffer is not an MTKMeshBuffer");
				[vertexBuffers release];
				[self release];
				return nil;
			}
			if (((MTKMeshBuffer*)entry).buffer.device != device) {
				MTKModelSetError(error, @"MTKMesh: vertexBuffer belongs to a different MTLDevice");
				[vertexBuffers release];
				[self release];
				return nil;
			}
		}
		[vertexBuffers addObject: entry];
	}

	NSMutableArray<MTKSubmesh*>* submeshes = [[NSMutableArray alloc] init];
	for (MDLSubmesh* mdlSubmesh in mesh.submeshes) {
		MTKSubmesh* submesh = [[MTKSubmesh alloc] _initWithMDLSubmesh: mdlSubmesh mesh: self device: device error: error];
		if (submesh == nil) {
			[submeshes release];
			[vertexBuffers release];
			[self release];
			return nil;
		}
		[submeshes addObject: submesh];
		[submesh release];
	}

	_vertexBuffers = [[NSArray alloc] initWithArray: vertexBuffers];
	_submeshes = [[NSArray alloc] initWithArray: submeshes];
	[vertexBuffers release];
	[submeshes release];

	_vertexDescriptor = [mesh.vertexDescriptor copy];
	_vertexCount = mesh.vertexCount;
	_name = [(mesh.name ?: @"") copy];
	return self;
}

+ (nullable NSArray<MTKMesh*>*)newMeshesFromAsset: (MDLAsset*)asset
                                          device: (id<MTLDevice>)device
                                    sourceMeshes: (NSArray<MDLMesh*>**)sourceMeshes
                                           error: (NSError**)error
{
	if (asset == nil || device == nil) {
		MTKModelSetError(error, @"MTKMesh: asset and device must be non-nil");
		return nil;
	}

	NSMutableArray<MTKMesh*>* mtkMeshes = [[NSMutableArray alloc] init];
	NSMutableArray<MDLMesh*>* mdlMeshes = [[NSMutableArray alloc] init];

	NSUInteger count = asset.count;
	for (NSUInteger i = 0; i < count; i++) {
		MDLObject* object = asset[i];
		if (object == nil) {
			continue;
		}
		if (!MTKCollectMeshesFromObject(object, device, mtkMeshes, mdlMeshes, error)) {
			[mtkMeshes release];
			[mdlMeshes release];
			return nil;
		}
	}

	if (sourceMeshes != NULL) {
		*sourceMeshes = [[mdlMeshes copy] autorelease];
	}
	[mdlMeshes release];

	NSArray<MTKMesh*>* result = [[NSArray alloc] initWithArray: mtkMeshes];
	[mtkMeshes release];
	return result;
}

- (void)setName: (NSString*)name
{
	if (_name != name) {
		[_name release];
		_name = [(name ?: @"") copy];
	}
}

- (void)dealloc
{
	[_name release];
	[_vertexDescriptor release];
	[_submeshes release];
	[_vertexBuffers release];
	[super dealloc];
}

@end

#else

@implementation MTKMeshBufferAllocator

@dynamic device;
MTL_UNSUPPORTED_CLASS

@end

@implementation MTKMeshBuffer

@dynamic length;
@dynamic allocator;
@dynamic zone;
@dynamic buffer;
@dynamic offset;
@dynamic type;
@dynamic name;
MTL_UNSUPPORTED_CLASS

@end

@implementation MTKSubmesh

@dynamic primitiveType;
@dynamic indexType;
@dynamic indexBuffer;
@dynamic indexCount;
@dynamic mesh;
@dynamic name;
MTL_UNSUPPORTED_CLASS

@end

@implementation MTKMesh

@dynamic vertexBuffers;
@dynamic vertexDescriptor;
@dynamic submeshes;
@dynamic vertexCount;
@dynamic name;
MTL_UNSUPPORTED_CLASS

@end

#endif
