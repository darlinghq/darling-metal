// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
// MTLDevice capability queries: supports32BitMSAA, maxArgumentBufferSamplerCount, the sparse tile sizes, the
// concurrent compilation properties, vertex amplification and the features of Apple6 and later GPUs that the device
// does not claim. The device reports the Mac and Common GPU families and the argument-buffer tier its resource heap
// supports, with 16 samplers at tier 1 and 1024 at tier 2. Also checks dynamic libraries and the read-write
// texture tier, and that unsupported shader features are not advertised. The sparse tile of a page size
// holds one page: width * height * depth * bytes per texel * samples == page bytes.
// Exits 77 when there is no Metal device.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <stdlib.h>
#include <string.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static void checkTile(id<MTLDevice> d, MTLTextureType type, MTLPixelFormat format, NSUInteger bytes, NSUInteger samples, MTLSparsePageSize page, NSUInteger pageBytes) {
    MTLSize s = [d sparseTileSizeWithTextureType:type pixelFormat:format sampleCount:samples sparsePageSize:page];
    CHECK(s.width * s.height * s.depth * bytes * samples == pageBytes);
}

int main(void) {
    @autoreleasepool {
        id<MTLDevice> d = MTLCreateSystemDefaultDevice();
        if (!d) { printf("SKIP no Metal device\n"); return 77; }

        CHECK([d supportsFamily: MTLGPUFamilyMac1]);
        // The Mac2 query is checked with function and pipeline creation in mesh_shader.
        CHECK([d supportsFamily: MTLGPUFamilyCommon1]);
        CHECK([d supportsFamily: MTLGPUFamilyCommon2]);
        CHECK([d supportsFamily: MTLGPUFamilyCommon3]);
        for (NSUInteger value = 10000; value <= 10005; ++value) {
            BOOL expected = value != MTLFeatureSet_macOS_ReadWriteTextureTier2
                || d.readWriteTextureSupport == MTLReadWriteTextureTier2;
            CHECK([d supportsFeatureSet: (MTLFeatureSet)value] == expected);
        }

		MTLArgumentBuffersTier tier = d.argumentBuffersSupport;
		CHECK(tier == MTLArgumentBuffersTier1 || tier == MTLArgumentBuffersTier2);
		CHECK(tier == MTLArgumentBuffersTier2 ? d.maxArgumentBufferSamplerCount == 1024
			: d.maxArgumentBufferSamplerCount == 16);
        CHECK(d.maximumConcurrentCompilationTaskCount == 1);
        d.shouldMaximizeConcurrentCompilation = YES;
        CHECK(d.shouldMaximizeConcurrentCompilation);
		CHECK(d.maximumConcurrentCompilationTaskCount == MAX((NSUInteger)1, [[NSProcessInfo processInfo] activeProcessorCount]));
        d.shouldMaximizeConcurrentCompilation = NO;
        CHECK(!d.shouldMaximizeConcurrentCompilation);
		CHECK(d.maximumConcurrentCompilationTaskCount == 1);

		CHECK(d.readWriteTextureSupport >= MTLReadWriteTextureTierNone && d.readWriteTextureSupport <= MTLReadWriteTextureTier2);
		CHECK([d supportsFeatureSet: MTLFeatureSet_macOS_ReadWriteTextureTier2] == (d.readWriteTextureSupport == MTLReadWriteTextureTier2));

        // an 8-bit unsigned normalized and a 32-bit float color format multisample on every Vulkan device
        printf("supports32BitMSAA %d\n", (int)d.supports32BitMSAA);

        // the default sparse page is 16 KB: RGBA8 2D tiles are 64x64x1
        CHECK(d.sparseTileSizeInBytes == 16 * 1024);
        MTLSize def = [d sparseTileSizeWithTextureType:MTLTextureType2D pixelFormat:MTLPixelFormatRGBA8Unorm sampleCount:1];
        CHECK(def.width == 64 && def.height == 64 && def.depth == 1);
        CHECK([d sparseTileSizeInBytesForSparsePageSize:MTLSparsePageSize16] == 16 * 1024);
        CHECK([d sparseTileSizeInBytesForSparsePageSize:MTLSparsePageSize64] == 64 * 1024);
        CHECK([d sparseTileSizeInBytesForSparsePageSize:MTLSparsePageSize256] == 256 * 1024);
        checkTile(d, MTLTextureType2D, MTLPixelFormatRGBA8Unorm, 4, 1, MTLSparsePageSize16, 16 * 1024);
        checkTile(d, MTLTextureType2D, MTLPixelFormatRGBA8Unorm, 4, 1, MTLSparsePageSize64, 64 * 1024);
        MTLSize t64 = [d sparseTileSizeWithTextureType:MTLTextureType2D pixelFormat:MTLPixelFormatRGBA8Unorm sampleCount:1 sparsePageSize:MTLSparsePageSize64];
        CHECK(t64.width == 128 && t64.height == 128);
        MTLSize t256 = [d sparseTileSizeWithTextureType:MTLTextureType2D pixelFormat:MTLPixelFormatRGBA8Unorm sampleCount:1 sparsePageSize:MTLSparsePageSize256];
        CHECK(t256.width == 256 && t256.height == 256);
        checkTile(d, MTLTextureType2D, MTLPixelFormatR8Unorm, 1, 1, MTLSparsePageSize64, 64 * 1024);
        checkTile(d, MTLTextureType2D, MTLPixelFormatRGBA32Float, 16, 1, MTLSparsePageSize256, 256 * 1024);
        checkTile(d, MTLTextureType3D, MTLPixelFormatRGBA8Unorm, 4, 1, MTLSparsePageSize64, 64 * 1024);
        MTLSize none = [d sparseTileSizeWithTextureType:MTLTextureTypeTextureBuffer pixelFormat:MTLPixelFormatRGBA8Unorm sampleCount:1];
        CHECK(none.width == 0 && none.height == 0 && none.depth == 0);
        none = [d sparseTileSizeWithTextureType:MTLTextureType2D pixelFormat:MTLPixelFormatInvalid sampleCount:1];
        CHECK(none.width == 0);

        CHECK([d supportsVertexAmplificationCount:1]);
        CHECK(![d supportsVertexAmplificationCount:2]);
        CHECK(d.supportsDynamicLibraries);
        CHECK(d.supportsRenderDynamicLibraries);
        CHECK(!d.supportsFunctionPointers);
        CHECK(!d.supportsFunctionPointersFromRender);
        CHECK(!d.supportsPrimitiveMotionBlur);
        CHECK(d.supportsQueryTextureLOD);
        CHECK(!d.supportsRaytracing);
        CHECK(!d.supportsRaytracingFromRender);
        CHECK(!d.supportsPlacementSparse);

        SEL maxPosSel = NSSelectorFromString(@"maxCustomSamplePositions");
        CHECK([d respondsToSelector:maxPosSel]);
        Method maxPosMethod = class_getInstanceMethod(object_getClass(d), maxPosSel);
        CHECK(maxPosMethod != NULL);
        if (maxPosMethod != NULL) {
            char *retType = method_copyReturnType(maxPosMethod);
            BOOL retTypeOk = (retType != NULL && strcmp(retType, @encode(NSUInteger)) == 0);
            unsigned int argCount = method_getNumberOfArguments(maxPosMethod);
            CHECK(retTypeOk);
            CHECK(argCount == 2);
            free(retType);
            if (retTypeOk && argCount == 2) {
                NSUInteger maxPos = ((NSUInteger (*)(id, SEL))objc_msgSend)(d, maxPosSel);
                if (d.areProgrammableSamplePositionsSupported)
                    CHECK(maxPos > 0);
                else
                    CHECK(maxPos == 0);
            }
        }

        printf(failures ? "FAIL\n" : "PASS\n");
        return failures != 0;
    }
}
