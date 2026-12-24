// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#import <Metal/stubs.h>
#include <stdint.h>
#import "MPSImageInternal.h"

#if __OBJC2__

typedef NS_ENUM(uint32_t, MPSWindowKind) {
    MPSWindowBox,
    MPSWindowTent,
    MPSWindowMax,
};

// Keep the members scalar so the Objective-C and MSL layouts agree.
typedef struct {
    int32_t size;
    uint32_t kind;
    int32_t sourceOffset;
    uint32_t width, height;
    uint32_t originX, originY;
    uint32_t vertical, clampEdge;
} MPSWindowPass;

// Box, tent and maximum are separable: a horizontal and a vertical pass. A tent of width 2r + 1 weighs
// the pixel at distance d from the centre by r + 1 - d.
static NSString *const windowShader =
    @"#include <metal_stdlib>\n"
    "using namespace metal;\n"
    "struct WindowPass {\n"
    "    int size;\n"
    "    uint kind;\n"
    "    int sourceOffset;\n"
    "    uint width, height, originX, originY, vertical, clampEdge;\n"
    "};\n"
    "kernel void filterWindow(texture2d<float, access::read> src [[texture(0)]],\n"
    "                         texture2d<float, access::write> dst [[texture(1)]],\n"
    "                         constant WindowPass& p [[buffer(0)]],\n"
    "                         uint2 gid [[thread_position_in_grid]]) {\n"
    "    if (gid.x >= p.width || gid.y >= p.height) return;\n"
    "    int last = int(p.vertical ? src.get_height() : src.get_width()) - 1;\n"
    "    int center = int(p.vertical ? gid.y : gid.x) + p.sourceOffset;\n"
    "    int radius = p.size / 2;\n"
    "    float total = 0.0f;\n"
    "    float4 result = float4(0.0f);\n"
    "    for (int tap = -radius; tap <= radius; ++tap) {\n"
    "        float weight = p.kind == 1u ? float(radius + 1 - (tap < 0 ? -tap : tap)) : 1.0f;\n"
    "        total += weight;\n"
    "        int at = center + tap;\n"
    "        float4 value = float4(0.0f);\n"
    "        if (p.clampEdge || (at >= 0 && at <= last)) {\n"
    "            uint coord = uint(clamp(at, 0, last));\n"
    "            value = src.read(p.vertical ? uint2(gid.x, coord) : uint2(coord, gid.y));\n"
    "        }\n"
    "        if (p.kind == 2u) result = tap == -radius ? value : max(result, value);\n"
    "        else result += weight * value;\n"
    "    }\n"
    "    if (p.kind != 2u) result /= total;\n"
    "    dst.write(result, gid + uint2(p.originX, p.originY));\n"
    "}\n";

// Encodes the two passes of a window filter; the pipeline is created on the first use and kept by the kernel.
static void encodeWindow(MPSUnaryImageKernel *kernel, id<MTLComputePipelineState> *pipeline,
                         MPSWindowKind kind, NSUInteger kernelWidth, NSUInteger kernelHeight,
                         id<MTLCommandBuffer> commandBuffer, id<MTLTexture> source, id<MTLTexture> destination) {
    const id<MTLTexture> textures[] = { source, destination };
    MPSImageCheckTextures(kernel, commandBuffer, textures, 1, 2);
    MTLRegion clip;
    if (!MPSImageClip(kernel.clipRect, destination, &clip)) {
        return;
    }
    @synchronized (kernel) {
        if (!*pipeline) {
            *pipeline = MPSImageNewPipeline(kernel.device, windowShader, @"filterWindow");
        }
    }
    MPSWindowPass horizontal = {
        .size = (int32_t)kernelWidth,
        .kind = kind,
        .sourceOffset = MPSImageShaderOffset(kernel.offset.x),
        .width = (uint32_t)clip.size.width,
        .height = (uint32_t)source.height,
        .clampEdge = kernel.edgeMode == MPSImageEdgeModeClamp,
    };
    MPSWindowPass vertical = horizontal;
    vertical.size = (int32_t)kernelHeight;
    vertical.sourceOffset = MPSImageShaderOffset(kernel.offset.y);
    vertical.height = (uint32_t)clip.size.height;
    vertical.originX = (uint32_t)clip.origin.x;
    vertical.originY = (uint32_t)clip.origin.y;
    vertical.vertical = 1;

    id<MTLTexture> intermediate = MPSImageNewIntermediate(kernel.device, clip.size.width, source.height);
    const id<MTLTexture> first[] = { source, intermediate };
    const id<MTLTexture> second[] = { intermediate, destination };
    @try {
        MPSImageKeepAlive(commandBuffer, @[intermediate]);
        MPSImageDispatch(commandBuffer, *pipeline, first, 2, &horizontal, sizeof(horizontal), nil,
                         horizontal.width, horizontal.height);
        MPSImageDispatch(commandBuffer, *pipeline, second, 2, &vertical, sizeof(vertical), nil,
                         vertical.width, vertical.height);
    } @finally {
        [intermediate release];
    }
}

// The documentation requires odd sizes. GUESS: others are refused with an exception.
static BOOL isWindowSize(NSUInteger size) {
    return (size & 1) && size < (1 << 16);
}

static void copyUnaryProperties(MPSUnaryImageKernel *from, MPSUnaryImageKernel *to) {
    to.clipRect = from.clipRect;
    to.offset = from.offset;
    to.edgeMode = from.edgeMode;
    to.label = from.label;
}

@implementation MPSImageBox {
    NSUInteger _kernelWidth;
    NSUInteger _kernelHeight;
    id<MTLComputePipelineState> _pipeline;
}

@synthesize kernelWidth = _kernelWidth;
@synthesize kernelHeight = _kernelHeight;

- (instancetype)initWithDevice:(id<MTLDevice>)device
                   kernelWidth:(NSUInteger)kernelWidth
                  kernelHeight:(NSUInteger)kernelHeight {
    if (!isWindowSize(kernelWidth) || !isWindowSize(kernelHeight)) {
        [self release];
        [NSException raise:NSInvalidArgumentException format:@"The width and height of a box or tent kernel have to be odd"];
    }
    if ((self = [super initWithDevice:device])) {
        _kernelWidth = kernelWidth;
        _kernelHeight = kernelHeight;
    }
    return self;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    [self release];
    [NSException raise:NSInvalidArgumentException format:@"Use initWithDevice:kernelWidth:kernelHeight:"];
    return nil;
}

- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSImageBox *copy = [[[self class] allocWithZone:zone] initWithDevice:device ?: self.device
                                                              kernelWidth:_kernelWidth kernelHeight:_kernelHeight];
    copyUnaryProperties(self, copy);
    return copy;
}

- (void)dealloc {
    [_pipeline release];
    [super dealloc];
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                sourceTexture:(id<MTLTexture>)sourceTexture
           destinationTexture:(id<MTLTexture>)destinationTexture {
    const MPSWindowKind kind = [self isKindOfClass:[MPSImageTent class]] ? MPSWindowTent : MPSWindowBox;
    encodeWindow(self, &_pipeline, kind, _kernelWidth, _kernelHeight, commandBuffer, sourceTexture, destinationTexture);
}

@end

@implementation MPSImageTent
@end

@implementation MPSImageAreaMax {
    NSUInteger _kernelWidth;
    NSUInteger _kernelHeight;
    id<MTLComputePipelineState> _pipeline;
}

@synthesize kernelWidth = _kernelWidth;
@synthesize kernelHeight = _kernelHeight;

- (instancetype)initWithDevice:(id<MTLDevice>)device
                   kernelWidth:(NSUInteger)kernelWidth
                  kernelHeight:(NSUInteger)kernelHeight {
    if (!isWindowSize(kernelWidth) || !isWindowSize(kernelHeight)) {
        [self release];
        [NSException raise:NSInvalidArgumentException format:@"The width and height of an area maximum have to be odd"];
    }
    if ((self = [super initWithDevice:device])) {
        _kernelWidth = kernelWidth;
        _kernelHeight = kernelHeight;
        // The documentation says the edge mode of this filter is always clamp.
        self.edgeMode = MPSImageEdgeModeClamp;
    }
    return self;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    [self release];
    [NSException raise:NSInvalidArgumentException format:@"Use initWithDevice:kernelWidth:kernelHeight:"];
    return nil;
}

- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSImageAreaMax *copy = [[[self class] allocWithZone:zone] initWithDevice:device ?: self.device
                                                                  kernelWidth:_kernelWidth kernelHeight:_kernelHeight];
    copyUnaryProperties(self, copy);
    return copy;
}

- (void)dealloc {
    [_pipeline release];
    [super dealloc];
}

- (void)setEdgeMode:(MPSImageEdgeMode)edgeMode {
    [super setEdgeMode:MPSImageEdgeModeClamp];
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                sourceTexture:(id<MTLTexture>)sourceTexture
           destinationTexture:(id<MTLTexture>)destinationTexture {
    encodeWindow(self, &_pipeline, MPSWindowMax, _kernelWidth, _kernelHeight, commandBuffer,
                 sourceTexture, destinationTexture);
}

@end

#else

@implementation MPSImageBox
MTL_UNSUPPORTED_CLASS
@dynamic kernelWidth, kernelHeight;
@end

@implementation MPSImageTent
@end

@implementation MPSImageAreaMax
MTL_UNSUPPORTED_CLASS
@dynamic kernelWidth, kernelHeight;
@end

#endif
