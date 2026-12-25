// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0
//
// MPSImageAreaMax: the maximum of each channel over the window, the fixed clamp edge mode, the offset, the clip
// rectangle and copies. Exits 77 when there is no Metal device.
#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#include <stdio.h>
#include <string.h>

static int failures;
#define CHECK(c, ...) do { if (!(c)) { printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); failures++; } } while (0)

enum { N = 7 };

static id<MTLTexture> makeTexture(id<MTLDevice> device, const uint8_t *bytes) {
    MTLTextureDescriptor *descriptor = [MTLTextureDescriptor
        texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:N height:N mipmapped:NO];
    descriptor.storageMode = MTLStorageModeShared;
    descriptor.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
    id<MTLTexture> texture = [[device newTextureWithDescriptor:descriptor] autorelease];
    [texture replaceRegion:MTLRegionMake2D(0, 0, N, N) mipmapLevel:0 withBytes:bytes bytesPerRow:N * 4];
    return texture;
}

int main(void) {
    @autoreleasepool {
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (device == nil) {
            printf("no Metal device\n");
            return 77;
        }
        id<MTLCommandQueue> queue = [[device newCommandQueue] autorelease];
        uint8_t in[N * N * 4], blank[N * N * 4], out[N * N * 4];
        for (int i = 0; i < N * N * 4; i++)
            in[i] = (i * 37 + i / 9) % 251;
        memset(blank, 9, sizeof(blank));
        id<MTLTexture> source = makeTexture(device, in);

        MPSImageAreaMax *filter = [[[MPSImageAreaMax alloc] initWithDevice:device kernelWidth:3 kernelHeight:5] autorelease];
        filter.edgeMode = MPSImageEdgeModeZero;
        CHECK(filter.kernelWidth == 3 && filter.kernelHeight == 5 && filter.edgeMode == MPSImageEdgeModeClamp,
              "3 by 5, always clamped");
        filter.offset = (MPSOffset){ -1, 1, 0 };
        filter.clipRect = MTLRegionMake2D(0, 1, 6, 5);
        MPSImageAreaMax *copy = [[filter copy] autorelease];
        id<MTLTexture> destination = makeTexture(device, blank);
        id<MTLCommandBuffer> command = [queue commandBuffer];
        [copy encodeToCommandBuffer:command sourceTexture:source destinationTexture:destination];
        [command commit];
        [command waitUntilCompleted];
        CHECK(command.status == MTLCommandBufferStatusCompleted, "completed: %s", command.error.description.UTF8String);
        [destination getBytes:out bytesPerRow:N * 4 fromRegion:MTLRegionMake2D(0, 0, N, N) mipmapLevel:0];
        for (int y = 0; y < N; y++)
            for (int x = 0; x < N; x++)
                for (int c = 0; c < 4; c++) {
                    int expected = 9;
                    if (x < 6 && y >= 1 && y < 6) {
                        expected = 0;
                        for (int j = -2; j <= 2; j++)
                            for (int i = -1; i <= 1; i++) {
                                int sx = x - 1 + i, sy = y - 1 + 1 + j;
                                sx = sx < 0 ? 0 : sx >= N ? N - 1 : sx;
                                sy = sy < 0 ? 0 : sy >= N ? N - 1 : sy;
                                if (in[4 * (sy * N + sx) + c] > expected)
                                    expected = in[4 * (sy * N + sx) + c];
                            }
                    }
                    CHECK(out[4 * (y * N + x) + c] == expected, "(%d, %d, %d): %u, not %d", x, y, c, out[4 * (y * N + x) + c], expected);
                }
    }
    if (failures == 0)
        printf("PASS\n");
    return failures ? 1 : 0;
}
