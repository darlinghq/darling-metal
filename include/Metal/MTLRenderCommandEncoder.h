// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#ifndef _METAL_MTLRENDERCOMMANDENCODER_H_
#define _METAL_MTLRENDERCOMMANDENCODER_H_

#import <Metal/MTLArgumentEncoder.h>
#import <Metal/MTLAPITypes.h>
#import <Metal/MTLDefines.h>
#import <Metal/MTLTypes.h>
#import <Metal/MTLFence.h>
#import <Foundation/Foundation.h>
#import <Metal/MTLCommandEncoder.h>
#import <Metal/MTLCounters.h>
#import <Metal/MTLRenderPipeline.h>

METAL_DECLARATIONS_BEGIN

@protocol MTLAccelerationStructure;
@protocol MTLIntersectionFunctionTable;
@class MTLLogicalToPhysicalColorAttachmentMap;
@class MTLVertexAmplificationViewMapping;

@protocol MTLIndirectCommandBuffer;
@protocol MTLBuffer;
@protocol MTLVisibleFunctionTable;
@protocol MTLResource;
@protocol MTLHeap;
@protocol MTLDepthStencilState;
@protocol MTLRasterizationRateMap;
@protocol MTLSamplerState;
@protocol MTLTexture;
@protocol MTLRenderPipelineState;

// The arguments an indirect draw reads from its buffer.
typedef struct {
	uint32_t vertexCount;
	uint32_t instanceCount;
	uint32_t vertexStart;
	uint32_t baseInstance;
} MTLDrawPrimitivesIndirectArguments;

typedef struct {
	uint32_t indexCount;
	uint32_t instanceCount;
	uint32_t indexStart;
	int32_t baseVertex;
	uint32_t baseInstance;
} MTLDrawIndexedPrimitivesIndirectArguments;

@class MTLRenderPassColorAttachmentDescriptorArray;
@class MTLRenderPassDepthAttachmentDescriptor;
@class MTLRenderPassStencilAttachmentDescriptor;
@class MTLRenderPassSampleBufferAttachmentDescriptorArray;
@class MTLRenderPassColorAttachmentDescriptor;
@class MTLRenderPassAttachmentDescriptor;


typedef NS_ENUM(NSUInteger, MTLLoadAction) {
	MTLLoadActionDontCare = 0,
	MTLLoadActionLoad = 1,
	MTLLoadActionClear = 2,
};

typedef NS_ENUM(NSUInteger, MTLStoreAction) {
	MTLStoreActionDontCare = 0,
	MTLStoreActionStore = 1,
	MTLStoreActionMultisampleResolve = 2,
	MTLStoreActionStoreAndMultisampleResolve = 3,
	MTLStoreActionUnknown = 4,
	MTLStoreActionCustomSampleDepthStore = 5,
};

typedef NS_OPTIONS(NSUInteger, MTLStoreActionOptions) {
	MTLStoreActionOptionNone = 0,
	MTLStoreActionOptionCustomSamplePositions = 1,
};

typedef NS_ENUM(NSUInteger, MTLMultisampleDepthResolveFilter) {
	MTLMultisampleDepthResolveFilterSample0 = 0,
	MTLMultisampleDepthResolveFilterMin = 1,
	MTLMultisampleDepthResolveFilterMax = 2,
};

typedef NS_ENUM(NSUInteger, MTLMultisampleStencilResolveFilter) {
	MTLMultisampleStencilResolveFilterSample0 = 0,
	MTLMultisampleStencilResolveFilterDepthResolvedSample = 1,
};

typedef NS_ENUM(NSUInteger, MTLTriangleFillMode) {
	MTLTriangleFillModeFill = 0,
	MTLTriangleFillModeLines = 1,
};

typedef NS_OPTIONS(NSUInteger, MTLCullMode) {
	MTLCullModeNone = 0,
	MTLCullModeFront = 1,
	MTLCullModeBack = 2,
};

typedef NS_ENUM(NSUInteger, MTLDepthClipMode) {
	MTLDepthClipModeClip = 0,
	MTLDepthClipModeClamp = 1,
};

typedef NS_ENUM(NSUInteger, MTLVisibilityResultMode) {
	MTLVisibilityResultModeDisabled = 0,
	MTLVisibilityResultModeBoolean = 1,
	MTLVisibilityResultModeCounting = 2,
};

// GUESS: the documentation names the cases but not their values.
typedef NS_ENUM(NSInteger, MTLVisibilityResultType) {
	MTLVisibilityResultTypeReset = 0,
	MTLVisibilityResultTypeAccumulate = 1,
};

typedef NS_ENUM(NSUInteger, MTLPrimitiveType) {
	MTLPrimitiveTypePoint = 0,
	MTLPrimitiveTypeLine = 1,
	MTLPrimitiveTypeLineStrip = 2,
	MTLPrimitiveTypeTriangle = 3,
	MTLPrimitiveTypeTriangleStrip = 4,
};

typedef NS_ENUM(NSUInteger, MTLIndexType) {
	MTLIndexTypeUInt16 = 0,
	MTLIndexTypeUInt32 = 1,
};

typedef struct MTLClearColor {
	double red;
	double green;
	double blue;
	double alpha;
} MTLClearColor;

typedef struct MTLViewport {
	double originX;
	double originY;
	double width;
	double height;
	double znear;
	double zfar;
} MTLViewport;

typedef struct MTLScissorRect {
	NSUInteger x;
	NSUInteger y;
	NSUInteger width;
	NSUInteger height;
} MTLScissorRect;

NS_INLINE
MTLClearColor MTLClearColorMake(double red, double green, double blue, double alpha) {
	MTLClearColor color = { red, green, blue, alpha };
  return color;
};

MTL_EXPORT
@interface MTLRenderPassAttachmentDescriptor : NSObject <NSCopying>

@property(nullable, nonatomic, strong) id<MTLTexture> texture;
@property(nonatomic) NSUInteger level;
@property(nonatomic) NSUInteger slice;
@property(nonatomic) NSUInteger depthPlane;
@property(nonatomic) MTLLoadAction loadAction;
@property(nonatomic) MTLStoreAction storeAction;
@property(nonatomic) MTLStoreActionOptions storeActionOptions;
@property(nullable, nonatomic, strong) id<MTLTexture> resolveTexture;
@property(nonatomic) NSUInteger resolveLevel;
@property(nonatomic) NSUInteger resolveSlice;
@property(nonatomic) NSUInteger resolveDepthPlane;

@end

MTL_EXPORT
@interface MTLRenderPassColorAttachmentDescriptor : MTLRenderPassAttachmentDescriptor

@property(nonatomic) MTLClearColor clearColor;

@end

MTL_EXPORT
@interface MTLRenderPassDepthAttachmentDescriptor : MTLRenderPassAttachmentDescriptor

@property(nonatomic) double clearDepth;
@property(nonatomic) MTLMultisampleDepthResolveFilter depthResolveFilter;

@end

MTL_EXPORT
@interface MTLRenderPassStencilAttachmentDescriptor : MTLRenderPassAttachmentDescriptor

@property(nonatomic) MTLMultisampleStencilResolveFilter stencilResolveFilter;
@property(nonatomic) uint32_t clearStencil;

@end

MTL_EXPORT
@interface MTLRenderPassColorAttachmentDescriptorArray : NSObject

- (MTLRenderPassColorAttachmentDescriptor*)objectAtIndexedSubscript: (NSUInteger)attachmentIndex;

-    (void)setObject: (MTLRenderPassColorAttachmentDescriptor*)attachment
  atIndexedSubscript: (NSUInteger)attachmentIndex;

@end

MTL_EXPORT
@interface MTLRenderPassSampleBufferAttachmentDescriptor : NSObject <NSCopying>

@property(nullable, nonatomic, retain) id<MTLCounterSampleBuffer> sampleBuffer;
// MTLCounterDontSample (the default) takes no sample. Where the device cannot tell the stages apart at the edges
// of a pass, the start samples are taken when the pass begins and the end samples when it ends.
@property(nonatomic) NSUInteger startOfVertexSampleIndex;
@property(nonatomic) NSUInteger endOfVertexSampleIndex;
@property(nonatomic) NSUInteger startOfFragmentSampleIndex;
@property(nonatomic) NSUInteger endOfFragmentSampleIndex;

@end

MTL_EXPORT
@interface MTLRenderPassSampleBufferAttachmentDescriptorArray : NSObject

- (MTLRenderPassSampleBufferAttachmentDescriptor*)objectAtIndexedSubscript: (NSUInteger)attachmentIndex;

-    (void)setObject: (nullable MTLRenderPassSampleBufferAttachmentDescriptor*)attachment
  atIndexedSubscript: (NSUInteger)attachmentIndex;

@end

MTL_EXPORT
@interface MTLRenderPassDescriptor : NSObject <NSCopying>
{
@private
	MTLSamplePosition* _samplePositions;
	NSUInteger _samplePositionCount;
}

@property(readonly) MTLRenderPassColorAttachmentDescriptorArray* colorAttachments;
@property(copy, nonatomic) MTLRenderPassDepthAttachmentDescriptor* depthAttachment;
@property(copy, nonatomic) MTLRenderPassStencilAttachmentDescriptor* stencilAttachment;
@property(nullable, nonatomic, strong) id<MTLBuffer> visibilityResultBuffer;
@property(nonatomic) NSUInteger renderTargetArrayLength;
@property(nonatomic) NSUInteger renderTargetWidth;
@property(nonatomic) NSUInteger renderTargetHeight;
@property(nonatomic) NSUInteger imageblockSampleLength;
@property(nonatomic) NSUInteger threadgroupMemoryLength;
@property(nonatomic) NSUInteger tileWidth;
@property(nonatomic) NSUInteger tileHeight;
@property(nonatomic) NSUInteger defaultRasterSampleCount;
@property(nullable, nonatomic, strong) id<MTLRasterizationRateMap> rasterizationRateMap;
@property(readonly) MTLRenderPassSampleBufferAttachmentDescriptorArray* sampleBufferAttachments;

+ (MTLRenderPassDescriptor*)renderPassDescriptor;

- (NSUInteger)getSamplePositions: (nullable MTLSamplePosition*)positions
                           count: (NSUInteger)count NS_REFINED_FOR_SWIFT;

- (void)setSamplePositions: (const MTLSamplePosition*)positions
                     count: (NSUInteger)count NS_REFINED_FOR_SWIFT;

@property(nonatomic) BOOL supportColorAttachmentMapping;
@property(nonatomic) MTLVisibilityResultType visibilityResultType;
@end

@protocol MTLRenderCommandEncoder <MTLCommandEncoder>

- (void)executeCommandsInBuffer: (id<MTLIndirectCommandBuffer>)indirectCommandBuffer withRange: (NSRange)executionRange NS_REFINED_FOR_SWIFT;
- (void)executeCommandsInBuffer: (id<MTLIndirectCommandBuffer>)indirectCommandBuffer
                 indirectBuffer: (id<MTLBuffer>)indirectRangeBuffer
           indirectBufferOffset: (NSUInteger)indirectBufferOffset NS_REFINED_FOR_SWIFT;

// Samples the counters of `sampleBuffer` into `sampleIndex` at this point in the encoder. Taking a sample inside
// the pass is supported where -supportsCounterSampling: says so for the matching sampling point.
- (void)sampleCountersInBuffer: (id<MTLCounterSampleBuffer>)sampleBuffer
                 atSampleIndex: (NSUInteger)sampleIndex
                   withBarrier: (BOOL)barrier;

- (void)setRenderPipelineState: (id<MTLRenderPipelineState>)pipelineState;
- (void)setTriangleFillMode: (MTLTriangleFillMode)fillMode;
- (void)setFrontFacingWinding: (MTLWinding)frontFacingWinding;
- (void)setCullMode: (MTLCullMode)cullMode;
// A fragment passes only if the depth already stored for it lies in the bounds; 0 and 1 let everything pass.
- (void)setDepthTestMinBound: (float)minBound maxBound: (float)maxBound;
- (void)setDepthClipMode: (MTLDepthClipMode)depthClipMode;
- (void)setViewport: (MTLViewport)viewport;
- (void)setViewports: (const MTLViewport*)viewports
               count: (NSUInteger)count NS_REFINED_FOR_SWIFT;
- (void)setScissorRect: (MTLScissorRect)rect;
- (void)setScissorRects: (const MTLScissorRect*)scissorRects
                  count: (NSUInteger)count NS_REFINED_FOR_SWIFT;
- (void)setBlendColorRed: (float)red
                   green: (float)green
                    blue: (float)blue
                   alpha: (float)alpha;
- (void)setStencilReferenceValue: (uint32_t)refValue;
- (void)setStencilFrontReferenceValue: (uint32_t)frontReferenceValue
                   backReferenceValue: (uint32_t)backReferenceValue;
- (void)setColorStoreAction: (MTLStoreAction)storeAction
                    atIndex: (NSUInteger)colorAttachmentIndex;
- (void)setDepthStoreAction: (MTLStoreAction)storeAction;
- (void)setStencilStoreAction: (MTLStoreAction)storeAction;
- (void)setColorStoreActionOptions: (MTLStoreActionOptions)storeActionOptions
                           atIndex: (NSUInteger)colorAttachmentIndex;
- (void)setDepthStoreActionOptions: (MTLStoreActionOptions)storeActionOptions;
- (void)setStencilStoreActionOptions: (MTLStoreActionOptions)storeActionOptions;
- (void)setDepthBias: (float)depthBias
          slopeScale: (float)slopeScale
               clamp: (float)clamp;
- (void)setDepthStencilState: (id<MTLDepthStencilState>)state;
- (void)textureBarrier;
- (void)memoryBarrierWithResources: (const id<MTLResource> __nonnull [__nonnull])resources
                             count: (NSUInteger)count
                       afterStages: (MTLRenderStages)after
                      beforeStages: (MTLRenderStages)before NS_SWIFT_NAME(__memoryBarrier(resources:count:after:before:));

- (void)memoryBarrierWithScope: (MTLBarrierScope)scope
                   afterStages: (MTLRenderStages)after
                  beforeStages: (MTLRenderStages)before;

/* Updates `fence` once the work of the `stages` of the commands encoded so far has finished. */
- (void)updateFence: (id<MTLFence>)fence
        afterStages: (MTLRenderStages)stages;

/* Holds the `stages` of the commands encoded after this call back until the work the fence was updated after in earlier encoders has finished. */
- (void)waitForFence: (id<MTLFence>)fence
        beforeStages: (MTLRenderStages)stages;
- (void)setVisibilityResultMode: (MTLVisibilityResultMode)mode
                          offset: (NSUInteger)offset;

- (void)setVertexBuffer: (id<MTLBuffer>)buffer
                 offset: (NSUInteger)offset
                atIndex: (NSUInteger)index;
- (void)setVertexBuffers: (const id<MTLBuffer> _Nullable [_Nonnull])buffers
                 offsets: (const NSUInteger*)offsets
               withRange: (NSRange)range NS_REFINED_FOR_SWIFT;

- (void)setVertexBufferOffset: (NSUInteger)offset
                      atIndex: (NSUInteger)index;

- (void)setVertexBytes: (const void*)bytes
                length: (NSUInteger)length
               atIndex: (NSUInteger)index;

// The forms with a stride are for buffers whose layout stride is MTLBufferLayoutStrideDynamic; the stride stays
// until it is set again. MTLAttributeStrideStatic leaves it as it is.
- (void)setVertexBuffer: (id<MTLBuffer>)buffer
                 offset: (NSUInteger)offset
        attributeStride: (NSUInteger)stride
                atIndex: (NSUInteger)index;
- (void)setVertexBuffers: (const id<MTLBuffer>*)buffers
                 offsets: (const NSUInteger*)offsets
        attributeStrides: (const NSUInteger*)strides
               withRange: (NSRange)range;
- (void)setVertexBufferOffset: (NSUInteger)offset
              attributeStride: (NSUInteger)stride
                      atIndex: (NSUInteger)index;
- (void)setVertexBytes: (const void*)bytes
                length: (NSUInteger)length
       attributeStride: (NSUInteger)stride
               atIndex: (NSUInteger)index;

// A function table is bound like a buffer, at the buffer index of the function's table argument.
- (void)setVertexVisibleFunctionTable: (id<MTLVisibleFunctionTable>)functionTable
                        atBufferIndex: (NSUInteger)bufferIndex;
- (void)setVertexVisibleFunctionTables: (const id<MTLVisibleFunctionTable>*)functionTables
                       withBufferRange: (NSRange)range;

- (void)setVertexTexture: (id<MTLTexture>)texture
                atIndex: (NSUInteger)index;
- (void)setVertexTextures: (const id<MTLTexture> _Nullable [_Nonnull])textures
                withRange: (NSRange)range NS_REFINED_FOR_SWIFT;

- (void)setVertexSamplerState: (id<MTLSamplerState>)sampler
                      atIndex: (NSUInteger)index;
- (void)setVertexSamplerStates: (const id<MTLSamplerState> _Nullable [_Nonnull])samplers
                      withRange: (NSRange)range NS_REFINED_FOR_SWIFT;
- (void)setVertexSamplerState: (id<MTLSamplerState>)sampler
                   lodMinClamp: (float)lodMinClamp
                   lodMaxClamp: (float)lodMaxClamp
                      atIndex: (NSUInteger)index;
- (void)setVertexSamplerStates: (const id<MTLSamplerState> _Nullable [_Nonnull])samplers
                   lodMinClamps: (const float*)lodMinClamps
                   lodMaxClamps: (const float*)lodMaxClamps
                      withRange: (NSRange)range NS_REFINED_FOR_SWIFT;

- (void)setFragmentBuffer: (id<MTLBuffer>)buffer
                   offset: (NSUInteger)offset
                  atIndex: (NSUInteger)index;
- (void)setFragmentBuffers: (const id<MTLBuffer> _Nullable [_Nonnull])buffers
                   offsets: (const NSUInteger*)offsets
                 withRange: (NSRange)range NS_REFINED_FOR_SWIFT;

- (void)setFragmentBufferOffset: (NSUInteger)offset
                        atIndex: (NSUInteger)index;

- (void)setFragmentBytes: (const void*)bytes
                  length: (NSUInteger)length
                 atIndex: (NSUInteger)index;

- (void)setFragmentVisibleFunctionTable: (id<MTLVisibleFunctionTable>)functionTable
                          atBufferIndex: (NSUInteger)bufferIndex;
- (void)setFragmentVisibleFunctionTables: (const id<MTLVisibleFunctionTable>*)functionTables
                         withBufferRange: (NSRange)range;

- (void)setFragmentTexture: (id<MTLTexture>)texture
                  atIndex: (NSUInteger)index;
- (void)setFragmentTextures: (const id<MTLTexture> _Nullable [_Nonnull])textures
                  withRange: (NSRange)range NS_REFINED_FOR_SWIFT;

- (void)setFragmentSamplerState: (id<MTLSamplerState>)sampler
                        atIndex: (NSUInteger)index;
- (void)setFragmentSamplerStates: (const id<MTLSamplerState> _Nullable [_Nonnull])samplers
                        withRange: (NSRange)range NS_REFINED_FOR_SWIFT;
- (void)setFragmentSamplerState: (id<MTLSamplerState>)sampler
                     lodMinClamp: (float)lodMinClamp
                     lodMaxClamp: (float)lodMaxClamp
                        atIndex: (NSUInteger)index;
- (void)setFragmentSamplerStates: (const id<MTLSamplerState> _Nullable [_Nonnull])samplers
                     lodMinClamps: (const float*)lodMinClamps
                     lodMaxClamps: (const float*)lodMaxClamps
                        withRange: (NSRange)range NS_REFINED_FOR_SWIFT;

- (void)drawPrimitives: (MTLPrimitiveType)primitiveType
           vertexStart: (NSUInteger)vertexStart
           vertexCount: (NSUInteger)vertexCount
         instanceCount: (NSUInteger)instanceCount
          baseInstance: (NSUInteger)baseInstance;

- (void)drawPrimitives: (MTLPrimitiveType)primitiveType
           vertexStart: (NSUInteger)vertexStart
           vertexCount: (NSUInteger)vertexCount
         instanceCount: (NSUInteger)instanceCount;

- (void)drawPrimitives: (MTLPrimitiveType)primitiveType
           vertexStart: (NSUInteger)vertexStart
           vertexCount: (NSUInteger)vertexCount;

- (void)drawIndexedPrimitives: (MTLPrimitiveType)primitiveType
                   indexCount: (NSUInteger)indexCount
                    indexType: (MTLIndexType)indexType
                  indexBuffer: (id<MTLBuffer>)indexBuffer
            indexBufferOffset: (NSUInteger)indexBufferOffset
                instanceCount: (NSUInteger)instanceCount
                   baseVertex: (NSInteger)baseVertex
                 baseInstance: (NSUInteger)baseInstance;

- (void)drawIndexedPrimitives: (MTLPrimitiveType)primitiveType
                   indexCount: (NSUInteger)indexCount
                    indexType: (MTLIndexType)indexType
                  indexBuffer: (id<MTLBuffer>)indexBuffer
            indexBufferOffset: (NSUInteger)indexBufferOffset
                instanceCount: (NSUInteger)instanceCount;

- (void)drawIndexedPrimitives: (MTLPrimitiveType)primitiveType
                   indexCount: (NSUInteger)indexCount
                    indexType: (MTLIndexType)indexType
                  indexBuffer: (id<MTLBuffer>)indexBuffer
            indexBufferOffset: (NSUInteger)indexBufferOffset;

- (void)drawPrimitives: (MTLPrimitiveType)primitiveType
         indirectBuffer: (id<MTLBuffer>)indirectBuffer
   indirectBufferOffset: (NSUInteger)indirectBufferOffset;

- (void)drawIndexedPrimitives: (MTLPrimitiveType)primitiveType
                    indexType: (MTLIndexType)indexType
                  indexBuffer: (id<MTLBuffer>)indexBuffer
            indexBufferOffset: (NSUInteger)indexBufferOffset
               indirectBuffer: (id<MTLBuffer>)indirectBuffer
         indirectBufferOffset: (NSUInteger)indirectBufferOffset;

// The resources the draws that follow use through an argument buffer or a heap. Every resource is resident
// here; the declaration tells the encoder what to order the work by.
- (void)useResource: (id<MTLResource>)resource
              usage: (MTLResourceUsage)usage;
- (void)useResources: (const id<MTLResource> __nonnull [__nonnull])resources
               count: (NSUInteger)count
               usage: (MTLResourceUsage)usage NS_REFINED_FOR_SWIFT;
- (void)useResource: (id<MTLResource>)resource
              usage: (MTLResourceUsage)usage
             stages: (MTLRenderStages)stages;
- (void)useResources: (const id<MTLResource> __nonnull [__nonnull])resources
               count: (NSUInteger)count
               usage: (MTLResourceUsage)usage
              stages: (MTLRenderStages)stages;
- (void)useHeap: (id<MTLHeap>)heap;
- (void)useHeaps: (const id<MTLHeap> __nonnull [__nonnull])heaps
           count: (NSUInteger)count NS_REFINED_FOR_SWIFT;
- (void)useHeap: (id<MTLHeap>)heap
         stages: (MTLRenderStages)stages;
- (void)useHeaps: (const id<MTLHeap> __nonnull [__nonnull])heaps
           count: (NSUInteger)count
          stages: (MTLRenderStages)stages;

- (void)setMeshBuffer: (id<MTLBuffer> _Nullable)a0 offset: (NSUInteger)a1 atIndex: (NSUInteger)a2;
- (void)setMeshBufferOffset: (NSUInteger)a0 atIndex: (NSUInteger)a1;
- (void)setMeshBuffers: (id<MTLBuffer>  _Nullable const * _Nonnull)a0 offsets: (const NSUInteger * _Nonnull)a1 withRange: (NSRange)a2;
- (void)setMeshBytes: (const void * _Nonnull)a0 length: (NSUInteger)a1 atIndex: (NSUInteger)a2;
- (void)setMeshSamplerState: (id<MTLSamplerState> _Nullable)a0 atIndex: (NSUInteger)a1;
- (void)setMeshSamplerState: (id<MTLSamplerState> _Nullable)a0 lodMinClamp: (float)a1 lodMaxClamp: (float)a2 atIndex: (NSUInteger)a3;
- (void)setMeshSamplerStates: (id<MTLSamplerState>  _Nullable const * _Nonnull)a0 lodMinClamps: (const float * _Nonnull)a1 lodMaxClamps: (const float * _Nonnull)a2 withRange: (NSRange)a3;
- (void)setMeshSamplerStates: (id<MTLSamplerState>  _Nullable const * _Nonnull)a0 withRange: (NSRange)a1;
- (void)setMeshTexture: (id<MTLTexture> _Nullable)a0 atIndex: (NSUInteger)a1;
- (void)setMeshTextures: (id<MTLTexture>  _Nullable const * _Nonnull)a0 withRange: (NSRange)a1;
- (void)setObjectBuffer: (id<MTLBuffer> _Nullable)a0 offset: (NSUInteger)a1 atIndex: (NSUInteger)a2;
- (void)setObjectBufferOffset: (NSUInteger)a0 atIndex: (NSUInteger)a1;
- (void)setObjectBuffers: (id<MTLBuffer>  _Nullable const * _Nonnull)a0 offsets: (const NSUInteger * _Nonnull)a1 withRange: (NSRange)a2;
- (void)setObjectBytes: (const void * _Nonnull)a0 length: (NSUInteger)a1 atIndex: (NSUInteger)a2;
- (void)setObjectSamplerState: (id<MTLSamplerState> _Nullable)a0 atIndex: (NSUInteger)a1;
- (void)setObjectSamplerState: (id<MTLSamplerState> _Nullable)a0 lodMinClamp: (float)a1 lodMaxClamp: (float)a2 atIndex: (NSUInteger)a3;
- (void)setObjectSamplerStates: (id<MTLSamplerState>  _Nullable const * _Nonnull)a0 lodMinClamps: (const float * _Nonnull)a1 lodMaxClamps: (const float * _Nonnull)a2 withRange: (NSRange)a3;
- (void)setObjectSamplerStates: (id<MTLSamplerState>  _Nullable const * _Nonnull)a0 withRange: (NSRange)a1;
- (void)setObjectTexture: (id<MTLTexture> _Nullable)a0 atIndex: (NSUInteger)a1;
- (void)setObjectTextures: (id<MTLTexture>  _Nullable const * _Nonnull)a0 withRange: (NSRange)a1;
- (void)setObjectThreadgroupMemoryLength: (NSUInteger)a0 atIndex: (NSUInteger)a1;
- (void)setTileBuffer: (id<MTLBuffer> _Nullable)a0 offset: (NSUInteger)a1 atIndex: (NSUInteger)a2;
- (void)setTileBufferOffset: (NSUInteger)a0 atIndex: (NSUInteger)a1;
- (void)setTileBuffers: (id<MTLBuffer>  _Nullable const * _Nonnull)a0 offsets: (const NSUInteger * _Nonnull)a1 withRange: (NSRange)a2;
- (void)setTileBytes: (const void * _Nonnull)a0 length: (NSUInteger)a1 atIndex: (NSUInteger)a2;
- (void)setTileSamplerState: (id<MTLSamplerState> _Nullable)a0 atIndex: (NSUInteger)a1;
- (void)setTileSamplerState: (id<MTLSamplerState> _Nullable)a0 lodMinClamp: (float)a1 lodMaxClamp: (float)a2 atIndex: (NSUInteger)a3;
- (void)setTileSamplerStates: (id<MTLSamplerState>  _Nullable const * _Nonnull)a0 lodMinClamps: (const float * _Nonnull)a1 lodMaxClamps: (const float * _Nonnull)a2 withRange: (NSRange)a3;
- (void)setTileSamplerStates: (id<MTLSamplerState>  _Nullable const * _Nonnull)a0 withRange: (NSRange)a1;
- (void)setTileTexture: (id<MTLTexture> _Nullable)a0 atIndex: (NSUInteger)a1;
- (void)setTileTextures: (id<MTLTexture>  _Nullable const * _Nonnull)a0 withRange: (NSRange)a1;
- (void)setThreadgroupMemoryLength: (NSUInteger)a0 offset: (NSUInteger)a1 atIndex: (NSUInteger)a2;
- (void)setTileAccelerationStructure: (id<MTLAccelerationStructure> _Nullable)a0 atBufferIndex: (NSUInteger)a1;
- (void)setTileIntersectionFunctionTable: (id<MTLIntersectionFunctionTable> _Nullable)a0 atBufferIndex: (NSUInteger)a1;
- (void)setTileIntersectionFunctionTables: (id<MTLIntersectionFunctionTable>  _Nullable const * _Nonnull)a0 withBufferRange: (NSRange)a1;
- (void)setTileVisibleFunctionTable: (id<MTLVisibleFunctionTable> _Nullable)a0 atBufferIndex: (NSUInteger)a1;
- (void)setTileVisibleFunctionTables: (id<MTLVisibleFunctionTable>  _Nullable const * _Nonnull)a0 withBufferRange: (NSRange)a1;
- (void)setVertexAccelerationStructure: (id<MTLAccelerationStructure> _Nullable)a0 atBufferIndex: (NSUInteger)a1;
- (void)setVertexIntersectionFunctionTable: (id<MTLIntersectionFunctionTable> _Nullable)a0 atBufferIndex: (NSUInteger)a1;
- (void)setVertexIntersectionFunctionTables: (id<MTLIntersectionFunctionTable>  _Nullable const * _Nonnull)a0 withBufferRange: (NSRange)a1;
- (void)setFragmentAccelerationStructure: (id<MTLAccelerationStructure> _Nullable)a0 atBufferIndex: (NSUInteger)a1;
- (void)setFragmentIntersectionFunctionTable: (id<MTLIntersectionFunctionTable> _Nullable)a0 atBufferIndex: (NSUInteger)a1;
- (void)setFragmentIntersectionFunctionTables: (id<MTLIntersectionFunctionTable>  _Nullable const * _Nonnull)a0 withBufferRange: (NSRange)a1;
- (void)setTessellationFactorBuffer: (id<MTLBuffer> _Nullable)a0 offset: (NSUInteger)a1 instanceStride: (NSUInteger)a2;
- (void)setTessellationFactorScale: (float)a0;
- (void)drawPatches: (NSUInteger)a0 patchStart: (NSUInteger)a1 patchCount: (NSUInteger)a2 patchIndexBuffer: (id<MTLBuffer> _Nullable)a3 patchIndexBufferOffset: (NSUInteger)a4 instanceCount: (NSUInteger)a5 baseInstance: (NSUInteger)a6;
- (void)drawPatches: (NSUInteger)a0 patchIndexBuffer: (id<MTLBuffer> _Nullable)a1 patchIndexBufferOffset: (NSUInteger)a2 indirectBuffer: (id<MTLBuffer> _Nonnull)a3 indirectBufferOffset: (NSUInteger)a4;
- (void)drawIndexedPatches: (NSUInteger)a0 patchStart: (NSUInteger)a1 patchCount: (NSUInteger)a2 patchIndexBuffer: (id<MTLBuffer> _Nullable)a3 patchIndexBufferOffset: (NSUInteger)a4 controlPointIndexBuffer: (id<MTLBuffer> _Nonnull)a5 controlPointIndexBufferOffset: (NSUInteger)a6 instanceCount: (NSUInteger)a7 baseInstance: (NSUInteger)a8;
- (void)drawIndexedPatches: (NSUInteger)a0 patchIndexBuffer: (id<MTLBuffer> _Nullable)a1 patchIndexBufferOffset: (NSUInteger)a2 controlPointIndexBuffer: (id<MTLBuffer> _Nonnull)a3 controlPointIndexBufferOffset: (NSUInteger)a4 indirectBuffer: (id<MTLBuffer> _Nonnull)a5 indirectBufferOffset: (NSUInteger)a6;
- (void)drawMeshThreadgroups: (MTLSize)a0 threadsPerObjectThreadgroup: (MTLSize)a1 threadsPerMeshThreadgroup: (MTLSize)a2;
- (void)drawMeshThreadgroupsWithIndirectBuffer: (id<MTLBuffer> _Nonnull)a0 indirectBufferOffset: (NSUInteger)a1 threadsPerObjectThreadgroup: (MTLSize)a2 threadsPerMeshThreadgroup: (MTLSize)a3;
- (void)drawMeshThreads: (MTLSize)a0 threadsPerObjectThreadgroup: (MTLSize)a1 threadsPerMeshThreadgroup: (MTLSize)a2;
- (void)dispatchThreadsPerTile: (MTLSize)a0;
- (NSUInteger)tileWidth;
- (NSUInteger)tileHeight;
- (void)setVertexAmplificationCount: (NSUInteger)a0 viewMappings: (const MTLVertexAmplificationViewMapping * _Nullable)a1;
- (void)setColorAttachmentMap: (MTLLogicalToPhysicalColorAttachmentMap * _Nullable)a0;
@end

METAL_DECLARATIONS_END

#endif // _METAL_MTLRENDERCOMMANDENCODER_H_
