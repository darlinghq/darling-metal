// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0
//
// MPSImageAdd: scales and bias, offsets, edge modes, strides, the clip rectangle, the value limits, copies and the
// in-place forms. Exits 77 when there is no Metal device.
#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#include <math.h>
#include <stdio.h>

static int failures;
#define CHECK(c, ...) do { if (!(c)) { printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); failures++; } } while (0)

enum { N = 5 };

static id<MTLTexture> makeTexture(id<MTLDevice> device, float scale) {
    MTLTextureDescriptor *descriptor = [MTLTextureDescriptor
        texture2DDescriptorWithPixelFormat:MTLPixelFormatR32Float width:N height:N mipmapped:NO];
    descriptor.storageMode = MTLStorageModeShared;
    descriptor.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
    id<MTLTexture> texture = [device newTextureWithDescriptor:descriptor];
    float values[N * N];
    for (int i = 0; i < N * N; i++) values[i] = scale * (i + 1);
    [texture replaceRegion:MTLRegionMake2D(0, 0, N, N) mipmapLevel:0 withBytes:values bytesPerRow:N * sizeof(float)];
    return texture;
}

// The pixel of an input made by makeTexture, zero or the nearest edge pixel outside of it.
static float pixel(float scale, int x, int y, BOOL clamp) {
    if (clamp) {
        x = x < 0 ? 0 : x >= N ? N - 1 : x;
        y = y < 0 ? 0 : y >= N ? N - 1 : y;
    }
    return x < 0 || y < 0 || x >= N || y >= N ? 0 : scale * (y * N + x + 1);
}

static void finish(id<MTLCommandBuffer> command, id<MTLTexture> texture, float out[N][N]) {
    [command commit];
    [command waitUntilCompleted];
    CHECK(command.status == MTLCommandBufferStatusCompleted, "completed: %s", command.error.description.UTF8String);
    [texture getBytes:out bytesPerRow:N * sizeof(float) fromRegion:MTLRegionMake2D(0, 0, N, N) mipmapLevel:0];
}

int main(void) {
    @autoreleasepool {
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (device == nil) {
            printf("no Metal device\n");
            return 77;
        }
        id<MTLCommandQueue> queue = [[device newCommandQueue] autorelease];
        id<MTLTexture> first = [makeTexture(device, 1) autorelease];
        id<MTLTexture> second = [makeTexture(device, 100) autorelease];
        id<MTLTexture> result = [makeTexture(device, 0) autorelease];
        float out[N][N];

        MPSImageAdd *add = [[[MPSImageAdd alloc] initWithDevice:device] autorelease];
        CHECK(add.primaryScale == 1 && add.secondaryScale == 1 && add.bias == 0, "the defaults make a plain sum");
        id<MTLCommandBuffer> command = [queue commandBuffer];
        [add encodeToCommandBuffer:command primaryTexture:first secondaryTexture:second destinationTexture:result];
        finish(command, result, out);
        CHECK(out[2][3] == pixel(1, 3, 2, NO) + pixel(100, 3, 2, NO), "plain sum: %f", out[2][3]);

        add.primaryScale = 2;
        add.secondaryScale = -0.5f;
        add.bias = 3;
        add.primaryOffset = (MPSOffset){ 2, -1, 0 };
        add.secondaryOffset = (MPSOffset){ -1, 2, 0 };
        add.secondaryEdgeMode = MPSImageEdgeModeClamp;
        add.clipRect = MTLRegionMake2D(1, 1, 3, 4);
        MPSImageAdd *copy = [[add copy] autorelease];
        result = [makeTexture(device, -1) autorelease];
        command = [queue commandBuffer];
        [copy encodeToCommandBuffer:command primaryTexture:first secondaryTexture:second destinationTexture:result];
        finish(command, result, out);
        for (int y = 0; y < N; y++)
            for (int x = 0; x < N; x++) {
                BOOL inside = x >= 1 && x < 4 && y >= 1;
                float expected = !inside ? pixel(-1, x, y, NO)
                    : 2 * pixel(1, x - 1 + 2, y - 1 - 1, NO) - 0.5f * pixel(100, x - 1 - 1, y - 1 + 2, YES) + 3;
                CHECK(fabsf(out[y][x] - expected) < 0.001f, "(%d, %d): %f, not %f", x, y, out[y][x], expected);
            }

        // a stride of 0 repeats one column of the secondary image; the limits bound the result
        MPSImageAdd *broadcast = [[[MPSImageAdd alloc] initWithDevice:device] autorelease];
        broadcast.secondaryStrideInPixels = MTLSizeMake(0, 1, 1);
        broadcast.maximumValue = 700;
        command = [queue commandBuffer];
        [broadcast encodeToCommandBuffer:command primaryTexture:first secondaryTexture:second destinationTexture:result];
        finish(command, result, out);
        for (int y = 0; y < N; y++)
            for (int x = 0; x < N; x++)
                CHECK(out[y][x] == fminf(700, pixel(1, x, y, NO) + pixel(100, 0, y, NO)), "stride 0 (%d, %d): %f", x, y, out[y][x]);

        BOOL refused = NO;
        @try {
            [broadcast encodeToCommandBuffer:[queue commandBuffer] primaryTexture:first
                            secondaryTexture:second destinationTexture:first];
        } @catch (NSException *exception) {
            refused = [exception.name isEqualToString:NSInvalidArgumentException];
        }
        CHECK(refused, "a destination that is a source is refused");

        add.primaryStrideInPixels = MTLSizeMake(2, 0, 1);
        MPSRegion region = [add primarySourceRegionForDestinationSize:MTLSizeMake(N, N, 1)];
        CHECK(region.origin.x == 2 && region.origin.y == -1 && region.size.width == 5 && region.size.height == 1 &&
              region.size.depth == 1, "primary source region: %f %f %f %f", region.origin.x, region.origin.y,
              region.size.width, region.size.height);
        region = [add secondarySourceRegionForDestinationSize:MTLSizeMake(N, N, 1)];
        CHECK(region.origin.x == -1 && region.origin.y == 2 && region.size.width == 3 && region.size.height == 4,
              "secondary source region: %f %f", region.size.width, region.size.height);

        id<MTLTexture> inPlace = makeTexture(device, 1);
        command = [queue commandBuffer];
        CHECK(![broadcast encodeToCommandBuffer:command inPlacePrimaryTexture:&inPlace secondaryTexture:second
                          fallbackCopyAllocator:nil], "in place needs a copy allocator");
        CHECK([broadcast encodeToCommandBuffer:command inPlacePrimaryTexture:&inPlace secondaryTexture:second
                         fallbackCopyAllocator:^id<MTLTexture>(MPSKernel *kernel, id<MTLCommandBuffer> buffer, id<MTLTexture> source) {
            return makeTexture(device, 0);
        }], "in place with a copy allocator");
        finish(command, inPlace, out);
        CHECK(out[4][4] == 700 && out[0][1] == 2 + 100, "in place: %f %f", out[4][4], out[0][1]);
        [inPlace release];
    }
    if (failures == 0)
        printf("PASS\n");
    return failures ? 1 : 0;
}
