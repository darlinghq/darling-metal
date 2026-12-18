// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
//
// MTKModelIOVertexFormatFromMetal and MTKMetalVertexFormatFromModelIO convert a single vertex format between Metal
// and ModelIO. The expectations follow the public MetalKit/MTKModel.h: every format both enums share round-trips, and
// a format the other enum cannot represent maps to that enum's Invalid value. The functions need no Metal device.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <MetalKit/MetalKit.h>
#import <ModelIO/ModelIO.h>
#include <stdio.h>

static int failures;
#define CHECK(c, ...) do { if (!(c)) { printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); failures++; } } while (0)

int main(void)
{
    @autoreleasepool {
        // Each row is spelled out from the public enum names, so two swapped table rows fail
#define PAIR(n) { MTLVertexFormat##n, MDLVertexFormat##n, #n }
        const struct { MTLVertexFormat metal; MDLVertexFormat model; const char *name; } shared[] = {
            PAIR(UChar),
            PAIR(UChar2),
            PAIR(UChar3),
            PAIR(UChar4),
            PAIR(Char),
            PAIR(Char2),
            PAIR(Char3),
            PAIR(Char4),
            PAIR(UCharNormalized),
            PAIR(UChar2Normalized),
            PAIR(UChar3Normalized),
            PAIR(UChar4Normalized),
            PAIR(CharNormalized),
            PAIR(Char2Normalized),
            PAIR(Char3Normalized),
            PAIR(Char4Normalized),
            PAIR(UShort),
            PAIR(UShort2),
            PAIR(UShort3),
            PAIR(UShort4),
            PAIR(Short),
            PAIR(Short2),
            PAIR(Short3),
            PAIR(Short4),
            PAIR(UShortNormalized),
            PAIR(UShort2Normalized),
            PAIR(UShort3Normalized),
            PAIR(UShort4Normalized),
            PAIR(ShortNormalized),
            PAIR(Short2Normalized),
            PAIR(Short3Normalized),
            PAIR(Short4Normalized),
            PAIR(Half),
            PAIR(Half2),
            PAIR(Half3),
            PAIR(Half4),
            PAIR(Float),
            PAIR(Float2),
            PAIR(Float3),
            PAIR(Float4),
            PAIR(Int),
            PAIR(Int2),
            PAIR(Int3),
            PAIR(Int4),
            PAIR(UInt),
            PAIR(UInt2),
            PAIR(UInt3),
            PAIR(UInt4),
            PAIR(Int1010102Normalized),
            PAIR(UInt1010102Normalized),
        };
#undef PAIR
        for (size_t i = 0; i < sizeof shared / sizeof shared[0]; i++) {
            CHECK(MTKModelIOVertexFormatFromMetal(shared[i].metal) == shared[i].model, "%s: Metal to ModelIO", shared[i].name);
            CHECK(MTKMetalVertexFormatFromModelIO(shared[i].model) == shared[i].metal, "%s: ModelIO to Metal", shared[i].name);
        }

        // ModelIO names the same formats by number of components and type
        CHECK(MTKModelIOVertexFormatFromMetal(MTLVertexFormatFloat3) == MDLVertexFormatFloat3, "float3");
        CHECK(MTKMetalVertexFormatFromModelIO(MDLVertexFormatUChar4Normalized) == MTLVertexFormatUChar4Normalized, "uchar4 normalized");

        CHECK(MTKModelIOVertexFormatFromMetal(MTLVertexFormatInvalid) == MDLVertexFormatInvalid, "invalid Metal format");
        CHECK(MTKModelIOVertexFormatFromMetal(MTLVertexFormatUChar4Normalized_BGRA) == MDLVertexFormatInvalid, "BGRA has no ModelIO format");
        CHECK(MTKModelIOVertexFormatFromMetal((MTLVertexFormat) 54 /* FloatRG11B10 */) == MDLVertexFormatInvalid, "RG11B10 has no ModelIO format");
        CHECK(MTKModelIOVertexFormatFromMetal((MTLVertexFormat) 55 /* FloatRGB9E5 */) == MDLVertexFormatInvalid, "RGB9E5 has no ModelIO format");
        CHECK(MTKModelIOVertexFormatFromMetal((MTLVertexFormat) 0xDEADBEEF) == MDLVertexFormatInvalid, "unknown Metal format");
        CHECK(MTKMetalVertexFormatFromModelIO(MDLVertexFormatInvalid) == MTLVertexFormatInvalid, "invalid ModelIO format");
        CHECK(MTKMetalVertexFormatFromModelIO((MDLVertexFormat) 0xDEADBEEF) == MTLVertexFormatInvalid, "unknown ModelIO format");
    }
    if (failures) { printf("%d failure(s)\n", failures); return 1; }
    printf("PASS\n");
    return 0;
}
