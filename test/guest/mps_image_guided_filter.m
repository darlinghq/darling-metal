// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0
//
// MPSImageGuidedFilter: regression and reconstruction with a pair of coefficient textures and with one, weights, the
// reconstruct scale and offset, and copies. The expected values follow the guided filter of He, Sun and Tang.
// Exits 77 when there is no Metal device.
#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#include <math.h>
#include <stdio.h>

static int failures;
#define CHECK(c, ...) do { if (!(c)) { printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); failures++; } } while (0)

enum { N = 7, D = 3 };

static id<MTLTexture> makeTexture(id<MTLDevice> device, MTLPixelFormat format, const float *values, int channels) {
    MTLTextureDescriptor *descriptor = [MTLTextureDescriptor
        texture2DDescriptorWithPixelFormat:format width:N height:N mipmapped:NO];
    descriptor.storageMode = MTLStorageModeShared;
    descriptor.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
    id<MTLTexture> texture = [[device newTextureWithDescriptor:descriptor] autorelease];
    if (values)
        [texture replaceRegion:MTLRegionMake2D(0, 0, N, N) mipmapLevel:0 withBytes:values
                   bytesPerRow:N * channels * sizeof(float)];
    return texture;
}

// The mean over the part of the window inside the image.
static void mean(const double in[N][N], double out[N][N]) {
    for (int y = 0; y < N; y++)
        for (int x = 0; x < N; x++) {
            double sum = 0;
            int count = 0;
            for (int j = y - D / 2; j <= y + D / 2; j++)
                for (int i = x - D / 2; i <= x + D / 2; i++)
                    if (i >= 0 && j >= 0 && i < N && j < N) {
                        sum += in[j][i];
                        count++;
                    }
            out[y][x] = sum / count;
        }
}

int main(void) {
    @autoreleasepool {
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (device == nil) {
            printf("no Metal device\n");
            return 77;
        }
        id<MTLCommandQueue> queue = [[device newCommandQueue] autorelease];
        const float epsilon = 0.01f;
        float guide[N * N], source[N * N], weight[N * N], color[N * N * 4] = {0}, out[N * N];
        double w[N][N], wi[N][N], wp[N][N], wii[N][N], wip[N][N], a[N][N], b[N][N];
        for (int y = 0; y < N; y++)
            for (int x = 0; x < N; x++) {
                int k = y * N + x;
                guide[k] = color[4 * k] = ((x * 5 + y * 3) % 7) / 7.0f;
                source[k] = ((x * x + y) % 9) / 9.0f;
                weight[k] = 1 + (x + 2 * y) % 3;
                w[y][x] = weight[k];
                wi[y][x] = w[y][x] * guide[k];
                wp[y][x] = w[y][x] * source[k];
                wii[y][x] = wi[y][x] * guide[k];
                wip[y][x] = wi[y][x] * source[k];
            }
        double sw[N][N], si[N][N], sp[N][N], sii[N][N], sip[N][N];
        mean(w, sw); mean(wi, si); mean(wp, sp); mean(wii, sii); mean(wip, sip);
        for (int y = 0; y < N; y++)
            for (int x = 0; x < N; x++) {
                double mi = si[y][x] / sw[y][x], mp = sp[y][x] / sw[y][x];
                a[y][x] = (sip[y][x] / sw[y][x] - mi * mp) / (sii[y][x] / sw[y][x] - mi * mi + epsilon);
                b[y][x] = mp - a[y][x] * mi;
            }
        double ma[N][N], mb[N][N];
        mean(a, ma); mean(b, mb);

        MPSImageGuidedFilter *filter = [[[MPSImageGuidedFilter alloc] initWithDevice:device kernelDiameter:D] autorelease];
        filter.epsilon = epsilon;
        filter.reconstructScale = 2;
        filter.reconstructOffset = 0.5f;
        MPSImageGuidedFilter *copy = [[filter copy] autorelease];
        CHECK(copy.kernelDiameter == D && copy.epsilon == epsilon && copy.reconstructScale == 2 && copy.reconstructOffset == 0.5f,
              "a copy keeps the parameters");

        id<MTLTexture> sourceTexture = makeTexture(device, MTLPixelFormatR32Float, source, 1);
        id<MTLTexture> weightTexture = makeTexture(device, MTLPixelFormatR32Float, weight, 1);
        // a single channel guidance with a pair of textures, then an RGB one (green and blue constant) with one texture
        for (int combined = 0; combined <= 1; combined++) {
            id<MTLTexture> guidance = combined ? makeTexture(device, MTLPixelFormatRGBA32Float, color, 4)
                                               : makeTexture(device, MTLPixelFormatR32Float, guide, 1);
            id<MTLTexture> first = makeTexture(device, MTLPixelFormatRGBA32Float, NULL, 4);
            id<MTLTexture> second = makeTexture(device, MTLPixelFormatRGBA32Float, NULL, 4);
            id<MTLTexture> destination = makeTexture(device, MTLPixelFormatR32Float, NULL, 1);
            id<MTLCommandBuffer> command = [queue commandBuffer];
            if (combined) {
                [copy encodeRegressionToCommandBuffer:command sourceTexture:sourceTexture guidanceTexture:guidance
                                       weightsTexture:weightTexture destinationCoefficientsTexture:first];
                [copy encodeReconstructionToCommandBuffer:command guidanceTexture:guidance coefficientsTexture:first
                                       destinationTexture:destination];
            } else {
                [copy encodeRegressionToCommandBuffer:command sourceTexture:sourceTexture guidanceTexture:guidance
                                       weightsTexture:weightTexture destinationCoefficientsTextureA:first
                      destinationCoefficientsTextureB:second];
                [copy encodeReconstructionToCommandBuffer:command guidanceTexture:guidance coefficientsTextureA:first
                                     coefficientsTextureB:second destinationTexture:destination];
            }
            [command commit];
            [command waitUntilCompleted];
            CHECK(command.status == MTLCommandBufferStatusCompleted, "completed: %s", command.error.description.UTF8String);
            [destination getBytes:out bytesPerRow:N * sizeof(float) fromRegion:MTLRegionMake2D(0, 0, N, N) mipmapLevel:0];
            for (int y = 0; y < N; y++)
                for (int x = 0; x < N; x++) {
                    double expected = 2 * (ma[y][x] * guide[y * N + x] + mb[y][x]) + 0.5;
                    CHECK(fabs(out[y * N + x] - expected) < 0.001, "combined %d (%d, %d): %f, not %f",
                          combined, x, y, out[y * N + x], expected);
                }
        }
    }
    if (failures == 0)
        printf("PASS\n");
    return failures ? 1 : 0;
}
