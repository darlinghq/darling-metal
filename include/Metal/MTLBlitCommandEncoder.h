// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#ifndef _METAL_MTLBLITCOMMANDENCODER_H_
#define _METAL_MTLBLITCOMMANDENCODER_H_

#import <Foundation/Foundation.h>
#import <Metal/MTLAPITypes.h>
#import <Metal/MTLDefines.h>
#import <Metal/MTLFence.h>
#import <Metal/MTLCommandEncoder.h>
#import <Metal/MTLCounters.h>
#import <Metal/MTLResource.h>
#import <Metal/MTLTypes.h>

METAL_DECLARATIONS_BEGIN

@protocol MTLTensor;
@class MTLTensorExtents;

@protocol MTLIndirectCommandBuffer;
@protocol MTLBuffer;
@protocol MTLCounterSampleBuffer;
@protocol MTLTexture;

typedef NS_OPTIONS(NSUInteger, MTLBlitOption) {
	MTLBlitOptionNone = 0,
	MTLBlitOptionDepthFromDepthStencil = 1 << 0,
	MTLBlitOptionStencilFromDepthStencil = 1 << 1,
	MTLBlitOptionRowLinearPVRTC = 1 << 2,
};

@protocol MTLBlitCommandEncoder <MTLCommandEncoder>

- (void)resetCommandsInBuffer: (id<MTLIndirectCommandBuffer>)buffer withRange: (NSRange)range NS_REFINED_FOR_SWIFT;
- (void)copyIndirectCommandBuffer: (id<MTLIndirectCommandBuffer>)source
                      sourceRange: (NSRange)sourceRange
                      destination: (id<MTLIndirectCommandBuffer>)destination
                 destinationIndex: (NSUInteger)destinationIndex NS_REFINED_FOR_SWIFT;
- (void)optimizeIndirectCommandBuffer: (id<MTLIndirectCommandBuffer>)indirectCommandBuffer withRange: (NSRange)range NS_REFINED_FOR_SWIFT;

/* Updates `fence` once the commands encoded so far in this encoder have finished. */
- (void)updateFence: (id<MTLFence>)fence;

/* Holds the commands encoded after this call back until the work the fence was updated after in earlier encoders has finished. */
- (void)waitForFence: (id<MTLFence>)fence;

- (void)copyFromBuffer: (id<MTLBuffer>)sourceBuffer
          sourceOffset: (NSUInteger)sourceOffset
              toBuffer: (id<MTLBuffer>)destinationBuffer
     destinationOffset: (NSUInteger)destinationOffset
                 size: (NSUInteger)size;

- (void)copyFromBuffer: (id<MTLBuffer>)sourceBuffer
          sourceOffset: (NSUInteger)sourceOffset
     sourceBytesPerRow: (NSUInteger)sourceBytesPerRow
   sourceBytesPerImage: (NSUInteger)sourceBytesPerImage
           sourceSize: (MTLSize)sourceSize
             toTexture: (id<MTLTexture>)destinationTexture
    destinationSlice: (NSUInteger)destinationSlice
  destinationLevel: (NSUInteger)destinationLevel
 destinationOrigin: (MTLOrigin)destinationOrigin;

- (void)copyFromBuffer: (id<MTLBuffer>)sourceBuffer
          sourceOffset: (NSUInteger)sourceOffset
     sourceBytesPerRow: (NSUInteger)sourceBytesPerRow
   sourceBytesPerImage: (NSUInteger)sourceBytesPerImage
           sourceSize: (MTLSize)sourceSize
             toTexture: (id<MTLTexture>)destinationTexture
    destinationSlice: (NSUInteger)destinationSlice
  destinationLevel: (NSUInteger)destinationLevel
 destinationOrigin: (MTLOrigin)destinationOrigin
               options: (MTLBlitOption)options;

- (void)copyFromTexture: (id<MTLTexture>)sourceTexture
             sourceSlice: (NSUInteger)sourceSlice
             sourceLevel: (NSUInteger)sourceLevel
            sourceOrigin: (MTLOrigin)sourceOrigin
              sourceSize: (MTLSize)sourceSize
                toBuffer: (id<MTLBuffer>)destinationBuffer
       destinationOffset: (NSUInteger)destinationOffset
  destinationBytesPerRow: (NSUInteger)destinationBytesPerRow
destinationBytesPerImage: (NSUInteger)destinationBytesPerImage;

- (void)copyFromTexture: (id<MTLTexture>)sourceTexture
             sourceSlice: (NSUInteger)sourceSlice
             sourceLevel: (NSUInteger)sourceLevel
            sourceOrigin: (MTLOrigin)sourceOrigin
              sourceSize: (MTLSize)sourceSize
                toBuffer: (id<MTLBuffer>)destinationBuffer
       destinationOffset: (NSUInteger)destinationOffset
  destinationBytesPerRow: (NSUInteger)destinationBytesPerRow
destinationBytesPerImage: (NSUInteger)destinationBytesPerImage
                options: (MTLBlitOption)options;

- (void)copyFromTexture: (id<MTLTexture>)sourceTexture
             sourceSlice: (NSUInteger)sourceSlice
             sourceLevel: (NSUInteger)sourceLevel
            sourceOrigin: (MTLOrigin)sourceOrigin
              sourceSize: (MTLSize)sourceSize
               toTexture: (id<MTLTexture>)destinationTexture
      destinationSlice: (NSUInteger)destinationSlice
    destinationLevel: (NSUInteger)destinationLevel
   destinationOrigin: (MTLOrigin)destinationOrigin;

- (void)copyFromTexture: (id<MTLTexture>)sourceTexture
              toTexture: (id<MTLTexture>)destinationTexture;

- (void)copyFromTexture: (id<MTLTexture>)sourceTexture
             sourceSlice: (NSUInteger)sourceSlice
             sourceLevel: (NSUInteger)sourceLevel
               toTexture: (id<MTLTexture>)destinationTexture
      destinationSlice: (NSUInteger)destinationSlice
    destinationLevel: (NSUInteger)destinationLevel
            sliceCount: (NSUInteger)sliceCount
            levelCount: (NSUInteger)levelCount;

- (void)fillBuffer: (id<MTLBuffer>)buffer
              range: (NSRange)range
             value: (uint8_t)value NS_REFINED_FOR_SWIFT;

- (void)generateMipmapsForTexture: (id<MTLTexture>)texture;

// Make what the GPU wrote to a managed resource before this point visible to the CPU once the command buffer
// completes.
- (void)optimizeContentsForGPUAccess: (id<MTLTexture>)texture;
- (void)optimizeContentsForGPUAccess: (id<MTLTexture>)texture slice: (NSUInteger)slice level: (NSUInteger)level;
- (void)optimizeContentsForCPUAccess: (id<MTLTexture>)texture;
- (void)optimizeContentsForCPUAccess: (id<MTLTexture>)texture slice: (NSUInteger)slice level: (NSUInteger)level;

- (void)synchronizeResource: (id<MTLResource>)resource;
- (void)synchronizeTexture: (id<MTLTexture>)texture
                     slice: (NSUInteger)slice
                     level: (NSUInteger)level;

// Samples the counters of `sampleBuffer` into `sampleIndex` at this point in the encoder. Taking a sample inside
// the pass is supported where -supportsCounterSampling: says so for the matching sampling point.
- (void)sampleCountersInBuffer: (id<MTLCounterSampleBuffer>)sampleBuffer
                 atSampleIndex: (NSUInteger)sampleIndex
                   withBarrier: (BOOL)barrier;

// Writes the samples in `range` to `destinationBuffer` as consecutive result structures of the sample buffer's
// counter set. `destinationOffset` should be a multiple of the minimum constant buffer alignment.
- (void)resolveCounters: (id<MTLCounterSampleBuffer>)sampleBuffer
                inRange: (NSRange)range
      destinationBuffer: (id<MTLBuffer>)destinationBuffer
      destinationOffset: (NSUInteger)destinationOffset;

- (void)copyFromTensor: (id<MTLTensor> _Nonnull)a0 sourceOrigin: (MTLTensorExtents * _Nonnull)a1 sourceDimensions: (MTLTensorExtents * _Nonnull)a2 toTensor: (id<MTLTensor> _Nonnull)a3 destinationOrigin: (MTLTensorExtents * _Nonnull)a4 destinationDimensions: (MTLTensorExtents * _Nonnull)a5;
- (void)getTextureAccessCounters: (id<MTLTexture> _Nonnull)a0 region: (MTLRegion)a1 mipLevel: (NSUInteger)a2 slice: (NSUInteger)a3 resetCounters: (BOOL)a4 countersBuffer: (id<MTLBuffer> _Nonnull)a5 countersBufferOffset: (NSUInteger)a6;
- (void)resetTextureAccessCounters: (id<MTLTexture> _Nonnull)a0 region: (MTLRegion)a1 mipLevel: (NSUInteger)a2 slice: (NSUInteger)a3;
@end

METAL_DECLARATIONS_END

#endif // _METAL_MTLBLITCOMMANDENCODER_H_
