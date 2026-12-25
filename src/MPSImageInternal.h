// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

// Helpers shared by the image kernels that run compute passes.

#import <MetalPerformanceShaders/MetalPerformanceShaders.h>

#if __OBJC2__

@interface MPSUnaryImageKernel (MPSImageCopying)
// A retained kernel with the parameters of this one, for copying; initialisers with parameters override it.
- (instancetype)newKernelWithZone:(NSZone *)zone device:(id<MTLDevice>)device;
@end

// Returns a retained pipeline for the named function of the source.
static inline id<MTLComputePipelineState> MPSImageNewPipeline(id<MTLDevice> device, NSString *source, NSString *name) {
    NSError *error = nil;
    id<MTLComputePipelineState> pipeline = nil;
    id<MTLLibrary> library = [device newLibraryWithSource:source options:nil error:&error];
    id<MTLFunction> function = [library newFunctionWithName:name];
    if (function) {
        pipeline = [device newComputePipelineStateWithFunction:function error:&error];
    }
    [function release];
    [library release];
    if (!pipeline) {
        [NSException raise:NSGenericException format:@"Couldn't compile the MPS kernel %@: %@", name, error];
    }
    return pipeline;
}

// Every texture has to be a 2D texture of the kernel device, and none of the first inputs may be written.
static inline void MPSImageCheckTextures(MPSKernel *kernel, id<MTLCommandBuffer> commandBuffer,
                                         const id<MTLTexture> *textures, NSUInteger inputs, NSUInteger count) {
    BOOL usable = kernel.device && commandBuffer.device == kernel.device;
    for (NSUInteger i = 0; usable && i < count; i++) {
        usable = textures[i].device == kernel.device && textures[i].textureType == MTLTextureType2D;
        for (NSUInteger j = 0; i >= inputs && j < inputs; j++) {
            usable = usable && textures[i] != textures[j];
        }
    }
    if (!usable) {
        [NSException raise:NSInvalidArgumentException
                    format:@"%@ requires distinct 2D textures and a command buffer on the kernel device", [kernel class]];
    }
}

// The part of the clip rectangle inside the destination; NO when there is nothing to write.
static inline BOOL MPSImageClip(MTLRegion clip, id<MTLTexture> destination, MTLRegion *result) {
    if (clip.origin.x >= destination.width || clip.origin.y >= destination.height ||
        clip.origin.z != 0 || !clip.size.depth) {
        return NO;
    }
    const NSUInteger width = MIN(clip.size.width, destination.width - clip.origin.x);
    const NSUInteger height = MIN(clip.size.height, destination.height - clip.origin.y);
    *result = MTLRegionMake2D(clip.origin.x, clip.origin.y, width, height);
    return width && height;
}

// Offsets beyond any texture size behave alike, so bound them to what the shaders can add up.
static inline int32_t MPSImageShaderOffset(NSInteger offset) {
    return (int32_t)MAX(-(1 << 29), MIN(offset, 1 << 29));
}

static inline void MPSImageKeepAlive(id<MTLCommandBuffer> commandBuffer, NSArray *objects) {
    if (!commandBuffer.retainedReferences) {
        [commandBuffer addCompletedHandler:^(id<MTLCommandBuffer> buffer) {
            (void)[objects count];
        }];
    }
}

static inline void MPSImageDispatch(id<MTLCommandBuffer> commandBuffer, id<MTLComputePipelineState> pipeline,
                                    const id<MTLTexture> *textures, NSUInteger count, const void *params,
                                    NSUInteger length, id<MTLBuffer> buffer, NSUInteger width, NSUInteger height) {
    MPSImageKeepAlive(commandBuffer, @[pipeline]);
    id<MTLComputeCommandEncoder> encoder = [commandBuffer computeCommandEncoder];
    if (!encoder) {
        [NSException raise:NSGenericException format:@"Couldn't create an MPS compute encoder"];
    }
    [encoder setComputePipelineState:pipeline];
    for (NSUInteger i = 0; i < count; i++) {
        [encoder setTexture:textures[i] atIndex:i];
    }
    [encoder setBytes:params length:length atIndex:0];
    if (buffer) {
        [encoder setBuffer:buffer offset:0 atIndex:1];
    }
    [encoder dispatchThreads:MTLSizeMake(width, height, 1)
        threadsPerThreadgroup:MTLSizeMake(pipeline.threadExecutionWidth, 1, 1)];
    [encoder endEncoding];
}

// Returns a retained float texture for the result of a first pass.
static inline id<MTLTexture> MPSImageNewIntermediate(id<MTLDevice> device, NSUInteger width, NSUInteger height) {
    MTLTextureDescriptor *descriptor = [MTLTextureDescriptor
        texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA32Float width:width height:height mipmapped:NO];
    descriptor.storageMode = MTLStorageModePrivate;
    descriptor.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
    id<MTLTexture> texture = [device newTextureWithDescriptor:descriptor];
    if (!texture) {
        [NSException raise:NSGenericException format:@"Couldn't allocate an intermediate MPS texture"];
    }
    return texture;
}

#endif
