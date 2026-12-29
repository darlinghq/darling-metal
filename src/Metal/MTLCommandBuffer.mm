// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLCommandBufferInternal.h>
#import <Metal/MTLBlitCommandEncoderInternal.h>
#import <Metal/MTLBlitPassInternal.h>
#import <Metal/MTLComputeCommandEncoderInternal.h>
#import <Metal/MTLDevice.h>
#import <Metal/MTLCommandQueue.h>
#import <Metal/MTLCommandQueueInternal.h>
#import <Metal/MTLDrawableInternal.h>
#import <Metal/stubs.h>
#import <Metal/MTLRenderCommandEncoderInternal.h>
#import <Metal/MTLParallelRenderCommandEncoderInternal.h>
#import <Metal/MTLIOSurfaceCopy.h>
#import <Metal/MTLTextureInternal.h>
#import <Metal/MTLEventInternal.h>
#import <Metal/MTLResidencySetInternal.h>
#import <Metal/MTLHeap.h>
#import <Metal/MTLResource.h>

#include <mach/mach_time.h>
#include <algorithm>
#include <mutex>

#if DARLING_METAL_ENABLED
@interface NSObject (MTLTimedPresentationInternal)
- (std::shared_ptr<Indium::Drawable>)_darlingPresentationWithTiming: (MTLDrawablePresentationTiming)timing
                                                             value: (CFTimeInterval)value;
- (std::shared_ptr<Indium::Drawable>)_darlingPresentationWithTime: (CFTimeInterval)time
                                                 minimumDuration: (CFTimeInterval)duration;
@end

#import <Metal/MTLCommandBufferErrorInternal.h>

static NSError* MTLTranslateCommandBufferError(const IndiumCommandBufferError& error)
{
	MTLCommandBufferError code = MTLCommandBufferErrorInternal;
	NSString* description = @"The command buffer encountered an internal error.";
	switch (error.code) {
		case IndiumCommandBufferErrorCode::Cancelled:
			description = @"The command buffer was cancelled before submission.";
			break;
		case IndiumCommandBufferErrorCode::ExpiredPeerTexture:
			code = MTLCommandBufferErrorInvalidResource;
			description = @"A shared texture referenced by the command buffer no longer exists.";
			break;
		case IndiumCommandBufferErrorCode::InvalidPeerTextureDevice:
			code = MTLCommandBufferErrorInvalidResource;
			description = @"A shared texture belongs to a different device.";
			break;
		case IndiumCommandBufferErrorCode::PeerTextureBusy:
			code = MTLCommandBufferErrorInvalidResource;
			description = @"The command buffer could not acquire access to a shared texture.";
			break;
		case IndiumCommandBufferErrorCode::EndRecording:
			if (error.vkResult == VK_ERROR_OUT_OF_DEVICE_MEMORY) {
				code = MTLCommandBufferErrorOutOfMemory;
			}
			description = [NSString stringWithFormat: @"Vulkan could not finish recording the command buffer (%d).",
				static_cast<int>(error.vkResult)];
			break;
		case IndiumCommandBufferErrorCode::ExportPeerSignal:
			description = @"Vulkan could not export synchronization for a released shared texture.";
			break;
		case IndiumCommandBufferErrorCode::DeviceLost:
			description = @"The GPU device was lost before the command buffer finished.";
			break;
	}
	return [NSError errorWithDomain: MTLCommandBufferErrorDomain
	                           code: code
	                       userInfo: @{ NSLocalizedDescriptionKey: description }];
}

// used to take care of RR while passing the block around in C++ code
struct MTLCommandBufferHandlerWrapper {
	MTLCommandBufferHandler handler = nil;
	id<MTLCommandBuffer> commandBuffer = nil;

	MTLCommandBufferHandlerWrapper(MTLCommandBufferHandler theHandler, id<MTLCommandBuffer> theCommandBuffer):
		handler([theHandler copy]),
		commandBuffer([theCommandBuffer retain])
		{};

	MTLCommandBufferHandlerWrapper(const MTLCommandBufferHandlerWrapper& other):
		handler([other.handler copy]),
		commandBuffer([other.commandBuffer retain])
		{};

	~MTLCommandBufferHandlerWrapper() {
		[handler release];
		[commandBuffer release];
	};

	MTLCommandBufferHandlerWrapper& operator=(const MTLCommandBufferHandlerWrapper& other) {
		[handler release];
		handler = [other.handler copy];
		[commandBuffer release];
		commandBuffer = [other.commandBuffer retain];
		return *this;
	};

	void operator()(std::shared_ptr<Indium::CommandBuffer> ignored) {
		// we assume that the Indium command buffer given as an argument refers to the same command buffer
		// as the one that created this wrapper (which is a currently always true).
		// Handlers run on Indium's threads, which have no autorelease pool of their own.
		@autoreleasepool {
			handler(commandBuffer);
		}
	};
};
#endif

#if DARLING_METAL_ENABLED
// How Indium's handlers reach a command buffer without keeping it alive: -dealloc empties the box, and a
// handler that is running holds the mutex, so the command buffer is not freed under it.
@class MTLCommandBufferInternal;
struct MTLCommandBufferStatusBox {
	std::mutex mutex;
	MTLCommandBufferInternal* target = nil;
};

struct MTLRetainedDrawables {
	std::mutex mutex;
	std::vector<id<MTLDrawable>> drawables;
	~MTLRetainedDrawables() {
		@autoreleasepool {
			for (id<MTLDrawable> d : drawables) {
				[d release];
			}
		}
	}
};

// The host clock CACurrentMediaTime() reads, in seconds, which is what the command buffer times are on.
static CFTimeInterval MTLHostTimeNow(void)
{
	static mach_timebase_info_data_t timebase;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		mach_timebase_info(&timebase);
	});
	return (double)mach_absolute_time() * timebase.numer / timebase.denom / 1e9;
}
#endif

@implementation MTLCommandBufferInternal

#if DARLING_METAL_ENABLED

{
	std::shared_ptr<Indium::CommandBuffer> _commandBuffer;
	// The IOSurfaces the commands encoded so far may write.
	std::shared_ptr<MTLIOSurfaceWriteSet> _iosurfaceWrites;
	// the status, and the times as the bit patterns of doubles, are written by the thread that commits
	// and by the thread that Indium calls its handlers on, and read by anyone
	MTLCommandBufferStatus _status;
	uint64_t _kernelStartTime;
	uint64_t _kernelEndTime;
	uint64_t _gpuStartTime;
	uint64_t _gpuEndTime;
	uint64_t _commitTime;
	BOOL _retainedReferences;
	MTLCommandBufferErrorOption _errorOptions;
	std::shared_ptr<MTLCommandBufferStatusBox> _statusBox;
	std::shared_ptr<MTLRetainedDrawables> _drawablesToPresent;
	NSMutableOrderedSet* _residencySets;
}

@synthesize device = _device;
@synthesize commandQueue = _commandQueue;
@synthesize label = _label;
@synthesize retainedReferences = _retainedReferences;
@synthesize errorOptions = _errorOptions;

static CFTimeInterval MTLLoadTime(uint64_t* slot)
{
	uint64_t bits = __atomic_load_n(slot, __ATOMIC_ACQUIRE);
	CFTimeInterval time;
	memcpy(&time, &bits, sizeof(time));
	return time;
}

- (instancetype)initWithCommandBuffer: (std::shared_ptr<Indium::CommandBuffer>)commandBuffer
                         commandQueue: (id<MTLCommandQueue>)commandQueue
{
	return [self initWithCommandBuffer: commandBuffer commandQueue: commandQueue retainedReferences: YES errorOptions: MTLCommandBufferErrorOptionNone];
}

- (instancetype)initWithCommandBuffer: (std::shared_ptr<Indium::CommandBuffer>)commandBuffer
                         commandQueue: (id<MTLCommandQueue>)commandQueue
                   retainedReferences: (BOOL)retainedReferences
                         errorOptions: (MTLCommandBufferErrorOption)errorOptions
{
	self = [super init];
	if (self != nil) {
		_commandBuffer = commandBuffer;
		_iosurfaceWrites = std::make_shared<MTLIOSurfaceWriteSet>();
		_drawablesToPresent = std::make_shared<MTLRetainedDrawables>();
		_residencySets = [NSMutableOrderedSet new];
		// The queue's sets as they are now. The documentation does not say what adding one to the queue later means for
		// this command buffer; it is not compared with a real Mac.
		[_residencySets addObjectsFromArray: [(MTLCommandQueueInternal*)commandQueue residencySets]];
		_device = [commandQueue.device retain];
		_commandQueue = [commandQueue retain];
		_status = MTLCommandBufferStatusNotEnqueued;
		// Indium keeps every resource a command buffer uses alive until it has completed, which is what a
		// command buffer that retains its references does, and is also safe for one that does not.
		_retainedReferences = retainedReferences;
		_errorOptions = errorOptions;

		// These two handlers are added before any the application adds, so the status and the times are
		// already updated when an application's handler looks at them. Indium keeps the handlers until the
		// command buffer has run them, so they must not keep this object alive (an uncommitted command
		// buffer would then never go away); they reach it through a box that -dealloc empties.
		_statusBox = std::make_shared<MTLCommandBufferStatusBox>();
		_statusBox->target = self;
		auto box = _statusBox;
		_commandBuffer->addScheduledHandler([box](std::shared_ptr<Indium::CommandBuffer>) {
			std::lock_guard<std::mutex> lock(box->mutex);
			[box->target commandBufferWasScheduled];
		});
		_commandBuffer->addCompletedHandler([box](std::shared_ptr<Indium::CommandBuffer>) {
			std::lock_guard<std::mutex> lock(box->mutex);
			[box->target commandBufferDidComplete];
		});
	}
	return self;
}

// These two are called from Indium's handlers and from the waits, whichever gets there first: Metal has the
// command buffer scheduled when -waitUntilScheduled returns and completed when -waitUntilCompleted does,
// and Indium wakes a waiter before it runs the handlers.
- (void)commandBufferWasScheduled
{
	if (MTLCommandBufferSubmittedWork(MTLGetIndiumCommandBufferError(_commandBuffer))) {
		uint64_t none = 0;
		CFTimeInterval now = MTLHostTimeNow();
		uint64_t bits;
		memcpy(&bits, &now, sizeof(bits));
		// The host sees when the command buffer was handed to the device.
		__atomic_compare_exchange_n(&_kernelStartTime, &none, bits, false, __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE);
	}
	MTLCommandBufferStatus status = __atomic_load_n(&_status, __ATOMIC_ACQUIRE);
	while (status < MTLCommandBufferStatusScheduled
		&& !__atomic_compare_exchange_n(&_status, &status, MTLCommandBufferStatusScheduled, false, __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE)) {
	}
}

- (void)commandBufferDidComplete
{
	// Both callers hold the status box lock.
	if ([self status] >= MTLCommandBufferStatusCompleted) {
		return;
	}
	// A command buffer that completed without being seen scheduled started at the latest now.
	[self commandBufferWasScheduled];
	const auto error = MTLGetIndiumCommandBufferError(_commandBuffer);
	if (MTLCommandBufferSubmittedWork(error)) {
		uint64_t none = 0;
		CFTimeInterval now = MTLHostTimeNow();
		uint64_t bits;
		memcpy(&bits, &now, sizeof(bits));
		__atomic_compare_exchange_n(&_kernelEndTime, &none, bits, false, __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE);

		CFTimeInterval start = [self kernelStartTime];
		CFTimeInterval end = now;
		uint64_t gpuStartNanoseconds = 0;
		uint64_t gpuEndNanoseconds = 0;
		if (_commandBuffer->gpuTimeRange(&gpuStartNanoseconds, &gpuEndNanoseconds)) {
			start = static_cast<CFTimeInterval>(gpuStartNanoseconds) / 1e9;
			end = static_cast<CFTimeInterval>(gpuEndNanoseconds) / 1e9;
		}
		const CFTimeInterval committed = MTLLoadTime(&_commitTime);
		start = std::min(now, std::max(committed, start));
		end = std::min(now, std::max(start, end));
		memcpy(&_gpuStartTime, &start, sizeof(start));
		memcpy(&_gpuEndTime, &end, sizeof(end));
	}
	const auto result = error ? MTLCommandBufferStatusError : MTLCommandBufferStatusCompleted;
	__atomic_store_n(&_status, result, __ATOMIC_RELEASE);
}

- (MTLCommandBufferStatus)status
{
	return __atomic_load_n(&_status, __ATOMIC_ACQUIRE);
}

- (CFTimeInterval)kernelStartTime
{
	return MTLLoadTime(&_kernelStartTime);
}

- (CFTimeInterval)kernelEndTime
{
	return MTLLoadTime(&_kernelEndTime);
}

- (CFTimeInterval)GPUStartTime
{
	return [self status] >= MTLCommandBufferStatusCompleted ? MTLLoadTime(&_gpuStartTime) : 0;
}

- (CFTimeInterval)GPUEndTime
{
	return [self status] >= MTLCommandBufferStatusCompleted ? MTLLoadTime(&_gpuEndTime) : 0;
}

- (std::shared_ptr<Indium::CommandBuffer>)indiumCommandBuffer
{
	return _commandBuffer;
}

- (void)dealloc
{
	if (_statusBox) {
		std::lock_guard<std::mutex> lock(_statusBox->mutex);
		_statusBox->target = nil;
	}
	[_device release];
	[_commandQueue release];
	[_label release];
	[_residencySets release];
	[super dealloc];
}

- (id<MTLComputeCommandEncoder>)computeEncoder: (MTLComputeCommandEncoderInternal*)encoder
{
	[encoder setIOSurfaceWrites: _iosurfaceWrites];
	[self applyResidencyToEncoder: encoder];
	return encoder;
}

- (void)applyResidencyToEncoder: (id)encoder
{
	// What the sets hold when the encoder is made. The documentation does not say what committing a change later means
	// for an encoder that exists; it is not compared with a real Mac.
	for (MTLResidencySetInternal* set in _residencySets) {
		for (id<MTLAllocation> allocation in [set committedAllocations]) {
			if ([allocation conformsToProtocol: @protocol(MTLResource)]) {
				[encoder useResource: (id<MTLResource>)allocation usage: MTLResourceUsageRead | MTLResourceUsageWrite];
			} else if ([allocation conformsToProtocol: @protocol(MTLHeap)]) {
				[encoder useHeap: (id<MTLHeap>)allocation];
			}
		}
	}
}

- (id<MTLComputeCommandEncoder>)computeCommandEncoderWithDescriptor: (MTLComputePassDescriptor*)computePassDescriptor
{
	auto encoder = _commandBuffer->computeCommandEncoder(computePassDescriptor.asIndiumDescriptor);
	if (!encoder) {
		return nil;
	}
	return [self computeEncoder: [[[MTLComputeCommandEncoderInternal alloc] initWithEncoder: encoder device: _device] autorelease]];
}

- (id<MTLComputeCommandEncoder>)computeCommandEncoderWithDispatchType: (MTLDispatchType)dispatchType
{
	auto encoder = _commandBuffer->computeCommandEncoder(static_cast<Indium::DispatchType>(dispatchType));
	if (!encoder) {
		return nil;
	}
	return [self computeEncoder: [[[MTLComputeCommandEncoderInternal alloc] initWithEncoder: encoder device: _device] autorelease]];
}

- (id<MTLComputeCommandEncoder>)computeCommandEncoder
{
	auto encoder = _commandBuffer->computeCommandEncoder();
	if (!encoder) {
		return nil;
	}
	return [self computeEncoder: [[[MTLComputeCommandEncoderInternal alloc] initWithEncoder: encoder device: _device] autorelease]];
}

// The attachments a pass stores, and what it resolves into, are written.
- (void)noteWrittenAttachments: (MTLRenderPassDescriptor*)renderPassDescriptor
{
	auto note = [&](MTLRenderPassAttachmentDescriptor* attachment) {
		if (attachment.storeAction != MTLStoreActionDontCare) {
			MTLIOSurfaceWriteSetNote(*_iosurfaceWrites, attachment.texture);
		}
		if (attachment.resolveTexture != nil) {
			MTLIOSurfaceWriteSetNote(*_iosurfaceWrites, attachment.resolveTexture);
		}
	};
	for (NSUInteger i = 0; i < 8; ++i) {
		note(renderPassDescriptor.colorAttachments[i]);
	}
	note(renderPassDescriptor.depthAttachment);
	note(renderPassDescriptor.stencilAttachment);
}

static Indium::RenderPassDescriptor renderPassForDevice(MTLRenderPassDescriptor* pass, id<MTLDevice> device)
{
	auto descriptor = pass ? [pass asIndiumDescriptor] : Indium::RenderPassDescriptor {};
	// The device says that it cannot program sample positions: such a pass is drawn at the standard ones.
	// Test: device_feature_queries.
	if (![device areProgrammableSamplePositionsSupported]) {
		descriptor.samplePositions.clear();
	}
	return descriptor;
}

- (id<MTLRenderCommandEncoder>)renderCommandEncoderWithDescriptor: (MTLRenderPassDescriptor*)renderPassDescriptor
{
	std::shared_ptr<Indium::RenderCommandEncoder> encoder;
	try {
		encoder = _commandBuffer->renderCommandEncoder(renderPassForDevice(renderPassDescriptor, _device));
	} catch (const std::exception& exception) {
		NSLog(@"MTLCommandBuffer: no render command encoder: %s", exception.what());
		return nil;
	}
	if (!encoder) {
		return nil;
	}
	[self noteWrittenAttachments: renderPassDescriptor];
	id result = [[[MTLRenderCommandEncoderInternal alloc] initWithEncoder: encoder device: _device] autorelease];
	[self applyResidencyToEncoder: result];
	return result;
}

- (id<MTLParallelRenderCommandEncoder>)parallelRenderCommandEncoderWithDescriptor: (MTLRenderPassDescriptor*)renderPassDescriptor
{
	std::shared_ptr<Indium::ParallelRenderCommandEncoder> encoder;
	try {
		encoder = _commandBuffer->parallelRenderCommandEncoder(renderPassForDevice(renderPassDescriptor, _device));
	} catch (const std::exception& exception) {
		NSLog(@"MTLCommandBuffer: no parallel render command encoder: %s", exception.what());
		return nil;
	}
	if (!encoder) {
		return nil;
	}
	[self noteWrittenAttachments: renderPassDescriptor];
	return [[[MTLParallelRenderCommandEncoderInternal alloc] initWithEncoder: encoder device: _device] autorelease];
}

- (id<MTLBlitCommandEncoder>)blitCommandEncoder
{
	auto encoder = _commandBuffer->blitCommandEncoder();
	if (!encoder) {
		return nil;
	}
	MTLBlitCommandEncoderInternal* blit = [[[MTLBlitCommandEncoderInternal alloc] initWithEncoder: encoder device: _device] autorelease];
	[blit setIOSurfaceWrites: _iosurfaceWrites];
	return blit;
}

- (id<MTLBlitCommandEncoder>)blitCommandEncoderWithDescriptor: (MTLBlitPassDescriptor*)blitPassDescriptor
{
	auto encoder = _commandBuffer->blitCommandEncoder(blitPassDescriptor.asIndiumDescriptor);
	if (!encoder) {
		return nil;
	}
	MTLBlitCommandEncoderInternal* blit = [[[MTLBlitCommandEncoderInternal alloc] initWithEncoder: encoder device: _device] autorelease];
	[blit setIOSurfaceWrites: _iosurfaceWrites];
	return blit;
}

- (void)addScheduledHandler: (MTLCommandBufferHandler)block
{
	_commandBuffer->addScheduledHandler(MTLCommandBufferHandlerWrapper(block, self));
}

- (void)waitUntilScheduled
{
	_commandBuffer->waitUntilScheduled();
	if ([self status] >= MTLCommandBufferStatusCommitted) {
		[self commandBufferWasScheduled];
	}
}

- (void)addCompletedHandler: (MTLCommandBufferHandler)block
{
	// The writes to IOSurfaces are reported before any handler runs, as the work counts as
	// complete once its results are visible.
	MTLCommandBufferHandlerWrapper handler(block, self);
	_commandBuffer->addCompletedHandler([handler](std::shared_ptr<Indium::CommandBuffer> buffer) mutable {
		MTLIOSurfaceCopyCompleted(buffer);
		handler(buffer);
	});
}

- (NSError *)error
{
	if ([self status] != MTLCommandBufferStatusError) {
		return nil;
	}
	const auto error = MTLGetIndiumCommandBufferError(_commandBuffer);
	return error ? MTLTranslateCommandBufferError(*error) : nil;
}

- (void)waitUntilCompleted
{
	_commandBuffer->waitUntilCompleted();
	// Indium wakes this thread before it runs the completion handlers.
	MTLIOSurfaceCopyCompleted(_commandBuffer);
	std::lock_guard lock(_statusBox->mutex);
	if ([self status] >= MTLCommandBufferStatusCommitted) {
		[self commandBufferDidComplete];
	}
}

- (void)_presentDrawable: (id<MTLDrawable>)drawable
                  timing: (MTLDrawablePresentationTiming)timing
                   value: (CFTimeInterval)value
{
	if (!drawable || [self status] >= MTLCommandBufferStatusCommitted) {
		return;
	}

	std::shared_ptr<Indium::Drawable> indiumDrawable;
	if ([drawable respondsToSelector: @selector(_darlingPresentationWithTiming:value:)]) {
		indiumDrawable = [(NSObject*)drawable _darlingPresentationWithTiming: timing value: value];
	} else if ([drawable respondsToSelector: @selector(_darlingPresentationWithTime:minimumDuration:)]) {
		indiumDrawable = [(NSObject*)drawable _darlingPresentationWithTime: timing == MTLDrawablePresentationTiming::AtTime ? value : 0
		                                                 minimumDuration: timing == MTLDrawablePresentationTiming::AfterMinimumDuration ? value : 0];
	} else if ([drawable respondsToSelector: @selector(drawable)]) {
		// Older QuartzCore exposes the immediate presentation bridge.
		indiumDrawable = ((id<MTLDrawableInternal>)drawable).drawable;
	} else {
		SEL selector = @selector(present);
		if (timing == MTLDrawablePresentationTiming::AtTime) {
			selector = @selector(presentAtTime:);
		} else if (timing == MTLDrawablePresentationTiming::AfterMinimumDuration) {
			selector = @selector(presentAfterMinimumDuration:);
		}
		if (![drawable respondsToSelector: selector]) {
			return;
		}
		auto retained = std::make_shared<MTLRetainedDrawables>();
		retained->drawables.push_back([drawable retain]);
		_commandBuffer->addScheduledHandler([retained, timing, value](std::shared_ptr<Indium::CommandBuffer>) {
			@autoreleasepool {
				id<MTLDrawable> drawable = retained->drawables.front();
				if (timing == MTLDrawablePresentationTiming::AtTime) {
					[drawable presentAtTime: value];
				} else if (timing == MTLDrawablePresentationTiming::AfterMinimumDuration) {
					[drawable presentAfterMinimumDuration: value];
				} else {
					[drawable present];
				}
			}
		});
	}
	if (!indiumDrawable) {
		return;
	}
	{
		std::lock_guard<std::mutex> lock(_drawablesToPresent->mutex);
		_drawablesToPresent->drawables.push_back([drawable retain]);
	}
	_commandBuffer->presentDrawable(indiumDrawable);
}

- (void)presentDrawable: (id<MTLDrawable>)drawable
{
	[self _presentDrawable: drawable timing: MTLDrawablePresentationTiming::Immediate value: 0];
}

- (void)presentDrawable: (id<MTLDrawable>)drawable
                 atTime: (CFTimeInterval)presentationTime
{
	[self _presentDrawable: drawable timing: MTLDrawablePresentationTiming::AtTime value: presentationTime];
}

- (void)presentDrawable: (id<MTLDrawable>)drawable
   afterMinimumDuration: (CFTimeInterval)duration
{
	[self _presentDrawable: drawable timing: MTLDrawablePresentationTiming::AfterMinimumDuration value: duration];
}

- (void)pushDebugGroup: (NSString*)string
{
	if (!Indium::debugLabelsEnabled()) return;
	_commandBuffer->pushDebugGroup(string ? [string UTF8String] : "");
}

- (void)popDebugGroup
{
	_commandBuffer->popDebugGroup();
}

- (id<MTLLogContainer>)logs
{
	// shaders cannot log, so there is never a message
	return (id<MTLLogContainer>)[NSArray array];
}

- (void)enqueue
{
	// Reserves the buffer's place in the queue's execution order: the buffers of a queue run in the order they were
	// enqueued, whatever the order they are committed in.
	_commandBuffer->enqueue();

	MTLCommandBufferStatus expected = MTLCommandBufferStatusNotEnqueued;
	__atomic_compare_exchange_n(&_status, &expected, MTLCommandBufferStatusEnqueued, false, __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE);
}

- (void)encodeSignalEvent: (id<MTLEvent>)event
                    value: (uint64_t)value
{
	_commandBuffer->encodeSignalEvent(MTLEventGetIndium(event), value);
}

- (void)encodeWaitForEvent: (id<MTLEvent>)event
                     value: (uint64_t)value
{
	_commandBuffer->encodeWaitForEvent(MTLEventGetIndium(event), value);
}

// Vulkan keeps memory resident. The command buffer retains explicitly used sets through completion.

- (void)useResidencySet: (id<MTLResidencySet>)residencySet
{
	if (residencySet) [_residencySets addObject: residencySet];
}

- (void)useResidencySets: (const id<MTLResidencySet> __nonnull[__nonnull])residencySets
                   count: (NSUInteger)count
{
	for (NSUInteger i = 0; i < count; ++i) [self useResidencySet: residencySets[i]];
}

- (void)commit
{
	// Textures that copy IOSurface planes get the CPU's writes before the GPU runs the work, and
	// the next lock of their surfaces copies its results back.
	MTLIOSurfaceCopyBeforeGPUUse();
	// committing enqueues the command buffer if it has not been
	MTLCommandBufferStatus status = __atomic_load_n(&_status, __ATOMIC_ACQUIRE);
	while (status < MTLCommandBufferStatusCommitted
		&& !__atomic_compare_exchange_n(&_status, &status, MTLCommandBufferStatusCommitted, false, __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE)) {
	}
	CFTimeInterval committed = MTLHostTimeNow();
	uint64_t committedBits;
	memcpy(&committedBits, &committed, sizeof(committedBits));
	uint64_t noCommitTime = 0;
	__atomic_compare_exchange_n(&_commitTime, &noCommitTime, committedBits, false, __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE);
	std::vector<MTLIOSurfaceWrite> writes;
	{
		std::lock_guard lock(_iosurfaceWrites->mutex);
		writes = _iosurfaceWrites->writes;
	}
	auto buffer = _commandBuffer;
	MTLIOSurfaceCopyCommitted(buffer, writes);
	if (!writes.empty()) {
		// Reported when the work completes, also when nobody waits for it.
		_commandBuffer->addCompletedHandler([](std::shared_ptr<Indium::CommandBuffer> completed) {
			MTLIOSurfaceCopyCompleted(completed);
		});
	}
	std::shared_ptr<MTLRetainedDrawables> presented;
	{
		std::lock_guard<std::mutex> lock(_drawablesToPresent->mutex);
		if (!_drawablesToPresent->drawables.empty()) {
			presented = std::make_shared<MTLRetainedDrawables>();
			presented->drawables.swap(_drawablesToPresent->drawables);
		}
	}
	if (presented) {
		// Keep presented drawables alive across autorelease-pool drains until Indium finishes
		// presenting and completes the command buffer, without retaining `self`.
		_commandBuffer->addCompletedHandler([presented](std::shared_ptr<Indium::CommandBuffer>) {});
	}
	MTLIOSurfaceCopyGPUMayHaveWritten();
	_commandBuffer->commit();
}

#else

@dynamic commandQueue;
@dynamic logs;
@dynamic device;
@dynamic label;
@dynamic status;
@dynamic error;
@dynamic retainedReferences;
@dynamic errorOptions;
@dynamic kernelStartTime;
@dynamic kernelEndTime;
@dynamic GPUStartTime;
@dynamic GPUEndTime;

MTL_UNSUPPORTED_CLASS

#endif

@end

MTL_EXTERN NSErrorDomain const MTLCommandBufferErrorDomain = @"MTLCommandBufferErrorDomain";

#if DARLING_METAL_ENABLED
// Value printed from the constant of macOS's own Metal; name from the public MTLCommandBuffer.h.
MTL_EXTERN NSErrorUserInfoKey const MTLCommandBufferEncoderInfoErrorKey = @"MTLCommandBufferEncoderInfoErrorKey";
#endif
