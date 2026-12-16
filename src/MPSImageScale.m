// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#include <math.h>
#include <stdint.h>

const MTLRegion MPSRectNoClip = {{0, 0, 0}, {NSUIntegerMax, NSUIntegerMax, NSUIntegerMax}};

#if __OBJC2__

// Keep the members scalar so the Objective-C and MSL layouts agree.
typedef struct {
    float sourceOrigin;
    float inverseScale;
    float filterWidth;
    uint32_t width, height;
    uint32_t originX, originY;
    uint32_t vertical, lanczos, clampEdge;
} MPSScalePass;

// Each filter is separable. Use a float texture between the passes to preserve
// the negative lobes of Lanczos and to avoid intermediate UNorm quantization.
static NSString *const scaleShader =
    @"#include <metal_stdlib>\n"
    "using namespace metal;\n"
    "struct ScalePass {\n"
    "    float sourceOrigin, inverseScale, filterWidth;\n"
    "    uint width, height, originX, originY, vertical, lanczos, clampEdge;\n"
    "};\n"
    "float sinc(float x) {\n"
    "    float angle = 3.141592653589793f * x;\n"
    "    return abs(x) < 0.00001f ? 1.0f : sin(angle) / angle;\n"
    "}\n"
    "kernel void scaleImage(texture2d<float, access::read> src [[texture(0)]],\n"
    "                       texture2d<float, access::write> dst [[texture(1)]],\n"
    "                       constant ScalePass& p [[buffer(0)]],\n"
    "                       uint2 gid [[thread_position_in_grid]]) {\n"
    "    if (gid.x >= p.width || gid.y >= p.height) return;\n"
    "    uint index = p.vertical ? gid.y : gid.x;\n"
    "    int last = int(p.vertical ? src.get_height() : src.get_width()) - 1;\n"
    "    float center = p.sourceOrigin + float(index) * p.inverseScale;\n"
    "    float radius = p.lanczos ? 3.0f * p.filterWidth : 1.0f;\n"
    "    float4 color = float4(0.0f);\n"
    "    if (center + radius < 0.0f || center - radius > float(last)) {\n"
    "        if (p.clampEdge) {\n"
    "            uint edge = center < 0.0f ? 0u : uint(last);\n"
    "            color = src.read(p.vertical ? uint2(gid.x, edge) : uint2(edge, gid.y));\n"
    "        }\n"
    "    } else {\n"
    "        float weightSum = 0.0f;\n"
    "        int first = int(ceil(center - radius));\n"
    "        int end = int(floor(center + radius));\n"
    "        for (int tap = first; tap <= end; ++tap) {\n"
    "            float distance = abs(float(tap) - center);\n"
    "            float x = distance / p.filterWidth;\n"
    "            float weight = p.lanczos ? sinc(x) * sinc(x / 3.0f) : 1.0f - distance;\n"
    "            weightSum += weight;\n"
    "            if (p.clampEdge || (tap >= 0 && tap <= last)) {\n"
    "                uint coord = uint(clamp(tap, 0, last));\n"
    "                uint2 xy = p.vertical ? uint2(gid.x, coord) : uint2(coord, gid.y);\n"
    "                color += weight * src.read(xy);\n"
    "            }\n"
    "        }\n"
    "        if (weightSum != 0.0f) color /= weightSum;\n"
    "    }\n"
    "    dst.write(color, gid + uint2(p.originX, p.originY));\n"
    "}\n";

static MPSScalePass makePass(double scale, double translation, NSInteger offset, BOOL lanczos) {
    const double inverse = 1.0 / scale;
    const double width = lanczos ? fmax(1.0, fabs(inverse)) : 1.0;
    const double origin = (0.5 - translation) * inverse - 0.5 + offset;
    // Keep shader tap indices representable and the filtering work bounded.
    // The limit includes automatic downscaling from the largest 2D textures to one pixel.
    if (!isfinite(origin) || !isfinite(inverse) || inverse == 0.0 || fabs(inverse) > 32768.0) {
        [NSException raise:NSInvalidArgumentException format:@"Invalid MPS image scaling transform"];
    }
    return (MPSScalePass){
        .sourceOrigin = (float)fmax(-0x1p30, fmin(0x1p30, origin)),
        .inverseScale = (float)inverse,
        .filterWidth = (float)width,
        .lanczos = lanczos,
    };
}

static void encodePass(id<MTLCommandBuffer> commandBuffer, id<MTLComputePipelineState> pipeline,
                       id<MTLTexture> source, id<MTLTexture> destination, const MPSScalePass *pass) {
    id<MTLComputeCommandEncoder> encoder = [commandBuffer computeCommandEncoder];
    if (!encoder) {
        [NSException raise:NSGenericException format:@"Couldn't create the MPS image scaling encoder"];
    }
    [encoder setComputePipelineState:pipeline];
    [encoder setTexture:source atIndex:0];
    [encoder setTexture:destination atIndex:1];
    [encoder setBytes:pass length:sizeof(*pass) atIndex:0];
    [encoder dispatchThreads:MTLSizeMake(pass->width, pass->height, 1)
        threadsPerThreadgroup:MTLSizeMake(pipeline.threadExecutionWidth, 1, 1)];
    [encoder endEncoding];
}

@implementation MPSImageScale {
    BOOL _hasTransform;
    MPSScaleTransform _transform;
    id<MTLComputePipelineState> _pipeline;
}

- (void)dealloc {
    [_pipeline release];
    [super dealloc];
}

- (const MPSScaleTransform *)scaleTransform {
    return _hasTransform ? &_transform : NULL;
}

- (void)setScaleTransform:(const MPSScaleTransform *)transform {
    _hasTransform = transform != NULL;
    if (transform) {
        _transform = *transform;
    }
}

- (id)copyWithZone:(NSZone *)zone {
    MPSImageScale *copy = [[[self class] allocWithZone:zone] initWithDevice:self.device];
    copy.clipRect = self.clipRect;
    copy.offset = self.offset;
    copy.edgeMode = self.edgeMode;
    copy.scaleTransform = self.scaleTransform;
    copy.label = self.label;
    return copy;
}

- (id<MTLComputePipelineState>)scalePipeline {
    @synchronized (self) {
        if (!_pipeline) {
            NSError *error = nil;
            id<MTLLibrary> library = [self.device newLibraryWithSource:scaleShader options:nil error:&error];
            id<MTLFunction> function = [library newFunctionWithName:@"scaleImage"];
            if (function) {
                _pipeline = [self.device newComputePipelineStateWithFunction:function error:&error];
            }
            [function release];
            [library release];
            if (!_pipeline) {
                [NSException raise:NSGenericException format:@"Couldn't compile the MPS image scaling kernel: %@", error];
            }
        }
        return _pipeline;
    }
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
                sourceTexture:(id<MTLTexture>)sourceTexture
           destinationTexture:(id<MTLTexture>)destinationTexture {
    BOOL lanczos = [self isKindOfClass:[MPSImageLanczosScale class]];
    if (!lanczos && ![self isKindOfClass:[MPSImageBilinearScale class]]) {
        [self doesNotRecognizeSelector:_cmd];
        return;
    }
    if (!self.device || commandBuffer.device != self.device ||
        sourceTexture.device != self.device || destinationTexture.device != self.device ||
        sourceTexture == destinationTexture || sourceTexture.textureType != MTLTextureType2D ||
        destinationTexture.textureType != MTLTextureType2D) {
        [NSException raise:NSInvalidArgumentException
                    format:@"MPS image scaling requires distinct 2D textures and a command buffer on the kernel device"];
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
    MPSScaleTransform transform = _hasTransform ? _transform : (MPSScaleTransform){
        .scaleX = (double)destinationTexture.width / sourceTexture.width,
        .scaleY = (double)destinationTexture.height / sourceTexture.height,
    };
    const MPSOffset offset = self.offset;
    const BOOL clampEdge = self.edgeMode == MPSImageEdgeModeClamp;
    MPSScalePass horizontal = makePass(transform.scaleX, transform.translateX, offset.x, lanczos);
    horizontal.width = (uint32_t)width;
    horizontal.height = (uint32_t)sourceTexture.height;
    horizontal.clampEdge = clampEdge;
    MPSScalePass vertical = makePass(transform.scaleY, transform.translateY, offset.y, lanczos);
    vertical.width = (uint32_t)width;
    vertical.height = (uint32_t)height;
    vertical.originX = (uint32_t)clip.origin.x;
    vertical.originY = (uint32_t)clip.origin.y;
    vertical.clampEdge = clampEdge;
    vertical.vertical = 1;

    id<MTLComputePipelineState> pipeline = [self scalePipeline];
    MTLTextureDescriptor *descriptor = [MTLTextureDescriptor
        texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA32Float
                                      width:width height:sourceTexture.height mipmapped:NO];
    descriptor.storageMode = MTLStorageModePrivate;
    descriptor.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
    id<MTLTexture> intermediate = [self.device newTextureWithDescriptor:descriptor];
    if (!intermediate) {
        [NSException raise:NSGenericException format:@"Couldn't allocate an intermediate MPS image scaling texture"];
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
@implementation MPSImageScale
@dynamic scaleTransform;
@end
#endif

@implementation MPSImageBilinearScale
@end

@implementation MPSImageLanczosScale
@end
