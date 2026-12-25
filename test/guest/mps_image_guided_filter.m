// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0
//
// MPSImageGuidedFilter: regression and reconstruction with a pair of coefficient textures and with one, weights, the
// reconstruct scale and offset, copies, an RGB guidance, an even diameter and a reconstruction at another size, windows without weight, and the release of
// an unsuitable texture from a copy allocator. The expected values follow the guided filter of He, Sun and Tang.
// Exits 77 when there is no Metal device.
#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#import <objc/runtime.h>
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

// The mean over the windows that contain the pixel.
static void average(const double in[N][N], double out[N][N], int d) {
    for (int y = 0; y < N; y++)
        for (int x = 0; x < N; x++) {
            double sum = 0;
            int count = 0;
            for (int j = y - (d - 1 - d / 2); j <= y + d / 2; j++)
                for (int i = x - (d - 1 - d / 2); i <= x + d / 2; i++)
                    if (i >= 0 && j >= 0 && i < N && j < N) {
                        sum += in[j][i];
                        count++;
                    }
            out[y][x] = sum / count;
        }
}

// The guided filter against an RGB guidance, with the models averaged: (a.r, a.g, a.b, b) per pixel.
static void models(const float *guide, const float *source, int d, double epsilon, double out[4][N][N]) {
    double raw[4][N][N];
    for (int y = 0; y < N; y++)
        for (int x = 0; x < N; x++) {
            double m[3][4] = {{0}}, mean[3] = {0}, sourceMean = 0;
            int left = MAX(x - d / 2, 0), right = MIN(x - d / 2 + d, N), top = MAX(y - d / 2, 0), bottom = MIN(y - d / 2 + d, N);
            int count = (right - left) * (bottom - top);
            for (int j = top; j < bottom; j++)
                for (int i = left; i < right; i++) {
                    for (int c = 0; c < 3; c++) mean[c] += guide[4 * (j * N + i) + c] / (double)count;
                    sourceMean += source[j * N + i] / (double)count;
                }
            for (int j = top; j < bottom; j++)
                for (int i = left; i < right; i++)
                    for (int c = 0; c < 3; c++) {
                        double g = guide[4 * (j * N + i) + c] - mean[c];
                        for (int k = 0; k < 3; k++) m[c][k] += g * (guide[4 * (j * N + i) + k] - mean[k]) / count;
                        m[c][3] += g * (source[j * N + i] - sourceMean) / count;
                    }
            for (int c = 0; c < 3; c++) m[c][c] += epsilon;
            // Gauss-Jordan elimination; epsilon keeps every pivot positive
            for (int c = 0; c < 3; c++)
                for (int k = 0; k < 3; k++) {
                    if (k == c) continue;
                    double f = m[k][c] / m[c][c];
                    for (int i = 0; i < 4; i++) m[k][i] -= f * m[c][i];
                }
            raw[3][y][x] = sourceMean;
            for (int c = 0; c < 3; c++) {
                raw[c][y][x] = m[c][3] / m[c][c];
                raw[3][y][x] -= raw[c][y][x] * mean[c];
            }
        }
    for (int c = 0; c < 4; c++)
        average(raw[c], out[c], d);
}

// Bilinear sampling of an N by N plane at the centres of a finer or coarser grid.
static double sample(const double in[N][N], int x, int y, int width, int height) {
    double fx = (x + 0.5) * N / width - 0.5, fy = (y + 0.5) * N / height - 0.5, sum = 0;
    fx = fx < 0 ? 0 : fx > N - 1 ? N - 1 : fx;
    fy = fy < 0 ? 0 : fy > N - 1 ? N - 1 : fy;
    for (int j = 0; j < N; j++)
        for (int i = 0; i < N; i++)
            sum += in[j][i] * fmax(0, 1 - fabs(fx - i)) * fmax(0, 1 - fabs(fy - j));
    return sum;
}

// An RGB guidance with three different channels, regression at N by N and reconstruction at another size.
static void checkColor(id<MTLDevice> device, id<MTLCommandQueue> queue, const float *source, int d) {
    enum { WIDE = 2 * N, HIGH = N + 3 };
    float guide[N * N * 4], big[HIGH][WIDE][4], out[HIGH][WIDE];
    for (int i = 0; i < N * N * 4; i++) guide[i] = ((i * 7 + i / 5) % 11) / 11.0f;
    for (int i = 0; i < HIGH * WIDE * 4; i++) (&big[0][0][0])[i] = ((i * 5 + i / 7) % 13) / 13.0f;
    double m[4][N][N];
    models(guide, source, d, 0.01, m);

    MPSImageGuidedFilter *filter = [[[MPSImageGuidedFilter alloc] initWithDevice:device kernelDiameter:d] autorelease];
    filter.epsilon = 0.01f;
    MTLTextureDescriptor *descriptor = [MTLTextureDescriptor
        texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA32Float width:WIDE height:HIGH mipmapped:NO];
    descriptor.storageMode = MTLStorageModeShared;
    descriptor.usage = MTLTextureUsageShaderRead;
    id<MTLTexture> bigTexture = [[device newTextureWithDescriptor:descriptor] autorelease];
    [bigTexture replaceRegion:MTLRegionMake2D(0, 0, WIDE, HIGH) mipmapLevel:0 withBytes:big bytesPerRow:sizeof(big[0])];
    descriptor.pixelFormat = MTLPixelFormatR32Float;
    descriptor.usage = MTLTextureUsageShaderWrite;
    id<MTLTexture> destination = [[device newTextureWithDescriptor:descriptor] autorelease];
    id<MTLTexture> coefficients = makeTexture(device, MTLPixelFormatRGBA32Float, NULL, 4);

    id<MTLCommandBuffer> command = [queue commandBuffer];
    [filter encodeRegressionToCommandBuffer:command
                              sourceTexture:makeTexture(device, MTLPixelFormatR32Float, source, 1)
                            guidanceTexture:makeTexture(device, MTLPixelFormatRGBA32Float, guide, 4)
                             weightsTexture:nil destinationCoefficientsTexture:coefficients];
    [filter encodeReconstructionToCommandBuffer:command guidanceTexture:bigTexture coefficientsTexture:coefficients
                             destinationTexture:destination];
    [command commit];
    [command waitUntilCompleted];
    CHECK(command.status == MTLCommandBufferStatusCompleted, "completed: %s", command.error.description.UTF8String);
    [destination getBytes:out bytesPerRow:sizeof(out[0]) fromRegion:MTLRegionMake2D(0, 0, WIDE, HIGH) mipmapLevel:0];
    for (int y = 0; y < HIGH; y++)
        for (int x = 0; x < WIDE; x++) {
            double expected = sample(m[3], x, y, WIDE, HIGH);
            for (int c = 0; c < 3; c++)
                expected += sample(m[c], x, y, WIDE, HIGH) * big[y][x][c];
            CHECK(fabs(out[y][x] - expected) < 0.001, "colour d=%d (%d, %d): %f, not %f", d, x, y, out[y][x], expected);
        }
}

// A constant source stays constant, also where every weight of a window is 0.
static void checkZeroWeights(id<MTLDevice> device, id<MTLCommandQueue> queue, const float *guide) {
    float source[N * N], weight[N * N], out[N * N];
    for (int i = 0; i < N * N; i++) {
        source[i] = 0.75f;
        weight[i] = i % N < 3;
    }
    MPSImageGuidedFilter *filter = [[[MPSImageGuidedFilter alloc] initWithDevice:device kernelDiameter:D] autorelease];
    id<MTLTexture> guidance = makeTexture(device, MTLPixelFormatR32Float, guide, 1);
    id<MTLTexture> a = makeTexture(device, MTLPixelFormatRGBA32Float, NULL, 4);
    id<MTLTexture> b = makeTexture(device, MTLPixelFormatRGBA32Float, NULL, 4);
    id<MTLTexture> destination = makeTexture(device, MTLPixelFormatR32Float, NULL, 1);
    id<MTLCommandBuffer> command = [queue commandBuffer];
    [filter encodeRegressionToCommandBuffer:command sourceTexture:makeTexture(device, MTLPixelFormatR32Float, source, 1)
                            guidanceTexture:guidance weightsTexture:makeTexture(device, MTLPixelFormatR32Float, weight, 1)
            destinationCoefficientsTextureA:a destinationCoefficientsTextureB:b];
    [filter encodeReconstructionToCommandBuffer:command guidanceTexture:guidance coefficientsTextureA:a
                           coefficientsTextureB:b destinationTexture:destination];
    [command commit];
    [command waitUntilCompleted];
    CHECK(command.status == MTLCommandBufferStatusCompleted, "completed: %s", command.error.description.UTF8String);
    [destination getBytes:out bytesPerRow:N * sizeof(float) fromRegion:MTLRegionMake2D(0, 0, N, N) mipmapLevel:0];
    for (int i = 0; i < N * N; i++)
        CHECK(fabsf(out[i] - 0.75f) < 0.001f, "zero weights (%d, %d): %f", i % N, i / N, out[i]);
}

// Epsilon 0 and a constant guidance except for its centre pixel, which has no weight: the variance of the guidance is
// exactly 0 there, and rounding noise in its place shows in the centre.
static void checkUnweightedCentre(id<MTLDevice> device, id<MTLCommandQueue> queue) {
    float guide[N * N], source[N * N], weight[N * N], out[N * N];
    for (int i = 0; i < N * N; i++) {
        guide[i] = 0.05f;
        source[i] = ((i * 5) % 7) / 7.0f;
        weight[i] = 1;
    }
    guide[N * N / 2] = 0.2f;
    weight[N * N / 2] = 0;
    MPSImageGuidedFilter *filter = [[[MPSImageGuidedFilter alloc] initWithDevice:device kernelDiameter:D] autorelease];
    filter.epsilon = 0;
    for (int combined = 0; combined <= 1; combined++) {
        id<MTLTexture> guidance = makeTexture(device, MTLPixelFormatR32Float, guide, 1);
        id<MTLTexture> sourceTexture = makeTexture(device, MTLPixelFormatR32Float, source, 1);
        id<MTLTexture> weights = makeTexture(device, MTLPixelFormatR32Float, weight, 1);
        id<MTLTexture> a = makeTexture(device, MTLPixelFormatRGBA32Float, NULL, 4);
        id<MTLTexture> b = makeTexture(device, MTLPixelFormatRGBA32Float, NULL, 4);
        id<MTLTexture> destination = makeTexture(device, MTLPixelFormatR32Float, NULL, 1);
        id<MTLCommandBuffer> command = [queue commandBuffer];
        if (combined) {
            [filter encodeRegressionToCommandBuffer:command sourceTexture:sourceTexture guidanceTexture:guidance
                                     weightsTexture:weights destinationCoefficientsTexture:a];
            [filter encodeReconstructionToCommandBuffer:command guidanceTexture:guidance coefficientsTexture:a
                                     destinationTexture:destination];
        } else {
            [filter encodeRegressionToCommandBuffer:command sourceTexture:sourceTexture guidanceTexture:guidance
                                     weightsTexture:weights destinationCoefficientsTextureA:a
                    destinationCoefficientsTextureB:b];
            [filter encodeReconstructionToCommandBuffer:command guidanceTexture:guidance coefficientsTextureA:a
                                   coefficientsTextureB:b destinationTexture:destination];
        }
        [command commit];
        [command waitUntilCompleted];
        CHECK(command.status == MTLCommandBufferStatusCompleted, "completed: %s", command.error.description.UTF8String);
        [destination getBytes:out bytesPerRow:N * sizeof(float) fromRegion:MTLRegionMake2D(0, 0, N, N) mipmapLevel:0];
        CHECK(fabsf(out[N * N / 2] - 0.51786f) < 0.001f, "unweighted centre, combined %d: %f", combined, out[N * N / 2]);
    }
}

static int released;
@interface ReleaseWatcher : NSObject
@end
@implementation ReleaseWatcher
- (void)dealloc {
    released++;
    [super dealloc];
}
@end

// The guided filter has no in-place form, so this uses a box filter. Its copy allocator hands over a 2D array
// texture, which the encoding refuses; the kernel owns that texture and has to release it.
static void checkUnsuitableAllocation(id<MTLDevice> device, id<MTLCommandQueue> queue, const float *source) {
    MPSImageBox *box = [[[MPSImageBox alloc] initWithDevice:device kernelWidth:3 kernelHeight:3] autorelease];
    id<MTLTexture> original = makeTexture(device, MTLPixelFormatR32Float, source, 1);
    id<MTLTexture> texture = original;
    BOOL refused = NO;
    @autoreleasepool {
        @try {
            [box encodeToCommandBuffer:[queue commandBuffer] inPlaceTexture:&texture
                 fallbackCopyAllocator:^id<MTLTexture>(MPSKernel *kernel, id<MTLCommandBuffer> buffer, id<MTLTexture> used) {
                MTLTextureDescriptor *descriptor = [MTLTextureDescriptor
                    texture2DDescriptorWithPixelFormat:MTLPixelFormatR32Float width:N height:N mipmapped:NO];
                descriptor.textureType = MTLTextureType2DArray;
                descriptor.arrayLength = 2;
                descriptor.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
                id<MTLTexture> array = [device newTextureWithDescriptor:descriptor];
                ReleaseWatcher *watcher = [[ReleaseWatcher alloc] init];
                objc_setAssociatedObject(array, &released, watcher, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                [watcher release];
                return array;
            }];
        } @catch (NSException *exception) {
            refused = [exception.name isEqualToString:NSInvalidArgumentException];
        }
    }
    CHECK(refused, "a 2D array from the allocator is refused");
    CHECK(texture == original, "the original texture is kept");
    CHECK(released == 1, "the unsuitable texture is released: %d", released);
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
        average(w, sw, D); average(wi, si, D); average(wp, sp, D); average(wii, sii, D); average(wip, sip, D);
        for (int y = 0; y < N; y++)
            for (int x = 0; x < N; x++) {
                double mi = si[y][x] / sw[y][x], mp = sp[y][x] / sw[y][x];
                a[y][x] = (sip[y][x] / sw[y][x] - mi * mp) / (sii[y][x] / sw[y][x] - mi * mi + epsilon);
                b[y][x] = mp - a[y][x] * mi;
            }
        double ma[N][N], mb[N][N];
        average(a, ma, D); average(b, mb, D);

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
        checkColor(device, queue, source, 3);
        checkColor(device, queue, source, 4);
        checkZeroWeights(device, queue, guide);
        checkUnweightedCentre(device, queue);
        checkUnsuitableAllocation(device, queue, source);
    }
    if (failures == 0)
        printf("PASS\n");
    return failures ? 1 : 0;
}
