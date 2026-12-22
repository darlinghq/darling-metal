// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
//
// MetalKit's mesh classes: MTKMeshBufferAllocator hands out buffers backed by Metal buffers, MTKMesh turns a ModelIO
// mesh into Metal vertex buffers and submeshes with the index data of each draw, and the functions that convert
// vertex descriptors between ModelIO and Metal. The expectations follow Apple's public documentation of MTKMesh,
// MTKSubmesh, MTKMeshBuffer, MTKMeshBufferAllocator and MTKModelIOVertexDescriptorFromMetal; the attribute names that
// MTKModelIOVertexDescriptorFromMetal chooses are not documented, so they are not checked.
// Exits 77 when there is no Metal device.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <MetalKit/MetalKit.h>
#import <ModelIO/ModelIO.h>
#include <stdio.h>
#include <string.h>

static int failures;
#define CHECK(c, ...) do { if (!(c)) { printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); failures++; } } while (0)

// A mesh of one triangle: position float3 and texture coordinate float2, 20 bytes a vertex
static MDLMesh *makeTriangle(id<MDLMeshBufferAllocator> allocator, MDLIndexBitDepth depth, MDLGeometryType geometry, NSUInteger indexCount)
{
    static const float vertices[3][5] = { { 0, 0, 0, 0, 0 }, { 1, 0, 0, 1, 0 }, { 0, 1, 0, 0, 1 } };
    id<MDLMeshBuffer> vertexBuffer = [allocator newBufferWithData:[NSData dataWithBytes:vertices length:sizeof vertices] type:MDLMeshBufferTypeVertex];
    uint8_t bytes[16] = { 0, 1, 2, 0, 0, 0, 0, 0 };
    uint16_t narrow[3] = { 0, 1, 2 };
    uint32_t wide[3] = { 0, 1, 2 };
    NSData *indices = depth == MDLIndexBitDepthUInt8 ? [NSData dataWithBytes:bytes length:3]
        : depth == MDLIndexBitDepthUInt16 ? [NSData dataWithBytes:narrow length:sizeof narrow]
        : [NSData dataWithBytes:wide length:sizeof wide];
    id<MDLMeshBuffer> indexBuffer = [allocator newBufferWithData:indices type:MDLMeshBufferTypeIndex];
    MDLSubmesh *submesh = [[[MDLSubmesh alloc] initWithName:@"triangle" indexBuffer:indexBuffer indexCount:indexCount indexType:depth
                                               geometryType:geometry material:nil] autorelease];

    MDLVertexDescriptor *descriptor = [[[MDLVertexDescriptor alloc] init] autorelease];
    [descriptor.attributes replaceObjectAtIndex:0 withObject:[[[MDLVertexAttribute alloc] initWithName:MDLVertexAttributePosition format:MDLVertexFormatFloat3 offset:0 bufferIndex:0] autorelease]];
    [descriptor.attributes replaceObjectAtIndex:1 withObject:[[[MDLVertexAttribute alloc] initWithName:MDLVertexAttributeTextureCoordinate format:MDLVertexFormatFloat2 offset:12 bufferIndex:0] autorelease]];
    descriptor.layouts[0].stride = 20;
    MDLMesh *mesh = [[[MDLMesh alloc] initWithVertexBuffer:vertexBuffer vertexCount:3 descriptor:descriptor submeshes:@[submesh]] autorelease];
    mesh.name = @"triangle mesh";
    [vertexBuffer release];
    [indexBuffer release];
    return mesh;
}

static void testAllocator(id<MTLDevice> device)
{
    MTKMeshBufferAllocator *allocator = [[[MTKMeshBufferAllocator alloc] initWithDevice:device] autorelease];
    CHECK(allocator.device == device, "the allocator keeps its device");

    MTKMeshBuffer *buffer = (MTKMeshBuffer *) [allocator newBuffer:64 type:MDLMeshBufferTypeVertex];
    CHECK([buffer isKindOfClass:[MTKMeshBuffer class]], "an MTKMeshBuffer");
    CHECK(buffer.length == 64 && buffer.type == MDLMeshBufferTypeVertex, "length and type");
    CHECK(buffer.offset == 0 && buffer.buffer != nil && buffer.buffer.length >= 64, "backed by a Metal buffer");
    CHECK(buffer.allocator == allocator, "the buffer knows its allocator");

    uint8_t bytes[4] = { 5, 6, 7, 8 };
    [buffer fillData:[NSData dataWithBytes:bytes length:4] offset:60];
    const uint8_t *seen = buffer.buffer.contents;
    CHECK(seen[60] == 5 && seen[63] == 8 && seen[59] == 0, "fillData goes to the Metal buffer");
    [buffer fillData:[NSData dataWithBytes:bytes length:4] offset:62];
    CHECK(seen[62] == 5 && seen[63] == 6 && buffer.length == 64, "data past the end is dropped");
    CHECK(((const uint8_t *) [buffer map].bytes)[60] == 5, "map shows the same bytes");

    MTKMeshBuffer *copy = [[(id) buffer copy] autorelease];
    ((uint8_t *) buffer.buffer.contents)[0] = 99;
    CHECK(copy.buffer != buffer.buffer && ((const uint8_t *) copy.buffer.contents)[60] == 5 && ((const uint8_t *) copy.buffer.contents)[0] == 0,
          "a copy has its own bytes");
    [buffer release];

    MTKMeshBuffer *withData = (MTKMeshBuffer *) [allocator newBufferWithData:[NSData dataWithBytes:bytes length:4] type:MDLMeshBufferTypeIndex];
    CHECK(withData.length == 4 && withData.type == MDLMeshBufferTypeIndex && ((const uint8_t *) withData.buffer.contents)[3] == 8, "buffer from data");
    [withData release];

    id<MDLMeshBufferZone> zone = [allocator newZone:128];
    CHECK(zone.capacity == 128 && zone.allocator == allocator, "a zone records its capacity and allocator");
    MTKMeshBuffer *inZone = (MTKMeshBuffer *) [allocator newBufferFromZone:zone length:32 type:MDLMeshBufferTypeVertex];
    CHECK(inZone.length == 32 && inZone.zone == zone, "a buffer from a zone knows it");
    [inZone release];
    [zone release];
}

static void testMesh(id<MTLDevice> device)
{
    MTKMeshBufferAllocator *allocator = [[[MTKMeshBufferAllocator alloc] initWithDevice:device] autorelease];
    MDLMesh *source = makeTriangle(allocator, MDLIndexBitDepthUInt16, MDLGeometryTypeTriangles, 3);

    NSError *error = nil;
    MTKMesh *mesh = [[[MTKMesh alloc] initWithMesh:source device:device error:&error] autorelease];
    CHECK(mesh != nil && error == nil, "the mesh is made: %s", error.description.UTF8String);
    if (mesh == nil)
        return;
    CHECK(mesh.vertexCount == 3 && [mesh.name isEqualToString:@"triangle mesh"], "vertex count and name");
    CHECK(mesh.vertexBuffers.count == 1, "one vertex buffer");
    MTKMeshBuffer *vertexBuffer = mesh.vertexBuffers[0];
    CHECK(vertexBuffer == (MTKMeshBuffer *) source.vertexBuffers[0], "the Metal buffers of the source are used as they are");
    const float *vertices = vertexBuffer.buffer.contents;
    CHECK(vertices[5] == 1 && vertices[8] == 1 && vertices[11] == 1 && vertices[14] == 1, "the vertex data is in the Metal buffer");
    CHECK([mesh.vertexDescriptor attributeNamed:MDLVertexAttributeTextureCoordinate].offset == 12 && mesh.vertexDescriptor.layouts[0].stride == 20,
          "the vertex descriptor is the mesh's");
    CHECK(mesh.vertexDescriptor != source.vertexDescriptor, "the descriptor is a copy");

    CHECK(mesh.submeshes.count == 1, "one submesh");
    MTKSubmesh *submesh = mesh.submeshes[0];
    CHECK(submesh.primitiveType == MTLPrimitiveTypeTriangle && submesh.indexType == MTLIndexTypeUInt16 && submesh.indexCount == 3, "triangle, 16-bit, 3 indices");
    CHECK([submesh.name isEqualToString:@"triangle"] && submesh.mesh == mesh, "the submesh has its name and its mesh");
    const uint16_t *indices = submesh.indexBuffer.buffer.contents;
    CHECK(indices[0] == 0 && indices[1] == 1 && indices[2] == 2, "the indices");
    CHECK(submesh.indexBuffer.type == MDLMeshBufferTypeIndex, "an index buffer");

    // a mesh whose data is not in Metal buffers is copied into them
    MDLMeshBufferDataAllocator *plain = [[[MDLMeshBufferDataAllocator alloc] init] autorelease];
    MDLMesh *plainSource = makeTriangle(plain, MDLIndexBitDepthUInt32, MDLGeometryTypeTriangles, 3);
    MTKMesh *copied = [[[MTKMesh alloc] initWithMesh:plainSource device:device error:&error] autorelease];
    CHECK(copied != nil, "a mesh from the default allocator: %s", error.description.UTF8String);
    CHECK(copied.vertexBuffers.count == 1 && ((const float *) copied.vertexBuffers[0].buffer.contents)[14] == 1, "vertex data copied");
    CHECK(copied.submeshes[0].indexType == MTLIndexTypeUInt32 && ((const uint32_t *) copied.submeshes[0].indexBuffer.buffer.contents)[2] == 2, "32-bit indices copied");

    // Metal has no 8-bit indices: they are widened
    MDLMesh *byteSource = makeTriangle(plain, MDLIndexBitDepthUInt8, MDLGeometryTypeTriangles, 3);
    MTKMesh *widened = [[[MTKMesh alloc] initWithMesh:byteSource device:device error:&error] autorelease];
    CHECK(widened != nil && widened.submeshes[0].indexType == MTLIndexTypeUInt16, "8-bit indices become 16-bit");
    const uint16_t *wideIndices = widened.submeshes[0].indexBuffer.buffer.contents;
    CHECK(wideIndices[0] == 0 && wideIndices[1] == 1 && wideIndices[2] == 2, "widened values");

    // strips, lines and points map to their Metal primitive types
    MDLMesh *strip = makeTriangle(plain, MDLIndexBitDepthUInt16, MDLGeometryTypeTriangleStrips, 3);
    CHECK([[[MTKMesh alloc] initWithMesh:strip device:device error:&error] autorelease].submeshes[0].primitiveType == MTLPrimitiveTypeTriangleStrip, "strips");
    MDLMesh *lines = makeTriangle(plain, MDLIndexBitDepthUInt16, MDLGeometryTypeLines, 2);
    CHECK([[[MTKMesh alloc] initWithMesh:lines device:device error:&error] autorelease].submeshes[0].primitiveType == MTLPrimitiveTypeLine, "lines");
    MDLMesh *points = makeTriangle(plain, MDLIndexBitDepthUInt16, MDLGeometryTypePoints, 3);
    CHECK([[[MTKMesh alloc] initWithMesh:points device:device error:&error] autorelease].submeshes[0].primitiveType == MTLPrimitiveTypePoint, "points");

    // quads and variable topology cannot be drawn: the creation fails with an error
    MDLMesh *quads = makeTriangle(plain, MDLIndexBitDepthUInt16, MDLGeometryTypeQuads, 3);
    error = nil;
    MTKMesh *refused = [[MTKMesh alloc] initWithMesh:quads device:device error:&error];
    CHECK(refused == nil && error != nil && [error.domain isEqualToString:MTKModelErrorDomain], "quads are refused with an error in MTKModelErrorDomain");

    // a whole asset
    MDLAsset *asset = [[[MDLAsset alloc] initWithBufferAllocator:allocator] autorelease];
    MDLObject *group = [[[MDLObject alloc] init] autorelease];
    [group addChild:source];
    [asset addObject:group];
    NSArray<MDLMesh *> *sources = nil;
    NSArray<MTKMesh *> *meshes = [MTKMesh newMeshesFromAsset:asset device:device sourceMeshes:&sources error:&error];
    CHECK(meshes.count == 1 && sources.count == 1 && sources[0] == source, "newMeshesFromAsset finds the mesh below the group");
    [meshes release];
}

static void testDescriptors(void)
{
    MTLVertexDescriptor *metal = [MTLVertexDescriptor vertexDescriptor];
    metal.attributes[0].format = MTLVertexFormatFloat3;
    metal.attributes[0].offset = 0;
    metal.attributes[0].bufferIndex = 0;
    metal.attributes[2].format = MTLVertexFormatHalf2;
    metal.attributes[2].offset = 12;
    metal.attributes[2].bufferIndex = 0;
    metal.attributes[3].format = MTLVertexFormatUChar4Normalized;
    metal.attributes[3].offset = 0;
    metal.attributes[3].bufferIndex = 1;
    metal.layouts[0].stride = 24;
    metal.layouts[1].stride = 4;

    MDLVertexDescriptor *modelIO = MTKModelIOVertexDescriptorFromMetal(metal);
    CHECK(modelIO.attributes.count >= 4, "an attribute keeps its index: %lu attributes", (unsigned long) modelIO.attributes.count);
    CHECK(modelIO.attributes[0].format == MDLVertexFormatFloat3 && modelIO.attributes[0].offset == 0 && modelIO.attributes[0].bufferIndex == 0, "attribute 0");
    CHECK(modelIO.attributes[1].format == MDLVertexFormatInvalid, "attribute 1 is unused");
    CHECK(modelIO.attributes[2].format == MDLVertexFormatHalf2 && modelIO.attributes[2].offset == 12, "attribute 2");
    CHECK(modelIO.attributes[3].format == MDLVertexFormatUChar4Normalized && modelIO.attributes[3].bufferIndex == 1, "attribute 3");
    CHECK(modelIO.layouts.count >= 2 && modelIO.layouts[0].stride == 24 && modelIO.layouts[1].stride == 4, "layouts");
    // the caller names the attributes
    modelIO.attributes[0].name = MDLVertexAttributePosition;
    CHECK([[modelIO attributeNamed:MDLVertexAttributePosition] bufferIndex] == 0, "attributes can be named afterwards");

    MTLVertexDescriptor *back = MTKMetalVertexDescriptorFromModelIO(modelIO);
    CHECK(back.attributes[0].format == MTLVertexFormatFloat3 && back.attributes[2].format == MTLVertexFormatHalf2 &&
          back.attributes[2].offset == 12 && back.attributes[3].format == MTLVertexFormatUChar4Normalized && back.attributes[3].bufferIndex == 1,
          "the round trip keeps the attributes");
    CHECK(back.attributes[1].format == MTLVertexFormatInvalid && back.layouts[0].stride == 24 && back.layouts[1].stride == 4, "and the layouts");
    CHECK(back.layouts[0].stepFunction == MTLVertexStepFunctionPerVertex && back.layouts[0].stepRate == 1, "per vertex stepping");

    NSError *error = nil;
    CHECK(MTKModelIOVertexDescriptorFromMetalWithError(metal, &error) != nil && error == nil, "the error variant succeeds");

    // a format that Metal cannot take
    MDLVertexDescriptor *odd = [[[MDLVertexDescriptor alloc] init] autorelease];
    [odd.attributes replaceObjectAtIndex:0 withObject:[[[MDLVertexAttribute alloc] initWithName:@"x" format:MDLVertexFormatFloatBits offset:0 bufferIndex:0] autorelease]];
    error = nil;
    CHECK(MTKMetalVertexDescriptorFromModelIOWithError(odd, &error) == nil && error != nil, "a format without a Metal counterpart gives an error");
}

int main(void)
{
    @autoreleasepool
    {
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (device == nil)
        {
            printf("no Metal device\n");
            return 77;
        }
        testAllocator(device);
        testMesh(device);
        testDescriptors();
    }
    if (failures == 0)
        printf("PASS\n");
    return failures ? 1 : 0;
}
