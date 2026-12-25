// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#ifndef _METAL_MTL4RENDERPASS_H_
#define _METAL_MTL4RENDERPASS_H_

#import <Foundation/Foundation.h>

#import <Metal/MTLDefines.h>
#import <Metal/MTLRasterizationRate.h>
#import <Metal/MTLRenderCommandEncoder.h>
#import <Metal/MTLTypes.h>

METAL_DECLARATIONS_BEGIN

// Only the descriptor is declared: Metal 4 command buffers and encoders are not implemented.
MTL_EXPORT
@interface MTL4RenderPassDescriptor : NSObject <NSCopying>

@property(readonly) MTLRenderPassColorAttachmentDescriptorArray* colorAttachments;
@property(null_resettable, nonatomic, copy) MTLRenderPassDepthAttachmentDescriptor* depthAttachment;
@property(null_resettable, nonatomic, copy) MTLRenderPassStencilAttachmentDescriptor* stencilAttachment;
@property(nonatomic) NSUInteger renderTargetArrayLength;
@property(nonatomic) NSUInteger renderTargetWidth;
@property(nonatomic) NSUInteger renderTargetHeight;
@property(nonatomic) NSUInteger imageblockSampleLength;
@property(nonatomic) NSUInteger threadgroupMemoryLength;
@property(nonatomic) NSUInteger tileWidth;
@property(nonatomic) NSUInteger tileHeight;
@property(nonatomic) NSUInteger defaultRasterSampleCount;
@property(nonatomic) BOOL supportColorAttachmentMapping;
@property(nonatomic) MTLVisibilityResultType visibilityResultType;
@property(nullable, nonatomic, strong) id<MTLBuffer> visibilityResultBuffer;
@property(nullable, nonatomic, strong) id<MTLRasterizationRateMap> rasterizationRateMap;

// A count of 0 disables custom sample positions.
- (void)setSamplePositions: (nullable const MTLSamplePosition*)positions
                     count: (NSUInteger)count;
// Returns the number of positions set, and writes them when `count` has room for all of them.
- (NSUInteger)getSamplePositions: (nullable MTLSamplePosition*)positions
                           count: (NSUInteger)count;

@end

METAL_DECLARATIONS_END

#endif // _METAL_MTL4RENDERPASS_H_
