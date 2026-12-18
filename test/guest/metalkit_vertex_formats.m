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
        const MTLVertexFormat shared[] = {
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
        for (size_t i = 0; i < sizeof shared / sizeof shared[0]; i++) {
            MDLVertexFormat model = MTKModelIOVertexFormatFromMetal(shared[i]);
            CHECK(model != MDLVertexFormatInvalid, "Metal format %lu has a ModelIO format", (unsigned long) shared[i]);
            CHECK(MTKMetalVertexFormatFromModelIO(model) == shared[i], "Metal format %lu round-trips", (unsigned long) shared[i]);
            for (size_t j = 0; j < i; j++)
                CHECK(MTKModelIOVertexFormatFromMetal(shared[j]) != model, "Metal formats %lu and %lu map to different ModelIO formats", (unsigned long) shared[j], (unsigned long) shared[i]);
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
