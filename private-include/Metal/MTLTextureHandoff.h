// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#pragma once

#import <Metal/MTLTexture.h>
#import <xpc/xpc.h>

#if DARLING_METAL_ENABLED
#include <array>
#include <atomic>
#include <functional>
#include <memory>

@protocol MTLCommandBuffer;

namespace Indium {
	class Device;
}

namespace MTLTextureHandoff {
	struct Identity {
		std::array<uint8_t, 16> device;
		std::array<uint8_t, 16> driver;
		bool operator==(const Identity& other) const { return device == other.device && driver == other.driver; }
	};

	struct Layout {
		Identity identity;
		MTLPixelFormat format;
		MTLTextureUsage usage;
		uint32_t width;
		uint32_t height;
		uint32_t pitch;
		uint32_t offset;
		uint64_t bytes;

		bool operator==(const Layout& other) const {
			return identity == other.identity && format == other.format && usage == other.usage &&
				width == other.width && height == other.height && pitch == other.pitch &&
				offset == other.offset && bytes == other.bytes;
		}
	};

	bool deviceIdentity(const std::shared_ptr<Indium::Device>& device, Identity& identity);

	// Packages an already released linear image. The caller supplies the actual release sync file
	// or -1 after verified completion. XPC duplicates the borrowed descriptors. A socket token
	// can be claimed once across every copy of the message.
	xpc_object_t create(const Layout& layout, int memoryFd, int releaseFd);
	bool encodePrepared(NSCoder* coder, NSString* key, xpc_object_t message);

	class Received {
	public:
		~Received();
		const Layout& layout() const { return _layout; }
		int memoryFd() const { return _memory; }
		int releaseFd() const { return _release; }

		// Call after validation and before any queue acquire. A successful claim consumes the
		// transferred right; failure to import or submit afterwards does not restore ownership.
		bool claim();

	private:
		friend std::unique_ptr<Received> decode(xpc_object_t message, const Identity& expected);
		explicit Received(const Layout& layout): _layout(layout) {}

		Layout _layout;
		int _memory = -1;
		int _release = -1;
		std::atomic<int> _token {-1};
		Received(const Received&) = delete;
		Received& operator=(const Received&) = delete;
	};

	std::unique_ptr<Received> decode(xpc_object_t message, const Identity& expected);
	std::unique_ptr<Received> decodePrepared(NSCoder* coder, NSString* key, const Identity& expected);

#if __OBJC2__
	/** Holds one local GPU root and its backing capability for repeated transfer. */
	class PeerTexture: public std::enable_shared_from_this<PeerTexture> {
	public:
		static std::shared_ptr<PeerTexture> fromExport(id<MTLTexture> texture);
		static std::shared_ptr<PeerTexture> importTexture(Received& parcel, id<MTLCommandBuffer> commands);
		~PeerTexture();

		// The wrapper and its pixel allocation live for the lifetime of this endpoint.
		id<MTLTexture> texture() const { return _texture; }

		// A return attaches the acquire to this same root. Invalid layouts and unrelated
		// allocations are refused before the one-shot token is consumed.
		bool reacquire(Received& parcel, id<MTLCommandBuffer> commands);

		// Register a release at the end of the actual Metal command buffer. The callback
		// runs on Indium's submission thread with an owned XPC dictionary or nullptr.
		using Publication = std::function<void(xpc_object_t)>;
		bool release(id<MTLCommandBuffer> commands, Publication publication);

	private:
		PeerTexture(id<MTLTexture> texture, const Layout& layout, int borrowedFd);
		PeerTexture(const PeerTexture&) = delete;
		PeerTexture& operator=(const PeerTexture&) = delete;

		id<MTLTexture> _texture;
		Layout _layout;
		int _memory;
	};
#endif
}
#endif
