// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPSRayInternal_h
#define MPSRayInternal_h

#import "MPSImageInternal.h"
#include "MPSRayLayout.h"

#if __OBJC2__
typedef struct {
    id<MTLBuffer> buffer;
    NSUInteger offset;
} MPSRayBinding;

__attribute__((visibility("hidden"))) @interface MPSRaySnapshot : NSObject {
@public
    uint32_t count, leaves;
    BOOL top;
    id<MTLBuffer> geometry, bounds, order, instances, instanceBounds;
    id<MTLBuffer> childGeometry, childBounds, childOrder;
}
@end

@interface MPSAccelerationStructure (MPSRayStorage)
- (MPSRaySnapshot *)mpsSnapshot;
@end

static inline uint32_t MPSRayGridWidth(uint32_t count) {
    return MIN(count, 16384u);
}

static inline MTLSize MPSRayGrid(uint32_t width, uint32_t count) {
    return MTLSizeMake(width, 1 + (count - 1) / width, 1);
}

static inline void MPSRayDispatch(id<MTLCommandBuffer> commandBuffer, id<MTLDevice> device,
                                  NSString *source, NSString *entry, MTLSize grid, BOOL predicated,
                                  const MPSRayBinding *bindings, NSUInteger bindingCount,
                                  const id<MTLTexture> *textures, NSUInteger textureCount,
                                  const void *parameters, NSUInteger length) {
    id<MTLComputePipelineState> pipeline = MPSImageNewPipeline(device, source, entry);
    @try {
        MTLSize group = MTLSizeMake(MAX(pipeline.threadExecutionWidth, 1), 1, 1);
        id<MTLBuffer> indirect = predicated ? MPSPreparePredicateDispatch(commandBuffer, grid, group) : nil;
        if (!commandBuffer.retainedReferences) {
            NSMutableArray *resources = [NSMutableArray arrayWithObject:pipeline];
            for (NSUInteger i = 0; i < bindingCount; ++i) {
                if (bindings[i].buffer) [resources addObject:bindings[i].buffer];
            }
            for (NSUInteger i = 0; i < textureCount; ++i) [resources addObject:textures[i]];
            MPSImageKeepAlive(commandBuffer, resources);
        }
        id<MTLComputeCommandEncoder> encoder = [commandBuffer computeCommandEncoder];
        if (!encoder) {
            [NSException raise:NSGenericException format:@"Couldn't create an MPS ray compute encoder"];
        }
        [encoder setComputePipelineState:pipeline];
        [encoder setBytes:parameters length:length atIndex:0];
        for (NSUInteger i = 0; i < bindingCount; ++i) {
            if (bindings[i].buffer) [encoder setBuffer:bindings[i].buffer offset:bindings[i].offset atIndex:i + 1];
        }
        for (NSUInteger i = 0; i < textureCount; ++i) [encoder setTexture:textures[i] atIndex:i];
        MPSDispatchThreads(encoder, grid, group, indirect);
        [encoder endEncoding];
    } @finally {
        [pipeline release];
    }
}
#endif
#endif
