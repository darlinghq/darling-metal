// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0
//
// Host check of the helpers behind -[MTLDevice name], registryID, supportsFamily: and
// supportsFeatureSet:. Build and run from the repository root:
//
//   c++ -std=c++17 -Iprivate-include test/device-info/device-info.cpp -o device-info && ./device-info

#include <Metal/MTLDeviceInfo.h>

#include <cstdio>
#include <string>

namespace {

unsigned failures = 0;

void report(bool ok, const std::string& what) {
	std::printf("%s %s\n", ok ? "PASS" : "FAIL", what.c_str());
	failures += !ok;
}

void expectName(const char* vulkan, const char* expected) {
	auto actual = MTLDeviceInfo::metalNameFromVulkanName(vulkan);
	report(actual == expected, std::string("name \"") + (vulkan ? vulkan : "(null)") + "\" -> \"" + actual + "\" (expected \"" + expected + "\")");
}

}

int main() {
	expectName("AMD Radeon RX 6800 XT (RADV NAVI21)", "AMD Radeon RX 6800 XT");
	expectName("AMD Radeon Graphics (RADV RENOIR)", "AMD Radeon Graphics");
	expectName("Intel(R) UHD Graphics 630 (CML GT2)", "Intel UHD Graphics 630");
	expectName("Intel(R) Arc(TM) A770 Graphics (DG2)", "Intel Arc A770 Graphics");
	expectName("NVIDIA GeForce RTX 4090", "NVIDIA GeForce RTX 4090");
	expectName("llvmpipe (LLVM 19.1.7, 256 bits)", "llvmpipe");
	expectName("  AMD   Radeon\tRX 7900 XTX  (RADV NAVI31) ", "AMD Radeon RX 7900 XTX");
	expectName("Foo GPU (driver (nested) x)", "Foo GPU");
	expectName("Foo (Bar) GPU", "Foo (Bar) GPU");
	expectName("(RADV NAVI21)", "(RADV NAVI21)");
	expectName("Broken (unbalanced", "Broken (unbalanced");
	expectName("(R)(TM)", "(R)(TM)");
	expectName("   ", MTLDeviceInfo::kFallbackName);
	expectName("", MTLDeviceInfo::kFallbackName);
	expectName(nullptr, MTLDeviceInfo::kFallbackName);

	std::array<uint8_t, 16> a {};
	std::array<uint8_t, 16> b {};
	b[15] = 1;
	report(MTLDeviceInfo::registryIDFromUUID(a) != 0 && MTLDeviceInfo::registryIDFromUUID(b) != 0, "registry IDs are non-zero");
	report(MTLDeviceInfo::registryIDFromUUID(a) != MTLDeviceInfo::registryIDFromUUID(b), "different UUIDs give different registry IDs");
	report(MTLDeviceInfo::registryIDFromUUID(b) == MTLDeviceInfo::registryIDFromUUID(b), "a UUID always gives the same registry ID");

	// the Qualcomm PCI vendor ID 0x5143 and a Khronos vendor ID that is wider than 16 bits
	auto qualcomm = MTLDeviceInfo::pciIDBytes(0x5143);
	report(qualcomm[0] == 0x43 && qualcomm[1] == 0x51 && qualcomm[2] == 0 && qualcomm[3] == 0, "a PCI id is 4 little-endian bytes");
	auto mesa = MTLDeviceInfo::pciIDBytes(0x10005);
	report(mesa[0] == 0x05 && mesa[1] == 0x00 && mesa[2] == 0x01 && mesa[3] == 0, "an id wider than 16 bits keeps its upper bytes");

	// MTLGPUFamily values from Metal's MTLDevice.h
	bool families = true;
	for (long family: { 2001L, 2002L, 3001L, 3002L, 3003L }) {
		families = families && MTLDeviceInfo::supportsFamily(family);
	}
	for (long family: { 0L, 1001L, 1007L, 1011L, 2003L, 3004L, 4001L, 4002L, 5001L, 5002L, -1L }) {
		families = families && !MTLDeviceInfo::supportsFamily(family);
	}
	report(families, "Mac1, Mac2 and Common1-3 only");

	// MTLFeatureSet values from Metal's MTLDevice.h
	bool featureSets = true;
	for (unsigned long featureSet = 10000; featureSet <= 10005; ++featureSet) {
		featureSets = featureSets && MTLDeviceInfo::supportsFeatureSet(featureSet);
	}
	for (unsigned long featureSet: { 0UL, 16UL, 9999UL, 10006UL, 30000UL }) {
		featureSets = featureSets && !MTLDeviceInfo::supportsFeatureSet(featureSet);
	}
	report(featureSets, "the macOS feature sets only");

	// MTLDeviceLocation values from Metal's MTLDevice.h; Indium::DeviceType order: Other,
	// IntegratedGPU, DiscreteGPU, VirtualGPU, CPU
	report(MTLDeviceInfo::locationForDeviceType(1) == 0, "an integrated GPU is built in");
	report(MTLDeviceInfo::locationForDeviceType(2) == 1, "a discrete GPU is in a slot");
	report(MTLDeviceInfo::locationForDeviceType(0) == ~0ul && MTLDeviceInfo::locationForDeviceType(3) == ~0ul
		&& MTLDeviceInfo::locationForDeviceType(4) == ~0ul && MTLDeviceInfo::locationForDeviceType(-1) == ~0ul,
		"other devices have no location");
	report(MTLDeviceInfo::locationNumberForDeviceType(1, true) == 0 && MTLDeviceInfo::locationNumberForDeviceType(1, false) == 1,
		"a built-in GPU's location number is 0 when low power and 1 otherwise");
	report(MTLDeviceInfo::locationNumberForDeviceType(2, false) == 0 && MTLDeviceInfo::locationNumberForDeviceType(4, false) == 0,
		"other locations have location number 0");

	// F6: texture creation failure formatting and deduplication
	{
		MTLDeviceInfo::TextureFailureDescriptor d { 70, 2, 1280, 720, 1, 0x5, 4, 2 };
		auto msg = MTLDeviceInfo::formatTextureCreationFailure(d, "vkCreateImage failed");
		report(msg == "MTLDevice: newTextureWithDescriptor failed (vkCreateImage failed) for pixelFormat=70 type=2 size=1280x720x1 usage=0x5 sampleCount=4 storageMode=2",
			"texture creation failure formats reason and descriptor fields");
		auto emptyReason = MTLDeviceInfo::formatTextureCreationFailure(d, nullptr);
		report(emptyReason.find("(unknown error)") != std::string::npos, "null reason formats as unknown error");

		MTLDeviceInfo::TextureFailureLogGate gate;
		report(gate.shouldLog(d, "unsupported format"), "first failure is logged");
		MTLDeviceInfo::TextureFailureDescriptor resized = d;
		resized.width = 640;
		resized.height = 480;
		report(!gate.shouldLog(resized, "unsupported format"), "same failure at different size is deduplicated");
		report(gate.shouldLog(d, "unsupported sample count"), "different error text is logged");
		MTLDeviceInfo::TextureFailureDescriptor otherFmt = d;
		otherFmt.pixelFormat = 80;
		report(gate.shouldLog(otherFmt, "unsupported format"), "different pixelFormat is logged");

		MTLDeviceInfo::TextureFailureLogGate capped;
		size_t logged = 0;
		for (unsigned long i = 0; i < MTLDeviceInfo::TextureFailureLogGate::kMaxEntries + 10; ++i) {
			MTLDeviceInfo::TextureFailureDescriptor x = d;
			x.pixelFormat = i;
			logged += capped.shouldLog(x, "fail") ? 1 : 0;
		}
		report(logged == MTLDeviceInfo::TextureFailureLogGate::kMaxEntries, "log gate caps distinct entries");
	}

	return failures ? 1 : 0;
}
