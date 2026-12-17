// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <MetalKit/MetalKit.h>
#import <ModelIO/ModelIO.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

static int gFailures = 0;
#define CHECK(cond) do { \
	if (!(cond)) { \
		printf("FAIL line %d: %s\n", __LINE__, #cond); \
		gFailures++; \
	} \
} while (0)

@interface MDLMeshBufferMap (TestBytes)
- (void*)bytes;
@end

@interface MockMTLBuffer : NSObject <MTLBuffer>
- (instancetype)initWithLength: (NSUInteger)length device: (id<MTLDevice>)device;
@end

@implementation MockMTLBuffer {
	NSMutableData* _data;
	id<MTLDevice> _device;
	NSString* _label;
}
@synthesize label = _label;
- (instancetype)initWithLength: (NSUInteger)length device: (id<MTLDevice>)device
{
	self = [super init];
	if (self != nil) {
		_data = [[NSMutableData alloc] initWithLength: length];
		_device = [device retain];
	}
	return self;
}
- (void)dealloc { [_label release]; [_device release]; [_data release]; [super dealloc]; }
- (NSUInteger)length { return _data.length; }
- (uint64_t)gpuAddress { return 0; }
- (void*)contents { return _data.mutableBytes; }
- (void)didModifyRange: (NSRange)range { (void)range; }
- (id<MTLTexture>)newTextureWithDescriptor: (MTLTextureDescriptor*)d offset: (NSUInteger)o bytesPerRow: (NSUInteger)b { (void)d; (void)o; (void)b; return nil; }
- (id<MTLDevice>)device { return _device; }
- (MTLCPUCacheMode)cpuCacheMode { return MTLCPUCacheModeDefaultCache; }
- (MTLStorageMode)storageMode { return MTLStorageModeShared; }
- (MTLHazardTrackingMode)hazardTrackingMode { return MTLHazardTrackingModeDefault; }
- (MTLResourceOptions)resourceOptions { return MTLResourceStorageModeShared; }
- (MTLPurgeableState)setPurgeableState: (MTLPurgeableState)s { (void)s; return MTLPurgeableStateNonVolatile; }
- (id<MTLHeap>)heap { return nil; }
- (NSUInteger)heapOffset { return 0; }
- (NSUInteger)allocatedSize { return _data.length; }
- (void)makeAliasable {}
- (BOOL)isAliasable { return NO; }
@end

@interface MockMTLDevice : NSObject
- (id<MTLBuffer>)newBufferWithLength: (NSUInteger)length options: (MTLResourceOptions)options;
@end

@implementation MockMTLDevice
- (id<MTLBuffer>)newBufferWithLength: (NSUInteger)length options: (MTLResourceOptions)options
{
	(void)options;
	return [[MockMTLBuffer alloc] initWithLength: length device: (id<MTLDevice>)self];
}
@end

@interface TestMDLVertexAttribute : MDLVertexAttribute
@end
@implementation TestMDLVertexAttribute {
	NSString* _name;
	MDLVertexFormat _format;
	NSUInteger _offset;
	NSUInteger _bufferIndex;
}
@synthesize name = _name;
@synthesize format = _format;
@synthesize offset = _offset;
@synthesize bufferIndex = _bufferIndex;
- (void)dealloc { [_name release]; [super dealloc]; }
- (id)copyWithZone: (NSZone*)zone
{
	TestMDLVertexAttribute* c = [[[self class] allocWithZone: zone] init];
	c.name = _name; c.format = _format; c.offset = _offset; c.bufferIndex = _bufferIndex;
	return c;
}
@end

@interface TestMDLVertexBufferLayout : MDLVertexBufferLayout
@end
@implementation TestMDLVertexBufferLayout {
	NSUInteger _stride;
}
@synthesize stride = _stride;
- (id)copyWithZone: (NSZone*)zone
{
	TestMDLVertexBufferLayout* c = [[[self class] allocWithZone: zone] init];
	c.stride = _stride;
	return c;
}
@end

@interface TestMDLVertexDescriptor : MDLVertexDescriptor
@end
@implementation TestMDLVertexDescriptor {
	NSMutableArray<MDLVertexAttribute*>* _attributes;
	NSMutableArray<MDLVertexBufferLayout*>* _layouts;
}
@synthesize attributes = _attributes;
@synthesize layouts = _layouts;
- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_attributes = [NSMutableArray new];
		_layouts = [NSMutableArray new];
	}
	return self;
}
- (void)dealloc { [_attributes release]; [_layouts release]; [super dealloc]; }
- (id)copyWithZone: (NSZone*)zone
{
	TestMDLVertexDescriptor* c = [[[self class] allocWithZone: zone] init];
	for (MDLVertexAttribute* a in _attributes) { id ac = [a copy]; [c.attributes addObject: ac]; [ac release]; }
	for (MDLVertexBufferLayout* l in _layouts) { id lc = [l copy]; [c.layouts addObject: lc]; [lc release]; }
	return c;
}
@end

@interface TestMDLSubmesh : MDLSubmesh
@property (nonatomic, readwrite, retain) id<MDLMeshBuffer> indexBuffer;
@property (nonatomic, readwrite) NSUInteger indexCount;
@property (nonatomic, readwrite) MDLIndexBitDepth indexType;
@property (nonatomic, readwrite) MDLGeometryType geometryType;
@property (nonatomic, readwrite, copy) NSString* name;
@end
@implementation TestMDLSubmesh {
	id<MDLMeshBuffer> _indexBuffer;
	NSUInteger _indexCount;
	MDLIndexBitDepth _indexType;
	MDLGeometryType _geometryType;
	NSString* _name;
}
@synthesize indexBuffer = _indexBuffer;
@synthesize indexCount = _indexCount;
@synthesize indexType = _indexType;
@synthesize geometryType = _geometryType;
@synthesize name = _name;
- (void)dealloc { [_indexBuffer release]; [_name release]; [super dealloc]; }
@end

@interface TestMDLMesh : MDLMesh
@property (nonatomic, readwrite) NSUInteger vertexCount;
@property (nonatomic, readwrite, copy) MDLVertexDescriptor* vertexDescriptor;
@property (nonatomic, readwrite, retain) NSArray<id<MDLMeshBuffer>>* vertexBuffers;
@property (nonatomic, readwrite, retain) NSMutableArray<MDLSubmesh*>* submeshes;
@property (nonatomic, readwrite, copy) NSString* name;
@property (nonatomic, readwrite, retain) id<MDLObjectContainerComponent> children;
@end
@implementation TestMDLMesh {
	NSUInteger _vertexCount;
	MDLVertexDescriptor* _vertexDescriptor;
	NSArray<id<MDLMeshBuffer>>* _vertexBuffers;
	NSMutableArray<MDLSubmesh*>* _submeshes;
	NSString* _name;
	id<MDLObjectContainerComponent> _children;
}
@synthesize vertexCount = _vertexCount;
@synthesize vertexDescriptor = _vertexDescriptor;
@synthesize vertexBuffers = _vertexBuffers;
@synthesize submeshes = _submeshes;
@synthesize name = _name;
@synthesize children = _children;
- (void)dealloc { [_vertexDescriptor release]; [_vertexBuffers release]; [_submeshes release]; [_name release]; [_children release]; [super dealloc]; }
@end

@interface TestMDLAsset : MDLAsset
- (void)addObject: (MDLObject*)obj;
@end
@implementation TestMDLAsset {
	NSMutableArray<MDLObject*>* _objects;
}
- (instancetype)init { self = [super init]; if (self) { _objects = [NSMutableArray new]; } return self; }
- (void)dealloc { [_objects release]; [super dealloc]; }
- (void)addObject: (MDLObject*)obj { [_objects addObject: obj]; }
- (NSUInteger)count { return _objects.count; }
- (MDLObject*)objectAtIndexedSubscript: (NSUInteger)index { return _objects[index]; }
@end

static void testFormats(void)
{
	CHECK([MTKModelErrorDomain isEqualToString: @"MTKModelErrorDomain"]);
	CHECK([MTKModelErrorKey isEqualToString: @"MTKModelErrorKey"]);
	CHECK(MTLBufferLayoutStrideDynamic == NSUIntegerMax);

	const MTLVertexFormat validMetal[] = {
		MTLVertexFormatUChar, MTLVertexFormatUChar2, MTLVertexFormatUChar3, MTLVertexFormatUChar4,
		MTLVertexFormatChar, MTLVertexFormatChar2, MTLVertexFormatChar3, MTLVertexFormatChar4,
		MTLVertexFormatUCharNormalized, MTLVertexFormatUChar2Normalized, MTLVertexFormatUChar3Normalized, MTLVertexFormatUChar4Normalized,
		MTLVertexFormatCharNormalized, MTLVertexFormatChar2Normalized, MTLVertexFormatChar3Normalized, MTLVertexFormatChar4Normalized,
		MTLVertexFormatUShort, MTLVertexFormatUShort2, MTLVertexFormatUShort3, MTLVertexFormatUShort4,
		MTLVertexFormatShort, MTLVertexFormatShort2, MTLVertexFormatShort3, MTLVertexFormatShort4,
		MTLVertexFormatUShortNormalized, MTLVertexFormatUShort2Normalized, MTLVertexFormatUShort3Normalized, MTLVertexFormatUShort4Normalized,
		MTLVertexFormatShortNormalized, MTLVertexFormatShort2Normalized, MTLVertexFormatShort3Normalized, MTLVertexFormatShort4Normalized,
		MTLVertexFormatHalf, MTLVertexFormatHalf2, MTLVertexFormatHalf3, MTLVertexFormatHalf4,
		MTLVertexFormatFloat, MTLVertexFormatFloat2, MTLVertexFormatFloat3, MTLVertexFormatFloat4,
		MTLVertexFormatInt, MTLVertexFormatInt2, MTLVertexFormatInt3, MTLVertexFormatInt4,
		MTLVertexFormatUInt, MTLVertexFormatUInt2, MTLVertexFormatUInt3, MTLVertexFormatUInt4,
		MTLVertexFormatInt1010102Normalized, MTLVertexFormatUInt1010102Normalized,
	};
	for (size_t i = 0; i < sizeof(validMetal) / sizeof(*validMetal); i++) {
		MDLVertexFormat mf = MTKModelIOVertexFormatFromMetal(validMetal[i]);
		CHECK(mf != MDLVertexFormatInvalid);
		CHECK(MTKMetalVertexFormatFromModelIO(mf) == validMetal[i]);
	}
	CHECK(MTKModelIOVertexFormatFromMetal(MTLVertexFormatInvalid) == MDLVertexFormatInvalid);
	CHECK(MTKModelIOVertexFormatFromMetal(MTLVertexFormatUChar4Normalized_BGRA) == MDLVertexFormatInvalid);
	CHECK(MTKModelIOVertexFormatFromMetal(MTLVertexFormatFloatRG11B10) == MDLVertexFormatInvalid);
	CHECK(MTKModelIOVertexFormatFromMetal(MTLVertexFormatFloatRGB9E5) == MDLVertexFormatInvalid);
	CHECK(MTKMetalVertexFormatFromModelIO(MDLVertexFormatInvalid) == MTLVertexFormatInvalid);
	CHECK(MTKMetalVertexFormatFromModelIO((MDLVertexFormat)0xDEADBEEF) == MTLVertexFormatInvalid);
}

static void testBuffers(id<MTLDevice> device)
{
	MTKMeshBufferAllocator* alloc = [[MTKMeshBufferAllocator alloc] initWithDevice: device];
	CHECK(alloc != nil && alloc.device == device);

	const uint8_t bytes[8] = { 1, 2, 3, 4, 5, 6, 7, 8 };
	NSData* data = [NSData dataWithBytes: bytes length: sizeof(bytes)];
	MTKMeshBuffer* buf = (MTKMeshBuffer*)[alloc newBufferWithData: data type: MDLMeshBufferTypeVertex];
	CHECK(buf != nil && buf.length == 8 && buf.offset == 0 && buf.zone == nil && buf.allocator == alloc);
	CHECK(buf.type == MDLMeshBufferTypeVertex && buf.buffer != nil);
	buf.name = @"vbuf";
	CHECK([buf.name isEqualToString: @"vbuf"]);

	MDLMeshBufferMap* map = [buf map];
	CHECK(map != nil && memcmp([map bytes], bytes, sizeof(bytes)) == 0);

	const uint8_t patch[4] = { 9, 10, 11, 12 };
	[buf fillData: [NSData dataWithBytes: patch length: 4] offset: 4];
	CHECK(memcmp((const uint8_t*)[map bytes] + 4, patch, 4) == 0);
	const uint8_t clampPatch[4] = { 21, 22, 23, 24 };
	[buf fillData: [NSData dataWithBytes: clampPatch length: 4] offset: 6];
	CHECK(((const uint8_t*)[map bytes])[6] == 21 && ((const uint8_t*)[map bytes])[7] == 22);
	[buf fillData: data offset: 100]; // out of range: no crash

	MTKMeshBuffer* copy = [buf copy];
	CHECK(copy != nil && copy != buf && copy.buffer != buf.buffer);
	CHECK([copy.name isEqualToString: @"vbuf"]);
	CHECK(memcmp([[copy map] bytes], [map bytes], 8) == 0);

	// Map keeps buffer alive after caller releases MTKMeshBuffer
	MDLMeshBufferMap* liveMap = nil;
	@autoreleasepool {
		MTKMeshBuffer* tempBuf = (MTKMeshBuffer*)[alloc newBufferWithData: data type: MDLMeshBufferTypeVertex];
		liveMap = [[tempBuf map] retain];
		[tempBuf release];
	}
	CHECK(liveMap != nil && memcmp([liveMap bytes], bytes, sizeof(bytes)) == 0);
	[liveMap release];

	CHECK([alloc newZoneForBuffersWithSize: @[@8] andType: @[]] == nil);
	CHECK([alloc newZoneForBuffersWithSize: @[@(NSUIntegerMax)] andType: @[@(MDLMeshBufferTypeVertex)]] == nil);

	id<MDLMeshBufferZone> zone = [alloc newZoneForBuffersWithSize: @[@12, @8, @12]
	                                                      andType: @[@(MDLMeshBufferTypeVertex), @(MDLMeshBufferTypeIndex), @(MDLMeshBufferTypeVertex)]];
	CHECK(zone != nil && zone.capacity >= 48 && zone.allocator == alloc);
	MTKMeshBuffer* z1 = (MTKMeshBuffer*)[alloc newBufferFromZone: zone data: data type: MDLMeshBufferTypeVertex];
	MTKMeshBuffer* z2 = (MTKMeshBuffer*)[alloc newBufferFromZone: zone length: 8 type: MDLMeshBufferTypeIndex];
	CHECK(z1 != nil && z2 != nil && z1.buffer == z2.buffer && z2.offset == 16);
	MTKMeshBuffer* zCopy = [z1 copy];
	CHECK(zCopy != nil && zCopy.zone == zone && zCopy.offset == 32 && memcmp([[zCopy map] bytes], bytes, 8) == 0);
	CHECK([alloc newBufferFromZone: zone length: 1024 type: MDLMeshBufferTypeVertex] == nil);

	// Strict 16-byte alignment in zone: 12 bytes at 0 leaves next aligned offset at 16
	id<MDLMeshBufferZone> tightZone = [alloc newZone: 20];
	MTKMeshBuffer* tz1 = (MTKMeshBuffer*)[alloc newBufferFromZone: tightZone length: 12 type: MDLMeshBufferTypeVertex];
	CHECK(tz1 != nil && tz1.offset == 0);
	CHECK([alloc newBufferFromZone: tightZone length: 8 type: MDLMeshBufferTypeIndex] == nil);
	MTKMeshBuffer* tz2 = (MTKMeshBuffer*)[alloc newBufferFromZone: tightZone length: 4 type: MDLMeshBufferTypeIndex];
	CHECK(tz2 != nil && tz2.offset == 16);

	// Foreign zone rejection
	id<MTLDevice> otherDevice = (id<MTLDevice>)[[MockMTLDevice alloc] init];
	MTKMeshBufferAllocator* otherAlloc = [[MTKMeshBufferAllocator alloc] initWithDevice: otherDevice];
	CHECK([otherAlloc newBufferFromZone: zone length: 4 type: MDLMeshBufferTypeVertex] == nil);
	[otherAlloc release];
	[(id)otherDevice release];

	[tz1 release]; [tz2 release]; [tightZone release];
	[zCopy release]; [z1 release]; [z2 release]; [zone release];
	[copy release]; [buf release]; [alloc release];
}

static void testDescriptorsAndMesh(id<MTLDevice> device)
{
	BOOL realModelIO = [MDLVertexDescriptor instancesRespondToSelector: @selector(setAttributes:)];

	NSError* err = nil;
	MDLVertexDescriptor* nilDesc = nil;
	CHECK(MTKMetalVertexDescriptorFromModelIOWithError(nilDesc, &err) == nil);
	CHECK(err != nil && [err.domain isEqualToString: MTKModelErrorDomain]);

	MDLVertexDescriptor* mdl = realModelIO ? [[MDLVertexDescriptor alloc] init] : [[TestMDLVertexDescriptor alloc] init];
	MDLVertexAttribute* a0 = realModelIO ? [[MDLVertexAttribute alloc] init] : [[TestMDLVertexAttribute alloc] init];
	a0.name = MDLVertexAttributePosition; a0.format = MDLVertexFormatFloat3; a0.offset = 0; a0.bufferIndex = 0;
	MDLVertexAttribute* a1 = realModelIO ? [[MDLVertexAttribute alloc] init] : [[TestMDLVertexAttribute alloc] init];
	a1.format = MDLVertexFormatInvalid;
	MDLVertexAttribute* a2 = realModelIO ? [[MDLVertexAttribute alloc] init] : [[TestMDLVertexAttribute alloc] init];
	a2.name = MDLVertexAttributeNormal; a2.format = MDLVertexFormatHalf4; a2.offset = 12; a2.bufferIndex = 0;
	MDLVertexBufferLayout* l0 = realModelIO ? [[MDLVertexBufferLayout alloc] init] : [[TestMDLVertexBufferLayout alloc] init];
	l0.stride = 20;
	mdl.attributes = [NSMutableArray arrayWithObjects: a0, a1, a2, nil];
	mdl.layouts = [NSMutableArray arrayWithObject: l0];

	err = nil;
	MTLVertexDescriptor* mtl = MTKMetalVertexDescriptorFromModelIOWithError(mdl, &err);
	CHECK(mtl != nil && err == nil);
	CHECK(MTKMetalVertexDescriptorFromModelIO(mdl) != nil);
	CHECK(mtl.attributes[0].format == MTLVertexFormatFloat3 && mtl.attributes[0].offset == 0 && mtl.attributes[0].bufferIndex == 0);
	CHECK(mtl.attributes[1].format == MTLVertexFormatInvalid);
	CHECK(mtl.attributes[2].format == MTLVertexFormatHalf4 && mtl.attributes[2].offset == 12);
	CHECK(mtl.layouts[0].stride == 20);

	if (realModelIO) {
		err = nil;
		MTLVertexDescriptor* nilMetal = nil;
		MDLVertexDescriptor* empty = MTKModelIOVertexDescriptorFromMetalWithError(nilMetal, &err);
		CHECK(empty != nil && err != nil && [err.domain isEqualToString: MTKModelErrorDomain]);
		CHECK(empty.attributes.count == 31 && empty.layouts.count == 31);

		err = nil;
		MTLVertexDescriptor* rg11 = [MTLVertexDescriptor vertexDescriptor];
		rg11.attributes[0].format = MTLVertexFormatFloatRG11B10;
		MDLVertexDescriptor* bad = MTKModelIOVertexDescriptorFromMetalWithError(rg11, &err);
		CHECK(bad != nil && err != nil && [err.domain isEqualToString: MTKModelErrorDomain]);

		err = nil;
		MTLVertexDescriptor* badBufIdx = [MTLVertexDescriptor vertexDescriptor];
		badBufIdx.attributes[0].format = MTLVertexFormatFloat3;
		badBufIdx.attributes[0].bufferIndex = 31;
		MDLVertexDescriptor* badBufDesc = MTKModelIOVertexDescriptorFromMetalWithError(badBufIdx, &err);
		CHECK(badBufDesc != nil && err != nil && [err.domain isEqualToString: MTKModelErrorDomain]);

		err = nil;
		MDLVertexDescriptor* roundTrip = MTKModelIOVertexDescriptorFromMetalWithError(mtl, &err);
		CHECK(roundTrip != nil && err == nil && roundTrip.attributes.count == 31 && roundTrip.layouts.count == 31);
		CHECK(roundTrip.attributes[0].format == MDLVertexFormatFloat3 && roundTrip.layouts[0].stride == 20);
		CHECK(roundTrip.attributes[1].format == MDLVertexFormatInvalid && roundTrip.attributes[30].format == MDLVertexFormatInvalid);
		CHECK(roundTrip.layouts[1].stride == 0 && roundTrip.layouts[30].stride == 0);
		CHECK(MTKModelIOVertexDescriptorFromMetal(mtl).attributes.count == 31);
	}

	// Out-of-range bufferIndex and invalid format errors
	a2.bufferIndex = 31;
	err = nil;
	CHECK(MTKMetalVertexDescriptorFromModelIOWithError(mdl, &err) == nil);
	CHECK(err != nil && [err.domain isEqualToString: MTKModelErrorDomain]);
	a2.bufferIndex = 0;

	a2.format = (MDLVertexFormat)0x12345;
	err = nil;
	CHECK(MTKMetalVertexDescriptorFromModelIOWithError(mdl, &err) == nil);
	CHECK(err != nil && [err.domain isEqualToString: MTKModelErrorDomain]);
	a2.format = MDLVertexFormatHalf4;

	// MTKMesh + MTKSubmesh (NSNull slot, UInt16, UInt32, UInt8 widening)
	MTKMeshBufferAllocator* alloc = [[MTKMeshBufferAllocator alloc] initWithDevice: device];
	MTKMeshBuffer* vb = (MTKMeshBuffer*)[alloc newBuffer: 60 type: MDLMeshBufferTypeVertex];
	const uint16_t idx16[3] = { 0, 1, 2 };
	MTKMeshBuffer* ib16 = (MTKMeshBuffer*)[alloc newBufferWithData: [NSData dataWithBytes: idx16 length: sizeof(idx16)] type: MDLMeshBufferTypeIndex];
	const uint8_t idx8[3] = { 2, 1, 0 };
	MTKMeshBuffer* ib8 = (MTKMeshBuffer*)[alloc newBufferWithData: [NSData dataWithBytes: idx8 length: sizeof(idx8)] type: MDLMeshBufferTypeIndex];
	const uint32_t idx32[3] = { 0, 2, 1 };
	MTKMeshBuffer* ib32 = (MTKMeshBuffer*)[alloc newBufferWithData: [NSData dataWithBytes: idx32 length: sizeof(idx32)] type: MDLMeshBufferTypeIndex];

	TestMDLSubmesh* s0 = [[TestMDLSubmesh alloc] init];
	s0.indexBuffer = ib16; s0.indexCount = 3; s0.indexType = MDLIndexBitDepthUInt16; s0.geometryType = MDLGeometryTypeTriangles; s0.name = @"tri16";
	TestMDLSubmesh* s1 = [[TestMDLSubmesh alloc] init];
	s1.indexBuffer = ib8; s1.indexCount = 3; s1.indexType = MDLIndexBitDepthUInt8; s1.geometryType = MDLGeometryTypeTriangles; s1.name = @"tri8";
	TestMDLSubmesh* s2 = [[TestMDLSubmesh alloc] init];
	s2.indexBuffer = ib32; s2.indexCount = 3; s2.indexType = MDLIndexBitDepthUInt32; s2.geometryType = MDLGeometryTypeTriangles; s2.name = @"tri32";

	TestMDLMesh* mesh = [[TestMDLMesh alloc] init];
	mesh.vertexCount = 3;
	mesh.vertexDescriptor = mdl;
	mesh.vertexBuffers = @[(id<MDLMeshBuffer>)[NSNull null], vb];
	mesh.submeshes = [NSMutableArray arrayWithObjects: s0, s1, s2, nil];
	mesh.name = @"triangle";

	err = nil;
	MTKMesh* mtkMesh = [[MTKMesh alloc] initWithMesh: mesh device: device error: &err];
	CHECK(mtkMesh != nil && err == nil);
	CHECK(mtkMesh.vertexCount == 3 && mtkMesh.vertexBuffers.count == 2 && mtkMesh.vertexBuffers[0] == (id)[NSNull null]);
	CHECK(mtkMesh.submeshes.count == 3 && [mtkMesh.name isEqualToString: @"triangle"]);
	CHECK(mtkMesh.submeshes[0].primitiveType == MTLPrimitiveTypeTriangle && mtkMesh.submeshes[0].indexType == MTLIndexTypeUInt16);
	@autoreleasepool {
		CHECK(mtkMesh.submeshes[0].mesh == mtkMesh && [mtkMesh.submeshes[0].name isEqualToString: @"tri16"]);
	}
	CHECK(mtkMesh.submeshes[1].indexType == MTLIndexTypeUInt16 && mtkMesh.submeshes[1].indexBuffer.length == 6);
	const uint16_t* widened = (const uint16_t*)[[mtkMesh.submeshes[1].indexBuffer map] bytes];
	CHECK(widened[0] == 2 && widened[1] == 1 && widened[2] == 0);
	CHECK(mtkMesh.submeshes[2].indexType == MTLIndexTypeUInt32 && mtkMesh.submeshes[2].indexCount == 3);

	TestMDLAsset* asset = [[TestMDLAsset alloc] init];
	[asset addObject: mesh];
	NSArray<MDLMesh*>* sourceMeshes = nil;
	err = nil;
	NSArray<MTKMesh*>* meshes = [MTKMesh newMeshesFromAsset: asset device: device sourceMeshes: &sourceMeshes error: &err];
	CHECK(meshes != nil && err == nil && meshes.count == 1 && sourceMeshes.count == 1 && sourceMeshes[0] == mesh);
	[meshes release];
	NSArray<MTKMesh*>* meshesNoSrc = [MTKMesh newMeshesFromAsset: asset device: device sourceMeshes: NULL error: &err];
	CHECK(meshesNoSrc != nil && meshesNoSrc.count == 1);
	[meshesNoSrc release];

	// Truncated index buffer, device mismatch, and non-MTKMeshBuffer errors
	s0.indexCount = 100;
	err = nil;
	CHECK([[MTKMesh alloc] initWithMesh: mesh device: device error: &err] == nil);
	CHECK(err != nil && [err.domain isEqualToString: MTKModelErrorDomain]);
	s0.indexCount = 3;

	id<MTLDevice> otherDev = (id<MTLDevice>)[[MockMTLDevice alloc] init];
	MTKMeshBufferAllocator* otherAlloc = [[MTKMeshBufferAllocator alloc] initWithDevice: otherDev];
	MTKMeshBuffer* otherVB = (MTKMeshBuffer*)[otherAlloc newBuffer: 60 type: MDLMeshBufferTypeVertex];
	MTKMeshBuffer* otherIB = (MTKMeshBuffer*)[otherAlloc newBuffer: 12 type: MDLMeshBufferTypeIndex];
	mesh.vertexBuffers = @[otherVB];
	err = nil;
	CHECK([[MTKMesh alloc] initWithMesh: mesh device: device error: &err] == nil);
	CHECK(err != nil && [err.domain isEqualToString: MTKModelErrorDomain]);
	mesh.vertexBuffers = @[vb];
	s0.indexBuffer = otherIB;
	err = nil;
	CHECK([[MTKMesh alloc] initWithMesh: mesh device: device error: &err] == nil);
	CHECK(err != nil && [err.domain isEqualToString: MTKModelErrorDomain]);
	s0.indexBuffer = ib16;
	[otherIB release]; [otherVB release]; [otherAlloc release]; [(id)otherDev release];

	mesh.vertexBuffers = @[(id<MDLMeshBuffer>)[[NSObject new] autorelease]];
	err = nil;
	CHECK([[MTKMesh alloc] initWithMesh: mesh device: device error: &err] == nil);
	CHECK(err != nil && [err.domain isEqualToString: MTKModelErrorDomain]);

	// Weak mesh reference cleared when MTKMesh is released
	MTKSubmesh* retainedSubmesh = [mtkMesh.submeshes[0] retain];
	[mtkMesh release];
	mtkMesh = nil;
	CHECK(retainedSubmesh.mesh == nil);
	[retainedSubmesh release];

	[asset release]; [mesh release]; [s2 release]; [s1 release]; [s0 release];
	[ib32 release]; [ib8 release]; [ib16 release]; [vb release]; [alloc release];
	[l0 release]; [a2 release]; [a1 release]; [a0 release]; [mdl release];
}

int main(void)
{
	@autoreleasepool {
		testFormats();
		id<MTLDevice> mock = (id<MTLDevice>)[[MockMTLDevice alloc] init];
		testBuffers(mock);
		testDescriptorsAndMesh(mock);
		[(id)mock release];
		if (gFailures == 0) {
			puts("PASS metalkit-model");
		}
		return gFailures ? 1 : 0;
	}
}
