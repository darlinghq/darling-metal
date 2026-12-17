// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLTextureHandoff.h>

#if DARLING_METAL_ENABLED
#import <Foundation/NSXPCCoder.h>

#include <indium/device.private.hpp>
#include <indium/dynamic-vk.hpp>

#include <cerrno>
#include <cstring>
#include <fcntl.h>
#include <limits>
#include <sys/socket.h>
#include <unistd.h>

#if __OBJC2__
#import <Metal/MTLCommandBufferInternal.h>
#import <Metal/MTLDeviceInternal.h>
#import <Metal/MTLTextureInternal.h>

#include <indium/command-buffer.private.hpp>
#include <indium/dmabuf-export.private.hpp>
#include <indium/texture.private.hpp>
#include <sys/stat.h>
#endif

namespace MTLTextureHandoff {
namespace {

constexpr uint64_t version = 1;
constexpr unsigned char ticket = 0x54;

uint32_t bytesPerPixel(MTLPixelFormat format)
{
	switch (format) {
		case MTLPixelFormatRGBA8Unorm:
		case MTLPixelFormatRGBA8Unorm_sRGB:
		case MTLPixelFormatBGRA8Unorm:
		case MTLPixelFormatBGRA8Unorm_sRGB:
			return 4;
		case MTLPixelFormatRGBA16Float:
			return 8;
		default:
			return 0;
	}
}

bool valid(const Layout& layout)
{
	const uint64_t row = static_cast<uint64_t>(layout.width) * bytesPerPixel(layout.format);
	constexpr auto usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite | MTLTextureUsageRenderTarget;
	return row && layout.height && !(layout.usage & ~usage) && layout.pitch >= row &&
		layout.offset <= layout.bytes && row <= layout.bytes - layout.offset &&
		layout.height - 1 <= (layout.bytes - layout.offset - row) / layout.pitch;
}

bool uintField(xpc_object_t message, const char* name, uint64_t& value)
{
	auto item = xpc_dictionary_get_value(message, name);
	if (!item || xpc_get_type(item) != XPC_TYPE_UINT64) {
		return false;
	}
	value = xpc_uint64_get_value(item);
	return true;
}

bool dataField(xpc_object_t message, const char* name, std::array<uint8_t, 16>& data)
{
	auto item = xpc_dictionary_get_value(message, name);
	if (!item || xpc_get_type(item) != XPC_TYPE_DATA || xpc_data_get_length(item) != data.size()) {
		return false;
	}
	std::memcpy(data.data(), xpc_data_get_bytes_ptr(item), data.size());
	return true;
}

bool setFd(xpc_object_t message, const char* name, int fd)
{
	auto item = xpc_fd_create(fd);
	if (!item) {
		return false;
	}
	xpc_dictionary_set_value(message, name, item);
	xpc_release(item);
	return true;
}

int getFd(xpc_object_t message, const char* name)
{
	auto item = xpc_dictionary_get_value(message, name);
	if (!item || xpc_get_type(item) != XPC_TYPE_FD) {
		return -1;
	}
	int descriptor = xpc_fd_dup(item);
	if (descriptor >= 0 && fcntl(descriptor, F_SETFD, FD_CLOEXEC) < 0) {
		close(descriptor);
		return -1;
	}
	return descriptor;
}

} // namespace

bool deviceIdentity(const std::shared_ptr<Indium::Device>& device, Identity& identity)
{
	auto implementation = std::dynamic_pointer_cast<Indium::PrivateDevice>(device);
	if (!implementation || !implementation->supportsDMABufExport() ||
		!Indium::DynamicVK::vkGetPhysicalDeviceProperties2.isAvailable()) {
		return false;
	}
	VkPhysicalDeviceIDProperties ids {};
	ids.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_ID_PROPERTIES;
	VkPhysicalDeviceProperties2 properties {};
	properties.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROPERTIES_2;
	properties.pNext = &ids;
	Indium::DynamicVK::vkGetPhysicalDeviceProperties2(implementation->physicalDevice(), &properties);
	std::memcpy(identity.device.data(), ids.deviceUUID, identity.device.size());
	std::memcpy(identity.driver.data(), ids.driverUUID, identity.driver.size());
	return true;
}

xpc_object_t create(const Layout& layout, int memoryFd, int releaseFd)
{
	if (!valid(layout) || memoryFd < 0 || releaseFd < -1) {
		return nullptr;
	}
	int sockets[2];
	if (socketpair(AF_UNIX, SOCK_STREAM, 0, sockets) != 0) {
		return nullptr;
	}
	if (fcntl(sockets[0], F_SETFD, FD_CLOEXEC) < 0 || fcntl(sockets[1], F_SETFD, FD_CLOEXEC) < 0) {
		close(sockets[0]);
		close(sockets[1]);
		return nullptr;
	}
	ssize_t written;
	do {
		written = write(sockets[0], &ticket, sizeof(ticket));
	} while (written < 0 && errno == EINTR);
	close(sockets[0]);
	auto result = written == sizeof(ticket) ? xpc_dictionary_create(nullptr, nullptr, 0) : nullptr;
	if (!result) {
		close(sockets[1]);
		return nullptr;
	}
	const bool hasDescriptors = setFd(result, "image", memoryFd) && setFd(result, "ticket", sockets[1]) &&
		(releaseFd < 0 || setFd(result, "release", releaseFd));
	close(sockets[1]);
	if (!hasDescriptors) {
		xpc_release(result);
		return nullptr;
	}

	xpc_dictionary_set_uint64(result, "version", version);
	xpc_dictionary_set_uint64(result, "format", layout.format);
	xpc_dictionary_set_uint64(result, "usage", layout.usage);
	xpc_dictionary_set_uint64(result, "modifier", 0);
	xpc_dictionary_set_uint64(result, "width", layout.width);
	xpc_dictionary_set_uint64(result, "height", layout.height);
	xpc_dictionary_set_uint64(result, "pitch", layout.pitch);
	xpc_dictionary_set_uint64(result, "offset", layout.offset);
	xpc_dictionary_set_uint64(result, "bytes", layout.bytes);
	xpc_dictionary_set_bool(result, "completed", releaseFd == -1);
	xpc_dictionary_set_data(result, "device", layout.identity.device.data(), layout.identity.device.size());
	xpc_dictionary_set_data(result, "driver", layout.identity.driver.data(), layout.identity.driver.size());
	return result;
}

bool encodePrepared(NSCoder* coder, NSString* key, xpc_object_t message)
{
	if (![coder isKindOfClass: [NSXPCCoder class]] || !key || !message ||
		xpc_get_type(message) != XPC_TYPE_DICTIONARY) {
		return false;
	}
	[(NSXPCCoder*)coder encodeXPCObject: message forKey: key];
	return true;
}

std::unique_ptr<Received> decode(xpc_object_t message, const Identity& expected)
{
	if (!message || xpc_get_type(message) != XPC_TYPE_DICTIONARY) {
		return nullptr;
	}
	uint64_t schema, format, usage, modifier, width, height, pitch, offset, bytes;
	Identity identity {};
	constexpr auto max = std::numeric_limits<uint32_t>::max();
	if (!uintField(message, "version", schema) || schema != version ||
		!uintField(message, "modifier", modifier) || modifier != 0 ||
		!uintField(message, "format", format) || !uintField(message, "usage", usage) ||
		!uintField(message, "width", width) || !uintField(message, "height", height) ||
		!uintField(message, "pitch", pitch) || !uintField(message, "offset", offset) ||
		!uintField(message, "bytes", bytes) || !dataField(message, "device", identity.device) ||
		!dataField(message, "driver", identity.driver) || !(identity == expected) ||
		width > max || height > max || pitch > max || offset > max) {
		return nullptr;
	}
	const Layout layout {
		identity, static_cast<MTLPixelFormat>(format), static_cast<MTLTextureUsage>(usage),
		static_cast<uint32_t>(width), static_cast<uint32_t>(height), static_cast<uint32_t>(pitch),
		static_cast<uint32_t>(offset), bytes,
	};
	auto completed = xpc_dictionary_get_value(message, "completed");
	if (!valid(layout) || !completed || xpc_get_type(completed) != XPC_TYPE_BOOL) {
		return nullptr;
	}

	auto result = std::unique_ptr<Received>(new Received(layout));
	result->_memory = getFd(message, "image");
	result->_token.store(getFd(message, "ticket"), std::memory_order_relaxed);
	if (result->_memory < 0 || result->_token.load(std::memory_order_relaxed) < 0) {
		return nullptr;
	}
	if (xpc_bool_get_value(completed)) {
		if (xpc_dictionary_get_value(message, "release")) {
			return nullptr;
		}
	} else {
		result->_release = getFd(message, "release");
		if (result->_release < 0) {
			return nullptr;
		}
	}
	return result;
}

std::unique_ptr<Received> decodePrepared(NSCoder* coder, NSString* key, const Identity& expected)
{
	if (![coder isKindOfClass: [NSXPCCoder class]] || !key) {
		return nullptr;
	}
	return decode([(NSXPCCoder*)coder decodeXPCObjectOfType: XPC_TYPE_DICTIONARY forKey: key], expected);
}

Received::~Received()
{
	if (_memory >= 0)
		close(_memory);
	if (_release >= 0)
		close(_release);
	const int token = _token.exchange(-1, std::memory_order_relaxed);
	if (token >= 0)
		close(token);
}

bool Received::claim()
{
	const int token = _token.exchange(-1, std::memory_order_relaxed);
	if (token < 0) {
		return false;
	}
	unsigned char value = 0;
	ssize_t received;
	do {
		received = recv(token, &value, sizeof(value), MSG_DONTWAIT);
	} while (received < 0 && errno == EINTR);
	close(token);
	return received == sizeof(value) && value == ticket;
}

#if __OBJC2__
namespace {

bool backingInfo(int fd, uint64_t minimumSize, struct stat& info)
{
	// Linux exposes the per-DMA-BUF inode and size through the passed descriptor.
	return fstat(fd, &info) == 0 && info.st_ino != 0 && info.st_size > 0 &&
		static_cast<uint64_t>(info.st_size) >= minimumSize;
}

bool sameAllocation(int localFd, int returnedFd, uint64_t minimumSize)
{
	struct stat local {};
	struct stat returned {};
	return backingInfo(localFd, minimumSize, local) && backingInfo(returnedFd, minimumSize, returned) &&
		local.st_dev == returned.st_dev && local.st_ino == returned.st_ino &&
		local.st_size == returned.st_size;
}

std::shared_ptr<Indium::PrivateCommandBuffer> nativeCommands(id<MTLCommandBuffer> commands)
{
	if (![commands isKindOfClass: [MTLCommandBufferInternal class]]) {
		return nullptr;
	}
	return std::dynamic_pointer_cast<Indium::PrivateCommandBuffer>(
		[(MTLCommandBufferInternal*)commands indiumCommandBuffer]);
}

} // namespace

PeerTexture::PeerTexture(id<MTLTexture> texture, const Layout& layout, int borrowedFd):
	_texture([texture retain]),
	_layout(layout),
	_memory(fcntl(borrowedFd, F_DUPFD_CLOEXEC, 0))
{
}

PeerTexture::~PeerTexture()
{
	if (_memory >= 0) {
		close(_memory);
	}
	@autoreleasepool {
		[_texture release];
	}
}

std::shared_ptr<PeerTexture> PeerTexture::fromExport(id<MTLTexture> texture)
{
	auto root = std::dynamic_pointer_cast<Indium::ConcreteTexture>(MTLTextureGetIndium(texture));
	const auto* exportImage = root ? root->vulkanPeerExport() : nullptr;
	Identity identity {};
	if (!exportImage || !deviceIdentity(root->device(), identity)) {
		return nullptr;
	}
	const auto& backing = exportImage->exported();
	const Layout layout {
		identity, texture.pixelFormat, texture.usage, backing.width, backing.height,
		backing.pitch, backing.offset, backing.size,
	};
	struct stat info {};
	if (backing.modifier != 0 || !valid(layout) || !backingInfo(backing.fd, layout.bytes, info)) {
		return nullptr;
	}
	auto endpoint = std::shared_ptr<PeerTexture>(new PeerTexture(texture, layout, backing.fd));
	return endpoint->_memory >= 0 ? endpoint : nullptr;
}

std::shared_ptr<PeerTexture> PeerTexture::importTexture(Received& parcel, id<MTLCommandBuffer> commands)
{
	auto commandBuffer = nativeCommands(commands);
	id<MTLDevice> device = commands.device;
	if (!commandBuffer || ![device isKindOfClass: [MTLDeviceInternal class]]) {
		return nullptr;
	}
	auto nativeDevice = std::dynamic_pointer_cast<Indium::PrivateDevice>([(MTLDeviceInternal*)device device]);
	const auto& layout = parcel.layout();
	Identity identity {};
	struct stat info {};
	if (!nativeDevice || nativeDevice != commandBuffer->device() ||
		!deviceIdentity(nativeDevice, identity) || !(identity == layout.identity) ||
		!backingInfo(parcel.memoryFd(), layout.bytes, info)) {
		return nullptr;
	}
	auto descriptor = Indium::TextureDescriptor::texture2DDescriptor(
		static_cast<Indium::PixelFormat>(layout.format), layout.width, layout.height, false);
	descriptor.resourceOptions = Indium::ResourceOptions::StorageModePrivate;
	descriptor.usage = static_cast<Indium::TextureUsage>(layout.usage);
	auto texture = nativeDevice->newVulkanPeerTextureWithDMABuf(descriptor, parcel.memoryFd(), layout.offset, layout.pitch);
	if (!texture) {
		return nullptr;
	}
	MTLTextureInternal* wrapper = [[MTLTextureInternal alloc] initWithTexture: texture
	                                                                 device: device
	                                                        resourceOptions: MTLResourceStorageModePrivate];
	if (!wrapper) {
		return nullptr;
	}
	auto endpoint = std::shared_ptr<PeerTexture>(new PeerTexture(wrapper, layout, parcel.memoryFd()));
	wrapper.sharedAllocation = YES;
	[wrapper release];
	if (endpoint->_memory < 0 || !parcel.claim() ||
		!commandBuffer->waitForExternalTexture(texture, parcel.releaseFd())) {
		return nullptr;
	}
	return endpoint;
}

bool PeerTexture::reacquire(Received& parcel, id<MTLCommandBuffer> commands)
{
	auto commandBuffer = nativeCommands(commands);
	const auto& texture = MTLTextureGetIndium(_texture);
	return commandBuffer && texture && _texture.device == commands.device &&
		_layout == parcel.layout() && sameAllocation(_memory, parcel.memoryFd(), _layout.bytes) &&
		parcel.claim() && commandBuffer->waitForExternalTexture(texture, parcel.releaseFd());
}

bool PeerTexture::release(id<MTLCommandBuffer> commands, Publication publication)
{
	auto commandBuffer = nativeCommands(commands);
	const auto& texture = MTLTextureGetIndium(_texture);
	if (!commandBuffer || !texture || !publication || _texture.device != commands.device) {
		return false;
	}
	return commandBuffer->signalExternalTexture(texture,
		[owner = shared_from_this(), publication = std::move(publication)](std::optional<int> sync) {
			xpc_object_t parcel = sync ? create(owner->_layout, owner->_memory, *sync) : nullptr;
			if (sync && *sync >= 0) {
				close(*sync);
			}
			publication(parcel);
		});
}
#endif

} // namespace MTLTextureHandoff
#endif
