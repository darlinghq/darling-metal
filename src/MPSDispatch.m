// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSImageInternal.h"
#import <objc/runtime.h>

#if __OBJC2__
static NSString *const predicateSource = @""
#include "mps/predicate.metal.inc"
;

__attribute__((visibility("hidden")))
@interface MPSPipelineEntry : NSObject {
@public
    id<MTLComputePipelineState> pipeline;
}
@end

@implementation MPSPipelineEntry
- (void)dealloc {
    [pipeline release];
    [super dealloc];
}
@end

static const char pipelineCacheKey;

static NSMutableDictionary *cacheForDevice(id<MTLDevice> device) {
    NSMutableDictionary *cache = objc_getAssociatedObject(device, &pipelineCacheKey);
    if (cache) {
        return cache;
    }
    @synchronized ([MPSPipelineEntry class]) {
        cache = objc_getAssociatedObject(device, &pipelineCacheKey);
        if (!cache) {
            // Metal pipelines retain their device. The device and its populated cache have process lifetime.
            cache = [[[NSMutableDictionary alloc] init] autorelease];
            objc_setAssociatedObject(device, &pipelineCacheKey, cache, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return cache;
    }
}

id<MTLComputePipelineState> MPSImageNewPipeline(id<MTLDevice> device, NSString *source, NSString *name) {
    if (!device) {
        [NSException raise:NSInvalidArgumentException format:@"Compiling an MPS kernel requires a Metal device"];
    }
    NSArray *key = @[source, name];
    NSMutableDictionary *cache = cacheForDevice(device);
    MPSPipelineEntry *entry;
    @synchronized (cache) {
        entry = [cache objectForKey:key];
        if (!entry) {
            entry = [[[MPSPipelineEntry alloc] init] autorelease];
            [cache setObject:entry forKey:key];
        }
    }

    @synchronized (entry) {
        if (!entry->pipeline) {
            NSError *error = nil;
            id<MTLLibrary> library = nil;
            id<MTLFunction> function = nil;
            @try {
                library = [device newLibraryWithSource:source options:nil error:&error];
                function = [library newFunctionWithName:name];
                if (library && !function) {
                    MTLFunctionDescriptor *descriptor = [MTLFunctionDescriptor functionDescriptor];
                    descriptor.name = name;
                    function = [library newFunctionWithDescriptor:descriptor error:&error];
                }
                if (function) {
                    entry->pipeline = [device newComputePipelineStateWithFunction:function error:&error];
                }
                if (!entry->pipeline) {
                    [NSException raise:NSGenericException format:@"Couldn't compile the MPS kernel %@: %@",
                        name, error.localizedDescription ?: @"the Metal library did not contain the function"];
                }
            } @finally {
                [function release];
                [library release];
            }
        }
        return [entry->pipeline retain];
    }
}

static NSUInteger groupCount(NSUInteger threads, NSUInteger groupSize) {
    return threads / groupSize + (threads % groupSize != 0);
}

id<MTLBuffer> MPSPreparePredicateDispatch(id<MTLCommandBuffer> commandBuffer, MTLSize grid, MTLSize group) {
    MPSPredicate *predicate = [(id)commandBuffer isKindOfClass:[MPSCommandBuffer class]] ?
        [(MPSCommandBuffer *)commandBuffer predicate] : nil;
    if (!predicate) {
        return nil;
    }
    id<MTLDevice> device = commandBuffer.device;
    if (predicate.predicateBuffer.device != device) {
        [NSException raise:NSInvalidArgumentException format:@"The MPS predicate and command buffer must use the same device"];
    }
    if (!group.width || !group.height || !group.depth) {
        [NSException raise:NSInvalidArgumentException format:@"The MPS predicate requires nonzero threadgroup dimensions"];
    }
    NSUInteger x = groupCount(grid.width, group.width);
    NSUInteger y = groupCount(grid.height, group.height);
    NSUInteger z = groupCount(grid.depth, group.depth);
    if (x > UINT32_MAX || y > UINT32_MAX || z > UINT32_MAX) {
        [NSException raise:NSInvalidArgumentException format:@"The MPS predicated threadgroup count exceeds 32 bits"];
    }
    uint32_t groups[] = {(uint32_t)x, (uint32_t)y, (uint32_t)z};
    id<MTLBuffer> indirect = [[device newBufferWithLength:sizeof(groups)
                                                   options:MTLResourceStorageModePrivate] autorelease];
    id<MTLComputePipelineState> pipeline = [MPSImageNewPipeline(device, predicateSource, @"mps_predicate_dispatch") autorelease];
    id<MTLComputeCommandEncoder> encoder = [commandBuffer computeCommandEncoder];
    if (!indirect || !encoder) {
        [NSException raise:NSGenericException format:@"Couldn't encode the MPS predicate"];
    }
    MPSImageKeepAlive(commandBuffer, @[indirect, pipeline, predicate.predicateBuffer]);
    [encoder setComputePipelineState:pipeline];
    [encoder setBuffer:predicate.predicateBuffer offset:predicate.predicateOffset atIndex:0];
    [encoder setBuffer:indirect offset:0 atIndex:1];
    [encoder setBytes:groups length:sizeof(groups) atIndex:2];
    [encoder dispatchThreadgroups:MTLSizeMake(1, 1, 1) threadsPerThreadgroup:MTLSizeMake(1, 1, 1)];
    [encoder endEncoding];
    return indirect;
}
#endif

#if __OBJC2__
void MPSImageEncodeOffset(NSCoder *coder, MPSOffset value, NSString *key) {
    // Coordinates are stored separately (Darling's archive keys).
    [coder encodeInt64:value.x forKey:[key stringByAppendingString:@".x"]];
    [coder encodeInt64:value.y forKey:[key stringByAppendingString:@".y"]];
    [coder encodeInt64:value.z forKey:[key stringByAppendingString:@".z"]];
}

MPSOffset MPSImageDecodeOffset(NSCoder *coder, NSString *key) {
    return (MPSOffset){
        (NSInteger)[coder decodeInt64ForKey:[key stringByAppendingString:@".x"]],
        (NSInteger)[coder decodeInt64ForKey:[key stringByAppendingString:@".y"]],
        (NSInteger)[coder decodeInt64ForKey:[key stringByAppendingString:@".z"]],
    };
}

void MPSImageEncodeClip(NSCoder *coder, MTLRegion clip) {
    [coder encodeInt64:(int64_t)clip.origin.x forKey:@"clipRect.x"];
    [coder encodeInt64:(int64_t)clip.origin.y forKey:@"clipRect.y"];
    [coder encodeInt64:(int64_t)clip.origin.z forKey:@"clipRect.z"];
    [coder encodeInt64:(int64_t)clip.size.width forKey:@"clipRect.width"];
    [coder encodeInt64:(int64_t)clip.size.height forKey:@"clipRect.height"];
    [coder encodeInt64:(int64_t)clip.size.depth forKey:@"clipRect.depth"];
}

MTLRegion MPSImageDecodeClip(NSCoder *coder) {
    if (![coder containsValueForKey:@"clipRect.width"]) {
        return MPSRectNoClip;
    }
    return MTLRegionMake3D((NSUInteger)[coder decodeInt64ForKey:@"clipRect.x"],
                           (NSUInteger)[coder decodeInt64ForKey:@"clipRect.y"],
                           (NSUInteger)[coder decodeInt64ForKey:@"clipRect.z"],
                           (NSUInteger)[coder decodeInt64ForKey:@"clipRect.width"],
                           (NSUInteger)[coder decodeInt64ForKey:@"clipRect.height"],
                           (NSUInteger)[coder decodeInt64ForKey:@"clipRect.depth"]);
}

MPSRegion MPSImageSourceRegion(MTLRegion clip, MTLSize destination, MPSOffset offset) {
    return (MPSRegion){
        .origin = {(double)offset.x, (double)offset.y, (double)offset.z},
        .size = {
            clip.origin.x < destination.width ? (double)MIN(clip.size.width, destination.width - clip.origin.x) : 0,
            clip.origin.y < destination.height ? (double)MIN(clip.size.height, destination.height - clip.origin.y) : 0,
            clip.origin.z < destination.depth ? (double)MIN(clip.size.depth, destination.depth - clip.origin.z) : 0,
        },
    };
}

static NSUInteger featurePlanes(MPSImage *image) {
    NSUInteger channels = image.featureChannels;
    return channels / 4 + (channels % 4 != 0);
}

static id<MTLTexture> planeTexture(MPSImage *image, NSUInteger plane, BOOL mipmapped) {
    id<MTLTexture> backing = [image mpsBackingTexture];
    if (backing.textureType == MTLTextureType2D) {
        return backing;
    }
    NSUInteger planes = featurePlanes(image);
    NSUInteger slice = [image mpsFirstSlice] + (plane / planes) * [image mpsSliceStride] + plane % planes;
    id<MTLTexture> texture = [[backing newTextureViewWithPixelFormat:backing.pixelFormat textureType:MTLTextureType2D
                                                            levels:NSMakeRange(0, mipmapped ? backing.mipmapLevelCount : 1)
                                                            slices:NSMakeRange(slice, 1)] autorelease];
    if (!texture) {
        [NSException raise:NSGenericException format:@"Couldn't bind an MPS image slice as a 2D texture"];
    }
    return texture;
}

void MPSImageEncodePlanes(MPSKernel *kernel, id<MTLCommandBuffer> commandBuffer, NSArray<MPSImage *> *sources,
                          MPSImage *destination, MTLRegion clip, void (^encode)(NSArray *, id<MTLTexture>)) {
    MPSImageEncodePlanesWithLevels(kernel, commandBuffer, sources, destination, clip, NO, encode);
}

void MPSImageEncodePlanesWithLevels(MPSKernel *kernel, id<MTLCommandBuffer> commandBuffer, NSArray<MPSImage *> *sources,
                                    MPSImage *destination, MTLRegion clip, BOOL mipmapped,
                                    void (^encode)(NSArray *, id<MTLTexture>)) {
    MPSImageEncodePlanesWithSliceStrides(kernel, commandBuffer, sources, destination, clip, mipmapped, NULL, encode);
}

void MPSImageEncodePlanesWithSliceStrides(MPSKernel *kernel, id<MTLCommandBuffer> commandBuffer,
                                          NSArray<MPSImage *> *sources, MPSImage *destination, MTLRegion clip,
                                          BOOL mipmapped, const NSUInteger *strides,
                                          void (^encode)(NSArray *, id<MTLTexture>)) {
    if (commandBuffer.device != kernel.device) {
        [NSException raise:NSInvalidArgumentException format:@"The MPS image kernel and command buffer must use the same device"];
    }
    [destination mpsCheckCommandBuffer:commandBuffer];
    NSUInteger slicesPerImage = featurePlanes(destination);
    NSUInteger planes = slicesPerImage * destination.numberOfImages;
    id<MTLTexture> backing = [destination mpsBackingTexture];
    if ([destination mpsFeatureChannelOffset] ||
        (destination.parent && destination.featureChannels % 4 &&
         destination.featureChannels != destination.parent.featureChannels)) {
        [NSException raise:NSGenericException format:@"This MPS texture kernel cannot preserve other channels in a destination view"];
    }
    for (NSUInteger i = 0; i < sources.count; i++) {
        MPSImage *source = sources[i];
        [source mpsCheckCommandBuffer:commandBuffer];
        BOOL repeats = strides && strides[i] == 0;
        if ([source mpsFeatureChannelOffset] || source.numberOfImages != destination.numberOfImages ||
            (!repeats && featurePlanes(source) != slicesPerImage) || [source mpsBackingTexture] == backing) {
            [NSException raise:NSInvalidArgumentException format:@"This MPS texture kernel needs matching image slices and disjoint storage"];
        }
    }
    NSUInteger first = MIN(clip.origin.z, planes);
    NSUInteger end = first + MIN(clip.size.depth, planes - first);
    for (NSUInteger plane = first; plane < end; plane++) {
        NSMutableArray *inputs = [NSMutableArray arrayWithCapacity:sources.count];
        for (NSUInteger i = 0; i < sources.count; i++) {
            MPSImage *source = sources[i];
            NSUInteger inputPlane = strides && strides[i] == 0 ? (plane / slicesPerImage) * featurePlanes(source) : plane;
            [inputs addObject:planeTexture(source, inputPlane, mipmapped)];
        }
        id<MTLTexture> output = planeTexture(destination, plane, mipmapped);
        MPSImageKeepAlive(commandBuffer, @[inputs, output]);
        encode(inputs, output);
    }
    for (MPSImage *source in sources) {
        [source mpsConsumeRead];
    }
}
#endif
