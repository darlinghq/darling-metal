// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLIndirectCommandBufferInternal.h>

#if __LP64__

#import <Metal/MTLBuffer.h>
#import <Metal/MTLComputePipeline.h>
#import <Metal/MTLRenderPipeline.h>

#include <algorithm>
#include <vector>

// the number of buffer argument table entries Metal has for a stage
static const NSUInteger MTLIndirectBufferSlots = 31;

namespace {

struct BufferBinding {
	id<MTLBuffer> buffer;
	NSUInteger offset;
	bool set;
	// the stride the command sets for a dynamic vertex layout; MTLAttributeStrideStatic for none
	NSUInteger stride;
};

void setBinding(BufferBinding* bindings, id<MTLBuffer> buffer, NSUInteger offset, NSUInteger index)
{
	if (index >= MTLIndirectBufferSlots) {
		[NSException raise: NSInvalidArgumentException format: @"Metal: buffer index %lu is out of range", (unsigned long)index];
	}
	[buffer retain];
	[bindings[index].buffer release];
	bindings[index] = BufferBinding { buffer, offset, true, MTLAttributeStrideStatic };
}

void clearBindings(BufferBinding* bindings)
{
	for (NSUInteger i = 0; i < MTLIndirectBufferSlots; ++i) {
		[bindings[i].buffer release];
		bindings[i] = BufferBinding {};
	}
}

void copyBindings(BufferBinding* to, const BufferBinding* from)
{
	for (NSUInteger i = 0; i < MTLIndirectBufferSlots; ++i) {
		[from[i].buffer retain];
		[to[i].buffer release];
		to[i] = from[i];
	}
}

}

@interface MTLIndirectRenderCommandInternal : NSObject <MTLIndirectRenderCommand>
{
@public
	MTLIndirectCommandBufferInternal* _owner; // not retained: it owns its commands
	id<MTLRenderPipelineState> _pipeline;
	BufferBinding _vertex[MTLIndirectBufferSlots];
	BufferBinding _fragment[MTLIndirectBufferSlots];
	enum { DrawNone, Draw, DrawIndexed } _draw;
	MTLPrimitiveType _primitiveType;
	NSUInteger _vertexStart, _count, _instanceCount, _baseInstance;
	MTLIndexType _indexType;
	id<MTLBuffer> _indexBuffer;
	NSUInteger _indexBufferOffset;
	NSInteger _baseVertex;
}
@end

@interface MTLIndirectComputeCommandInternal : NSObject <MTLIndirectComputeCommand>
{
@public
	MTLIndirectCommandBufferInternal* _owner; // not retained: it owns its commands
	id<MTLComputePipelineState> _pipeline;
	BufferBinding _buffers[MTLIndirectBufferSlots];
	NSUInteger _threadgroupMemory[MTLIndirectBufferSlots];
	bool _hasStageInRegion;
	MTLRegion _stageInRegion;
	enum { DispatchNone, DispatchThreadgroups, DispatchThreads } _dispatch;
	MTLSize _grid, _threadsPerThreadgroup;
	bool _barrier;
}
@end

@interface MTLIndirectCommandBufferInternal ()
- (void)requireCommandType: (MTLIndirectCommandType)type;
@property(readonly) BOOL inheritPipelineState;
@property(readonly) BOOL inheritBuffers;
@property(readonly) BOOL supportDynamicAttributeStride;
@end

@implementation MTLIndirectRenderCommandInternal

- (void)dealloc
{
	[self reset];
	[super dealloc];
}

- (void)reset
{
	[_pipeline release];
	_pipeline = nil;
	clearBindings(_vertex);
	clearBindings(_fragment);
	[_indexBuffer release];
	_indexBuffer = nil;
	_draw = DrawNone;
}

- (void)setRenderPipelineState: (id<MTLRenderPipelineState>)pipelineState
{
	if (_owner.inheritPipelineState) {
		[NSException raise: NSInvalidArgumentException format: @"MTLIndirectRenderCommand: the pipeline state is inherited"];
	}
	[pipelineState retain];
	[_pipeline release];
	_pipeline = pipelineState;
}

- (void)setBuffer: (id<MTLBuffer>)buffer offset: (NSUInteger)offset atIndex: (NSUInteger)index into: (BufferBinding*)bindings
{
	if (_owner.inheritBuffers) {
		[NSException raise: NSInvalidArgumentException format: @"MTLIndirectRenderCommand: buffers are inherited"];
	}
	setBinding(bindings, buffer, offset, index);
}

- (void)setVertexBuffer: (id<MTLBuffer>)buffer offset: (NSUInteger)offset atIndex: (NSUInteger)index
{
	[self setBuffer: buffer offset: offset atIndex: index into: _vertex];
}

- (void)setVertexBuffer: (id<MTLBuffer>)buffer
                 offset: (NSUInteger)offset
        attributeStride: (NSUInteger)stride
                atIndex: (NSUInteger)index
{
	if (!_owner.supportDynamicAttributeStride) {
		[NSException raise: NSInvalidArgumentException format: @"MTLIndirectRenderCommand: the buffer does not support dynamic attribute strides"];
	}
	[self setBuffer: buffer offset: offset atIndex: index into: _vertex];
	_vertex[index].stride = stride;
}

- (void)setFragmentBuffer: (id<MTLBuffer>)buffer offset: (NSUInteger)offset atIndex: (NSUInteger)index
{
	[self setBuffer: buffer offset: offset atIndex: index into: _fragment];
}

- (void)drawPrimitives: (MTLPrimitiveType)primitiveType
           vertexStart: (NSUInteger)vertexStart
           vertexCount: (NSUInteger)vertexCount
         instanceCount: (NSUInteger)instanceCount
          baseInstance: (NSUInteger)baseInstance
{
	[_owner requireCommandType: MTLIndirectCommandTypeDraw];
	_draw = Draw;
	_primitiveType = primitiveType;
	_vertexStart = vertexStart;
	_count = vertexCount;
	_instanceCount = instanceCount;
	_baseInstance = baseInstance;
}

- (void)drawIndexedPrimitives: (MTLPrimitiveType)primitiveType
                   indexCount: (NSUInteger)indexCount
                    indexType: (MTLIndexType)indexType
                  indexBuffer: (id<MTLBuffer>)indexBuffer
            indexBufferOffset: (NSUInteger)indexBufferOffset
                instanceCount: (NSUInteger)instanceCount
                   baseVertex: (NSInteger)baseVertex
                 baseInstance: (NSUInteger)baseInstance
{
	[_owner requireCommandType: MTLIndirectCommandTypeDrawIndexed];
	_draw = DrawIndexed;
	_primitiveType = primitiveType;
	_count = indexCount;
	_indexType = indexType;
	[indexBuffer retain];
	[_indexBuffer release];
	_indexBuffer = indexBuffer;
	_indexBufferOffset = indexBufferOffset;
	_instanceCount = instanceCount;
	_baseVertex = baseVertex;
	_baseInstance = baseInstance;
}

- (void)copyFrom: (MTLIndirectRenderCommandInternal*)other
{
	[other->_pipeline retain];
	[_pipeline release];
	_pipeline = other->_pipeline;
	copyBindings(_vertex, other->_vertex);
	copyBindings(_fragment, other->_fragment);
	[other->_indexBuffer retain];
	[_indexBuffer release];
	_indexBuffer = other->_indexBuffer;
	_draw = other->_draw;
	_primitiveType = other->_primitiveType;
	_vertexStart = other->_vertexStart;
	_count = other->_count;
	_instanceCount = other->_instanceCount;
	_baseInstance = other->_baseInstance;
	_indexType = other->_indexType;
	_indexBufferOffset = other->_indexBufferOffset;
	_baseVertex = other->_baseVertex;
}

- (void)executeWithEncoder: (id<MTLRenderCommandEncoder>)encoder
{
	if (_draw == DrawNone) {
		return;
	}
	if (_pipeline != nil) {
		[encoder setRenderPipelineState: _pipeline];
	}
	for (NSUInteger i = 0; i < MTLIndirectBufferSlots; ++i) {
		if (_vertex[i].set) {
			[encoder setVertexBuffer: _vertex[i].buffer offset: _vertex[i].offset attributeStride: _vertex[i].stride atIndex: i];
		}
		if (_fragment[i].set) {
			[encoder setFragmentBuffer: _fragment[i].buffer offset: _fragment[i].offset atIndex: i];
		}
	}
	if (_draw == Draw) {
		[encoder drawPrimitives: _primitiveType vertexStart: _vertexStart vertexCount: _count
		          instanceCount: _instanceCount baseInstance: _baseInstance];
	} else {
		[encoder drawIndexedPrimitives: _primitiveType indexCount: _count indexType: _indexType indexBuffer: _indexBuffer
		             indexBufferOffset: _indexBufferOffset instanceCount: _instanceCount baseVertex: _baseVertex
		                  baseInstance: _baseInstance];
	}
}

@end

@implementation MTLIndirectComputeCommandInternal

- (void)dealloc
{
	[self reset];
	[super dealloc];
}

- (void)reset
{
	[_pipeline release];
	_pipeline = nil;
	clearBindings(_buffers);
	std::fill(_threadgroupMemory, _threadgroupMemory + MTLIndirectBufferSlots, 0);
	_hasStageInRegion = false;
	_dispatch = DispatchNone;
	_barrier = false;
}

- (void)setComputePipelineState: (id<MTLComputePipelineState>)pipelineState
{
	if (_owner.inheritPipelineState) {
		[NSException raise: NSInvalidArgumentException format: @"MTLIndirectComputeCommand: the pipeline state is inherited"];
	}
	[pipelineState retain];
	[_pipeline release];
	_pipeline = pipelineState;
}

- (void)setKernelBuffer: (id<MTLBuffer>)buffer offset: (NSUInteger)offset atIndex: (NSUInteger)index
{
	if (_owner.inheritBuffers) {
		[NSException raise: NSInvalidArgumentException format: @"MTLIndirectComputeCommand: buffers are inherited"];
	}
	setBinding(_buffers, buffer, offset, index);
}

- (void)concurrentDispatchThreadgroups: (MTLSize)threadgroupsPerGrid threadsPerThreadgroup: (MTLSize)threadsPerThreadgroup
{
	[_owner requireCommandType: MTLIndirectCommandTypeConcurrentDispatch];
	_dispatch = DispatchThreadgroups;
	_grid = threadgroupsPerGrid;
	_threadsPerThreadgroup = threadsPerThreadgroup;
}

- (void)concurrentDispatchThreads: (MTLSize)threadsPerGrid threadsPerThreadgroup: (MTLSize)threadsPerThreadgroup
{
	[_owner requireCommandType: MTLIndirectCommandTypeConcurrentDispatchThreads];
	_dispatch = DispatchThreads;
	_grid = threadsPerGrid;
	_threadsPerThreadgroup = threadsPerThreadgroup;
}

- (void)setThreadgroupMemoryLength: (NSUInteger)length atIndex: (NSUInteger)index
{
	if (index >= MTLIndirectBufferSlots) {
		[NSException raise: NSInvalidArgumentException format: @"Metal: threadgroup memory index %lu is out of range", (unsigned long)index];
	}
	_threadgroupMemory[index] = length;
}

- (void)setStageInRegion: (MTLRegion)region
{
	_hasStageInRegion = true;
	_stageInRegion = region;
}

- (void)setBarrier
{
	_barrier = true;
}

- (void)clearBarrier
{
	_barrier = false;
}

- (void)copyFrom: (MTLIndirectComputeCommandInternal*)other
{
	[other->_pipeline retain];
	[_pipeline release];
	_pipeline = other->_pipeline;
	copyBindings(_buffers, other->_buffers);
	std::copy(other->_threadgroupMemory, other->_threadgroupMemory + MTLIndirectBufferSlots, _threadgroupMemory);
	_hasStageInRegion = other->_hasStageInRegion;
	_stageInRegion = other->_stageInRegion;
	_dispatch = other->_dispatch;
	_grid = other->_grid;
	_threadsPerThreadgroup = other->_threadsPerThreadgroup;
	_barrier = other->_barrier;
}

- (void)executeWithEncoder: (id<MTLComputeCommandEncoder>)encoder
{
	if (_dispatch == DispatchNone) {
		return;
	}
	if (_barrier) {
		[encoder memoryBarrierWithScope: MTLBarrierScopeBuffers | MTLBarrierScopeTextures];
	}
	if (_pipeline != nil) {
		[encoder setComputePipelineState: _pipeline];
	}
	for (NSUInteger i = 0; i < MTLIndirectBufferSlots; ++i) {
		if (_buffers[i].set) {
			[encoder setBuffer: _buffers[i].buffer offset: _buffers[i].offset atIndex: i];
		}
		if (_threadgroupMemory[i]) {
			[encoder setThreadgroupMemoryLength: _threadgroupMemory[i] atIndex: i];
		}
	}
	if (_hasStageInRegion) {
		[encoder setStageInRegion: _stageInRegion];
	}
	if (_dispatch == DispatchThreadgroups) {
		[encoder dispatchThreadgroups: _grid threadsPerThreadgroup: _threadsPerThreadgroup];
	} else {
		[encoder dispatchThreads: _grid threadsPerThreadgroup: _threadsPerThreadgroup];
	}
}

@end

@implementation MTLIndirectRenderCommandInternal (IndirectRenderExtras)

- (void)setBarrier
{
	// the commands of an indirect buffer are replayed in order, each after the one before
}

- (void)clearBarrier
{
	// see -setBarrier
}

- (void)drawPatches: (NSUInteger)a0 patchStart: (NSUInteger)a1 patchCount: (NSUInteger)a2 patchIndexBuffer: (id<MTLBuffer> _Nullable)a3 patchIndexBufferOffset: (NSUInteger)a4 instanceCount: (NSUInteger)a5 baseInstance: (NSUInteger)a6 tessellationFactorBuffer: (id<MTLBuffer> _Nonnull)a7 tessellationFactorBufferOffset: (NSUInteger)a8 tessellationFactorBufferInstanceStride: (NSUInteger)a9
{
	[NSException raise: NSInvalidArgumentException format: @"Metal: tessellation commands in indirect command buffers are not supported"];
}

- (void)drawIndexedPatches: (NSUInteger)a0 patchStart: (NSUInteger)a1 patchCount: (NSUInteger)a2 patchIndexBuffer: (id<MTLBuffer> _Nullable)a3 patchIndexBufferOffset: (NSUInteger)a4 controlPointIndexBuffer: (id<MTLBuffer> _Nonnull)a5 controlPointIndexBufferOffset: (NSUInteger)a6 instanceCount: (NSUInteger)a7 baseInstance: (NSUInteger)a8 tessellationFactorBuffer: (id<MTLBuffer> _Nonnull)a9 tessellationFactorBufferOffset: (NSUInteger)a10 tessellationFactorBufferInstanceStride: (NSUInteger)a11
{
	[NSException raise: NSInvalidArgumentException format: @"Metal: tessellation commands in indirect command buffers are not supported"];
}

- (void)drawMeshThreadgroups: (MTLSize)a0 threadsPerObjectThreadgroup: (MTLSize)a1 threadsPerMeshThreadgroup: (MTLSize)a2
{
	[NSException raise: NSInvalidArgumentException format: @"Metal: the device does not support mesh shaders"];
}

- (void)drawMeshThreads: (MTLSize)a0 threadsPerObjectThreadgroup: (MTLSize)a1 threadsPerMeshThreadgroup: (MTLSize)a2
{
	[NSException raise: NSInvalidArgumentException format: @"Metal: the device does not support mesh shaders"];
}

- (void)setMeshBuffer: (id<MTLBuffer> _Nonnull)a0 offset: (NSUInteger)a1 atIndex: (NSUInteger)a2
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setObjectBuffer: (id<MTLBuffer> _Nonnull)a0 offset: (NSUInteger)a1 atIndex: (NSUInteger)a2
{
	// binds a resource of a stage that no pipeline on this device has
}

- (void)setObjectThreadgroupMemoryLength: (NSUInteger)a0 atIndex: (NSUInteger)a1
{
	// binds a resource of a stage that no pipeline on this device has
}

@end

@implementation MTLIndirectComputeCommandInternal (IndirectComputeExtras)

- (void)setKernelBuffer: (id<MTLBuffer> _Nonnull)a0 offset: (NSUInteger)a1 attributeStride: (NSUInteger)a2 atIndex: (NSUInteger)a3
{
	[self setKernelBuffer: a0 offset: a1 atIndex: a3];
}

- (void)setImageblockWidth: (NSUInteger)a0 height: (NSUInteger)a1
{
	// sizes imageblock memory, which no kernel here can use
}

@end

@implementation MTLIndirectCommandBufferInternal
{
	id<MTLDevice> _device;
	NSString* _label;
	MTLResourceOptions _resourceOptions;
	MTLIndirectCommandType _commandTypes;
	BOOL _inheritPipelineState;
	BOOL _inheritBuffers;
	BOOL _supportDynamicAttributeStride;
	// each command is made when first asked for, and lives as long as the buffer; several threads may encode at once
	std::vector<id> _commands;
}

@synthesize device = _device;
@synthesize label = _label;
@synthesize resourceOptions = _resourceOptions;
@synthesize inheritPipelineState = _inheritPipelineState;
@synthesize inheritBuffers = _inheritBuffers;
@synthesize supportDynamicAttributeStride = _supportDynamicAttributeStride;

- (instancetype)initWithDescriptor: (MTLIndirectCommandBufferDescriptor*)descriptor
                   maxCommandCount: (NSUInteger)maxCount
                           options: (MTLResourceOptions)options
                            device: (id<MTLDevice>)device
{
	self = [super init];
	if (self == nil) {
		return nil;
	}

	const NSUInteger render = MTLIndirectCommandTypeDraw | MTLIndirectCommandTypeDrawIndexed;
	const NSUInteger compute = MTLIndirectCommandTypeConcurrentDispatch | MTLIndirectCommandTypeConcurrentDispatchThreads;
	const NSUInteger types = descriptor.commandTypes;
	// a buffer holds render commands or compute commands, not both
	if (maxCount == 0 || types == 0 || (types & ~(render | compute)) != 0 || ((types & render) != 0 && (types & compute) != 0)) {
		[self release];
		return nil;
	}

	_device = [device retain];
	_resourceOptions = options;
	_commandTypes = descriptor.commandTypes;
	_inheritPipelineState = descriptor.inheritPipelineState;
	_inheritBuffers = descriptor.inheritBuffers;
	_supportDynamicAttributeStride = descriptor.supportDynamicAttributeStride;
	_commands.resize(maxCount);
	return self;
}

- (void)dealloc
{
	for (id command: _commands) {
		[command release];
	}
	[_device release];
	[_label release];
	[super dealloc];
}

- (NSUInteger)size
{
	return _commands.size();
}

- (BOOL)isRender
{
	return (_commandTypes & (MTLIndirectCommandTypeDraw | MTLIndirectCommandTypeDrawIndexed)) != 0;
}

- (void)requireCommandType: (MTLIndirectCommandType)type
{
	if ((_commandTypes & type) == 0) {
		[NSException raise: NSInvalidArgumentException
		            format: @"MTLIndirectCommandBuffer: command type %lu was not in the descriptor's commandTypes", (unsigned long)type];
	}
}

- (void)checkRange: (NSRange)range
{
	if (range.location > _commands.size() || range.length > _commands.size() - range.location) {
		[NSException raise: NSInvalidArgumentException
		            format: @"MTLIndirectCommandBuffer: range %@ is outside the %lu commands",
		                    NSStringFromRange(range), (unsigned long)_commands.size()];
	}
}

- (id)commandAtIndex: (NSUInteger)index class: (Class)commandClass
{
	[self checkRange: NSMakeRange(index, 1)];
	@synchronized(self) {
		if (_commands[index] == nil) {
			id command = [[commandClass alloc] init];
			if (commandClass == [MTLIndirectRenderCommandInternal class]) {
				((MTLIndirectRenderCommandInternal*)command)->_owner = self;
			} else {
				((MTLIndirectComputeCommandInternal*)command)->_owner = self;
			}
			_commands[index] = command;
		}
		return _commands[index];
	}
}

- (id<MTLIndirectRenderCommand>)indirectRenderCommandAtIndex: (NSUInteger)index
{
	if (![self isRender]) {
		[NSException raise: NSInvalidArgumentException format: @"MTLIndirectCommandBuffer: it holds compute commands"];
	}
	return [self commandAtIndex: index class: [MTLIndirectRenderCommandInternal class]];
}

- (id<MTLIndirectComputeCommand>)indirectComputeCommandAtIndex: (NSUInteger)index
{
	if ([self isRender]) {
		[NSException raise: NSInvalidArgumentException format: @"MTLIndirectCommandBuffer: it holds render commands"];
	}
	return [self commandAtIndex: index class: [MTLIndirectComputeCommandInternal class]];
}

- (void)resetWithRange: (NSRange)range
{
	[self checkRange: range];
	for (NSUInteger i = range.location; i < NSMaxRange(range); ++i) {
		[_commands[i] reset];
	}
}

- (void)executeRange: (NSRange)range withRenderEncoder: (id<MTLRenderCommandEncoder>)encoder
{
	[self checkRange: range];
	if (![self isRender]) {
		[NSException raise: NSInvalidArgumentException format: @"MTLIndirectCommandBuffer: it holds compute commands"];
	}
	for (NSUInteger i = range.location; i < NSMaxRange(range); ++i) {
		[(MTLIndirectRenderCommandInternal*)_commands[i] executeWithEncoder: encoder];
	}
}

- (void)executeRange: (NSRange)range withComputeEncoder: (id<MTLComputeCommandEncoder>)encoder
{
	[self checkRange: range];
	if ([self isRender]) {
		[NSException raise: NSInvalidArgumentException format: @"MTLIndirectCommandBuffer: it holds render commands"];
	}
	for (NSUInteger i = range.location; i < NSMaxRange(range); ++i) {
		[(MTLIndirectComputeCommandInternal*)_commands[i] executeWithEncoder: encoder];
	}
}

- (void)copyRange: (NSRange)range to: (MTLIndirectCommandBufferInternal*)destination atIndex: (NSUInteger)index
{
	[self checkRange: range];
	[destination checkRange: NSMakeRange(index, range.length)];
	if ([self isRender] != [destination isRender]) {
		[NSException raise: NSInvalidArgumentException format: @"MTLIndirectCommandBuffer: render and compute commands cannot be copied into each other"];
	}

	// through a snapshot, so that overlapping ranges of one buffer copy what was there
	std::vector<id> source;
	for (NSUInteger i = range.location; i < NSMaxRange(range); ++i) {
		id command = _commands[i];
		id copy = nil;
		if (command != nil) {
			copy = [[[command class] alloc] init];
			[copy copyFrom: command];
		}
		source.push_back(copy);
	}
	for (NSUInteger i = 0; i < range.length; ++i) {
		if (source[i] == nil) {
			[destination->_commands[index + i] reset];
			continue;
		}
		id command = [destination commandAtIndex: index + i class: [source[i] class]];
		[command copyFrom: source[i]];
		[source[i] release];
	}
}

// MTLResource

- (MTLCPUCacheMode)cpuCacheMode
{
	return static_cast<MTLCPUCacheMode>((_resourceOptions >> MTLResourceCPUCacheModeShift) & 0x0f);
}

- (MTLStorageMode)storageMode
{
	return static_cast<MTLStorageMode>((_resourceOptions >> MTLResourceStorageModeShift) & 0x0f);
}

- (MTLHazardTrackingMode)hazardTrackingMode
{
	return static_cast<MTLHazardTrackingMode>((_resourceOptions >> MTLResourceHazardTrackingModeShift) & 0x0f);
}

// as for buffers: never purgeable
- (MTLPurgeableState)setPurgeableState: (MTLPurgeableState)state
{
	return MTLPurgeableStateNonVolatile;
}

- (id<MTLHeap>)heap
{
	return nil;
}

- (NSUInteger)heapOffset
{
	return 0;
}

- (NSUInteger)allocatedSize
{
	return _commands.size() * sizeof(id);
}

- (void)makeAliasable
{
}

- (BOOL)isAliasable
{
	return NO;
}

@end

#endif // __LP64__

