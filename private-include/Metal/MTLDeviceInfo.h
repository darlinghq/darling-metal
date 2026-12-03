// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#ifndef _METAL_MTLDEVICEINFO_H_
#define _METAL_MTLDEVICEINFO_H_

// Helpers for the values MTLDevice reports about a GPU. Plain C++ (no Objective-C, Vulkan or
// Indium), so test/device-info can check them on the host.

#include <array>
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <set>
#include <string>
#include <tuple>

namespace MTLDeviceInfo {

// Used when the Vulkan name has no characters at all.
static constexpr const char* kFallbackName = "Vulkan Device";

static inline bool isSpace(char c) {
	return c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\f' || c == '\v';
}

// Collapses runs of whitespace into one space and trims both ends.
static inline std::string collapseWhitespace(const std::string& text) {
	std::string out;
	bool pendingSpace = false;
	for (char c: text) {
		if (isSpace(c)) {
			pendingSpace = !out.empty();
			continue;
		}
		if (pendingSpace) {
			out.push_back(' ');
			pendingSpace = false;
		}
		out.push_back(c);
	}
	return out;
}

static inline char lower(char c) {
	return (c >= 'A' && c <= 'Z') ? static_cast<char>(c - 'A' + 'a') : c;
}

// Removes "(R)" and "(TM)" in any letter case.
static inline std::string removeTrademarks(const std::string& text) {
	std::string out;
	for (size_t i = 0; i < text.size();) {
		if (text[i] == '(') {
			if (i + 2 < text.size() && lower(text[i + 1]) == 'r' && text[i + 2] == ')') {
				i += 3;
				continue;
			}
			if (i + 3 < text.size() && lower(text[i + 1]) == 't' && lower(text[i + 2]) == 'm' && text[i + 3] == ')') {
				i += 4;
				continue;
			}
		}
		out.push_back(text[i++]);
	}
	return out;
}

// Drops one trailing parenthesised group, the driver's annotation (" (RADV NAVI21)",
// " (CML GT2)", " (LLVM 19.1.7, 256 bits)"), unless it is the whole name. Expects collapsed
// whitespace.
static inline std::string removeTrailingGroup(const std::string& text) {
	if (text.empty() || text.back() != ')') {
		return text;
	}
	int depth = 0;
	for (size_t i = text.size(); i-- > 0;) {
		if (text[i] == ')') {
			++depth;
		} else if (text[i] == '(' && --depth == 0) {
			std::string prefix = collapseWhitespace(text.substr(0, i));
			return prefix.empty() ? text : prefix;
		}
	}
	return text; // unbalanced: leave it alone
}

// The name of a GPU as Metal reports it, from VkPhysicalDeviceProperties::deviceName: the
// marketing name without trademark signs or the driver's annotation, e.g.
// "AMD Radeon RX 6800 XT (RADV NAVI21)" -> "AMD Radeon RX 6800 XT".
static inline std::string metalNameFromVulkanName(const char* vulkanName) {
	std::string raw = vulkanName ? vulkanName : "";
	std::string cleaned = removeTrailingGroup(collapseWhitespace(removeTrademarks(raw)));
	if (!cleaned.empty()) {
		return cleaned;
	}
	std::string rawTrimmed = collapseWhitespace(raw);
	return rawTrimmed.empty() ? std::string(kFallbackName) : rawTrimmed;
}

// A registry ID for a device from its Vulkan device UUID. Like the IORegistry ID on macOS it is the
// same in every process and differs between devices; it is never 0.
static inline uint64_t registryIDFromUUID(const std::array<uint8_t, 16>& uuid) {
	// FNV-1a over the 16 bytes
	uint64_t hash = 0xcbf29ce484222325ull;
	for (uint8_t byte: uuid) {
		hash ^= byte;
		hash *= 0x100000001b3ull;
	}
	return hash != 0 ? hash : 1;
}

// A PCI id (VkPhysicalDeviceProperties::vendorID or deviceID) as the 4 little-endian bytes that the
// "vendor-id" and "device-id" properties of an IOPCIDevice hold, which is what a WebGPU implementation reads
// from the IORegistry entry of a device.
static inline std::array<uint8_t, 4> pciIDBytes(uint32_t id) {
	return { static_cast<uint8_t>(id), static_cast<uint8_t>(id >> 8), static_cast<uint8_t>(id >> 16), static_cast<uint8_t>(id >> 24) };
}

// GPU families (MTLGPUFamily values) the device reports. Only the families whose features Indium
// implements: the Mac families and the Common families every Metal GPU has. The Apple families
// (Apple-silicon features such as tile shading and imageblocks), Metal3/Metal4 and Mac Catalyst are
// not claimed.
static inline bool supportsFamily(long family) {
	switch (family) {
		case 2001: // MTLGPUFamilyMac1
		case 2002: // MTLGPUFamilyMac2
		case 3001: // MTLGPUFamilyCommon1
		case 3002: // MTLGPUFamilyCommon2
		case 3003: // MTLGPUFamilyCommon3
			return true;
		default:
			return false;
	}
}

// Feature sets (MTLFeatureSet values) the device reports: the macOS ones that the claimed families
// correspond to. iOS and tvOS feature sets are not claimed.
static inline bool supportsFeatureSet(unsigned long featureSet) {
	switch (featureSet) {
		case 10000: // MTLFeatureSet_macOS_GPUFamily1_v1
		case 10001: // MTLFeatureSet_macOS_GPUFamily1_v2
		case 10002: // MTLFeatureSet_macOS_ReadWriteTextureTier2
		case 10003: // MTLFeatureSet_macOS_GPUFamily1_v3
		case 10004: // MTLFeatureSet_macOS_GPUFamily1_v4
		case 10005: // MTLFeatureSet_macOS_GPUFamily2_v1
			return true;
		default:
			return false;
	}
}

// MTLDeviceLocation values for the kind of Vulkan device (Indium::DeviceType order: Other,
// IntegratedGPU, DiscreteGPU, VirtualGPU, CPU). A GPU integrated into the machine is built in and
// a discrete one is taken to sit in a slot (Vulkan cannot tell an external GPU apart); a virtual or
// software device has no location.
static constexpr unsigned long kLocationBuiltIn = 0;
static constexpr unsigned long kLocationSlot = 1;
static constexpr unsigned long kLocationUnspecified = ~0ul;

static inline unsigned long locationForDeviceType(int deviceType) {
	switch (deviceType) {
		case 1: return kLocationBuiltIn;
		case 2: return kLocationSlot;
		default: return kLocationUnspecified;
	}
}

// MTLDevice.locationNumber: for a built-in GPU 0 when it is the low-power one and 1 otherwise; a
// slot number cannot be told through Vulkan, so every other location reports 0.
static inline unsigned long locationNumberForDeviceType(int deviceType, bool lowPower) {
	return locationForDeviceType(deviceType) == kLocationBuiltIn && !lowPower ? 1 : 0;
}

// Plain descriptor fields for diagnosing a failed -[MTLDevice newTextureWithDescriptor:] call.
struct TextureFailureDescriptor {
	unsigned long pixelFormat = 0;
	unsigned long textureType = 0;
	unsigned long width = 0;
	unsigned long height = 0;
	unsigned long depth = 0;
	unsigned long usage = 0;
	unsigned long sampleCount = 0;
	unsigned long storageMode = 0;
};

static inline std::string formatTextureCreationFailure(const TextureFailureDescriptor& desc, const char* reason) {
	const char* why = (reason && reason[0] != '\0') ? reason : "unknown error";
	char buf[256];
	std::snprintf(buf, sizeof(buf),
		"pixelFormat=%lu type=%lu size=%lux%lux%lu usage=0x%lx sampleCount=%lu storageMode=%lu",
		desc.pixelFormat, desc.textureType, desc.width, desc.height, desc.depth,
		desc.usage, desc.sampleCount, desc.storageMode);
	return std::string("MTLDevice: newTextureWithDescriptor failed (") + why + ") for " + buf;
}

// Deduplicates texture creation failure logs by descriptor shape (excluding dimensions) and error text,
// capped so repeated failures from a render loop neither spam the log nor grow unbounded.
class TextureFailureLogGate {
public:
	static constexpr size_t kMaxEntries = 64;

	bool shouldLog(const TextureFailureDescriptor& desc, const char* reason) {
		if (_seen.size() >= kMaxEntries) {
			return false;
		}
		std::string why = (reason && reason[0] != '\0') ? reason : "unknown error";
		Key key { desc.pixelFormat, desc.textureType, desc.usage, desc.sampleCount, desc.storageMode, std::move(why) };
		return _seen.insert(std::move(key)).second;
	}

private:
	using Key = std::tuple<unsigned long, unsigned long, unsigned long, unsigned long, unsigned long, std::string>;
	std::set<Key> _seen;
};

} // namespace MTLDeviceInfo

#endif // _METAL_MTLDEVICEINFO_H_
