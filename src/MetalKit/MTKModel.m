// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <MetalKit/MTKModel.h>
#import <Metal/stubs.h>

NSString* const MTKModelErrorDomain = @"MTKModelErrorDomain";
NSString* const MTKModelErrorKey = @"MTKModelErrorKey";

#pragma mark - Vertex formats

static const struct {
	MTLVertexFormat metal;
	MDLVertexFormat modelIO;
} kVertexFormats[] = {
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
	{ MTLVertexFormatUInt, MDLVertexFormatUInt },
	{ MTLVertexFormatUInt2, MDLVertexFormatUInt2 },
	{ MTLVertexFormatUInt3, MDLVertexFormatUInt3 },
	{ MTLVertexFormatUInt4, MDLVertexFormatUInt4 },
	{ MTLVertexFormatInt, MDLVertexFormatInt },
	{ MTLVertexFormatInt2, MDLVertexFormatInt2 },
	{ MTLVertexFormatInt3, MDLVertexFormatInt3 },
	{ MTLVertexFormatInt4, MDLVertexFormatInt4 },
	{ MTLVertexFormatInt1010102Normalized, MDLVertexFormatInt1010102Normalized },
	{ MTLVertexFormatUInt1010102Normalized, MDLVertexFormatUInt1010102Normalized },
};

MDLVertexFormat MTKModelIOVertexFormatFromMetal(MTLVertexFormat format)
{
	for (size_t i = 0; i < sizeof(kVertexFormats) / sizeof(kVertexFormats[0]); i++)
	{
		if (kVertexFormats[i].metal == format)
			return kVertexFormats[i].modelIO;
	}
	return MDLVertexFormatInvalid;
}

MTLVertexFormat MTKMetalVertexFormatFromModelIO(MDLVertexFormat format)
{
	for (size_t i = 0; i < sizeof(kVertexFormats) / sizeof(kVertexFormats[0]); i++)
	{
		if (kVertexFormats[i].modelIO == format)
			return kVertexFormats[i].metal;
	}
	return MTLVertexFormatInvalid;
}

#ifdef __LP64__

static NSError* MTKModelError(NSString* message)
{
	return [NSError errorWithDomain: MTKModelErrorDomain code: 0
		userInfo: @{ MTKModelErrorKey: message, NSLocalizedDescriptionKey: message }];
}

// A Metal descriptor has 31 attribute slots and 31 buffer layouts
static const NSUInteger kMaxVertexSlots = 31;

MDLVertexDescriptor* MTKModelIOVertexDescriptorFromMetal(MTLVertexDescriptor* metalDescriptor)
{
	MDLVertexDescriptor* descriptor = [[[MDLVertexDescriptor alloc] init] autorelease];
	if (metalDescriptor == nil)
		return descriptor;

	for (NSUInteger i = 0; i < kMaxVertexSlots; i++)
	{
		MTLVertexAttributeDescriptor* attribute = metalDescriptor.attributes[i];
		MDLVertexFormat format = MTKModelIOVertexFormatFromMetal(attribute.format);
		// Unused slots in between stay as invalid attributes, so that an attribute keeps its index
		if (format == MDLVertexFormatInvalid && descriptor.attributes.count <= i)
		{
			bool laterUsed = false;
			for (NSUInteger j = i + 1; j < kMaxVertexSlots; j++)
				laterUsed = laterUsed || MTKModelIOVertexFormatFromMetal(metalDescriptor.attributes[j].format) != MDLVertexFormatInvalid;
			if (!laterUsed)
				break;
		}
		// The names are placeholders that the caller replaces with the names of the mesh's attributes
		MDLVertexAttribute* modelIOAttribute = [[MDLVertexAttribute alloc]
			initWithName: [NSString stringWithFormat: @"attribute%lu", (unsigned long) i]
			format: format
			offset: attribute.offset
			bufferIndex: attribute.bufferIndex];
		[descriptor.attributes addObject: modelIOAttribute];
		[modelIOAttribute release];
	}

	NSUInteger layoutCount = 0;
	for (NSUInteger i = 0; i < kMaxVertexSlots; i++)
	{
		if (metalDescriptor.layouts[i].stride != 0)
			layoutCount = i + 1;
	}
	for (NSUInteger i = 0; i < layoutCount; i++)
	{
		MDLVertexBufferLayout* layout = [[MDLVertexBufferLayout alloc] initWithStride: metalDescriptor.layouts[i].stride];
		[descriptor.layouts addObject: layout];
		[layout release];
	}
	return descriptor;
}

MDLVertexDescriptor* MTKModelIOVertexDescriptorFromMetalWithError(MTLVertexDescriptor* metalDescriptor, NSError** error)
{
	for (NSUInteger i = 0; i < kMaxVertexSlots; i++)
	{
		MTLVertexFormat format = metalDescriptor.attributes[i].format;
		if (format != MTLVertexFormatInvalid && MTKModelIOVertexFormatFromMetal(format) == MDLVertexFormatInvalid)
		{
			if (error != NULL)
				*error = MTKModelError(@"The Metal vertex descriptor has a vertex format that ModelIO cannot represent");
			return nil;
		}
	}
	return MTKModelIOVertexDescriptorFromMetal(metalDescriptor);
}

MTLVertexDescriptor* MTKMetalVertexDescriptorFromModelIO(MDLVertexDescriptor* modelIODescriptor)
{
	return MTKMetalVertexDescriptorFromModelIOWithError(modelIODescriptor, NULL);
}

MTLVertexDescriptor* MTKMetalVertexDescriptorFromModelIOWithError(MDLVertexDescriptor* modelIODescriptor, NSError** error)
{
	MTLVertexDescriptor* descriptor = [MTLVertexDescriptor vertexDescriptor];
	NSUInteger count = MIN(modelIODescriptor.attributes.count, kMaxVertexSlots);
	for (NSUInteger i = 0; i < count; i++)
	{
		MDLVertexAttribute* attribute = modelIODescriptor.attributes[i];
		if (attribute.format == MDLVertexFormatInvalid)
			continue;
		MTLVertexFormat format = MTKMetalVertexFormatFromModelIO(attribute.format);
		if (format == MTLVertexFormatInvalid)
		{
			if (error != NULL)
				*error = MTKModelError(@"The ModelIO vertex descriptor has a vertex format that Metal cannot represent");
			return nil;
		}
		descriptor.attributes[i].format = format;
		descriptor.attributes[i].offset = attribute.offset;
		descriptor.attributes[i].bufferIndex = attribute.bufferIndex;
	}
	NSUInteger layoutCount = MIN(modelIODescriptor.layouts.count, kMaxVertexSlots);
	for (NSUInteger i = 0; i < layoutCount; i++)
	{
		descriptor.layouts[i].stride = modelIODescriptor.layouts[i].stride;
		descriptor.layouts[i].stepFunction = MTLVertexStepFunctionPerVertex;
		descriptor.layouts[i].stepRate = 1;
	}
	return descriptor;
}

#pragma mark - Buffers

@interface MTKMeshBufferZone : NSObject <MDLMeshBufferZone>
- (instancetype)initWithCapacity: (NSUInteger)capacity allocator: (MTKMeshBufferAllocator*)allocator;
@end

@interface MTKMeshBuffer ()
- (instancetype)initWithBuffer: (id<MTLBuffer>)buffer
                        offset: (NSUInteger)offset
                          type: (MDLMeshBufferType)type
                     allocator: (MTKMeshBufferAllocator*)allocator
                          zone: (id<MDLMeshBufferZone>)zone;
@end

@implementation MTKMeshBufferZone
{
	NSUInteger _capacity;
	MTKMeshBufferAllocator* _allocator;
}

- (instancetype)initWithCapacity: (NSUInteger)capacity allocator: (MTKMeshBufferAllocator*)allocator
{
	if ((self = [super init]))
	{
		_capacity = capacity;
		_allocator = [allocator retain];
	}
	return self;
}

- (void)dealloc
{
	[_allocator release];
	[super dealloc];
}

- (NSUInteger)capacity
{
	return _capacity;
}

- (id<MDLMeshBufferAllocator>)allocator
{
	return _allocator;
}

@end

@implementation MTKMeshBufferAllocator
{
	id<MTLDevice> _device;
}

- (instancetype)initWithDevice: (id<MTLDevice>)device
{
	if ((self = [super init]))
		_device = [device retain];
	return self;
}

- (void)dealloc
{
	[_device release];
	[super dealloc];
}

- (id<MTLDevice>)device
{
	return _device;
}

- (id<MDLMeshBufferZone>)newZone: (NSUInteger)capacity
{
	return [[MTKMeshBufferZone alloc] initWithCapacity: capacity allocator: self];
}

- (id<MDLMeshBufferZone>)newZoneForBuffersWithSize: (NSArray<NSNumber*>*)sizes andType: (NSArray<NSNumber*>*)types
{
	NSUInteger total = 0;
	for (NSNumber* size in sizes)
		total += size.unsignedIntegerValue;
	return [[MTKMeshBufferZone alloc] initWithCapacity: total allocator: self];
}

- (id<MDLMeshBuffer>)newBuffer: (NSUInteger)length type: (MDLMeshBufferType)type
{
	return [self newBufferFromZone: nil length: length type: type];
}

- (id<MDLMeshBuffer>)newBufferWithData: (NSData*)data type: (MDLMeshBufferType)type
{
	return [self newBufferFromZone: nil data: data type: type];
}

- (id<MDLMeshBuffer>)newBufferFromZone: (id<MDLMeshBufferZone>)zone length: (NSUInteger)length type: (MDLMeshBufferType)type
{
	// Metal does not allow a buffer without bytes
	id<MTLBuffer> buffer = [_device newBufferWithLength: MAX(length, (NSUInteger) 1) options: MTLResourceStorageModeShared];
	if (buffer == nil)
		return nil;
	MTKMeshBuffer* meshBuffer = [[MTKMeshBuffer alloc] initWithBuffer: buffer offset: 0 type: type allocator: self zone: zone];
	[buffer release];
	return meshBuffer;
}

- (id<MDLMeshBuffer>)newBufferFromZone: (id<MDLMeshBufferZone>)zone data: (NSData*)data type: (MDLMeshBufferType)type
{
	id<MTLBuffer> buffer = [_device newBufferWithBytes: data.bytes length: MAX(data.length, (NSUInteger) 1) options: MTLResourceStorageModeShared];
	if (buffer == nil)
		return nil;
	MTKMeshBuffer* meshBuffer = [[MTKMeshBuffer alloc] initWithBuffer: buffer offset: 0 type: type allocator: self zone: zone];
	[buffer release];
	return meshBuffer;
}

@end

@implementation MTKMeshBuffer
{
	id<MTLBuffer> _buffer;
	NSUInteger _offset;
	MDLMeshBufferType _type;
	MTKMeshBufferAllocator* _allocator;
	id<MDLMeshBufferZone> _zone;
}

- (instancetype)initWithBuffer: (id<MTLBuffer>)buffer
                        offset: (NSUInteger)offset
                          type: (MDLMeshBufferType)type
                     allocator: (MTKMeshBufferAllocator*)allocator
                          zone: (id<MDLMeshBufferZone>)zone
{
	if ((self = [super init]))
	{
		_buffer = [buffer retain];
		_offset = offset;
		_type = type;
		_allocator = [allocator retain];
		_zone = [zone retain];
	}
	return self;
}

- (void)dealloc
{
	[_buffer release];
	[_allocator release];
	[_zone release];
	[super dealloc];
}

- (NSUInteger)length
{
	return _buffer.length - _offset;
}

- (MTKMeshBufferAllocator*)allocator
{
	return _allocator;
}

- (id<MDLMeshBufferZone>)zone
{
	return _zone;
}

- (id<MTLBuffer>)buffer
{
	return _buffer;
}

- (NSUInteger)offset
{
	return _offset;
}

- (MDLMeshBufferType)type
{
	return _type;
}

- (void)fillData: (NSData*)data offset: (NSUInteger)offset
{
	// Data that does not fit is dropped rather than written past the end of the buffer
	if (offset >= self.length)
		return;
	NSUInteger count = MIN(data.length, self.length - offset);
	memcpy((char*) _buffer.contents + _offset + offset, data.bytes, count);
}

- (MDLMeshBufferMap*)map
{
	id<MTLBuffer> buffer = [_buffer retain];
	return [[[MDLMeshBufferMap alloc] initWithBytes: (char*) buffer.contents + _offset deallocator: ^{
		[buffer release];
	}] autorelease];
}

- (id)copyWithZone: (NSZone*)zone
{
	id<MTLBuffer> copy = [_allocator.device newBufferWithBytes: (char*) _buffer.contents + _offset
		length: MAX(self.length, (NSUInteger) 1) options: MTLResourceStorageModeShared];
	MTKMeshBuffer* result = [[MTKMeshBuffer allocWithZone: zone] initWithBuffer: copy offset: 0 type: _type allocator: _allocator zone: _zone];
	[copy release];
	return result;
}

@end

#pragma mark - Meshes

@interface MTKSubmesh ()
- (instancetype)initWithSubmesh: (MDLSubmesh*)submesh device: (id<MTLDevice>)device allocator: (MTKMeshBufferAllocator*)allocator mesh: (MTKMesh*)mesh error: (NSError**)error;
- (void)detachFromMesh;
@end

@implementation MTKSubmesh
{
	MTLPrimitiveType _primitiveType;
	MTLIndexType _indexType;
	MTKMeshBuffer* _indexBuffer;
	NSUInteger _indexCount;
	MTKMesh* _mesh;
	NSString* _name;
}

// Returns nil and sets the error for a submesh Metal cannot draw as it is
- (instancetype)initWithSubmesh: (MDLSubmesh*)submesh device: (id<MTLDevice>)device allocator: (MTKMeshBufferAllocator*)allocator mesh: (MTKMesh*)mesh error: (NSError**)error
{
	if ((self = [super init]))
	{
		switch (submesh.geometryType)
		{
			case MDLGeometryTypePoints: _primitiveType = MTLPrimitiveTypePoint; break;
			case MDLGeometryTypeLines: _primitiveType = MTLPrimitiveTypeLine; break;
			case MDLGeometryTypeTriangles: _primitiveType = MTLPrimitiveTypeTriangle; break;
			case MDLGeometryTypeTriangleStrips: _primitiveType = MTLPrimitiveTypeTriangleStrip; break;
			default:
				if (error != NULL)
					*error = MTKModelError(@"A submesh of quads or variable topology cannot be drawn with Metal");
				[self release];
				return nil;
		}

		MDLIndexBitDepth depth = submesh.indexType;
		if (depth != MDLIndexBitDepthUInt8 && depth != MDLIndexBitDepthUInt16 && depth != MDLIndexBitDepthUInt32)
		{
			if (error != NULL)
				*error = MTKModelError(@"The submesh has an invalid index type");
			[self release];
			return nil;
		}
		_indexCount = submesh.indexCount;
		_indexType = depth == MDLIndexBitDepthUInt32 ? MTLIndexTypeUInt32 : MTLIndexTypeUInt16;
		_name = [submesh.name copy];
		_mesh = mesh;

		id<MDLMeshBuffer> source = submesh.indexBuffer;
		if (depth != MDLIndexBitDepthUInt8 && [source isKindOfClass: [MTKMeshBuffer class]])
		{
			_indexBuffer = [source retain];
		}
		else
		{
			// Index data from another allocator is copied; Metal has no 8-bit indices, so those are widened
			MDLMeshBufferMap* map = [source map];
			NSData* data;
			if (depth == MDLIndexBitDepthUInt8)
			{
				NSMutableData* wide = [NSMutableData dataWithLength: sizeof(uint16_t) * _indexCount];
				const uint8_t* from = map.bytes;
				uint16_t* to = wide.mutableBytes;
				for (NSUInteger i = 0; i < _indexCount; i++)
					to[i] = from[i];
				data = wide;
			}
			else
			{
				data = [NSData dataWithBytes: map.bytes length: (depth / 8) * _indexCount];
			}
			_indexBuffer = (MTKMeshBuffer*) [allocator newBufferWithData: data type: MDLMeshBufferTypeIndex];
		}
		if (_indexBuffer == nil)
		{
			if (error != NULL)
				*error = MTKModelError(@"The index buffer could not be created");
			[self release];
			return nil;
		}
	}
	return self;
}

- (void)dealloc
{
	[_indexBuffer release];
	[_name release];
	[super dealloc];
}

- (void)detachFromMesh
{
	_mesh = nil;
}

- (MTLPrimitiveType)primitiveType
{
	return _primitiveType;
}

- (MTLIndexType)indexType
{
	return _indexType;
}

- (MTKMeshBuffer*)indexBuffer
{
	return _indexBuffer;
}

- (NSUInteger)indexCount
{
	return _indexCount;
}

- (MTKMesh*)mesh
{
	return _mesh;
}

- (NSString*)name
{
	return _name;
}

- (void)setName: (NSString*)name
{
	if (_name != name)
	{
		[_name release];
		_name = [name copy];
	}
}

@end


@implementation MTKMesh
{
	NSArray<MTKMeshBuffer*>* _vertexBuffers;
	MDLVertexDescriptor* _vertexDescriptor;
	NSArray<MTKSubmesh*>* _submeshes;
	NSUInteger _vertexCount;
	NSString* _name;
}

- (instancetype)initWithMesh: (MDLMesh*)mesh device: (id<MTLDevice>)device error: (NSError**)error
{
	if ((self = [super init]))
	{
		MTKMeshBufferAllocator* allocator = [[MTKMeshBufferAllocator alloc] initWithDevice: device];

		NSMutableArray<MTKMeshBuffer*>* vertexBuffers = [NSMutableArray array];
		for (id<MDLMeshBuffer> source in mesh.vertexBuffers)
		{
			MTKMeshBuffer* buffer;
			if ([source isKindOfClass: [MTKMeshBuffer class]])
			{
				buffer = [(MTKMeshBuffer*) source retain];
			}
			else
			{
				MDLMeshBufferMap* map = [source map];
				NSData* data = [NSData dataWithBytes: map.bytes length: source.length];
				buffer = (MTKMeshBuffer*) [allocator newBufferWithData: data type: MDLMeshBufferTypeVertex];
			}
			if (buffer == nil)
			{
				if (error != NULL)
					*error = MTKModelError(@"A vertex buffer could not be created");
				[allocator release];
				[self release];
				return nil;
			}
			[vertexBuffers addObject: buffer];
			[buffer release];
		}

		NSMutableArray<MTKSubmesh*>* submeshes = [NSMutableArray array];
		for (MDLSubmesh* source in mesh.submeshes)
		{
			MTKSubmesh* submesh = [[MTKSubmesh alloc] initWithSubmesh: source device: device allocator: allocator mesh: self error: error];
			if (submesh == nil)
			{
				[allocator release];
				[self release];
				return nil;
			}
			[submeshes addObject: submesh];
			[submesh release];
		}
		[allocator release];

		_vertexBuffers = [vertexBuffers copy];
		_submeshes = [submeshes copy];
		_vertexDescriptor = [mesh.vertexDescriptor copy];
		_vertexCount = mesh.vertexCount;
		_name = [mesh.name copy];
	}
	return self;
}

- (void)dealloc
{
	// The submeshes point back at this mesh without owning it
	for (MTKSubmesh* submesh in _submeshes)
		[submesh detachFromMesh];
	[_vertexBuffers release];
	[_vertexDescriptor release];
	[_submeshes release];
	[_name release];
	[super dealloc];
}

+ (NSArray<MTKMesh*>*)newMeshesFromAsset: (MDLAsset*)asset
                                  device: (id<MTLDevice>)device
                            sourceMeshes: (NSArray<MDLMesh*>**)sourceMeshes
                                   error: (NSError**)error
{
	NSArray<MDLObject*>* objects = [asset childObjectsOfClass: [MDLMesh class]];
	NSMutableArray<MTKMesh*>* meshes = [[NSMutableArray alloc] init];
	for (MDLMesh* source in objects)
	{
		MTKMesh* mesh = [[MTKMesh alloc] initWithMesh: source device: device error: error];
		if (mesh == nil)
		{
			[meshes release];
			return nil;
		}
		[meshes addObject: mesh];
		[mesh release];
	}
	if (sourceMeshes != NULL)
		*sourceMeshes = (NSArray<MDLMesh*>*) objects;
	return meshes;
}

- (NSArray<MTKMeshBuffer*>*)vertexBuffers
{
	return _vertexBuffers;
}

- (MDLVertexDescriptor*)vertexDescriptor
{
	return _vertexDescriptor;
}

- (NSArray<MTKSubmesh*>*)submeshes
{
	return _submeshes;
}

- (NSUInteger)vertexCount
{
	return _vertexCount;
}

- (NSString*)name
{
	return _name;
}

- (void)setName: (NSString*)name
{
	if (_name != name)
	{
		[_name release];
		_name = [name copy];
	}
}

@end

#else

// The 32-bit slice uses the legacy Objective-C runtime, which has no instance variables outside the interface, and
// Metal does not exist there: these classes are for linkage only and refuse any use. The declared methods are left
// unimplemented on purpose, so that the forwarding below catches them too.
#pragma clang diagnostic ignored "-Wincomplete-implementation"

@implementation MTKMeshBufferAllocator

MTL_UNSUPPORTED_CLASS

@end

@implementation MTKMeshBuffer

MTL_UNSUPPORTED_CLASS

@end

@implementation MTKSubmesh

MTL_UNSUPPORTED_CLASS

@end

@implementation MTKMesh

MTL_UNSUPPORTED_CLASS

@end

MDLVertexDescriptor* MTKModelIOVertexDescriptorFromMetal(MTLVertexDescriptor* metalDescriptor)
{
	abort();
}

MDLVertexDescriptor* MTKModelIOVertexDescriptorFromMetalWithError(MTLVertexDescriptor* metalDescriptor, NSError** error)
{
	abort();
}

MTLVertexDescriptor* MTKMetalVertexDescriptorFromModelIO(MDLVertexDescriptor* modelIODescriptor)
{
	abort();
}

MTLVertexDescriptor* MTKMetalVertexDescriptorFromModelIOWithError(MDLVertexDescriptor* modelIODescriptor, NSError** error)
{
	abort();
}

#endif
