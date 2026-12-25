// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#import <Metal/stubs.h>
#include <stdint.h>
#import "MPSImageInternal.h"

#if __OBJC2__

// Keep the members scalar so the Objective-C and MSL layouts agree.
typedef struct {
    int32_t before, after;
    uint32_t combined, grayGuide, weighted;
    float epsilon, scale, offset;
} MPSGuidedPass;

// GUESS: the documentation does not give the arithmetic. This is the guided filter of He, Sun and Tang:
// a linear model of the source over the guidance in each window (the part of it inside the image), the
// models averaged over the window, and bilinear sampling of them when the guidance is larger. A single
// coefficients texture holds (a.r, a.g, a.b, b) for one source channel against an RGB guidance; a pair
// holds a and b per channel, each channel guided by the same channel (or by the only one). The result is
// (a * guidance + b) * reconstructScale + reconstructOffset.
static NSString *const guidedShader =
    @"#include <metal_stdlib>\n"
    "using namespace metal;\n"
    "struct GuidedPass {\n"
    "    int before, after;\n"
    "    uint combined, grayGuide, weighted;\n"
    "    float epsilon, scale, offset;\n"
    "};\n"
    "static float4 differences(float4 g) { return float4(g.x, g.y - g.x, g.z - g.x, 0.0f); }\n"
    "kernel void guidedRegress(texture2d<float, access::read> src [[texture(0)]],\n"
    "                          texture2d<float, access::read> guide [[texture(1)]],\n"
    "                          texture2d<float, access::read> weights [[texture(2)]],\n"
    "                          texture2d<float, access::write> dstA [[texture(3)]],\n"
    "                          texture2d<float, access::write> dstB [[texture(4)]],\n"
    "                          constant GuidedPass& p [[buffer(0)]],\n"
    "                          uint2 gid [[thread_position_in_grid]]) {\n"
    "    if (gid.x >= src.get_width() || gid.y >= src.get_height()) return;\n"
    "    float4 guideOrigin = float4(0.0f), srcOrigin = float4(0.0f);\n"
    "    float total = 0.0f;\n"
    "    float4 sx = float4(0.0f), sp = float4(0.0f), sxx = float4(0.0f), sxp = float4(0.0f), sxy = float4(0.0f);\n"
    "    for (int y = max(int(gid.y) - p.before, 0); y <= min(int(gid.y) + p.after, int(src.get_height()) - 1); ++y) {\n"
    "        for (int x = max(int(gid.x) - p.before, 0); x <= min(int(gid.x) + p.after, int(src.get_width()) - 1); ++x) {\n"
    "            uint2 at = uint2(uint(x), uint(y));\n"
    "            float weight = p.weighted ? weights.read(at).x : 1.0f;\n"
    "            float4 g = guide.read(at);\n"
    "            if (p.grayGuide) g = float4(g.x);\n"
    "            if (p.combined) g = differences(g);\n"
    "            float4 s = src.read(at);\n"
    // relative to the first pixel with a weight: keeps the sums precise, and a constant guidance exactly 0
    "            if (total == 0.0f && weight != 0.0f) { guideOrigin = g; srcOrigin = s; }\n"
    "            g = g - guideOrigin;\n"
    "            s = s - srcOrigin;\n"
    "            total += weight;\n"
    "            sx += weight * g;\n"
    "            sp += weight * s;\n"
    "            sxx += weight * g * g;\n"
    "            sxp += weight * g * (p.combined ? float4(s.x) : s);\n"
    "            sxy += weight * float4(g.x * g.y, g.x * g.z, g.y * g.z, 0.0f);\n"
    "        }\n"
    "    }\n"
    "    float4 a = float4(0.0f), b = float4(0.0f);\n"
    // GUESS: a window without any weight keeps the source, rather than darkening the average with a model of 0
    "    if (total == 0.0f) {\n"
    "        if (p.combined) a.w = src.read(gid).x;\n"
    "        else b = src.read(gid);\n"
    "    } else {\n"
    "        float4 mx = sx / total, mp = sp / total;\n"
    "        float4 var = sxx / total - mx * mx + float4(p.epsilon);\n"
    "        float4 cov = sxp / total - mx * (p.combined ? float4(mp.x) : mp);\n"
    "        if (p.combined) {\n"
    // Solved for the guidance (r, g - r, b - r), in which a nearly gray one keeps the precision of its small
    // differences; epsilon becomes epsilon * T T' for that change of variables T.
    "            float e = p.epsilon;\n"
    "            float m00 = var.x, m11 = var.y + e, m22 = var.z + e;\n"
    "            float m01 = sxy.x / total - mx.x * mx.y - e;\n"
    "            float m02 = sxy.y / total - mx.x * mx.z - e;\n"
    "            float m12 = sxy.z / total - mx.y * mx.z + e;\n"
    // LDL^T; only a pivot lost in rounding error gives its direction a coefficient of 0
    "            bool u0 = m00 > 0.0f;\n"
    "            float l10 = u0 ? m01 / m00 : 0.0f, l20 = u0 ? m02 / m00 : 0.0f;\n"
    "            float d1 = m11 - l10 * m01;\n"
    "            bool u1 = d1 > 1e-6f * m11;\n"
    "            float l21 = u1 ? (m12 - l20 * m01) / d1 : 0.0f;\n"
    "            float d2 = m22 - l20 * m02 - (u1 ? l21 * l21 * d1 : 0.0f);\n"
    "            bool u2 = d2 > 1e-6f * m22;\n"
    "            float z1 = cov.y - l10 * cov.x;\n"
    "            float z2 = cov.z - l20 * cov.x - l21 * z1;\n"
    "            float a2 = u2 ? z2 / d2 : 0.0f;\n"
    "            float a1 = (u1 ? z1 / d1 : 0.0f) - l21 * a2;\n"
    "            float a0 = (u0 ? cov.x / m00 : 0.0f) - l10 * a1 - l20 * a2;\n"
    "            float4 mean = mx + guideOrigin;\n"
    "            a = float4(a0 - a1 - a2, a1, a2, mp.x + srcOrigin.x - a0 * mean.x - a1 * mean.y - a2 * mean.z);\n"
    "        } else {\n"
    "            for (int c = 0; c < 4; ++c) a[c] = var[c] > 1e-12f ? cov[c] / var[c] : 0.0f;\n"
    "            b = mp + srcOrigin - a * (mx + guideOrigin);\n"
    "        }\n"
    "    }\n"
    "    dstA.write(a, gid);\n"
    "    dstB.write(b, gid);\n"
    "}\n"
    "kernel void guidedAverage(texture2d<float, access::read> src [[texture(0)]],\n"
    "                          texture2d<float, access::write> dst [[texture(1)]],\n"
    "                          constant GuidedPass& p [[buffer(0)]],\n"
    "                          uint2 gid [[thread_position_in_grid]]) {\n"
    "    if (gid.x >= src.get_width() || gid.y >= src.get_height()) return;\n"
    "    float4 sum = float4(0.0f);\n"
    "    float count = 0.0f;\n"
    // the windows that contain this pixel: the regression window mirrored
    "    for (int y = max(int(gid.y) - p.after, 0); y <= min(int(gid.y) + p.before, int(src.get_height()) - 1); ++y) {\n"
    "        for (int x = max(int(gid.x) - p.after, 0); x <= min(int(gid.x) + p.before, int(src.get_width()) - 1); ++x) {\n"
    "            sum += src.read(uint2(uint(x), uint(y)));\n"
    "            count += 1.0f;\n"
    "        }\n"
    "    }\n"
    "    dst.write(sum / count, gid);\n"
    "}\n"
    "static float4 sampleLinear(texture2d<float, access::read> src, float x, float y) {\n"
    "    int lastX = int(src.get_width()) - 1, lastY = int(src.get_height()) - 1;\n"
    "    x = clamp(x, 0.0f, float(lastX));\n"
    "    y = clamp(y, 0.0f, float(lastY));\n"
    "    int x0 = int(x), y0 = int(y), x1 = min(x0 + 1, lastX), y1 = min(y0 + 1, lastY);\n"
    "    float tx = x - float(x0), ty = y - float(y0);\n"
    "    float4 top = src.read(uint2(uint(x0), uint(y0))) * (1.0f - tx) + src.read(uint2(uint(x1), uint(y0))) * tx;\n"
    "    float4 bottom = src.read(uint2(uint(x0), uint(y1))) * (1.0f - tx) + src.read(uint2(uint(x1), uint(y1))) * tx;\n"
    "    return top * (1.0f - ty) + bottom * ty;\n"
    "}\n"
    "kernel void guidedReconstruct(texture2d<float, access::read> guide [[texture(0)]],\n"
    "                              texture2d<float, access::read> coefficientsA [[texture(1)]],\n"
    "                              texture2d<float, access::read> coefficientsB [[texture(2)]],\n"
    "                              texture2d<float, access::write> dst [[texture(3)]],\n"
    "                              constant GuidedPass& p [[buffer(0)]],\n"
    "                              uint2 gid [[thread_position_in_grid]]) {\n"
    "    if (gid.x >= dst.get_width() || gid.y >= dst.get_height()) return;\n"
    "    float x = (float(gid.x) + 0.5f) * float(coefficientsA.get_width()) / float(dst.get_width()) - 0.5f;\n"
    "    float y = (float(gid.y) + 0.5f) * float(coefficientsA.get_height()) / float(dst.get_height()) - 0.5f;\n"
    "    float4 g = guide.read(gid);\n"
    "    if (p.grayGuide) g = float4(g.x);\n"
    "    float4 a = sampleLinear(coefficientsA, x, y);\n"
    "    float4 q;\n"
    "    if (p.combined) q = float4(a.x * g.x + a.y * g.y + a.z * g.z + a.w);\n"
    "    else q = a * g + sampleLinear(coefficientsB, x, y);\n"
    "    dst.write(q * p.scale + float4(p.offset), gid);\n"
    "}\n";

static BOOL isSingleChannel(MTLPixelFormat format) {
    switch (format) {
        case MTLPixelFormatR8Unorm:
        case MTLPixelFormatR8Unorm_sRGB:
        case MTLPixelFormatR8Snorm:
        case MTLPixelFormatR16Unorm:
        case MTLPixelFormatR16Snorm:
        case MTLPixelFormatR16Float:
        case MTLPixelFormatR32Float:
            return YES;
        default:
            return NO;
    }
}

static void requireSameSize(id<MTLTexture> first, id<MTLTexture> other) {
    if (first.width != other.width || first.height != other.height) {
        [NSException raise:NSInvalidArgumentException format:@"MPS guided filter textures differ in size"];
    }
}

@implementation MPSImageGuidedFilter {
    NSUInteger _kernelDiameter;
    id<MTLComputePipelineState> _regress, _average, _reconstruct;
}

@synthesize kernelDiameter = _kernelDiameter;

- (instancetype)initWithDevice:(id<MTLDevice>)device kernelDiameter:(NSUInteger)kernelDiameter {
    // GUESS: the bound keeps the window arithmetic in range.
    if (!kernelDiameter || kernelDiameter > (1 << 16)) {
        [self release];
        [NSException raise:NSInvalidArgumentException format:@"Invalid MPS guided filter kernel diameter"];
    }
    if ((self = [super initWithDevice:device])) {
        _kernelDiameter = kernelDiameter;
        // GUESS: the documentation gives no default.
        _epsilon = 0.0001f;
        _reconstructScale = 1.0f;
    }
    return self;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    [self release];
    [NSException raise:NSInvalidArgumentException format:@"Use initWithDevice:kernelDiameter:"];
    return nil;
}

- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSImageGuidedFilter *copy = [[[self class] allocWithZone:zone] initWithDevice:device ?: self.device
                                                                   kernelDiameter:_kernelDiameter];
    copy.epsilon = _epsilon;
    copy.reconstructScale = _reconstructScale;
    copy.reconstructOffset = _reconstructOffset;
    copy.label = self.label;
    return copy;
}

- (void)dealloc {
    [_regress release];
    [_average release];
    [_reconstruct release];
    [super dealloc];
}

- (id<MTLComputePipelineState>)pipeline:(id<MTLComputePipelineState> *)pipeline name:(NSString *)name {
    @synchronized (self) {
        if (!*pipeline) {
            *pipeline = MPSImageNewPipeline(self.device, guidedShader, name);
        }
        return *pipeline;
    }
}

// An even diameter has one pixel more before the centre than after it (GUESS).
- (MPSGuidedPass)passCombined:(BOOL)combined guidance:(id<MTLTexture>)guidance {
    return (MPSGuidedPass){
        .before = (int32_t)(_kernelDiameter / 2),
        .after = (int32_t)(_kernelDiameter - 1 - _kernelDiameter / 2),
        .combined = combined,
        .grayGuide = !combined && isSingleChannel(guidance.pixelFormat),
        .epsilon = _epsilon,
        .scale = _reconstructScale,
        .offset = _reconstructOffset,
    };
}

- (void)regress:(id<MTLCommandBuffer>)commandBuffer source:(id<MTLTexture>)source guidance:(id<MTLTexture>)guidance
        weights:(id<MTLTexture>)weights a:(id<MTLTexture>)a b:(id<MTLTexture>)b combined:(BOOL)combined {
    if (b && a == b) {
        [NSException raise:NSInvalidArgumentException format:@"MPS guided filter needs two distinct coefficient textures"];
    }
    const id<MTLTexture> used[] = { source, guidance, weights ?: guidance, a, b ?: a };
    MPSImageCheckTextures(self, commandBuffer, used, 3, 5);
    for (int i = 1; i < 5; i++) {
        requireSameSize(source, used[i]);
    }
    MPSGuidedPass pass = [self passCombined:combined guidance:guidance];
    pass.weighted = weights != nil;
    const NSUInteger width = source.width, height = source.height;
    id<MTLComputePipelineState> regress = [self pipeline:&_regress name:@"guidedRegress"];
    id<MTLComputePipelineState> average = [self pipeline:&_average name:@"guidedAverage"];
    id<MTLTexture> rawA = nil, rawB = nil;
    @try {
        rawA = MPSImageNewIntermediate(self.device, width, height);
        rawB = MPSImageNewIntermediate(self.device, width, height);
        MPSImageKeepAlive(commandBuffer, @[rawA, rawB]);
        const id<MTLTexture> first[] = { source, guidance, weights ?: guidance, rawA, rawB };
        MPSImageDispatch(commandBuffer, regress, first, 5, &pass, sizeof(pass), nil, width, height);
        const id<MTLTexture> averageA[] = { rawA, a };
        MPSImageDispatch(commandBuffer, average, averageA, 2, &pass, sizeof(pass), nil, width, height);
        if (b) {
            const id<MTLTexture> averageB[] = { rawB, b };
            MPSImageDispatch(commandBuffer, average, averageB, 2, &pass, sizeof(pass), nil, width, height);
        }
    } @finally {
        [rawA release];
        [rawB release];
    }
}

- (void)reconstruct:(id<MTLCommandBuffer>)commandBuffer guidance:(id<MTLTexture>)guidance a:(id<MTLTexture>)a
                  b:(id<MTLTexture>)b destination:(id<MTLTexture>)destination combined:(BOOL)combined {
    const id<MTLTexture> textures[] = { guidance, a, b ?: a, destination };
    MPSImageCheckTextures(self, commandBuffer, textures, 3, 4);
    requireSameSize(guidance, destination);
    requireSameSize(a, textures[2]);
    const MPSGuidedPass pass = [self passCombined:combined guidance:guidance];
    MPSImageDispatch(commandBuffer, [self pipeline:&_reconstruct name:@"guidedReconstruct"], textures, 4,
                     &pass, sizeof(pass), nil, destination.width, destination.height);
}

- (void)encodeRegressionToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                          sourceTexture:(id<MTLTexture>)sourceTexture
                        guidanceTexture:(id<MTLTexture>)guidanceTexture
                         weightsTexture:(id<MTLTexture>)weightsTexture
         destinationCoefficientsTexture:(id<MTLTexture>)destinationCoefficientsTexture {
    [self regress:commandBuffer source:sourceTexture guidance:guidanceTexture weights:weightsTexture
                a:destinationCoefficientsTexture b:nil combined:YES];
}

- (void)encodeRegressionToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                          sourceTexture:(id<MTLTexture>)sourceTexture
                        guidanceTexture:(id<MTLTexture>)guidanceTexture
                         weightsTexture:(id<MTLTexture>)weightsTexture
        destinationCoefficientsTextureA:(id<MTLTexture>)destinationCoefficientsTextureA
        destinationCoefficientsTextureB:(id<MTLTexture>)destinationCoefficientsTextureB {
    if (!destinationCoefficientsTextureB) {
        [NSException raise:NSInvalidArgumentException format:@"MPS guided filter needs both coefficient textures"];
    }
    [self regress:commandBuffer source:sourceTexture guidance:guidanceTexture weights:weightsTexture
                a:destinationCoefficientsTextureA b:destinationCoefficientsTextureB combined:NO];
}

- (void)encodeReconstructionToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                            guidanceTexture:(id<MTLTexture>)guidanceTexture
                        coefficientsTexture:(id<MTLTexture>)coefficientsTexture
                         destinationTexture:(id<MTLTexture>)destinationTexture {
    [self reconstruct:commandBuffer guidance:guidanceTexture a:coefficientsTexture b:nil
          destination:destinationTexture combined:YES];
}

- (void)encodeReconstructionToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                            guidanceTexture:(id<MTLTexture>)guidanceTexture
                       coefficientsTextureA:(id<MTLTexture>)coefficientsTextureA
                       coefficientsTextureB:(id<MTLTexture>)coefficientsTextureB
                         destinationTexture:(id<MTLTexture>)destinationTexture {
    if (!coefficientsTextureB) {
        [NSException raise:NSInvalidArgumentException format:@"MPS guided filter needs both coefficient textures"];
    }
    [self reconstruct:commandBuffer guidance:guidanceTexture a:coefficientsTextureA b:coefficientsTextureB
          destination:destinationTexture combined:NO];
}

@end

#else

@implementation MPSImageGuidedFilter
MTL_UNSUPPORTED_CLASS
@dynamic kernelDiameter, epsilon, reconstructScale, reconstructOffset;
@end

#endif
