// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <Foundation/Foundation.h>
#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#import <Metal/stubs.h>
#include <limits.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#if __OBJC2__

typedef struct {
    float bgR, bgG, bgB;
    int32_t offsetX, offsetY;
    uint32_t width, height;
    uint32_t originX, originY;
    uint32_t srcAlpha, destAlpha;
    uint32_t clampEdge;
} MPSConversionParams;

static NSString *const conversionShader =
    @"#include <metal_stdlib>\n"
    "using namespace metal;\n"
    "struct ConversionParams {\n"
    "    float bgR, bgG, bgB;\n"
    "    int offsetX, offsetY;\n"
    "    uint width, height;\n"
    "    uint originX, originY;\n"
    "    uint srcAlpha, destAlpha;\n"
    "    uint clampEdge;\n"
    "};\n"
    "static uint sampleCoord(uint gidCoord, int offset, uint srcSize, thread bool& inBounds, bool clampEdge) {\n"
    "    if (srcSize == 0u) {\n"
    "        inBounds = false;\n"
    "        return 0u;\n"
    "    }\n"
    "    uint umax = srcSize - 1u;\n"
    "    if (offset >= 0) {\n"
    "        uint uoff = uint(offset);\n"
    "        if (uoff > umax || gidCoord > umax - uoff) {\n"
    "            inBounds = clampEdge;\n"
    "            return umax;\n"
    "        }\n"
    "        inBounds = true;\n"
    "        return gidCoord + uoff;\n"
    "    }\n"
    "    uint neg = uint(-offset);\n"
    "    if (gidCoord < neg) {\n"
    "        inBounds = clampEdge;\n"
    "        return 0u;\n"
    "    }\n"
    "    uint sc = gidCoord - neg;\n"
    "    if (sc > umax) {\n"
    "        inBounds = clampEdge;\n"
    "        return umax;\n"
    "    }\n"
    "    inBounds = true;\n"
    "    return sc;\n"
    "}\n"
    "kernel void convertImage(texture2d<float, access::read> src [[texture(0)]],\n"
    "                         texture2d<float, access::write> dst [[texture(1)]],\n"
    "                         constant ConversionParams& p [[buffer(0)]],\n"
    "                         uint2 gid [[thread_position_in_grid]]) {\n"
    "    if (gid.x >= p.width || gid.y >= p.height) return;\n"
    "    bool inX = false, inY = false;\n"
    "    uint sx = sampleCoord(gid.x, p.offsetX, src.get_width(), inX, p.clampEdge != 0u);\n"
    "    uint sy = sampleCoord(gid.y, p.offsetY, src.get_height(), inY, p.clampEdge != 0u);\n"
    "    float4 color = (inX && inY) ? src.read(uint2(sx, sy))\n"
    "                                : ((p.srcAlpha == 1u) ? float4(0.0f, 0.0f, 0.0f, 1.0f) : float4(0.0f));\n"
    "    float3 bg = float3(p.bgR, p.bgG, p.bgB);\n"
    "    float4 outColor = color;\n"
    "    if (p.srcAlpha == 1u) {\n"
    "        outColor = float4(color.rgb, 1.0f);\n"
    "    } else if (p.srcAlpha == 0u) {\n"
    "        if (p.destAlpha == 1u) {\n"
    "            outColor = float4(color.rgb * color.a + bg * (1.0f - color.a), 1.0f);\n"
    "        } else if (p.destAlpha == 2u) {\n"
    "            outColor = float4(color.rgb * color.a, color.a);\n"
    "        }\n"
    "    } else if (p.srcAlpha == 2u) {\n"
    "        if (p.destAlpha == 0u) {\n"
    "            float3 unpremul = color.a > 0.0f ? (color.rgb / color.a) : float3(0.0f);\n"
    "            outColor = float4(unpremul, color.a);\n"
    "        } else if (p.destAlpha == 1u) {\n"
    "            outColor = float4(color.rgb + bg * (1.0f - color.a), 1.0f);\n"
    "        }\n"
    "    }\n"
    "    dst.write(outColor, gid + uint2(p.originX, p.originY));\n"
    "}\n";

__attribute__((visibility("hidden")))
static BOOL MPSImageConversionIsValidAlphaType(MPSAlphaType alphaType) {
    return alphaType == MPSAlphaTypeNonPremultiplied ||
           alphaType == MPSAlphaTypeAlphaIsOne ||
           alphaType == MPSAlphaTypePremultiplied;
}

__attribute__((visibility("hidden")))
static int32_t MPSImageConversionClampOffset(NSInteger offset, NSUInteger dstSize, NSUInteger srcSize) {
    if (offset > (NSInteger)srcSize) {
        return (int32_t)srcSize;
    }
    if (offset < -(NSInteger)dstSize) {
        return -(int32_t)dstSize;
    }
    return (int32_t)offset;
}

@implementation MPSImageConversion {
    CGColorConversionInfoRef _conversionInfo;
    CGFloat *_backgroundColor;
    NSUInteger _backgroundColorCount;
    id<MTLComputePipelineState> _pipeline;
}

@synthesize sourceAlpha = _sourceAlpha;
@synthesize destinationAlpha = _destinationAlpha;

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    return [self initWithDevice:device
                       srcAlpha:MPSAlphaTypeAlphaIsOne
                      destAlpha:MPSAlphaTypeAlphaIsOne
                backgroundColor:NULL
                 conversionInfo:NULL];
}

- (instancetype)initWithDevice:(id<MTLDevice>)device
                      srcAlpha:(MPSAlphaType)srcAlpha
                     destAlpha:(MPSAlphaType)destAlpha
               backgroundColor:(CGFloat *)backgroundColor
                conversionInfo:(CGColorConversionInfoRef)conversionInfo {
    if (!MPSImageConversionIsValidAlphaType(srcAlpha) ||
        !MPSImageConversionIsValidAlphaType(destAlpha)) {
        [self release];
        [NSException raise:NSInvalidArgumentException
                    format:@"Invalid MPSAlphaType (%lu -> %lu)",
                           (unsigned long)srcAlpha, (unsigned long)destAlpha];
        return nil;
    }
    if (!device || !MPSSupportsMTLDevice(device)) {
        [self release];
        return nil;
    }
    if ((self = [super initWithDevice:device])) {
        _sourceAlpha = srcAlpha;
        _destinationAlpha = destAlpha;
        if (conversionInfo != NULL) {
            _conversionInfo = (CGColorConversionInfoRef)CFRetain(conversionInfo);
        }
        if (backgroundColor != NULL) {
            const NSUInteger componentCount = 3;
            _backgroundColor = malloc(componentCount * sizeof(CGFloat));
            if (!_backgroundColor) {
                [self release];
                return nil;
            }
            memcpy(_backgroundColor, backgroundColor, componentCount * sizeof(CGFloat));
            _backgroundColorCount = componentCount;
        }
    }
    return self;
}

- (void)dealloc {
    if (_conversionInfo != NULL) {
        CFRelease(_conversionInfo);
        _conversionInfo = NULL;
    }
    free(_backgroundColor);
    _backgroundColor = NULL;
    _backgroundColorCount = 0;
    [_pipeline release];
    _pipeline = nil;
    [super dealloc];
}

- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSImageConversion *copy = [[[self class] allocWithZone:zone]
        initWithDevice:device ?: self.device
              srcAlpha:_sourceAlpha
             destAlpha:_destinationAlpha
       backgroundColor:_backgroundColor
        conversionInfo:_conversionInfo];
    if (copy) {
        copy.clipRect = self.clipRect;
        copy.offset = self.offset;
        copy.edgeMode = self.edgeMode;
        copy.label = self.label;
    }
    return copy;
}

- (id)copyWithZone:(NSZone *)zone {
    return [self copyWithZone:zone device:self.device];
}

- (id<MTLComputePipelineState>)conversionPipeline {
    @synchronized (self) {
        if (!_pipeline) {
            NSError *error = nil;
            id<MTLLibrary> library = [self.device newLibraryWithSource:conversionShader options:nil error:&error];
            id<MTLFunction> function = [library newFunctionWithName:@"convertImage"];
            if (function) {
                _pipeline = [self.device newComputePipelineStateWithFunction:function error:&error];
            }
            [function release];
            [library release];
            if (!_pipeline) {
                [NSException raise:NSGenericException
                            format:@"Couldn't compile the MPS image conversion kernel: %@", error];
            }
        }
        return _pipeline;
    }
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                sourceTexture:(id<MTLTexture>)sourceTexture
           destinationTexture:(id<MTLTexture>)destinationTexture {
    if (!self.device || !commandBuffer || !sourceTexture || !destinationTexture ||
        commandBuffer.device != self.device ||
        sourceTexture.device != self.device ||
        destinationTexture.device != self.device ||
        sourceTexture == destinationTexture ||
        sourceTexture.textureType != MTLTextureType2D ||
        destinationTexture.textureType != MTLTextureType2D) {
        [NSException raise:NSInvalidArgumentException
                    format:@"MPS image conversion requires distinct 2D textures and a command buffer on the kernel device"];
    }
    if (_conversionInfo != NULL) {
        [NSException raise:NSGenericException
                    format:@"MPSImageConversion color-space conversion via CGColorConversionInfo is not supported in Darling"];
    }
    const MTLRegion clip = self.clipRect;
    if (clip.origin.x >= destinationTexture.width || clip.origin.y >= destinationTexture.height ||
        clip.origin.z != 0 || !clip.size.depth) {
        return;
    }
    const NSUInteger width = MIN(clip.size.width, destinationTexture.width - clip.origin.x);
    const NSUInteger height = MIN(clip.size.height, destinationTexture.height - clip.origin.y);
    if (!width || !height) {
        return;
    }
    if (width > (NSUInteger)INT32_MAX || height > (NSUInteger)INT32_MAX ||
        sourceTexture.width > (NSUInteger)INT32_MAX || sourceTexture.height > (NSUInteger)INT32_MAX ||
        clip.origin.x > (NSUInteger)UINT32_MAX - width || clip.origin.y > (NSUInteger)UINT32_MAX - height) {
        [NSException raise:NSInvalidArgumentException
                    format:@"MPS image conversion texture or clip dimensions exceed 32-bit bounds"];
    }

    const MPSOffset offset = self.offset;
    MPSConversionParams params = {
        .bgR = (_backgroundColor && _backgroundColorCount > 0) ? (float)_backgroundColor[0] : 0.0f,
        .bgG = (_backgroundColor && _backgroundColorCount > 1) ? (float)_backgroundColor[1] : 0.0f,
        .bgB = (_backgroundColor && _backgroundColorCount > 2) ? (float)_backgroundColor[2] : 0.0f,
        .offsetX = MPSImageConversionClampOffset(offset.x, width, sourceTexture.width),
        .offsetY = MPSImageConversionClampOffset(offset.y, height, sourceTexture.height),
        .width = (uint32_t)width,
        .height = (uint32_t)height,
        .originX = (uint32_t)clip.origin.x,
        .originY = (uint32_t)clip.origin.y,
        .srcAlpha = (uint32_t)_sourceAlpha,
        .destAlpha = (uint32_t)_destinationAlpha,
        .clampEdge = (self.edgeMode == MPSImageEdgeModeClamp) ? 1u : 0u,
    };

    id<MTLComputePipelineState> pipeline = [self conversionPipeline];
    id<MTLComputeCommandEncoder> encoder = [commandBuffer computeCommandEncoder];
    if (!encoder) {
        [NSException raise:NSGenericException format:@"Couldn't create the MPS image conversion encoder"];
    }
    @try {
        if (!commandBuffer.retainedReferences) {
            [commandBuffer addCompletedHandler:^(id<MTLCommandBuffer> buffer) {
                (void)[pipeline self];
            }];
        }
        NSUInteger tgWidth = pipeline.threadExecutionWidth;
        if (tgWidth == 0) {
            tgWidth = 1;
        }
        [encoder setComputePipelineState:pipeline];
        [encoder setTexture:sourceTexture atIndex:0];
        [encoder setTexture:destinationTexture atIndex:1];
        [encoder setBytes:&params length:sizeof(params) atIndex:0];
        [encoder dispatchThreads:MTLSizeMake(width, height, 1)
           threadsPerThreadgroup:MTLSizeMake(tgWidth, 1, 1)];
    } @finally {
        [encoder endEncoding];
    }
}

@end

#else

@implementation MPSImageConversion
MTL_UNSUPPORTED_CLASS
@dynamic sourceAlpha;
@dynamic destinationAlpha;
@end

#endif
