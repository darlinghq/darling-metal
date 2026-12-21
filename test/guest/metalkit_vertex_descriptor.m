// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0
//
// MTKModelIOVertexDescriptorFromMetal converts an MTLVertexDescriptor into an MDLVertexDescriptor in which attribute
// i and layout i carry the Metal attribute i and layout i. A new MDLVertexDescriptor already holds 31 attribute and
// 31 layout slots (unused while the attribute format is invalid), as on macOS, so the conversion must fill those slots
// and not append behind them. Assigning the result to MDLMesh.vertexDescriptor re-lays out the vertex data, which must
// then be non-zero. Spec: public MetalKit/MTKModel.h and ModelIO MDLMesh.vertexDescriptor documentation.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <MetalKit/MetalKit.h>
#import <ModelIO/ModelIO.h>
#include <stdio.h>

static int failures;
#define CHECK(c, ...) do { if (!(c)) { printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); failures++; } } while (0)

static MTLVertexDescriptor *chessLikeDescriptor(void)
{
    MTLVertexDescriptor *v = [MTLVertexDescriptor vertexDescriptor];
    v.attributes[0].format = MTLVertexFormatFloat3; v.attributes[0].offset = 0;  v.attributes[0].bufferIndex = 0;
    v.attributes[1].format = MTLVertexFormatFloat2; v.attributes[1].offset = 0;  v.attributes[1].bufferIndex = 1;
    v.attributes[2].format = MTLVertexFormatFloat3; v.attributes[2].offset = 8;  v.attributes[2].bufferIndex = 1;
    v.attributes[3].format = MTLVertexFormatFloat3; v.attributes[3].offset = 20; v.attributes[3].bufferIndex = 1;
    v.attributes[4].format = MTLVertexFormatFloat3; v.attributes[4].offset = 32; v.attributes[4].bufferIndex = 1;
    v.layouts[0].stride = 12;
    v.layouts[1].stride = 44;
    return v;
}

static void testConversion(void)
{
    MDLVertexDescriptor *d = MTKModelIOVertexDescriptorFromMetal(chessLikeDescriptor());
    CHECK(d.attributes.count == 31, "31 attribute slots, got %lu", (unsigned long) d.attributes.count);
    CHECK(d.layouts.count == 31, "31 layout slots, got %lu", (unsigned long) d.layouts.count);
    const MDLVertexFormat formats[5] = { MDLVertexFormatFloat3, MDLVertexFormatFloat2, MDLVertexFormatFloat3, MDLVertexFormatFloat3, MDLVertexFormatFloat3 };
    const NSUInteger offsets[5] = { 0, 0, 8, 20, 32 }, buffers[5] = { 0, 1, 1, 1, 1 };
    for (NSUInteger i = 0; i < 5; i++) {
        MDLVertexAttribute *a = d.attributes[i];
        CHECK(a.format == formats[i] && a.offset == offsets[i] && a.bufferIndex == buffers[i],
              "attribute %lu: format %lu offset %lu buffer %lu", (unsigned long) i, (unsigned long) a.format, (unsigned long) a.offset, (unsigned long) a.bufferIndex);
    }
    for (NSUInteger i = 5; i < 31; i++)
        CHECK(d.attributes[i].format == MDLVertexFormatInvalid, "attribute %lu is unused", (unsigned long) i);
    CHECK(d.layouts[0].stride == 12 && d.layouts[1].stride == 44, "strides %lu and %lu", (unsigned long) d.layouts[0].stride, (unsigned long) d.layouts[1].stride);
    CHECK(d.layouts[2].stride == 0, "layout 2 is unused");

    MDLVertexDescriptor *empty = MTKModelIOVertexDescriptorFromMetal([MTLVertexDescriptor vertexDescriptor]);
    CHECK(empty.attributes.count == 31 && empty.attributes[0].format == MDLVertexFormatInvalid, "an empty Metal descriptor stays empty");

    MTLVertexDescriptor *back = MTKMetalVertexDescriptorFromModelIO(d);
    CHECK(back.attributes[4].format == MTLVertexFormatFloat3 && back.attributes[4].offset == 32 && back.attributes[4].bufferIndex == 1 && back.layouts[1].stride == 44,
          "the descriptor converts back");
}

static void testRelayout(id<MTLDevice> device)
{
    MTKMeshBufferAllocator *allocator = [[[MTKMeshBufferAllocator alloc] initWithDevice:device] autorelease];
    // Three vertices of 32 bytes in one buffer: position (3 floats), normal (3 floats), texture coordinate (2 floats)
    float vertices[3][8];
    for (int v = 0; v < 3; v++) {
        const float row[8] = { 1.0f + v, 2.0f + v, 3.0f + v, 0, 1, 0, 0.25f * (v + 1), 0.5f };
        memcpy(vertices[v], row, sizeof row);
    }
    id<MDLMeshBuffer> vertexBuffer = [allocator newBufferWithData:[NSData dataWithBytes:vertices length:sizeof vertices] type:MDLMeshBufferTypeVertex];
    uint16_t indices[3] = { 0, 1, 2 };
    id<MDLMeshBuffer> indexBuffer = [allocator newBufferWithData:[NSData dataWithBytes:indices length:sizeof indices] type:MDLMeshBufferTypeIndex];
    MDLSubmesh *submesh = [[[MDLSubmesh alloc] initWithName:@"s" indexBuffer:indexBuffer indexCount:3 indexType:MDLIndexBitDepthUInt16
                                               geometryType:MDLGeometryTypeTriangles material:nil] autorelease];
    MDLVertexDescriptor *source = [[[MDLVertexDescriptor alloc] init] autorelease];
    const struct { NSString *name; MDLVertexFormat format; NSUInteger offset; } layout[3] = {
        { MDLVertexAttributePosition, MDLVertexFormatFloat3, 0 },
        { MDLVertexAttributeNormal, MDLVertexFormatFloat3, 12 },
        { MDLVertexAttributeTextureCoordinate, MDLVertexFormatFloat2, 24 },
    };
    for (NSUInteger i = 0; i < 3; i++) {
        source.attributes[i].name = layout[i].name;
        source.attributes[i].format = layout[i].format;
        source.attributes[i].offset = layout[i].offset;
        source.attributes[i].bufferIndex = 0;
    }
    source.layouts[0].stride = 32;
    MDLMesh *mesh = [[[MDLMesh alloc] initWithVertexBuffer:vertexBuffer vertexCount:3 descriptor:source submeshes:@[submesh]] autorelease];
    [vertexBuffer release];
    [indexBuffer release];

    // Position alone in buffer 0, texture coordinate and normal in buffer 1
    MTLVertexDescriptor *metal = [MTLVertexDescriptor vertexDescriptor];
    metal.attributes[0].format = MTLVertexFormatFloat3; metal.attributes[0].offset = 0; metal.attributes[0].bufferIndex = 0;
    metal.attributes[1].format = MTLVertexFormatFloat2; metal.attributes[1].offset = 0; metal.attributes[1].bufferIndex = 1;
    metal.attributes[2].format = MTLVertexFormatFloat3; metal.attributes[2].offset = 8; metal.attributes[2].bufferIndex = 1;
    metal.layouts[0].stride = 12;
    metal.layouts[1].stride = 20;
    MDLVertexDescriptor *target = MTKModelIOVertexDescriptorFromMetal(metal);
    target.attributes[0].name = MDLVertexAttributePosition;
    target.attributes[1].name = MDLVertexAttributeTextureCoordinate;
    target.attributes[2].name = MDLVertexAttributeNormal;
    mesh.vertexDescriptor = target;

    CHECK(mesh.vertexBuffers.count >= 2, "two vertex buffers, got %lu", (unsigned long) mesh.vertexBuffers.count);
    if (mesh.vertexBuffers.count < 2)
        return;
    MTKMeshBuffer *b0 = (MTKMeshBuffer *) mesh.vertexBuffers[0], *b1 = (MTKMeshBuffer *) mesh.vertexBuffers[1];
    const float *p = (const float *) ((const char *) b0.buffer.contents + b0.offset);
    const float *u = (const float *) ((const char *) b1.buffer.contents + b1.offset);
    for (int v = 0; v < 3; v++) {
        CHECK(p[3 * v] == 1.0f + v && p[3 * v + 1] == 2.0f + v && p[3 * v + 2] == 3.0f + v, "vertex %d position %g %g %g", v, p[3 * v], p[3 * v + 1], p[3 * v + 2]);
        const float *e = u + 5 * v;
        CHECK(e[0] == 0.25f * (v + 1) && e[1] == 0.5f && e[2] == 0 && e[3] == 1 && e[4] == 0, "vertex %d uv and normal %g %g | %g %g %g", v, e[0], e[1], e[2], e[3], e[4]);
    }
}

int main(void)
{
    @autoreleasepool {
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (device == nil)
        {
            printf("no Metal device\n");
            return 77;
        }
        testConversion();
        testRelayout(device);
    }
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
