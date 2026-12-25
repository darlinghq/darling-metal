// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#ifndef _METAL_MTLINDIRECTCOMMANDBUFFER_H_
#define _METAL_MTLINDIRECTCOMMANDBUFFER_H_

#import <Foundation/Foundation.h>

#import <Metal/MTLDefines.h>
#import <Metal/MTLRenderCommandEncoder.h>
#import <Metal/MTLResource.h>
#import <Metal/MTLTypes.h>

METAL_DECLARATIONS_BEGIN

typedef struct MTLIndirectCommandBufferExecutionRange {
	uint32_t location;
	uint32_t length;
} MTLIndirectCommandBufferExecutionRange;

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
}

@property(nonatomic) BOOL inheritPipelineState;
@property(nonatomic) BOOL inheritBuffers;
// whether commands may set the stride of their vertex buffers
@property(nonatomic) BOOL supportDynamicAttributeStride;
@property(nonatomic) NSUInteger maxVertexBufferBindCount;
@property(nonatomic) NSUInteger maxFragmentBufferBindCount;
@property(nonatomic) NSUInteger maxKernelBufferBindCount;
@property(nonatomic) MTLIndirectCommandType commandTypes;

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

@end

@protocol MTLIndirectCommandBuffer <MTLResource>

@property(readonly) NSUInteger size;

- (void)resetWithRange: (NSRange)range NS_REFINED_FOR_SWIFT;
- (id<MTLIndirectRenderCommand>)indirectRenderCommandAtIndex: (NSUInteger)commandIndex;
- (id<MTLIndirectComputeCommand>)indirectComputeCommandAtIndex: (NSUInteger)commandIndex;

@end

METAL_DECLARATIONS_END

#endif // _METAL_MTLINDIRECTCOMMANDBUFFER_H_
