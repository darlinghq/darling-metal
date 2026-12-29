// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef _METAL_MTLARGUMENTENCODER_H_
#define _METAL_MTLARGUMENTENCODER_H_

#import <Foundation/Foundation.h>
#import <Metal/MTLAPITypes.h>

#import <Metal/MTLDefines.h>

METAL_DECLARATIONS_BEGIN

@protocol MTLAccelerationStructure;
@protocol MTLDepthStencilState;
@protocol MTLIntersectionFunctionTable;
@protocol MTLVisibleFunctionTable;

// the stride of a buffer whose layout has a stride of its own
static const NSUInteger MTLAttributeStrideStatic = NSUIntegerMax;

@protocol MTLDevice;
@protocol MTLBuffer;
@protocol MTLTexture;
@protocol MTLSamplerState;
@protocol MTLRenderPipelineState;
@protocol MTLComputePipelineState;
@protocol MTLIndirectCommandBuffer;

/**
 * Writes resources into an argument buffer at the layout a function's argument buffer has. Encoders come from
 * -[MTLFunction newArgumentEncoderWithBufferIndex:] of functions compiled from source.
 */
@protocol MTLArgumentEncoder <NSObject>

@property(readonly) id<MTLDevice> device;
@property(nullable, copy, atomic) NSString* label;
@property(readonly) NSUInteger encodedLength;
@property(readonly) NSUInteger alignment;

- (void)setArgumentBuffer: (nullable id<MTLBuffer>)argumentBuffer offset: (NSUInteger)offset;
- (void)setArgumentBuffer: (nullable id<MTLBuffer>)argumentBuffer startOffset: (NSUInteger)startOffset arrayElement: (NSUInteger)arrayElement;
- (void)setBuffer: (nullable id<MTLBuffer>)buffer offset: (NSUInteger)offset atIndex: (NSUInteger)index;
- (void)setBuffers: (const id<MTLBuffer> _Nullable[_Nonnull])buffers offsets: (const NSUInteger[_Nonnull])offsets withRange: (NSRange)range NS_REFINED_FOR_SWIFT;
- (void)setTexture: (nullable id<MTLTexture>)texture atIndex: (NSUInteger)index;
- (void)setTextures: (const id<MTLTexture> _Nullable[_Nonnull])textures withRange: (NSRange)range NS_REFINED_FOR_SWIFT;
- (void)setSamplerState: (nullable id<MTLSamplerState>)sampler atIndex: (NSUInteger)index;
- (void)setSamplerStates: (const id<MTLSamplerState> _Nullable[_Nonnull])samplers withRange: (NSRange)range NS_REFINED_FOR_SWIFT;
- (void*)constantDataAtIndex: (NSUInteger)index;
- (void)setRenderPipelineState: (nullable id<MTLRenderPipelineState>)pipeline atIndex: (NSUInteger)index;
- (void)setRenderPipelineStates: (const id<MTLRenderPipelineState> _Nullable[_Nonnull])pipelines withRange: (NSRange)range NS_REFINED_FOR_SWIFT;
- (void)setComputePipelineState: (nullable id<MTLComputePipelineState>)pipeline atIndex: (NSUInteger)index;
- (void)setIndirectCommandBuffer: (nullable id<MTLIndirectCommandBuffer>)indirectCommandBuffer atIndex: (NSUInteger)index;
- (void)setIndirectCommandBuffers: (const id<MTLIndirectCommandBuffer> _Nullable[_Nonnull])buffers withRange: (NSRange)range NS_REFINED_FOR_SWIFT;
- (nullable id<MTLArgumentEncoder>)newArgumentEncoderForBufferAtIndex: (NSUInteger)index API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));

- (void)setComputePipelineStates: (id<MTLComputePipelineState>  _Nullable const * _Nonnull)a0 withRange: (NSRange)a1;
- (void)setDepthStencilState: (id<MTLDepthStencilState> _Nullable)a0 atIndex: (NSUInteger)a1;
- (void)setDepthStencilStates: (id<MTLDepthStencilState>  _Nullable const * _Nonnull)a0 withRange: (NSRange)a1;
- (void)setVisibleFunctionTables: (id<MTLVisibleFunctionTable>  _Nullable const * _Nonnull)a0 withRange: (NSRange)a1;
- (void)setVisibleFunctionTable: (id<MTLVisibleFunctionTable> _Nullable)a0 atIndex: (NSUInteger)a1;
- (void)setAccelerationStructure: (id<MTLAccelerationStructure> _Nullable)a0 atIndex: (NSUInteger)a1;
- (void)setIntersectionFunctionTable: (id<MTLIntersectionFunctionTable> _Nullable)a0 atIndex: (NSUInteger)a1;
- (void)setIntersectionFunctionTables: (id<MTLIntersectionFunctionTable>  _Nullable const * _Nonnull)a0 withRange: (NSRange)a1;
@end

METAL_DECLARATIONS_END

#endif // _METAL_MTLARGUMENTENCODER_H_
