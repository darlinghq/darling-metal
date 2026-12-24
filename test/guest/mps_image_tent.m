// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0
//
// MPSImageTent: the weights of an impulse, both edge modes, the offset, the clip rectangle, copies, the refusal of an
// even size and in-place encoding. Exits 77 when there is no Metal device.
#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

static int failures;
#define CHECK(c, ...) do { if (!(c)) { printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); failures++; } } while (0)

enum { N = 7 };
static const float zero[N][N];

static id<MTLTexture> makeTexture(id<MTLDevice> device, const float values[N][N]) {
    MTLTextureDescriptor *descriptor = [MTLTextureDescriptor
        texture2DDescriptorWithPixelFormat:MTLPixelFormatR32Float width:N height:N mipmapped:NO];
    descriptor.storageMode = MTLStorageModeShared;
    descriptor.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
    id<MTLTexture> texture = [device newTextureWithDescriptor:descriptor];
    [texture replaceRegion:MTLRegionMake2D(0, 0, N, N) mipmapLevel:0 withBytes:values bytesPerRow:N * sizeof(float)];
    return texture;
}

static void finish(id<MTLCommandBuffer> command, id<MTLTexture> texture, float out[N][N]) {
    [command commit];
    [command waitUntilCompleted];
    CHECK(command.status == MTLCommandBufferStatusCompleted, "completed: %s", command.error.description.UTF8String);
    [texture getBytes:out bytesPerRow:N * sizeof(float) fromRegion:MTLRegionMake2D(0, 0, N, N) mipmapLevel:0];
}

// The tent of the given size at one pixel, computed directly.
static float tent(const float in[N][N], int x, int y, int width, int height, BOOL clamp) {
    int rx = width / 2, ry = height / 2;
    float sum = 0, total = 0;
    for (int j = -ry; j <= ry; j++)
        for (int i = -rx; i <= rx; i++) {
            float weight = (rx + 1 - abs(i)) * (ry + 1 - abs(j));
            int sx = x + i, sy = y + j;
            if (clamp) {
                sx = sx < 0 ? 0 : sx >= N ? N - 1 : sx;
                sy = sy < 0 ? 0 : sy >= N ? N - 1 : sy;
            }
            total += weight;
            if (sx >= 0 && sy >= 0 && sx < N && sy < N)
                sum += weight * in[sy][sx];
        }
    return sum / total;
}

int main(void) {
    @autoreleasepool {
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (device == nil) {
            printf("no Metal device\n");
            return 77;
        }
        id<MTLCommandQueue> queue = [[device newCommandQueue] autorelease];
        float in[N][N], out[N][N];
        for (int y = 0; y < N; y++)
            for (int x = 0; x < N; x++)
                in[y][x] = (x * 7 + y * 3) % 11;
        id<MTLTexture> source = [makeTexture(device, in) autorelease];

        MPSImageTent *filter = [[[MPSImageTent alloc] initWithDevice:device kernelWidth:5 kernelHeight:3] autorelease];
        CHECK(filter.kernelWidth == 5 && filter.kernelHeight == 3 && [filter isKindOfClass:[MPSImageBox class]], "a box kernel of 5 by 3");
        for (int clamp = 0; clamp <= 1; clamp++) {
            filter.edgeMode = clamp ? MPSImageEdgeModeClamp : MPSImageEdgeModeZero;
            id<MTLTexture> destination = [makeTexture(device, zero) autorelease];
            id<MTLCommandBuffer> command = [queue commandBuffer];
            [filter encodeToCommandBuffer:command sourceTexture:source destinationTexture:destination];
            finish(command, destination, out);
            for (int y = 0; y < N; y++)
                for (int x = 0; x < N; x++)
                    CHECK(fabsf(out[y][x] - tent(in, x, y, 5, 3, clamp)) < 0.001f, "edge %d (%d, %d): %f", clamp, x, y, out[y][x]);
        }

        filter.offset = (MPSOffset){ 1, 2, 0 };
        filter.clipRect = MTLRegionMake2D(2, 1, 3, 4);
        MPSImageTent *copy = [[filter copy] autorelease];
        CHECK(copy.kernelWidth == 5 && copy.offset.y == 2, "a copy keeps the size and offset");
        id<MTLTexture> destination = [makeTexture(device, zero) autorelease];
        id<MTLCommandBuffer> command = [queue commandBuffer];
        [copy encodeToCommandBuffer:command sourceTexture:source destinationTexture:destination];
        finish(command, destination, out);
        for (int y = 0; y < N; y++)
            for (int x = 0; x < N; x++) {
                BOOL inside = x >= 2 && x < 5 && y >= 1 && y < 5;
                float expected = inside ? tent(in, x - 2 + 1, y - 1 + 2, 5, 3, YES) : 0;
                CHECK(fabsf(out[y][x] - expected) < 0.001f, "clip (%d, %d): %f, not %f", x, y, out[y][x], expected);
            }

        BOOL refused = NO;
        @try {
            [[[MPSImageTent alloc] initWithDevice:device kernelWidth:4 kernelHeight:3] autorelease];
        } @catch (NSException *exception) {
            refused = [exception.name isEqualToString:NSInvalidArgumentException];
        }
        CHECK(refused, "an even size is refused");

        filter = [[[MPSImageTent alloc] initWithDevice:device kernelWidth:3 kernelHeight:3] autorelease];
        id<MTLTexture> inPlace = makeTexture(device, in);
        command = [queue commandBuffer];
        CHECK(![filter encodeToCommandBuffer:command inPlaceTexture:&inPlace fallbackCopyAllocator:nil], "in place needs an allocator");
        CHECK([filter encodeToCommandBuffer:command inPlaceTexture:&inPlace
                      fallbackCopyAllocator:^id<MTLTexture>(MPSKernel *kernel, id<MTLCommandBuffer> buffer, id<MTLTexture> texture) {
            return makeTexture(device, zero);
        }], "in place with an allocator");
        finish(command, inPlace, out);
        CHECK(fabsf(out[3][3] - tent(in, 3, 3, 3, 3, NO)) < 0.001f, "in place: %f", out[3][3]);
        [inPlace release];
    }
    if (failures == 0)
        printf("PASS\n");
    return failures ? 1 : 0;
}
