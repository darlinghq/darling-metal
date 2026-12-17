// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#import <Metal/stubs.h>
#include <math.h>
#include <stdint.h>

#if __OBJC2__

// Keep the members scalar so the Objective-C and MSL layouts agree.
typedef struct {
    float sigma;
    int32_t radius;
    uint32_t width, height;
    uint32_t sourceOffset;
    uint32_t originX, originY;
    uint32_t vertical, clampEdge;
} MPSBlurPass;

// A Gaussian is separable: a horizontal and a vertical pass, with a float texture between them. A pixel
// beyond the image is zero, or the nearest edge pixel with the clamp edge mode; the weights always sum to one over
// the whole window, so the zero mode darkens the borders.
static NSString *const blurShader =
    @"#include <metal_stdlib>\n"
    "using namespace metal;\n"
    "struct BlurPass {\n"
    "    float sigma;\n"
    "    int radius;\n"
    "    uint width, height, sourceOffset, originX, originY, vertical, clampEdge;\n"
    "};\n"
    "kernel void blurImage(texture2d<float, access::read> src [[texture(0)]],\n"
    "                      texture2d<float, access::write> dst [[texture(1)]],\n"
    "                      constant BlurPass& p [[buffer(0)]],\n"
    "                      uint2 gid [[thread_position_in_grid]]) {\n"
    "    if (gid.x >= p.width || gid.y >= p.height) return;\n"
    "    int last = int(p.vertical ? src.get_height() : src.get_width()) - 1;\n"
    "    int center = int(p.vertical ? gid.y : gid.x) + int(p.sourceOffset);\n"
    "    float scale = -0.5f / (p.sigma * p.sigma);\n"
    "    float weightSum = 0.0f;\n"
    "    float4 color = float4(0.0f);\n"
    "    for (int tap = -p.radius; tap <= p.radius; ++tap) {\n"
    "        float weight = exp(scale * float(tap * tap));\n"
    "        weightSum += weight;\n"
    "        int at = center + tap;\n"
    "        if (p.clampEdge || (at >= 0 && at <= last)) {\n"
    "            uint coord = uint(clamp(at, 0, last));\n"
    "            uint2 xy = p.vertical ? uint2(gid.x, coord) : uint2(coord, gid.y);\n"
    "            color += weight * src.read(xy);\n"
    "        }\n"
    "    }\n"
    "    dst.write(color / weightSum, gid + uint2(p.originX, p.originY));\n"
    "}\n";

static void encodePass(id<MTLCommandBuffer> commandBuffer, id<MTLComputePipelineState> pipeline,
                       id<MTLTexture> source, id<MTLTexture> destination, const MPSBlurPass *pass) {
    id<MTLComputeCommandEncoder> encoder = [commandBuffer computeCommandEncoder];
    if (!encoder) {
        [NSException raise:NSGenericException format:@"Couldn't create the MPS Gaussian blur encoder"];
    }
    [encoder setComputePipelineState:pipeline];
    [encoder setTexture:source atIndex:0];
    [encoder setTexture:destination atIndex:1];
    [encoder setBytes:pass length:sizeof(*pass) atIndex:0];
    [encoder dispatchThreads:MTLSizeMake(pass->width, pass->height, 1)
        threadsPerThreadgroup:MTLSizeMake(pipeline.threadExecutionWidth, 1, 1)];
    [encoder endEncoding];
}

@implementation MPSImageGaussianBlur {
    float _sigma;
    id<MTLComputePipelineState> _pipeline;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device sigma:(float)sigma {
    if (!(sigma > 0.0f) || !isfinite(sigma)) {
        [NSException raise:NSInvalidArgumentException format:@"The sigma of a Gaussian blur has to be greater than 0"];
    }
    if ((self = [super initWithDevice:device])) {
        _sigma = sigma;
    }
    return self;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    [self release];
    [NSException raise:NSInvalidArgumentException format:@"Use initWithDevice:sigma: to create an MPSImageGaussianBlur"];
    return nil;
}

- (void)dealloc {
    [_pipeline release];
    [super dealloc];
}

- (float)sigma {
    return _sigma;
}

- (id)copyWithZone:(NSZone *)zone {
    MPSImageGaussianBlur *copy = [[[self class] allocWithZone:zone] initWithDevice:self.device sigma:_sigma];
    copy.clipRect = self.clipRect;
    copy.offset = self.offset;
    copy.edgeMode = self.edgeMode;
    copy.label = self.label;
    return copy;
}

- (id<MTLComputePipelineState>)blurPipeline {
    @synchronized (self) {
        if (!_pipeline) {
            NSError *error = nil;
            id<MTLLibrary> library = [self.device newLibraryWithSource:blurShader options:nil error:&error];
            id<MTLFunction> function = [library newFunctionWithName:@"blurImage"];
            if (function) {
                _pipeline = [self.device newComputePipelineStateWithFunction:function error:&error];
            }
            [function release];
            [library release];
            if (!_pipeline) {
                [NSException raise:NSGenericException format:@"Couldn't compile the MPS Gaussian blur kernel: %@", error];
            }
        }
        return _pipeline;
    }
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                sourceTexture:(id<MTLTexture>)sourceTexture
           destinationTexture:(id<MTLTexture>)destinationTexture {
    if (!self.device || commandBuffer.device != self.device ||
        sourceTexture.device != self.device || destinationTexture.device != self.device ||
        sourceTexture == destinationTexture || sourceTexture.textureType != MTLTextureType2D ||
        destinationTexture.textureType != MTLTextureType2D) {
        [NSException raise:NSInvalidArgumentException
                    format:@"MPS Gaussian blur requires distinct 2D textures and a command buffer on the kernel device"];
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
    const MPSOffset offset = self.offset;
    const BOOL clampEdge = self.edgeMode == MPSImageEdgeModeClamp;
    // The window covers three standard deviations on each side.
    const int32_t radius = (int32_t)MIN(ceil(3.0 * _sigma), 1024.0);

    // The pass over the rows reads the source at the offset horizontally and keeps the rows of the source; the pass over
    // the columns reads those at the offset vertically and writes the clip rectangle.
    MPSBlurPass horizontal = { .sigma = _sigma, .radius = radius, .clampEdge = clampEdge };
    horizontal.width = (uint32_t)width;
    horizontal.height = (uint32_t)sourceTexture.height;
    horizontal.sourceOffset = (uint32_t)offset.x;
    MPSBlurPass vertical = horizontal;
    vertical.width = (uint32_t)width;
    vertical.height = (uint32_t)height;
    vertical.sourceOffset = (uint32_t)offset.y;
    vertical.originX = (uint32_t)clip.origin.x;
    vertical.originY = (uint32_t)clip.origin.y;
    vertical.vertical = 1;

    id<MTLComputePipelineState> pipeline = [self blurPipeline];
    MTLTextureDescriptor *descriptor = [MTLTextureDescriptor
        texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA32Float
                                      width:width height:sourceTexture.height mipmapped:NO];
    descriptor.storageMode = MTLStorageModePrivate;
    descriptor.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
    id<MTLTexture> intermediate = [self.device newTextureWithDescriptor:descriptor];
    if (!intermediate) {
        [NSException raise:NSGenericException format:@"Couldn't allocate an intermediate MPS Gaussian blur texture"];
    }
    @try {
        if (!commandBuffer.retainedReferences) {
            [commandBuffer addCompletedHandler:^(id<MTLCommandBuffer> buffer) {
                (void)[intermediate self];
                (void)[pipeline self];
            }];
        }
        encodePass(commandBuffer, pipeline, sourceTexture, intermediate, &horizontal);
        encodePass(commandBuffer, pipeline, intermediate, destinationTexture, &vertical);
    } @finally {
        [intermediate release];
    }
}

@end

#else

@implementation MPSImageGaussianBlur
MTL_UNSUPPORTED_CLASS
@end

#endif
