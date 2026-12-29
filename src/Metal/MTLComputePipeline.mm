// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLComputePipelineInternal.h>
#import <Metal/MTLPipelineInternal.h>
#import <Metal/MTLLibraryInternal.h>
#import <Metal/MTLTypesInternal.h>
#import <Metal/MTLDevice.h>
#import <Metal/MTLLinkedFunctions.h>
#import <Metal/MTLStageInputOutputDescriptorInternal.h>
#import <Metal/MTLVisibleFunctionTableInternal.h>
#import <Metal/stubs.h>

#include <algorithm>

@implementation MTLComputePipelineDescriptor

#if DARLING_METAL_ENABLED

@synthesize shaderValidation = _shaderValidation;

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_computeFunction = nil;
		_threadGroupSizeIsMultipleOfThreadExecutionWidth = NO;
		_maxTotalThreadsPerThreadgroup = 0;
		_requiredThreadsPerThreadgroup = MTLSizeMake(0, 0, 0);
		_maxCallStackDepth = 1;
		_stageInputDescriptor = [MTLStageInputOutputDescriptor new];
		_buffers = [MTLPipelineBufferDescriptorArray new];
		_supportIndirectCommandBuffers = NO;
		_preloadedLibraries = [NSArray new];
		_linkedFunctions = [MTLLinkedFunctions new];
		_supportAddingBinaryFunctions = NO;
		_binaryArchives = nil;
	}
	return self;
}

- (void)dealloc
{
	[_computeFunction release];
	[_stageInputDescriptor release];
	[_buffers release];
	[_preloadedLibraries release];
	[_linkedFunctions release];
	[_binaryArchives release];
	[_label release];

	[super dealloc];
}

- (id)copyWithZone: (NSZone*)zone
{
	MTLComputePipelineDescriptor* copy = [MTLComputePipelineDescriptor new];

	copy.computeFunction = self.computeFunction;
	copy.threadGroupSizeIsMultipleOfThreadExecutionWidth = self.threadGroupSizeIsMultipleOfThreadExecutionWidth;
	copy.maxTotalThreadsPerThreadgroup = self.maxTotalThreadsPerThreadgroup;
	copy.requiredThreadsPerThreadgroup = self.requiredThreadsPerThreadgroup;
	copy.maxCallStackDepth = self.maxCallStackDepth;
	copy.stageInputDescriptor = self.stageInputDescriptor;
	[copy->_buffers release];
	copy->_buffers = [_buffers copy];
	copy.supportIndirectCommandBuffers = self.supportIndirectCommandBuffers;
	copy.preloadedLibraries = self.preloadedLibraries;
	copy.linkedFunctions = self.linkedFunctions;
	copy.supportAddingBinaryFunctions = self.supportAddingBinaryFunctions;
	copy.binaryArchives = self.binaryArchives;
	copy.label = self.label;
	copy.shaderValidation = _shaderValidation;

	return copy;
}

// QUIRK: linkedFunctions never reads as nil: a new or reset descriptor has an empty one, and setting nil gives an
// empty one again. Not documented. Evidence: black-box observation on an Apple M2, macOS 27.3.
// Test: render_pipeline_vertex_descriptor.
- (void)setLinkedFunctions: (MTLLinkedFunctions*)linkedFunctions
{
	MTLLinkedFunctions* value = linkedFunctions ? [linkedFunctions copy] : [MTLLinkedFunctions new];
	[_linkedFunctions release];
	_linkedFunctions = value;
}

- (NSArray<id<MTLDynamicLibrary>>*)insertLibraries
{
	return [[self.preloadedLibraries retain] autorelease];
}

- (void)setInsertLibraries: (NSArray<id<MTLDynamicLibrary>>*)insertLibraries
{
	self.preloadedLibraries = insertLibraries;
}

- (void)reset
{
	self.computeFunction = nil;
	self.threadGroupSizeIsMultipleOfThreadExecutionWidth = NO;
	self.maxTotalThreadsPerThreadgroup = 0;
	self.requiredThreadsPerThreadgroup = MTLSizeMake(0, 0, 0);
	self.maxCallStackDepth = 1;
	self.stageInputDescriptor = [MTLStageInputOutputDescriptor stageInputOutputDescriptor];
	[_buffers release];
	_buffers = [MTLPipelineBufferDescriptorArray new];
	self.supportIndirectCommandBuffers = NO;
	self.preloadedLibraries = @[];
	self.linkedFunctions = nil;
	self.supportAddingBinaryFunctions = NO;
	self.binaryArchives = nil;
	self.label = nil;
	self.shaderValidation = MTLShaderValidationDefault;
}

#else

@dynamic computeFunction;
@dynamic shaderValidation;
@dynamic threadGroupSizeIsMultipleOfThreadExecutionWidth;
@dynamic maxTotalThreadsPerThreadgroup;
@dynamic requiredThreadsPerThreadgroup;
@dynamic maxCallStackDepth;
@dynamic stageInputDescriptor;
@dynamic buffers;
@dynamic supportIndirectCommandBuffers;
@dynamic preloadedLibraries;
@dynamic insertLibraries;
@dynamic linkedFunctions;
@dynamic supportAddingBinaryFunctions;
@dynamic binaryArchives;
@dynamic label;

MTL_UNSUPPORTED_CLASS

#endif

@end

@implementation MTLComputePipelineDescriptor (Internal)

#if DARLING_METAL_ENABLED

- (Indium::ComputePipelineDescriptor)asIndiumDescriptor
{
	auto function = MTLFunctionToIndium(_computeFunction, _preloadedLibraries);
	std::optional<Indium::StageInputOutputDescriptor> stageInput;
	if (_stageInputDescriptor && function) {
		const auto& arguments = function->argumentInfo();
		// A layout has no effect on a kernel that declares no attribute inputs.
		if (std::any_of(arguments.begin(), arguments.end(), [](const auto& argument) {
			return argument.kind == Indium::ArgumentKind::VertexInput;
		})) {
			stageInput = [_stageInputDescriptor asIndiumDescriptor];
		}
	}
	return Indium::ComputePipelineDescriptor {
		std::move(function),
		static_cast<bool>(_threadGroupSizeIsMultipleOfThreadExecutionWidth),
		_maxTotalThreadsPerThreadgroup,
		_maxCallStackDepth,
		std::move(stageInput),
		[_buffers asIndiumDescriptors],
		static_cast<bool>(_supportIndirectCommandBuffers),
		MTLDynamicLibrariesToIndium(_computeFunction, _preloadedLibraries),
		MTLLinkedFunctionsToIndium(_linkedFunctions),
		static_cast<bool>(_supportAddingBinaryFunctions),
		{}, // TODO
		MTLSizeToIndium(_requiredThreadsPerThreadgroup),
	};
}

#endif

@end

@implementation MTLComputePipelineStateInternal

#if DARLING_METAL_ENABLED

@synthesize device = _device;
@synthesize state = _pso;

const std::shared_ptr<Indium::ComputePipelineState>& MTLComputePipelineStateGetIndium(id<MTLComputePipelineState> object)
{
	static const std::shared_ptr<Indium::ComputePipelineState> none;
	static const Class internalClass = [MTLComputePipelineStateInternal class];

	if (!MTLObjectIsInstanceOf(object, internalClass)) {
		return none;
	}
	return ((MTLComputePipelineStateInternal*)object)->_pso;
}
@synthesize label = _label;

- (instancetype)initWithState: (std::shared_ptr<Indium::ComputePipelineState>)state
                       device: (id<MTLDevice>)device
                        label: (NSString*)label
{
	self = [super init];
	if (self != nil) {
		_pso = state;
		_device = [device retain];
		_label = [label copy];
	}
	return self;
}

- (void)dealloc
{
	[_device release];
	[_label release];
	[super dealloc];
}

- (NSUInteger)imageblockMemoryLengthForDimensions: (MTLSize)imageblockDimensions
{
	return _pso->imageblockMemoryLength(MTLSizeToIndium(imageblockDimensions));
}

- (id<MTLFunctionHandle>)functionHandleWithFunction: (id<MTLFunction>)function
{
	if (!MTLObjectIsInstanceOf(function, [MTLFunctionInternal class])) {
		return nil;
	}
	auto handle = _pso->functionHandle(((MTLFunctionInternal*)function).function);
	if (!handle) {
		return nil;
	}
	return [[[MTLFunctionHandleInternal alloc] initWithHandle: handle device: _device] autorelease];
}

- (id<MTLComputePipelineState>)newComputePipelineStateWithAdditionalBinaryFunctions: (NSArray<id<MTLFunction>>*)functions 
                                                                              error: (NSError**)error
{
	// TODO
	return nil;
}

- (id<MTLVisibleFunctionTable>)newVisibleFunctionTableWithDescriptor: (MTLVisibleFunctionTableDescriptor*)descriptor
{
	if (descriptor == nil) {
		return nil;
	}
	auto table = _pso->newVisibleFunctionTable(Indium::VisibleFunctionTableDescriptor { descriptor.functionCount });
	if (!table) {
		return nil;
	}
	return [[MTLVisibleFunctionTableInternal alloc] initWithTable: table device: _device];
}

- (id<MTLIntersectionFunctionTable>)newIntersectionFunctionTableWithDescriptor: (MTLIntersectionFunctionTableDescriptor*)descriptor
{
	// TODO
	return nil;
}

- (NSUInteger)maxTotalThreadsPerThreadgroup
{
	return _pso->maxTotalThreadsPerThreadgroup();
}

- (MTLSize)requiredThreadsPerThreadgroup
{
	auto size = _pso->requiredThreadsPerThreadgroup();
	return MTLSizeMake(size.width, size.height, size.depth);
}

- (NSUInteger)threadExecutionWidth
{
	return _pso->threadExecutionWidth();
}

- (NSUInteger)staticThreadgroupMemoryLength
{
	return _pso->staticThreadgroupMemoryLength();
}

- (BOOL)supportIndirectCommandBuffers
{
	return _pso->supportIndirectCommandBuffers();
}

#else

@dynamic maxTotalThreadsPerThreadgroup;
@dynamic requiredThreadsPerThreadgroup;
@dynamic threadExecutionWidth;
@dynamic staticThreadgroupMemoryLength;
@dynamic device;
@dynamic supportIndirectCommandBuffers;
@dynamic label;

MTL_UNSUPPORTED_CLASS

#endif

@end
