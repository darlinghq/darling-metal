// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#import "MPSImageInternal.h"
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
    uint32_t vertical, lanczos, edgeMode;
} MPSScalePass;

// Each filter is separable. Use a float texture between the passes to preserve
// the negative lobes of Lanczos and to avoid intermediate UNorm quantization.
static NSString *const scaleShader = @""
#include "mps/filter-region.metal.inc"
#include "mps/filter-scale.metal.inc"
;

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
    id<MTLTexture> textures[] = {source, destination};
    MPSImageDispatch(commandBuffer, pipeline, textures, 2, pass, sizeof(*pass), nil, pass->width, pass->height);
}

@implementation MPSImageScale {
    BOOL _hasTransform;
    MPSScaleTransform _transform;
    id<MTLComputePipelineState> _pipeline;
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        _hasTransform = [coder decodeBoolForKey:@"hasScaleTransform"];
        if (_hasTransform) {
            _transform = (MPSScaleTransform){
                .scaleX = [coder decodeDoubleForKey:@"scaleX"],
                .scaleY = [coder decodeDoubleForKey:@"scaleY"],
                .translateX = [coder decodeDoubleForKey:@"translateX"],
                .translateY = [coder decodeDoubleForKey:@"translateY"],
            };
        }
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [coder encodeBool:_hasTransform forKey:@"hasScaleTransform"];
    if (_hasTransform) {
        [coder encodeDouble:_transform.scaleX forKey:@"scaleX"];
        [coder encodeDouble:_transform.scaleY forKey:@"scaleY"];
        [coder encodeDouble:_transform.translateX forKey:@"translateX"];
        [coder encodeDouble:_transform.translateY forKey:@"translateY"];
    }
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

- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSImageScale *copy = [super copyWithZone:zone device:device];
    copy.scaleTransform = self.scaleTransform;
    return copy;
}

- (id<MTLComputePipelineState>)scalePipeline {
    @synchronized (self) {
        if (!_pipeline) {
            _pipeline = MPSImageNewPipeline(self.device, scaleShader, @"scaleImage");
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
    const uint32_t edgeMode = (uint32_t)self.edgeMode;
    MPSScalePass horizontal = makePass(transform.scaleX, transform.translateX, offset.x, lanczos);
    horizontal.width = (uint32_t)width;
    horizontal.height = (uint32_t)sourceTexture.height;
    horizontal.edgeMode = edgeMode;
    MPSScalePass vertical = makePass(transform.scaleY, transform.translateY, offset.y, lanczos);
    vertical.width = (uint32_t)width;
    vertical.height = (uint32_t)height;
    vertical.originX = (uint32_t)clip.origin.x;
    vertical.originY = (uint32_t)clip.origin.y;
    vertical.edgeMode = edgeMode;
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
