// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#ifndef _METAL_MTLINDIRECTCOMMANDBUFFER_H_
#define _METAL_MTLINDIRECTCOMMANDBUFFER_H_

#import <Foundation/Foundation.h>

#import <Metal/MTLAPITypes.h>
#import <Metal/MTLDefines.h>
#import <Metal/MTLRenderCommandEncoder.h>
#import <Metal/MTLResource.h>
#import <Metal/MTLTypes.h>

METAL_DECLARATIONS_BEGIN

typedef struct MTLIndirectCommandBufferExecutionRange {
	uint32_t location;
	uint32_t length;
} MTLIndirectCommandBufferExecutionRange API_AVAILABLE(macos(10.14), ios(13.0), tvos(13.0));

NS_INLINE
API_AVAILABLE(macos(10.14), ios(13.0), tvos(13.0))
MTLIndirectCommandBufferExecutionRange MTLIndirectCommandBufferExecutionRangeMake(uint32_t location, uint32_t length) {
	MTLIndirectCommandBufferExecutionRange range = { location, length };
	return range;
}

typedef NS_OPTIONS(NSUInteger, MTLIndirectCommandType) {
	MTLIndirectCommandTypeDraw = 1,
	MTLIndirectCommandTypeDrawIndexed = 1 << 1,
	MTLIndirectCommandTypeDrawPatches = 1 << 2,
	MTLIndirectCommandTypeDrawIndexedPatches = 1 << 3,
	MTLIndirectCommandTypeConcurrentDispatch = 1 << 5,
	MTLIndirectCommandTypeConcurrentDispatchThreads = 1 << 6,
	MTLIndirectCommandTypeDrawMeshThreadgroups = 1 << 7,
	MTLIndirectCommandTypeDrawMeshThreads = 1 << 8,
};

/**
 * Describes an indirect command buffer to allocate (-[MTLDevice
 * newIndirectCommandBufferWithDescriptor:maxCommandCount:options:]).
 *
 * The commands are encoded by the CPU and replayed into the encoder that executes them, when it executes them: a change
 * to the buffer after -executeCommandsInBuffer:withRange: and before the command buffer is committed is not seen.
 * Shaders cannot encode commands, and patch and mesh draws are not supported.
 */
MTL_EXPORT
@interface MTLIndirectCommandBufferDescriptor : NSObject <NSCopying>
{
	// declared here because the 32-bit runtime cannot add instance variables in the implementation
@private
	BOOL _inheritPipelineState;
	BOOL _inheritBuffers;
	BOOL _supportDynamicAttributeStride;
	NSUInteger _maxVertexBufferBindCount;
	NSUInteger _maxFragmentBufferBindCount;
	NSUInteger _maxKernelBufferBindCount;
	MTLIndirectCommandType _commandTypes;
	BOOL _inheritCullMode;
	BOOL _inheritDepthBias;
	BOOL _inheritDepthClipMode;
	BOOL _inheritDepthStencilState;
	BOOL _inheritFrontFacingWinding;
	BOOL _inheritTriangleFillMode;
	BOOL _supportColorAttachmentMapping;
	BOOL _supportRayTracing;
	NSUInteger _maxKernelThreadgroupMemoryBindCount;
	NSUInteger _maxMeshBufferBindCount;
	NSUInteger _maxObjectBufferBindCount;
	NSUInteger _maxObjectThreadgroupMemoryBindCount;
}

@property(nonatomic) BOOL inheritPipelineState;
@property(nonatomic) BOOL inheritBuffers;
// whether commands may set the stride of their vertex buffers
@property(nonatomic) BOOL supportDynamicAttributeStride;
@property(nonatomic) NSUInteger maxVertexBufferBindCount;
@property(nonatomic) NSUInteger maxFragmentBufferBindCount;
@property(nonatomic) NSUInteger maxKernelBufferBindCount;
@property(nonatomic) MTLIndirectCommandType commandTypes;

@property(nonatomic) BOOL inheritCullMode;
@property(nonatomic) BOOL inheritDepthBias;
@property(nonatomic) BOOL inheritDepthClipMode;
@property(nonatomic) BOOL inheritDepthStencilState;
@property(nonatomic) BOOL inheritFrontFacingWinding;
@property(nonatomic) BOOL inheritTriangleFillMode;
@property(nonatomic) NSUInteger maxKernelThreadgroupMemoryBindCount;
@property(nonatomic) NSUInteger maxMeshBufferBindCount;
@property(nonatomic) NSUInteger maxObjectBufferBindCount;
@property(nonatomic) NSUInteger maxObjectThreadgroupMemoryBindCount;
@property(nonatomic) BOOL supportColorAttachmentMapping;
@property(nonatomic) BOOL supportRayTracing;
@end

@protocol MTLRenderPipelineState;
@protocol MTLComputePipelineState;
@protocol MTLBuffer;

// Setting any part of a command replaces what the command held for it; -reset makes the command empty, and an empty
// command does nothing when executed.
@protocol MTLIndirectRenderCommand <NSObject>

- (void)setRenderPipelineState: (id<MTLRenderPipelineState>)pipelineState;
- (void)setVertexBuffer: (id<MTLBuffer>)buffer offset: (NSUInteger)offset atIndex: (NSUInteger)index;
- (void)setVertexBuffer: (id<MTLBuffer>)buffer
                 offset: (NSUInteger)offset
        attributeStride: (NSUInteger)stride
                atIndex: (NSUInteger)index;
- (void)setFragmentBuffer: (id<MTLBuffer>)buffer offset: (NSUInteger)offset atIndex: (NSUInteger)index;
- (void)drawPrimitives: (MTLPrimitiveType)primitiveType
           vertexStart: (NSUInteger)vertexStart
           vertexCount: (NSUInteger)vertexCount
         instanceCount: (NSUInteger)instanceCount
          baseInstance: (NSUInteger)baseInstance;
- (void)drawIndexedPrimitives: (MTLPrimitiveType)primitiveType
                   indexCount: (NSUInteger)indexCount
                    indexType: (MTLIndexType)indexType
                  indexBuffer: (id<MTLBuffer>)indexBuffer
            indexBufferOffset: (NSUInteger)indexBufferOffset
                instanceCount: (NSUInteger)instanceCount
                   baseVertex: (NSInteger)baseVertex
                 baseInstance: (NSUInteger)baseInstance;
- (void)reset;

- (void)setBarrier;
- (void)clearBarrier;
- (void)drawPatches: (NSUInteger)a0 patchStart: (NSUInteger)a1 patchCount: (NSUInteger)a2 patchIndexBuffer: (id<MTLBuffer> _Nullable)a3 patchIndexBufferOffset: (NSUInteger)a4 instanceCount: (NSUInteger)a5 baseInstance: (NSUInteger)a6 tessellationFactorBuffer: (id<MTLBuffer> _Nonnull)a7 tessellationFactorBufferOffset: (NSUInteger)a8 tessellationFactorBufferInstanceStride: (NSUInteger)a9;
- (void)drawIndexedPatches: (NSUInteger)a0 patchStart: (NSUInteger)a1 patchCount: (NSUInteger)a2 patchIndexBuffer: (id<MTLBuffer> _Nullable)a3 patchIndexBufferOffset: (NSUInteger)a4 controlPointIndexBuffer: (id<MTLBuffer> _Nonnull)a5 controlPointIndexBufferOffset: (NSUInteger)a6 instanceCount: (NSUInteger)a7 baseInstance: (NSUInteger)a8 tessellationFactorBuffer: (id<MTLBuffer> _Nonnull)a9 tessellationFactorBufferOffset: (NSUInteger)a10 tessellationFactorBufferInstanceStride: (NSUInteger)a11;
- (void)drawMeshThreadgroups: (MTLSize)a0 threadsPerObjectThreadgroup: (MTLSize)a1 threadsPerMeshThreadgroup: (MTLSize)a2;
- (void)drawMeshThreads: (MTLSize)a0 threadsPerObjectThreadgroup: (MTLSize)a1 threadsPerMeshThreadgroup: (MTLSize)a2;
- (void)setMeshBuffer: (id<MTLBuffer> _Nonnull)a0 offset: (NSUInteger)a1 atIndex: (NSUInteger)a2;
- (void)setObjectBuffer: (id<MTLBuffer> _Nonnull)a0 offset: (NSUInteger)a1 atIndex: (NSUInteger)a2;
- (void)setObjectThreadgroupMemoryLength: (NSUInteger)a0 atIndex: (NSUInteger)a1;
@end

@protocol MTLIndirectComputeCommand <NSObject>

- (void)setComputePipelineState: (id<MTLComputePipelineState>)pipelineState;
- (void)setKernelBuffer: (id<MTLBuffer>)buffer offset: (NSUInteger)offset atIndex: (NSUInteger)index;
- (void)concurrentDispatchThreadgroups: (MTLSize)threadgroupsPerGrid threadsPerThreadgroup: (MTLSize)threadsPerThreadgroup;
- (void)concurrentDispatchThreads: (MTLSize)threadsPerGrid threadsPerThreadgroup: (MTLSize)threadsPerThreadgroup;
- (void)setThreadgroupMemoryLength: (NSUInteger)length atIndex: (NSUInteger)index;
- (void)setStageInRegion: (MTLRegion)region;
- (void)setBarrier;
- (void)clearBarrier;
- (void)reset;

- (void)setKernelBuffer: (id<MTLBuffer> _Nonnull)a0 offset: (NSUInteger)a1 attributeStride: (NSUInteger)a2 atIndex: (NSUInteger)a3;
- (void)setImageblockWidth: (NSUInteger)a0 height: (NSUInteger)a1;
@end

@protocol MTLIndirectCommandBuffer <MTLResource>

@property(readonly) NSUInteger size;

- (void)resetWithRange: (NSRange)range NS_REFINED_FOR_SWIFT;
- (id<MTLIndirectRenderCommand>)indirectRenderCommandAtIndex: (NSUInteger)commandIndex;
- (id<MTLIndirectComputeCommand>)indirectComputeCommandAtIndex: (NSUInteger)commandIndex;

@end

METAL_DECLARATIONS_END

#endif // _METAL_MTLINDIRECTCOMMANDBUFFER_H_
