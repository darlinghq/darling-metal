// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0
//
// MPSImageGaussianPyramid: every mipmap level of an odd sized texture, with the default kernel, another centre weight
// and custom weights of an odd by even size. Exits 77 when there is no Metal device.
#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#include <math.h>
#include <stdio.h>

static int failures;
#define CHECK(c, ...) do { if (!(c)) { printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); failures++; } } while (0)

enum { W = 11, H = 9 };

static void checkLevels(id<MTLDevice> device, id<MTLCommandQueue> queue, MPSImagePyramid *filter,
                  const float *weights, int kw, int kh) {
    MTLTextureDescriptor *descriptor = [MTLTextureDescriptor
        texture2DDescriptorWithPixelFormat:MTLPixelFormatR32Float width:W height:H mipmapped:YES];
    descriptor.storageMode = MTLStorageModeShared;
    descriptor.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite | MTLTextureUsagePixelFormatView;
    id<MTLTexture> texture = [[device newTextureWithDescriptor:descriptor] autorelease];
    float above[W * H], level[W * H];
    for (int i = 0; i < W * H; i++)
        above[i] = (i * 13) % 31;
    [texture replaceRegion:MTLRegionMake2D(0, 0, W, H) mipmapLevel:0 withBytes:above bytesPerRow:W * sizeof(float)];

    id<MTLCommandBuffer> command = [queue commandBuffer];
    id<MTLTexture> target = texture;
    CHECK([filter encodeToCommandBuffer:command inPlaceTexture:&target fallbackCopyAllocator:nil] && target == texture,
          "the pyramid is built in place");
    [command commit];
    [command waitUntilCompleted];
    CHECK(command.status == MTLCommandBufferStatusCompleted, "completed: %s", command.error.description.UTF8String);

    int width = W, height = H;
    for (NSUInteger n = 1; n < texture.mipmapLevelCount; n++) {
        int nextWidth = width > 1 ? width / 2 : 1, nextHeight = height > 1 ? height / 2 : 1;
        [texture getBytes:level bytesPerRow:nextWidth * sizeof(float)
               fromRegion:MTLRegionMake2D(0, 0, nextWidth, nextHeight) mipmapLevel:n];
        float expected[W * H];
        for (int y = 0; y < nextHeight; y++)
            for (int x = 0; x < nextWidth; x++) {
                float sum = 0;
                for (int j = 0; j < kh; j++)
                    for (int i = 0; i < kw; i++) {
                        int sx = 2 * x + i - kw / 2, sy = 2 * y + j - kh / 2;
                        sx = sx < 0 ? 0 : sx >= width ? width - 1 : sx;
                        sy = sy < 0 ? 0 : sy >= height ? height - 1 : sy;
                        sum += weights[j * kw + i] * above[sy * width + sx];
                    }
                expected[y * nextWidth + x] = sum;
                CHECK(fabsf(level[y * nextWidth + x] - sum) < 0.001f, "level %lu (%d, %d): %f, not %f",
                      (unsigned long)n, x, y, level[y * nextWidth + x], sum);
            }
        width = nextWidth;
        height = nextHeight;
        for (int i = 0; i < width * height; i++)
            above[i] = expected[i];
    }
}

static void gaussian(float center, float weights[25]) {
    float taps[5] = { 0.25f - center / 2, 0.25f, center, 0.25f, 0.25f - center / 2 };
    for (int i = 0; i < 25; i++)
        weights[i] = taps[i / 5] * taps[i % 5];
}

int main(void) {
    @autoreleasepool {
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (device == nil) {
            printf("no Metal device\n");
            return 77;
        }
        id<MTLCommandQueue> queue = [[device newCommandQueue] autorelease];
        float weights[25];

        gaussian(0.375f, weights);
        MPSImageGaussianPyramid *filter = [[[MPSImageGaussianPyramid alloc] initWithDevice:device] autorelease];
        CHECK(filter.kernelWidth == 5 && filter.kernelHeight == 5, "a 5 tap kernel");
        // as on macOS 27.3 (arm64); the levels below are computed for clamped edges
        CHECK(filter.edgeMode == MPSImageEdgeModeZero, "the default edge mode");
        filter.edgeMode = MPSImageEdgeModeClamp;
        checkLevels(device, queue, filter, weights, 5, 5);

        gaussian(0.6f, weights);
        filter = [[[MPSImageGaussianPyramid alloc] initWithDevice:device centerWeight:0.6f] autorelease];
        filter.edgeMode = MPSImageEdgeModeClamp;
        checkLevels(device, queue, [[filter copy] autorelease], weights, 5, 5);

        const float custom[6] = { 0.1f, 0.2f, 0.3f, 0.15f, 0.05f, 0.2f };
        filter = [[[MPSImageGaussianPyramid alloc] initWithDevice:device kernelWidth:3 kernelHeight:2
                                                          weights:custom] autorelease];
        filter.edgeMode = MPSImageEdgeModeClamp;
        checkLevels(device, queue, filter, custom, 3, 2);
    }
    if (failures == 0)
        printf("PASS\n");
    return failures ? 1 : 0;
}
