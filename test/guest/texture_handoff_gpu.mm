// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0
//
// Run a named NSXPC service and a separate client on the same Vulkan GPU.

#import <Foundation/Foundation.h>
#import <Foundation/NSXPCCoder.h>
#import <Metal/Metal.h>
#import <Metal/MTLDeviceInternal.h>
#import <Metal/MTLTextureHandoff.h>

#include <indium/device.private.hpp>
#include <indium/dynamic-vk.hpp>

#include <array>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <mutex>
#include <poll.h>

namespace {

using MTLTextureHandoff::Identity;
using MTLTextureHandoff::PeerTexture;
using MTLTextureHandoff::Received;
using Pixel = std::array<uint8_t, 4>;
constexpr Pixel red { 255, 0, 0, 255 };
constexpr Pixel blue { 0, 0, 255, 255 };
constexpr Pixel green { 0, 255, 0, 255 };
constexpr size_t side = 4;
constexpr size_t stride = 256;

void checkCondition(bool condition, const char* message)
{
	if (!condition) {
		std::fprintf(stderr, "FAIL %s\n", message);
		std::exit(1);
	}
}

void wait(dispatch_semaphore_t ready)
{
	checkCondition(dispatch_semaphore_wait(ready, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC)) == 0,
		"bounded wait for the test peer");
}

std::shared_ptr<Indium::PrivateDevice> nativeDevice(id<MTLDevice> device)
{
	return device ? std::static_pointer_cast<Indium::PrivateDevice>([(MTLDeviceInternal*)device device]) : nullptr;
}

bool getIdentity(id<MTLDevice> device, Identity& identity)
{
	return MTLTextureHandoff::deviceIdentity(nativeDevice(device), identity);
}

bool stillPending(int descriptor)
{
	pollfd poller { descriptor, POLLIN, 0 };
	return descriptor >= 0 && poll(&poller, 1, 0) == 0;
}

void clear(id<MTLCommandBuffer> commands, id<MTLTexture> texture, const Pixel& color)
{
	MTLRenderPassDescriptor* pass = [MTLRenderPassDescriptor renderPassDescriptor];
	pass.colorAttachments[0].texture = texture;
	pass.colorAttachments[0].loadAction = MTLLoadActionClear;
	pass.colorAttachments[0].storeAction = MTLStoreActionStore;
	pass.colorAttachments[0].clearColor = MTLClearColorMake(color[0] / 255.0, color[1] / 255.0,
		color[2] / 255.0, color[3] / 255.0);
	id<MTLRenderCommandEncoder> encoder = [commands renderCommandEncoderWithDescriptor: pass];
	checkCondition(encoder != nil, "create a real render encoder");
	[encoder endEncoding];
}

void readPixels(id<MTLCommandBuffer> commands, id<MTLTexture> texture, id<MTLBuffer> data)
{
	id<MTLBlitCommandEncoder> encoder = [commands blitCommandEncoder];
	[encoder copyFromTexture: texture sourceSlice: 0 sourceLevel: 0 sourceOrigin: MTLOriginMake(0, 0, 0)
	               sourceSize: MTLSizeMake(side, side, 1) toBuffer: data destinationOffset: 0
	   destinationBytesPerRow: stride destinationBytesPerImage: stride * side];
	[encoder endEncoding];
}

bool hasPixels(id<MTLBuffer> data, const Pixel& expected)
{
	const auto* bytes = static_cast<const uint8_t*>(data.contents);
	for (size_t y = 0; y < side; ++y) {
		for (size_t x = 0; x < side; ++x) {
			if (std::memcmp(bytes + y * stride + x * 4, expected.data(), expected.size()) != 0) {
				return false;
			}
		}
	}
	return true;
}

class Publication {
public:
	Publication(): ready(dispatch_semaphore_create(0)) {}
	~Publication() {
		if (parcel) {
			xpc_release(parcel);
		}
		dispatch_release(ready);
	}

	void publish(xpc_object_t value) {
		parcel = value;
		dispatch_semaphore_signal(ready);
	}

	xpc_object_t waitForParcel() {
		wait(ready);
		return parcel;
	}

private:
	dispatch_semaphore_t ready;
	xpc_object_t parcel = nullptr;
};

std::shared_ptr<Publication> release(const std::shared_ptr<PeerTexture>& peer, id<MTLCommandBuffer> commands)
{
	auto result = std::make_shared<Publication>();
	checkCondition(peer->release(commands, [result](xpc_object_t parcel) { result->publish(parcel); }),
		"register the real queue release");
	return result;
}

class QueueGate {
public:
	explicit QueueGate(std::shared_ptr<Indium::PrivateDevice> device):
		_device(std::move(device)),
		_gate(_device->getWrappedTimelineSemaphore())
	{
		VkSemaphoreSubmitInfo waitInfo {};
		waitInfo.sType = VK_STRUCTURE_TYPE_SEMAPHORE_SUBMIT_INFO;
		waitInfo.semaphore = _gate->semaphore;
		waitInfo.value = 1;
		waitInfo.stageMask = VK_PIPELINE_STAGE_2_ALL_COMMANDS_BIT;
		VkSubmitInfo2 submit {};
		submit.sType = VK_STRUCTURE_TYPE_SUBMIT_INFO_2;
		submit.waitSemaphoreInfoCount = 1;
		submit.pWaitSemaphoreInfos = &waitInfo;
		std::scoped_lock lock(_device->graphicsQueueMutex());
		checkCondition(Indium::DynamicVK::vkQueueSubmit2(_device->graphicsQueue(), 1, &submit, VK_NULL_HANDLE) == VK_SUCCESS,
			"submit a real Vulkan timeline gate before the producer");
	}

	void open() const {
		VkSemaphoreSignalInfo signal {};
		signal.sType = VK_STRUCTURE_TYPE_SEMAPHORE_SIGNAL_INFO;
		signal.semaphore = _gate->semaphore;
		signal.value = 1;
		checkCondition(Indium::DynamicVK::vkSignalSemaphore(_device->device(), &signal) == VK_SUCCESS,
			"release the producer timeline gate");
	}

private:
	std::shared_ptr<Indium::PrivateDevice> _device;
	std::shared_ptr<Indium::TimelineSemaphore> _gate;
};

} // namespace

@interface DarlingGPUTextureParcel : NSObject <NSSecureCoding>
- (instancetype)initWithParcel: (xpc_object_t)parcel;
- (std::unique_ptr<Received>)decodeForDevice: (id<MTLDevice>)device;
@end

@implementation DarlingGPUTextureParcel {
	xpc_object_t _wire;
}

+ (BOOL)supportsSecureCoding { return YES; }

- (instancetype)initWithParcel: (xpc_object_t)parcel
{
	self = [super init];
	if (self && !parcel) {
		[self release];
		return nil;
	}
	if (self) {
		_wire = xpc_retain(parcel);
	}
	return self;
}

- (instancetype)initWithCoder: (NSCoder*)coder
{
	xpc_object_t parcel = [coder isKindOfClass: [NSXPCCoder class]]
		? [(NSXPCCoder*)coder decodeXPCObjectOfType: XPC_TYPE_DICTIONARY forKey: @"payload"]
		: nullptr;
	return [self initWithParcel: parcel];
}

- (void)encodeWithCoder: (NSCoder*)coder
{
	if (!MTLTextureHandoff::encodePrepared(coder, @"payload", _wire)) {
		[NSException raise: NSInvalidArgumentException format: @"Expected a prepared GPU transfer parcel"];
	}
}

- (std::unique_ptr<Received>)decodeForDevice: (id<MTLDevice>)device
{
	Identity identity {};
	return getIdentity(device, identity) ? MTLTextureHandoff::decode(_wire, identity) : nullptr;
}

- (void)dealloc
{
	if (_wire) {
		xpc_release(_wire);
	}
	[super dealloc];
}
@end

@protocol DarlingGPUTextureTest
- (void)begin: (DarlingGPUTextureParcel*)parcel step: (NSUInteger)step reply: (void (^)(BOOL, BOOL))reply;
- (void)finish: (void (^)(DarlingGPUTextureParcel*))reply;
- (void)checkReplay: (DarlingGPUTextureParcel*)parcel reply: (void (^)(BOOL))reply;
@end

static NSXPCInterface* serviceInterface()
{
	NSXPCInterface* interface = [NSXPCInterface interfaceWithProtocol: @protocol(DarlingGPUTextureTest)];
	NSSet* allowed = [NSSet setWithObject: [DarlingGPUTextureParcel class]];
	[interface setClasses: allowed forSelector: @selector(begin:step:reply:) argumentIndex: 0 ofReply: NO];
	[interface setClasses: allowed forSelector: @selector(finish:) argumentIndex: 0 ofReply: YES];
	[interface setClasses: allowed forSelector: @selector(checkReplay:reply:) argumentIndex: 0 ofReply: NO];
	return interface;
}

@interface DarlingGPUTextureService : NSObject <DarlingGPUTextureTest, NSXPCListenerDelegate>
@end

@implementation DarlingGPUTextureService {
	id<MTLDevice> _device;
	id<MTLCommandQueue> _queue;
	id<MTLBuffer> _readback;
	id<MTLCommandBuffer> _pending;
	std::shared_ptr<PeerTexture> _peer;
	std::shared_ptr<Publication> _publication;
	NSUInteger _step;
}

- (instancetype)init
{
	self = [super init];
	if (self) {
		_device = MTLCreateSystemDefaultDevice();
		Identity identity {};
		if (!getIdentity(_device, identity)) {
			puts("SKIP peer GPU cannot export DMA-BUF and SYNC_FD");
			std::exit(77);
		}
		_queue = [_device newCommandQueue];
		_readback = [_device newBufferWithLength: stride * side options: MTLResourceStorageModeShared];
		checkCondition(_queue && _readback, "create peer queue and readback");
	}
	return self;
}

- (BOOL)listener: (NSXPCListener*)listener shouldAcceptNewConnection: (NSXPCConnection*)connection
{
	[connection setExportedInterface: serviceInterface()];
	[connection setExportedObject: self];
	[connection resume];
	return YES;
}

- (void)begin: (DarlingGPUTextureParcel*)parcel step: (NSUInteger)step reply: (void (^)(BOOL, BOOL))reply
{
	auto received = [parcel decodeForDevice: _device];
	if (_pending || step != _step || step > 1 || !received) {
		reply(NO, NO);
		return;
	}
	id<MTLCommandBuffer> commands = [_queue commandBuffer];
	if (_peer) {
		if (!_peer->reacquire(*received, commands)) {
			reply(NO, NO);
			return;
		}
	} else {
		_peer = PeerTexture::importTexture(*received, commands);
		if (!_peer) {
			reply(NO, NO);
			return;
		}
	}
	std::memset(_readback.contents, 0, _readback.length);
	readPixels(commands, _peer->texture(), _readback);
	clear(commands, _peer->texture(), step == 0 ? blue : red);
	_pending = [commands retain];
	_publication = release(_peer, commands);
	[commands commit];
	[commands waitUntilScheduled];
	const bool waiting = stillPending(received->releaseFd()) && commands.status == MTLCommandBufferStatusScheduled;
	reply(YES, waiting);
}

- (void)finish: (void (^)(DarlingGPUTextureParcel*))reply
{
	if (!_pending) {
		reply(nil);
		return;
	}
	[_pending waitUntilCompleted];
	const bool hasExpectedPixels = _pending.status == MTLCommandBufferStatusCompleted &&
		hasPixels(_readback, _step == 0 ? red : green);
	xpc_object_t wire = _publication->waitForParcel();
	DarlingGPUTextureParcel* response = hasExpectedPixels
		? [[[DarlingGPUTextureParcel alloc] initWithParcel: wire] autorelease] : nil;
	[_pending release];
	_pending = nil;
	_publication.reset();
	++_step;
	reply(response);
}

- (void)checkReplay: (DarlingGPUTextureParcel*)parcel reply: (void (^)(BOOL))reply
{
	auto received = [parcel decodeForDevice: _device];
	id<MTLCommandBuffer> commands = [_queue commandBuffer];
	reply(received && _peer && !_peer->reacquire(*received, commands));
}
@end

static int client(NSString* name)
{
	id<MTLDevice> device = MTLCreateSystemDefaultDevice();
	Identity identity {};
	if (!getIdentity(device, identity)) {
		puts("SKIP client GPU cannot export DMA-BUF and SYNC_FD");
		[device release];
		return 77;
	}
	id<MTLCommandQueue> queue = [device newCommandQueue];
	id<MTLBuffer> readback = [device newBufferWithLength: stride * side options: MTLResourceStorageModeShared];
	checkCondition(queue && readback, "create client queue and readback");
	MTLTextureDescriptor* descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat: MTLPixelFormatRGBA8Unorm
		width: side height: side mipmapped: NO];
	descriptor.storageMode = MTLStorageModePrivate;
	descriptor.usage = MTLTextureUsageRenderTarget;
	id<MTLTexture> source = [device newSharedTextureWithDescriptor: descriptor];
	auto origin = PeerTexture::fromExport(source);
	checkCondition(!!origin, "retain the original exportable Metal root");
	MTLSharedTextureHandle* aliasHandle = [source newSharedTextureHandle];
	id<MTLTexture> alias = [device newSharedTextureWithHandle: aliasHandle];
	checkCondition(alias && alias != source, "open a distinct Metal alias of the original root");
	[source release];
	[aliasHandle release];

	id<MTLTexture> otherTexture = [device newSharedTextureWithDescriptor: descriptor];
	auto other = PeerTexture::fromExport(otherTexture);
	checkCondition(!!other, "allocate a different image with the same layout");
	[otherTexture release];

	NSXPCConnection* connection = [[NSXPCConnection alloc] initWithMachServiceName: name options: 0];
	[connection setRemoteObjectInterface: serviceInterface()];
	[connection resume];
	id<DarlingGPUTextureTest> remote = [connection remoteObjectProxyWithErrorHandler: ^(NSError* error) {
		std::fprintf(stderr, "%s\n", error.localizedDescription.UTF8String);
		std::exit(1);
	}];
	dispatch_semaphore_t ready = dispatch_semaphore_create(0);

	for (NSUInteger step = 0; step < 2; ++step) {
		id<MTLCommandBuffer> offered = [queue commandBuffer];
		clear(offered, alias, step == 0 ? red : green);
		auto publication = release(origin, offered);
		auto gate = step == 0 ? std::make_unique<QueueGate>(nativeDevice(device)) : nullptr;
		[offered commit];
		DarlingGPUTextureParcel* parcel = [[[DarlingGPUTextureParcel alloc]
			initWithParcel: publication->waitForParcel()] autorelease];
		auto probe = [parcel decodeForDevice: device];
		checkCondition(probe && (!gate || stillPending(probe->releaseFd())), "export a genuinely pending sync file");

		__block BOOL accepted = NO;
		__block BOOL waiting = NO;
		[remote begin: parcel step: step reply: ^(BOOL ok, BOOL pending) {
			accepted = ok;
			waiting = pending;
			dispatch_semaphore_signal(ready);
		}];
		wait(ready);
		checkCondition(accepted && (!gate || (waiting && stillPending(probe->releaseFd()))),
			"receiver scheduled GPU work while the producer fence was still pending");
		if (gate) {
			gate->open();
			puts("PASS consumer scheduled against a genuinely pending producer sync file");
		}
		[offered waitUntilCompleted];
		checkCondition(offered.status == MTLCommandBufferStatusCompleted, "producer commands completed");

		id<MTLCommandBuffer> denied = [queue commandBuffer];
		readPixels(denied, alias, readback);
		[denied commit];
		[denied waitUntilCompleted];
		checkCondition(denied.status == MTLCommandBufferStatusError
			&& denied.error.code == MTLCommandBufferErrorInvalidResource,
			"existing local alias cannot submit GPU work while the texture is peer-owned");

		__block DarlingGPUTextureParcel* returned = nil;
		[remote finish: ^(DarlingGPUTextureParcel* answer) {
			returned = [answer retain];
			dispatch_semaphore_signal(ready);
		}];
		wait(ready);
		auto incoming = [returned decodeForDevice: device];
		checkCondition(!!incoming, "peer verified all pixels and returned the image");
		id<MTLCommandBuffer> restored = [queue commandBuffer];
		checkCondition(!other->reacquire(*incoming, restored), "reject a different allocation without consuming the parcel");
		checkCondition(origin->reacquire(*incoming, restored), "reacquire the same retained Metal root");
		readPixels(restored, alias, readback);
		[restored commit];
		[restored waitUntilCompleted];
		checkCondition(restored.status == MTLCommandBufferStatusCompleted &&
			hasPixels(readback, step == 0 ? blue : red), "existing Metal alias reads the returned GPU pixels");
		std::printf("PASS round %lu GPU pixels %s\n", static_cast<unsigned long>(step + 1),
			step == 0 ? "red to blue" : "green to red");
		[returned release];

		__block BOOL refused = NO;
		[remote checkReplay: parcel reply: ^(BOOL rejected) {
			refused = rejected;
			dispatch_semaphore_signal(ready);
		}];
		wait(ready);
		checkCondition(refused, "typed XPC parcel cannot be reused after a cross-process claim");
	}
	origin.reset();
	id<MTLCommandBuffer> aliasOnly = [queue commandBuffer];
	readPixels(aliasOnly, alias, readback);
	[aliasOnly commit];
	[aliasOnly waitUntilCompleted];
	checkCondition(aliasOnly.status == MTLCommandBufferStatusCompleted && hasPixels(readback, red),
		"the original alias keeps the root alive after the transport endpoint is released");

	dispatch_release(ready);
	[connection invalidate];
	[connection release];
	[alias release];
	[queue release];
	[readback release];
	[device release];
	puts("PASS pending Vulkan wait, bidirectional Metal pixels, same-root reacquire and replay rejection");
	return 0;
}

int main(int argc, char** argv)
{
	@autoreleasepool {
		if (argc == 3 && !std::strcmp(argv[1], "--server")) {
			DarlingGPUTextureService* service = [DarlingGPUTextureService new];
			NSXPCListener* listener = [[NSXPCListener alloc] initWithMachServiceName: [NSString stringWithUTF8String: argv[2]]];
			[listener setDelegate: service];
			[listener resume];
			dispatch_main();
		}
		if (argc == 2) {
			return client([NSString stringWithUTF8String: argv[1]]);
		}
		return 2;
	}
}
