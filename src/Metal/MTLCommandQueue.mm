// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLCommandQueueInternal.h>
#import <Metal/MTLDevice.h>
#import <Metal/MTLCommandBufferInternal.h>
#import <Metal/stubs.h>

#if DARLING_METAL_ENABLED
#include <atomic>
#include <condition_variable>
#include <memory>
#include <mutex>

namespace {

class CommandBufferCapacity {
public:
	explicit CommandBufferCapacity(NSUInteger capacity): _available(capacity) {}

	void acquire() {
		std::unique_lock<std::mutex> lock(_mutex);
		_changed.wait(lock, [this] { return _available != 0; });
		--_available;
	}

	void release() {
		{
			std::lock_guard<std::mutex> lock(_mutex);
			++_available;
		}
		_changed.notify_one();
	}

private:
	std::mutex _mutex;
	std::condition_variable _changed;
	NSUInteger _available;
};

class CommandBufferReservation {
public:
	explicit CommandBufferReservation(std::shared_ptr<CommandBufferCapacity> capacity): _capacity(capacity) {
		_capacity->acquire();
	}

	~CommandBufferReservation() { release(); }

	void release() {
		if (!_released.exchange(true))
			_capacity->release();
	}

private:
	std::shared_ptr<CommandBufferCapacity> _capacity;
	std::atomic<bool> _released{false};
};

} // namespace
#endif

@implementation MTLCommandQueueInternal

#if DARLING_METAL_ENABLED

{
	std::shared_ptr<Indium::CommandQueue> _queue;
	std::shared_ptr<CommandBufferCapacity> _capacity;
	NSMutableOrderedSet* _residencySets;
}

@synthesize device = _device;
@synthesize label = _label;

- (instancetype)initWithQueue: (std::shared_ptr<Indium::CommandQueue>)queue
                       device: (id<MTLDevice>)device
        maxCommandBufferCount: (NSUInteger)maxCommandBufferCount
{
	self = [super init];
	if (self != nil) {
		_queue = queue;
		_capacity = std::make_shared<CommandBufferCapacity>(maxCommandBufferCount);
		_device = [device retain];
		_residencySets = [NSMutableOrderedSet new];
	}
	return self;
}

- (void)dealloc
{
	[_device release];
	[_label release];
	[_residencySets release];
	[super dealloc];
}

- (std::shared_ptr<Indium::CommandBuffer>)makeCommandBuffer
{
	auto reservation = std::make_shared<CommandBufferReservation>(_capacity);
	auto buffer = _queue->commandBuffer();
	if (buffer) {
		// Completing a buffer frees its slot before the caller's completion handlers
		// run. Destroying an abandoned buffer drops the capture and frees it too.
		buffer->addCompletedHandler([reservation](std::shared_ptr<Indium::CommandBuffer>) {
			reservation->release();
		});
	}
	return buffer;
}

- (void)insertDebugCaptureBoundary
{
	// marks a frame for capture tools, of which there are none
}

- (id<MTLCommandBuffer>)commandBuffer
{
	auto buf = [self makeCommandBuffer];
	if (!buf) {
		return nil;
	}
	return [[[MTLCommandBufferInternal alloc] initWithCommandBuffer: buf commandQueue: self] autorelease];
}

- (id<MTLCommandBuffer>)commandBufferWithUnretainedReferences
{
	auto buf = [self makeCommandBuffer];
	if (!buf) {
		return nil;
	}
	return [[[MTLCommandBufferInternal alloc] initWithCommandBuffer: buf commandQueue: self retainedReferences: NO errorOptions: MTLCommandBufferErrorOptionNone] autorelease];
}

- (id<MTLCommandBuffer>)commandBufferWithDescriptor: (MTLCommandBufferDescriptor*)descriptor
{
	if (descriptor == nil) {
		return nil;
	}
	auto buf = [self makeCommandBuffer];
	if (!buf) {
		return nil;
	}
	return [[[MTLCommandBufferInternal alloc] initWithCommandBuffer: buf commandQueue: self retainedReferences: descriptor.retainedReferences errorOptions: descriptor.errorOptions] autorelease];
}

// Vulkan keeps memory resident. Retaining the sets keeps their committed allocations alive while queue work can use them.

- (void)addResidencySet: (id<MTLResidencySet>)residencySet
{
	if (residencySet) [_residencySets addObject: residencySet];
}

- (void)addResidencySets: (const id<MTLResidencySet> __nonnull[__nonnull])residencySets
                   count: (NSUInteger)count
{
	for (NSUInteger i = 0; i < count; ++i) [self addResidencySet: residencySets[i]];
}

- (void)removeResidencySet: (id<MTLResidencySet>)residencySet
{
	if (residencySet) [_residencySets removeObject: residencySet];
}

- (void)removeResidencySets: (const id<MTLResidencySet> __nonnull[__nonnull])residencySets
                      count: (NSUInteger)count
{
	for (NSUInteger i = 0; i < count; ++i) [self removeResidencySet: residencySets[i]];
}

- (NSArray<id<MTLResidencySet>>*)residencySets
{
	return _residencySets.array;
}

#else

@dynamic device;
@dynamic label;

MTL_UNSUPPORTED_CLASS

#endif

@end
