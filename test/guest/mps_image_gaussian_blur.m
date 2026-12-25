// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
//
// MPSImageGaussianBlur: the sigma property, the refusal of a sigma that is not positive, the blur of an impulse and of a
// uniform image with each edge mode, the clip rectangle and the offset. The expectations follow Apple's public
// documentation of MPSImageGaussianBlur, MPSUnaryImageKernel and MPSImageEdgeMode and the properties of a Gaussian (the
// weights are symmetric, fall off with the distance and sum to one); the exact width of the window is not documented
// and is not checked.
// Exits 77 when there is no Metal device.
#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int failures;
#define CHECK(c, ...) do { if (!(c)) { printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); failures++; } } while (0)

enum { N = 9 };

static id<MTLTexture> makeTexture(id<MTLDevice> device) {
    MTLTextureDescriptor *descriptor = [MTLTextureDescriptor
        texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:N height:N mipmapped:NO];
    descriptor.storageMode = MTLStorageModeShared;
    descriptor.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
    return [[device newTextureWithDescriptor:descriptor] autorelease];
}

static void fill(id<MTLTexture> texture, uint8_t red) {
    uint8_t bytes[N * N * 4];
    for (int i = 0; i < N * N; i++) {
        bytes[4 * i] = red;
        bytes[4 * i + 1] = red;
        bytes[4 * i + 2] = red;
        bytes[4 * i + 3] = 255;
    }
    [texture replaceRegion:MTLRegionMake2D(0, 0, N, N) mipmapLevel:0 withBytes:bytes bytesPerRow:N * 4];
}

static void setPixel(id<MTLTexture> texture, int x, int y, uint8_t red) {
    uint8_t pixel[4] = { red, red, red, 255 };
    [texture replaceRegion:MTLRegionMake2D(x, y, 1, 1) mipmapLevel:0 withBytes:pixel bytesPerRow:4];
}

static void run(MPSImageGaussianBlur *blur, id<MTLCommandQueue> queue, id<MTLTexture> source, id<MTLTexture> destination, uint8_t out[N][N]) {
    id<MTLCommandBuffer> command = [queue commandBuffer];
    [blur encodeToCommandBuffer:command sourceTexture:source destinationTexture:destination];
    [command commit];
    [command waitUntilCompleted];
    CHECK(command.status == MTLCommandBufferStatusCompleted, "the blur completed: %s", command.error.description.UTF8String);
    uint8_t bytes[N * N * 4];
    [destination getBytes:bytes bytesPerRow:N * 4 fromRegion:MTLRegionMake2D(0, 0, N, N) mipmapLevel:0];
    for (int y = 0; y < N; y++)
        for (int x = 0; x < N; x++)
            out[y][x] = bytes[4 * (y * N + x)];
}

int main(void) {
    @autoreleasepool {
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (device == nil) {
            printf("no Metal device\n");
            return 77;
        }
        id<MTLCommandQueue> queue = [[device newCommandQueue] autorelease];
        id<MTLTexture> source = makeTexture(device);
        id<MTLTexture> destination = makeTexture(device);
        uint8_t out[N][N];

        MPSImageGaussianBlur *blur = [[[MPSImageGaussianBlur alloc] initWithDevice:device sigma:1.0f] autorelease];
        CHECK(blur.sigma == 1.0f && blur.device == device, "sigma and device are kept");
        CHECK([[blur copy] sigma] == 1.0f, "a copy keeps the sigma");
        blur.offset = (MPSOffset){ 1, 2, 0 };
        MPSImageGaussianBlur *onDevice = [[blur copyWithZone:nil device:device] autorelease];
        CHECK(onDevice.sigma == 1.0f && onDevice.device == device && onDevice.offset.y == 2,
              "a copy for a device keeps the sigma and offset");
        blur.offset = (MPSOffset){ 0, 0, 0 };

        BOOL refused = NO;
        @try {
            [[[MPSImageGaussianBlur alloc] initWithDevice:device sigma:0.0f] autorelease];
        } @catch (NSException *exception) {
            refused = [exception.name isEqualToString:NSInvalidArgumentException];
        }
        CHECK(refused, "a sigma of 0 is refused with NSInvalidArgumentException");

        // an impulse spreads out symmetrically and keeps its energy
        fill(source, 0);
        setPixel(source, 4, 4, 255);
        run(blur, queue, source, destination, out);
        CHECK(out[4][4] > out[4][5] && out[4][5] > out[4][6] && out[4][6] >= out[4][7], "the row falls off with the distance: %u %u %u %u", out[4][4], out[4][5], out[4][6], out[4][7]);
        CHECK(abs((int) out[4][3] - (int) out[4][5]) <= 1 && abs((int) out[3][4] - (int) out[5][4]) <= 1 && abs((int) out[3][4] - (int) out[4][5]) <= 1,
              "the blur is symmetric");
        CHECK(out[4][4] < 255 && out[4][4] > 20, "the peak is lower than the impulse: %u", out[4][4]);
        int sum = 0;
        for (int y = 0; y < N; y++)
            for (int x = 0; x < N; x++)
                sum += out[y][x];
        CHECK(sum > 255 * 0.94 && sum < 255 * 1.06, "the sum of the pixels is kept: %d", sum);

        // a wider sigma has a lower peak
        MPSImageGaussianBlur *wide = [[[MPSImageGaussianBlur alloc] initWithDevice:device sigma:2.0f] autorelease];
        uint8_t wideOut[N][N];
        run(wide, queue, source, destination, wideOut);
        CHECK(wideOut[4][4] < out[4][4], "a larger sigma lowers the peak: %u against %u", wideOut[4][4], out[4][4]);

        // a uniform image: unchanged inside; the clamp edge mode keeps the edge, the zero edge mode darkens it
        fill(source, 100);
        MPSImageGaussianBlur *clamped = [[[MPSImageGaussianBlur alloc] initWithDevice:device sigma:1.0f] autorelease];
        clamped.edgeMode = MPSImageEdgeModeClamp;
        run(clamped, queue, source, destination, out);
        CHECK(abs((int) out[4][4] - 100) <= 1 && abs((int) out[0][0] - 100) <= 1 && abs((int) out[0][4] - 100) <= 1, "clamped uniform image stays 100: %u %u %u", out[4][4], out[0][0], out[0][4]);
        run(blur, queue, source, destination, out);
        CHECK(abs((int) out[4][4] - 100) <= 1, "the middle of a uniform image stays 100: %u", out[4][4]);
        CHECK(out[0][4] < 90 && out[0][0] < out[0][4], "zero edge mode darkens the edge and more the corner: %u %u", out[0][4], out[0][0]);

        // the clip rectangle limits what is written
        fill(source, 100);
        fill(destination, 77);
        MPSImageGaussianBlur *clipped = [[[MPSImageGaussianBlur alloc] initWithDevice:device sigma:1.0f] autorelease];
        clipped.edgeMode = MPSImageEdgeModeClamp;
        clipped.clipRect = MTLRegionMake2D(2, 3, 3, 2);
        run(clipped, queue, source, destination, out);
        BOOL clipOk = YES;
        for (int y = 0; y < N; y++) {
            for (int x = 0; x < N; x++) {
                BOOL inside = x >= 2 && x < 5 && y >= 3 && y < 5;
                clipOk = clipOk && (inside ? abs((int) out[y][x] - 100) <= 1 : out[y][x] == 77);
            }
        }
        CHECK(clipOk, "only the clip rectangle is written");

        // the offset: destination (x, y) reads the source at (x + offset.x, y + offset.y)
        fill(source, 0);
        setPixel(source, 6, 4, 255);
        MPSImageGaussianBlur *shifted = [[[MPSImageGaussianBlur alloc] initWithDevice:device sigma:1.0f] autorelease];
        shifted.offset = (MPSOffset){ 2, 0, 0 };
        run(shifted, queue, source, destination, out);
        int bestX = 0, bestY = 0;
        for (int y = 0; y < N; y++)
            for (int x = 0; x < N; x++)
                if (out[y][x] > out[bestY][bestX]) { bestX = x; bestY = y; }
        CHECK(bestX == 4 && bestY == 4, "the impulse at (6, 4) shows at (4, 4) with an offset of 2: got (%d, %d)", bestX, bestY);
    }
    if (failures == 0)
        printf("PASS\n");
    return failures ? 1 : 0;
}
