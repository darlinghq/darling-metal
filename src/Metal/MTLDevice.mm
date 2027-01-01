// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLDeviceInternal.h>
#import <dispatch/dispatch.h>
#import <Metal/MTLLibraryInternal.h>
#import <Metal/MTLComputePipelineInternal.h>
#import <Metal/MTLCommandQueueInternal.h>
#import <Metal/MTLBufferInternal.h>
#import <Metal/MTLHeapInternal.h>
#import <Metal/MTLLibraryInternal.h>
#import <Metal/stubs.h>
#import <Metal/MTLRenderPipelineInternal.h>
#import <Metal/MTLIndiumErrors.h>
#import <Metal/MTLArgumentInternal.h>
#import <Metal/MTLTextureDescriptorInternal.h>
#import <Metal/MTLTextureInternal.h>
#import <IOSurface/IOSurfaceRef.h>
#import <IOSurface/IOSurfacePriv.h>
#import <Metal/MTLSamplerDescriptorInternal.h>
#import <Metal/MTLSamplerStateInternal.h>
#import <Metal/MTLEventInternal.h>
#import <Metal/MTLFenceInternal.h>
#import <Metal/MTLDepthStencilDescriptorInternal.h>
#import <Metal/MTLDeviceInfo.h>
#import <Metal/MTLCompileOptions.h>
#import <Metal/MTLMSLReflection.h>
#import <Metal/MTLSourceCompileCache.h>
#import <Metal/MTLDiagnostics.h>
#import <Metal/MTLCountersInternal.h>
#import <Metal/MTLBinaryArchiveInternal.h>
#import <Metal/MTLResidencySetInternal.h>
#import <Metal/MTLIndirectCommandBufferInternal.h>
#import <Metal/MTLArgumentEncoderInternal.h>

#include <mslc/mslc.h>
#include <mach/mach_time.h>
#include <IOKit/IOKitLib.h>
#include <os/log.h>
#include <algorithm>
#include <mutex>
#if DARLING_METAL_ENABLED
#include <indium/device.private.hpp>
#include <indium/dynamic-vk.hpp>
#include <indium/library.private.hpp>
#include <Metal/MTLCompilationTasks.h>
#import <Metal/MTLDeviceStorageCapabilities.h>

id<MTLLibrary> MTLNewStitchedLibrary(MTLDeviceInternal* device, MTLStitchedLibraryDescriptor* descriptor, NSError** error);
#endif

#include <dlfcn.h>
#include <functional>
#include <initializer_list>
#include <memory>
#include <mutex>
#include <atomic>
#include <stdlib.h>
#include <string.h>
#include <string>
#include <thread>
#include <unordered_set>
#include <vector>

#if DARLING_METAL_ENABLED
// mslc is a 64-bit-only library (it needs 128-bit integers that the 32-bit slice of this
// framework cannot compile), so Metal does not link it: it is loaded the first time source
// is compiled. In a 32-bit process, or when the library is missing, source compilation is
// reported as unsupported.
namespace {
bool sourceModuleHasInterlock(const uint8_t* spirv, size_t size) {
	const uint32_t mask = Indium::stageIOFeatureBit(Indium::StageIOFeature::PixelInterlock)
		| Indium::stageIOFeatureBit(Indium::StageIOFeature::SampleInterlock);
	return (Indium::spirvDeclaredStageIOFeatures(reinterpret_cast<const uint32_t*>(spirv),
		size / sizeof(uint32_t)) & mask) != 0;
}

struct MslcApi {
	void (*default_options)(MslcOptions*);
	int (*translate)(const char*, size_t, const MslcOptions*, uint8_t**, size_t*, char**, char**);
	int (*translate_libraries)(const MslcSourceUnit*, size_t, uint8_t**, size_t*, char**, char**);
	int (*translate_entry_point)(const char*, size_t, const char*, const MslcOptions*, uint8_t**, size_t*, char**, char**);
	decltype(&mslc_translate_libraries_entry_point) translate_libraries_entry_point;
	void (*free_buffer)(void*);
};

const MslcApi* LoadMslc() {
	static MslcApi api;
	static const MslcApi* loaded = nullptr;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
#if !defined(__i386__)
		void* handle = dlopen("/usr/lib/darling/libmslc.dylib", RTLD_NOW | RTLD_LOCAL);
		if (handle) {
			api.default_options = (void (*)(MslcOptions*)) dlsym(handle, "mslc_default_options");
			api.translate = (int (*)(const char*, size_t, const MslcOptions*, uint8_t**, size_t*, char**, char**)) dlsym(handle, "mslc_translate");
			api.translate_libraries = (int (*)(const MslcSourceUnit*, size_t, uint8_t**, size_t*, char**, char**)) dlsym(handle, "mslc_translate_libraries");
			api.translate_entry_point = (int (*)(const char*, size_t, const char*, const MslcOptions*, uint8_t**, size_t*, char**, char**)) dlsym(handle, "mslc_translate_entry_point");
			api.translate_libraries_entry_point = reinterpret_cast<decltype(api.translate_libraries_entry_point)>(
				dlsym(handle, "mslc_translate_libraries_entry_point"));
			api.free_buffer = (void (*)(void*)) dlsym(handle, "mslc_free");
			if (api.default_options && api.translate && api.free_buffer)
				loaded = &api;
		}
#endif
	});
	return loaded;
}

bool macroNameIsIdentifier(NSString* name) {
	if (name.length == 0) return false;
	const char* utf8 = name.UTF8String;
	if (utf8 == nullptr || !(utf8[0] == '_' || (utf8[0] >= 'a' && utf8[0] <= 'z')
		|| (utf8[0] >= 'A' && utf8[0] <= 'Z'))) return false;
	for (size_t i = 1; utf8[i] != '\0'; i++) {
		if (!(utf8[i] == '_' || (utf8[i] >= 'a' && utf8[i] <= 'z')
			|| (utf8[i] >= 'A' && utf8[i] <= 'Z') || (utf8[i] >= '0' && utf8[i] <= '9'))) return false;
	}
	return true;
}

struct OwnedMslcOptions {
	MslcOptions value {};
	std::vector<std::string> names;
	std::vector<std::string> values;
	std::vector<const char*> namePointers;
	std::vector<const char*> valuePointers;

	OwnedMslcOptions(const MslcApi& api, MTLCompileOptions* options) {
		api.default_options(&value);
		value.maskGridSize = 1;
		for (id key in [options.preprocessorMacros.allKeys sortedArrayUsingSelector: @selector(compare:)]) {
			id object = options.preprocessorMacros[key];
			NSString* string = [object isKindOfClass: [NSString class]] ? object
				: [object isKindOfClass: [NSNumber class]] ? [object stringValue] : nil;
			if (![key isKindOfClass: [NSString class]] || string == nil || [key UTF8String] == nullptr
				|| [string UTF8String] == nullptr) {
				throw std::invalid_argument("a source library has an invalid preprocessor macro");
			}
			if (!macroNameIsIdentifier(key)) continue;
			names.emplace_back([key UTF8String]);
			values.emplace_back([string UTF8String]);
		}
		for (const std::string& name: names) namePointers.push_back(name.c_str());
		for (const std::string& contents: values) valuePointers.push_back(contents.c_str());
		if (!namePointers.empty()) {
			value.macroNames = namePointers.data();
			value.macroValues = valuePointers.data();
			value.macroCount = namePointers.size();
		}
	}
};

void appendCompileField(std::string& key, const void* bytes, size_t length) {
	key.append(reinterpret_cast<const char*>(&length), sizeof(length));
	if (length != 0) key.append(static_cast<const char*>(bytes), length);
}

void appendCompileOptions(std::string& key, const OwnedMslcOptions& options) {
	const MslcOptions& value = options.value;
	const auto scalar = [&](const auto& field) { appendCompileField(key, &field, sizeof(field)); };
	scalar(value.stage);
	scalar(value.localSizeX);
	scalar(value.localSizeY);
	scalar(value.localSizeZ);
	scalar(value.imageSetPolicy);
	scalar(value.maskGridSize);
	scalar(value.storageMipCounts);
	scalar(value.argumentBuffersTier2);
	for (size_t i = 0; i < options.names.size(); ++i) {
		appendCompileField(key, options.names[i].data(), options.names[i].size());
		appendCompileField(key, options.values[i].data(), options.values[i].size());
	}
	appendCompileField(key, nullptr, 0);
}

Indium::FunctionConstantValues linkedConstantValues(MTLFunctionInternal* function,
	const std::shared_ptr<Indium::Function>& linked) {
	Indium::FunctionConstantValues result;
	NSDictionary* byIndex = [function.constantValues constantsByIndex];
	NSDictionary* byName = [function.constantValues constantsByName];
	for (const auto& constant: linked->functionConstants()) {
		NSString* name = [NSString stringWithUTF8String: constant.name.c_str()];
		NSDictionary* entry = byIndex[@(constant.index)] ?: byName[name];
		if (entry == nil) continue;
		const MTLDataType type = static_cast<MTLDataType>([entry[@"type"] unsignedIntegerValue]);
		NSData* data = entry[@"data"];
		size_t componentSize = 0;
		const size_t components = constant.componentCount();
		const MTLDataType expected = MTLFunctionConstantDataType(constant.type, components, &componentSize);
		if (expected == MTLDataTypeNone || type != expected
			|| data.length != componentSize * (components == 3 ? 4 : components)) {
			throw std::invalid_argument("the value for function constant " + constant.name
				+ " does not have the constant's type");
		}
		std::vector<uint64_t> bits(components, 0);
		for (size_t i = 0; i < components; ++i) {
			const uint8_t* component = static_cast<const uint8_t*>(data.bytes) + i * componentSize;
			if (constant.type == Indium::FunctionConstantType::Bool) bits[i] = *component != 0;
			else memcpy(&bits[i], component, componentSize);
		}
		if (components == 1) result.setValue(constant.index, constant.type, bits[0]);
		else result.setVectorValue(constant.index, constant.type, bits);
	}
	return result;
}
}

std::shared_ptr<Indium::Function> MTLFunctionToIndium(
	id<MTLFunction> function, NSArray<id<MTLDynamicLibrary>>* preloadedLibraries)
{
	if (function == nil) return nullptr;
	MTLFunctionInternal* internalFunction = (MTLFunctionInternal*)function;
	MTLLibraryInternal* owner = (MTLLibraryInternal*)internalFunction.metalLibrary;
	NSArray<MTLDynamicLibraryInternal*>* libraries = MTLResolveDynamicLibraries(function, preloadedLibraries);
	if (owner.source == nil) {
		for (MTLDynamicLibraryInternal* dynamic in libraries) {
			if (dynamic.metalLibrary.source != nil) {
				throw std::invalid_argument("source and metallib dynamic libraries cannot be mixed yet (" +
					std::string(dynamic.installName.UTF8String ?: "unnamed library") +
					" is source); a cross-representation linker is missing");
			}
		}
		return internalFunction.function;
	}
	if (libraries.count == 0) return internalFunction.function;

	const MslcApi* mslc = LoadMslc();
	if (mslc == nullptr || mslc->translate_libraries == nullptr) {
		throw std::invalid_argument("source dynamic libraries need mslc multi-library compilation");
	}
	NSData* mainBytes = [owner.source dataUsingEncoding: NSUTF8StringEncoding allowLossyConversion: NO];
	if (mainBytes == nil) throw std::invalid_argument("the main source is not representable in UTF-8");

	std::vector<std::unique_ptr<OwnedMslcOptions>> ownedOptions;
	std::vector<NSData*> sourceBytes;
	std::vector<MslcSourceUnit> units;
	auto device = ((MTLDeviceInternal*)owner.device).device;
	ownedOptions.push_back(std::make_unique<OwnedMslcOptions>(*mslc, owner.sourceOptions));
	ownedOptions.back()->value.argumentBuffersTier2 = device->supportsArgumentBuffersTier2();
	units.push_back(MslcSourceUnit { static_cast<const char*>(mainBytes.bytes), mainBytes.length,
		&ownedOptions.back()->value });
	for (MTLDynamicLibraryInternal* dynamic in libraries) {
		MTLLibraryInternal* sourceLibrary = dynamic.metalLibrary;
		if (sourceLibrary.source == nil) {
			throw std::invalid_argument("source and metallib dynamic libraries cannot be mixed yet (" +
				std::string(dynamic.installName.UTF8String ?: "unnamed library") +
				" has no MSL source); a cross-representation linker is missing");
		}
		NSData* bytes = [sourceLibrary.source dataUsingEncoding: NSUTF8StringEncoding allowLossyConversion: NO];
		if (bytes == nil) throw std::invalid_argument("dynamic library " +
			std::string(dynamic.installName.UTF8String ?: "unnamed library") + " is not representable in UTF-8");
		sourceBytes.push_back(bytes);
		ownedOptions.push_back(std::make_unique<OwnedMslcOptions>(*mslc, sourceLibrary.sourceOptions));
		units.push_back(MslcSourceUnit { static_cast<const char*>(bytes.bytes), bytes.length,
			&ownedOptions.back()->value });
	}

	std::string cacheKey;
	for (size_t i = 0; i < units.size(); ++i) {
		appendCompileField(cacheKey, units[i].source, units[i].sourceLength);
		appendCompileOptions(cacheKey, *ownedOptions[i]);
	}
	const std::string& functionName = internalFunction.function->name();
	appendCompileField(cacheKey, functionName.data(), functionName.size());
	static MTLSourceCompileCache* linkedCompiles = new MTLSourceCompileCache;
	std::string compileFailure;
	auto compiled = linkedCompiles->findOrCompile(cacheKey,
		[&]() -> std::shared_ptr<const MTLSourceCompileCache::Entry> {
			uint8_t* spirv = nullptr;
			size_t spirvSize = 0;
			char* reflection = nullptr;
			char* diagnostic = nullptr;
			int status = mslc->translate_libraries(units.data(), units.size(), &spirv, &spirvSize,
				&reflection, &diagnostic);
			if (status == 0 && mslc->translate_libraries_entry_point && sourceModuleHasInterlock(spirv, spirvSize)) {
				mslc->free_buffer(spirv);
				mslc->free_buffer(reflection);
				mslc->free_buffer(diagnostic);
				spirv = nullptr;
				spirvSize = 0;
				reflection = nullptr;
				diagnostic = nullptr;
				status = mslc->translate_libraries_entry_point(units.data(), units.size(), functionName.c_str(),
					&spirv, &spirvSize, &reflection, &diagnostic);
			}
			std::shared_ptr<MTLSourceCompileCache::Entry> entry;
			if (status == 0) {
				entry = std::make_shared<MTLSourceCompileCache::Entry>();
				if (spirv) entry->spirv.assign(spirv, spirv + spirvSize);
				if (reflection) entry->reflection = reflection;
			} else {
				compileFailure = diagnostic ? diagnostic : "mslc gave no diagnostic";
			}
			mslc->free_buffer(spirv);
			mslc->free_buffer(reflection);
			mslc->free_buffer(diagnostic);
			return entry;
		});
	if (!compiled) throw std::invalid_argument("source dynamic link failed: " + compileFailure);
	const uint8_t* spirv = compiled->spirv.empty() ? nullptr : compiled->spirv.data();
	const size_t spirvSize = compiled->spirv.size();
	const char* reflection = compiled->reflection.empty() ? nullptr : compiled->reflection.c_str();

	Indium::LibraryReflection libraryReflection;
	std::map<std::string, std::string> unusableFunctions;
	NSString* reflectionError = nil;
	if (!MTLReadMSLReflection(reflection, reflection ? strlen(reflection) : 0,
		libraryReflection, unusableFunctions, reflectionError)) {
		throw std::invalid_argument("source dynamic link reflection failed: " +
			std::string(reflectionError.UTF8String ?: "unknown reflection error"));
	}
	std::string indiumError;
	auto library = device->newLibrary(spirv, spirvSize, libraryReflection, &indiumError);
	if (!library) {
		throw std::invalid_argument("source dynamic link produced an unusable module: " + indiumError);
	}
	auto plain = library->newFunction(functionName);
	if (!plain) throw std::invalid_argument("source dynamic link lost function " + functionName);
	const Indium::FunctionConstantValues values = linkedConstantValues(internalFunction, plain);
	std::string specializationError;
	auto linked = library->newFunction(functionName, values, &specializationError);
	if (!linked) throw std::invalid_argument("source dynamic link could not specialize function "
		+ functionName + ": " + specializationError);
	return linked;
}
#endif

MTL_EXTERN const MTLDeviceNotificationName MTLDeviceWasAddedNotification = @"MTLDeviceWasAdded";
MTL_EXTERN const MTLDeviceNotificationName MTLDeviceRemovalRequestedNotification = @"MTLDeviceRemovalRequested";
MTL_EXTERN const MTLDeviceNotificationName MTLDeviceWasRemovedNotification = @"MTLDeviceWasRemoved";

#if DARLING_METAL_ENABLED

static NSMutableArray<MTLDeviceInternal*>* devices = nil;
static dispatch_once_t devicesInitToken = 0;
static MTLDeviceInternal* systemDefaultDevice = nil;

// Platform identity settings (org.darlinghq.platform, as for the rest of the system's identity).
// They are read once, when the device list is made.
static CFPropertyListRef copyPlatformPreference(CFStringRef key) {
	return CFPreferencesCopyValue(key, CFSTR("org.darlinghq.platform"), kCFPreferencesAnyUser, kCFPreferencesCurrentHost);
}

// PreferredGPU: the index of a device in MTLCopyAllDevices() or a part of its name.
static std::string preferredGPU(void) {
	std::string preference;
	CFPropertyListRef value = copyPlatformPreference(CFSTR("PreferredGPU"));
	if (!value) {
		return preference;
	}
	if (CFGetTypeID(value) == CFStringGetTypeID()) {
		preference = [(NSString*)value UTF8String] ?: "";
	} else if (CFGetTypeID(value) == CFNumberGetTypeID()) {
		long long index = -1;
		if (CFNumberGetValue((CFNumberRef)value, kCFNumberLongLongType, &index) && index >= 0) {
			preference = std::to_string(index);
		}
	}
	CFRelease(value);
	return preference;
}

static BOOL copyBoolPreference(CFStringRef key, BOOL* result) {
	CFPropertyListRef value = copyPlatformPreference(key);
	if (!value) {
		return NO;
	}
	BOOL found = NO;
	if (CFGetTypeID(value) == CFBooleanGetTypeID()) {
		*result = CFBooleanGetValue((CFBooleanRef)value);
		found = YES;
	} else if (CFGetTypeID(value) == CFNumberGetTypeID()) {
		long long number = 0;
		if (CFNumberGetValue((CFNumberRef)value, kCFNumberLongLongType, &number)) {
			*result = number != 0;
			found = YES;
		}
	}
	CFRelease(value);
	return found;
}

static void applyPlatformIdentity(MTLDeviceInternal* defaultDevice) {
	CFPropertyListRef name = copyPlatformPreference(CFSTR("GPUName"));
	if (name) {
		if (CFGetTypeID(name) == CFStringGetTypeID() && CFStringGetLength((CFStringRef)name) > 0) {
			[defaultDevice setReportedName: (NSString*)name];
		}
		CFRelease(name);
	}

	CFPropertyListRef memory = copyPlatformPreference(CFSTR("GPUMemoryMB"));
	if (memory) {
		long long megabytes = 0;
		if (CFGetTypeID(memory) == CFNumberGetTypeID() && CFNumberGetValue((CFNumberRef)memory, kCFNumberLongLongType, &megabytes) &&
		    megabytes > 0 && static_cast<unsigned long long>(megabytes) <= UINT64_MAX / (1024 * 1024)) {
			[defaultDevice setReportedWorkingSetSize: static_cast<uint64_t>(megabytes) * 1024 * 1024];
		}
		CFRelease(memory);
	}

	BOOL unifiedMemory = YES;
	if (copyBoolPreference(CFSTR("GPUHasUnifiedMemory"), &unifiedMemory)) {
		for (MTLDeviceInternal* device in devices) {
			[device setReportedUnifiedMemory: unifiedMemory];
		}
	}
}

// Tells iokitd about a device, so that IORegistryEntryIDMatching(registryID) finds an IOAccelerator that holds the
// PCI "vendor-id" and "device-id" Vulkan reports, as the IORegistry of a Mac holds them. WebGPU implementations
// read them there; without them they can only guess the vendor from the device name.
// Uses CoreFoundation directly so callers without an autorelease pool do not leak.
static bool publishToIORegistry(uint64_t registryID, uint32_t vendorID, uint32_t deviceID, bool& errorLogged) {
	io_service_t registry = IOServiceGetMatchingService(kIOMasterPortDefault, IOServiceMatching("DarlingGPURegistry"));
	if (registry == IO_OBJECT_NULL) {
		if (!errorLogged) {
			os_log_error(OS_LOG_DEFAULT, "Metal: iokitd has no DarlingGPURegistry service, the device is not in the IORegistry");
			errorLogged = true;
		}
		return false;
	}

	// a registry ID has all 64 bits, so it is a signed 64-bit number with the same bits, as IORegistryEntryIDMatching() makes it
	int64_t registryIDBits = static_cast<int64_t>(registryID);
	CFNumberRef registryIDNumber = CFNumberCreate(kCFAllocatorDefault, kCFNumberSInt64Type, &registryIDBits);
	auto vendorBytes = MTLDeviceInfo::pciIDBytes(vendorID);
	auto deviceBytes = MTLDeviceInfo::pciIDBytes(deviceID);
	CFDataRef vendorData = CFDataCreate(kCFAllocatorDefault, vendorBytes.data(), vendorBytes.size());
	CFDataRef deviceData = CFDataCreate(kCFAllocatorDefault, deviceBytes.data(), deviceBytes.size());
	if (!registryIDNumber || !vendorData || !deviceData) {
		if (registryIDNumber) CFRelease(registryIDNumber);
		if (vendorData) CFRelease(vendorData);
		if (deviceData) CFRelease(deviceData);
		IOObjectRelease(registry);
		return false;
	}

	const void* keys[3] = { CFSTR("IORegistryEntryID"), CFSTR("vendor-id"), CFSTR("device-id") };
	const void* values[3] = { registryIDNumber, vendorData, deviceData };
	CFDictionaryRef properties = CFDictionaryCreate(
		kCFAllocatorDefault, keys, values, 3,
		&kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
	IOReturn result = properties ? IORegistryEntrySetCFProperties(registry, properties) : kIOReturnNoMemory;
	if (properties) CFRelease(properties);
	CFRelease(deviceData);
	CFRelease(vendorData);
	CFRelease(registryIDNumber);
	IOObjectRelease(registry);
	if (result != kIOReturnSuccess) {
		if (!errorLogged) {
			os_log_error(OS_LOG_DEFAULT, "Metal: iokitd refused to publish the device (0x%x)", result);
			errorLogged = true;
		}
		return false;
	}
	return true;
}

static void ensureDevices(void) {
	dispatch_once(&devicesInitToken, ^{
		ensureMetalInitialized();
		devices = [NSMutableArray new];

		// Indium lists the default device first. Wrapping a device is cheap: Indium creates its
		// Vulkan device only once something is created on it.
		for (const auto& indiumDevice: Indium::copyAllDevices()) {
			MTLDeviceInternal* device = [[MTLDeviceInternal alloc] initWithDevice: indiumDevice];
			[devices addObject: device];
			[device release];
		}

		if (devices.count == 0) {
			return;
		}

		auto chosen = Indium::createSystemDefaultDevice(preferredGPU());
		for (MTLDeviceInternal* device in devices) {
			if (device.device == chosen) {
				systemDefaultDevice = [device retain];
				break;
			}
		}
		if (!systemDefaultDevice) {
			systemDefaultDevice = [devices[0] retain];
		}

		applyPlatformIdentity(systemDefaultDevice);
		MTLDiagnosticsConfigure(devices);
	});
};

void MTLDeviceDestroyAll(void) {
	for (MTLDeviceInternal* device in devices) {
		[device stopPolling];
		[device waitUntilPollingIsStopped];
	}

	if (systemDefaultDevice) {
		[systemDefaultDevice release];
	}

	if (devices) {
		[devices release];
	}
};

#endif

MTL_EXTERN
id<MTLDevice> MTLCreateSystemDefaultDevice(void) {
#if DARLING_METAL_ENABLED
	ensureDevices();
	if (systemDefaultDevice) {
		return [systemDefaultDevice retain];
	}
#endif
	return nil;
};

MTL_EXTERN
NSArray<id<MTLDevice>>* MTLCopyAllDevices(void) {
#if DARLING_METAL_ENABLED
	ensureDevices();
	return [devices copy];
#else
	return [NSArray new];
#endif
};

id<MTLDevice> MTLCopyDeviceForRegistryID(uint64_t registryID) {
#if DARLING_METAL_ENABLED
	if (registryID == 0) {
		return nil;
	}

	ensureDevices();
	for (MTLDeviceInternal* device in devices) {
		// Compare the same UUID-derived ID as registryID without registering unrelated devices.
		if (MTLDeviceInfo::registryIDFromUUID(device.device->deviceUUID()) == registryID) {
			return [device retain];
		}
	}
#endif
	return nil;
}

MTL_EXTERN
NSArray<id<MTLDevice>>* MTLCopyAllDevicesWithObserver(id<NSObject>* observer, MTLDeviceNotificationHandler handler) {
	// TODO: actually use observer
	if (observer) {
		*observer = [NSObject new];
	}
	return MTLCopyAllDevices();
};

static NSError* MSLLibraryError(NSString* reason, MTLLibraryError code) {
	return [NSError errorWithDomain: MTLLibraryErrorDomain
	                           code: code
	                       userInfo: @{
		NSLocalizedDescriptionKey: reason,
	}];
}

MTL_EXTERN
void MTLRemoveDeviceObserver(id<NSObject> observer) {
	// TODO: actually use observer
	[observer release];
};

@implementation MTLDeviceInternal

#if DARLING_METAL_ENABLED

{
	std::thread _pollingThread;
	std::atomic<bool> _stopPolling;
	NSString* _name;
	BOOL _lowPower;
	uint64_t _reportedWorkingSetSize;
	BOOL _unifiedMemory;
	std::unique_ptr<MTLCompilationTasks> _compilationTasks;
	std::mutex _registryMutex;
	bool _registryPublished;
	bool _registryErrorLogged;
}

@synthesize device = _device;

- (instancetype)initWithDevice: (std::shared_ptr<Indium::Device>)device
{
	self = [super init];
	if (self != nil) {
		_device = device;
		_compilationTasks = std::make_unique<MTLCompilationTasks>(
			std::max<NSUInteger>(1, [[NSProcessInfo processInfo] activeProcessorCount]));
		_name = [[NSString alloc] initWithUTF8String: MTLDeviceInfo::metalNameFromVulkanName(_device->name().c_str()).c_str()];

		// On a Mac with automatic graphics switching, the integrated GPU is the low-power one.
		if (_device->deviceType() == Indium::DeviceType::IntegratedGPU) {
			for (const auto& other: Indium::copyAllDevices()) {
				if (other->deviceType() == Indium::DeviceType::DiscreteGPU) {
					_lowPower = YES;
					break;
				}
			}
		}

		// Implementation limit: Indium does not complete the Managed (didModifyRange:,
		// synchronizeResource:) and Private upload paths that applications take on a GPU without
		// unified memory, so every device reports unified memory until they work, unless the
		// GPUHasUnifiedMemory setting says otherwise.
		_unifiedMemory = YES;

		_stopPolling.store(false);
		// The worker holds Indium's device without retaining the Metal object.
		// Joining it before releasing the Metal wrapper lets Indium destroy its
		// logical device before tearing down the Vulkan instance.
		_pollingThread = std::thread([device, stop = &_stopPolling] {
			@autoreleasepool {
				while (!stop->load()) {
					device->pollEvents(UINT64_MAX);
				}
			}
		});
	}
	return self;
}

- (void)dealloc
{
	[self stopPolling];
	[self waitUntilPollingIsStopped];
	[_name release];

	[super dealloc];
}

- (void)stopPolling
{
	if (_pollingThread.joinable() && !_stopPolling.exchange(true)) {
		_device->wakeupEventLoop();
	}
}

- (void)waitUntilPollingIsStopped
{
	if (_pollingThread.joinable()) {
		_pollingThread.join();
	}
}

- (NSString*)name
{
	return _name;
}

- (uint64_t)registryID
{
	uint64_t registryID = MTLDeviceInfo::registryIDFromUUID(_device->deviceUUID());
	// the registry ID is what an application looks the device up by in the IORegistry, so the device is in it by the
	// time the application has the ID
	std::lock_guard<std::mutex> lock(_registryMutex);
	if (!_registryPublished) {
		_registryPublished = publishToIORegistry(registryID, _device->vendorID(), _device->deviceID(), _registryErrorLogged);
	}
	return registryID;
}

- (BOOL)isLowPower
{
	return _lowPower;
}

- (BOOL)isHeadless
{
	// whether a GPU drives no display is not known through Vulkan
	return NO;
}

- (BOOL)isRemovable
{
	// external GPUs are not told apart from internal ones through Vulkan
	return NO;
}

- (BOOL)hasUnifiedMemory
{
	return _unifiedMemory;
}

- (uint64_t)recommendedMaxWorkingSetSize
{
	return _reportedWorkingSetSize != 0 ? _reportedWorkingSetSize : _device->recommendedMaxWorkingSetSize();
}

- (NSUInteger)currentAllocatedSize
{
	return static_cast<NSUInteger>(_device->currentAllocatedSize());
}

- (void)setReportedName: (NSString*)name
{
	NSString* copy = [name copy];
	[_name release];
	_name = copy;
}

- (void)setReportedWorkingSetSize: (uint64_t)size
{
	_reportedWorkingSetSize = size;
}

- (void)setReportedUnifiedMemory: (BOOL)unifiedMemory
{
	_unifiedMemory = unifiedMemory;
}

- (NSUInteger)maxBufferLength
{
	uint64_t length = _device->maxBufferLength();
	return length > NSUIntegerMax ? NSUIntegerMax : static_cast<NSUInteger>(length);
}

- (MTLSize)maxThreadsPerThreadgroup
{
	auto size = _device->maxThreadsPerThreadgroup();
	return MTLSizeMake(size.width, size.height, size.depth);
}

- (NSUInteger)maxThreadgroupMemoryLength
{
	return _device->maxThreadgroupMemoryLength();
}

- (BOOL)isDepth24Stencil8PixelFormatSupported
{
	return _device->supportsDepth24Stencil8PixelFormat();
}

- (BOOL)_supportsShaderByteAddressing
{
	auto device = std::dynamic_pointer_cast<Indium::PrivateDevice>(_device);
	if (!device) {
		return NO;
	}
	const auto& features = device->shaderCapabilityFeatures();
	if (!features.shaderInt64 || !device->supportsFloat32Preservation()) {
		return NO;
	}
	return features.storageBuffer8BitAccess && features.shaderInt8;
}

- (NSString *)_missingMPSShaderFeature
{
	auto device = std::dynamic_pointer_cast<Indium::PrivateDevice>(_device);
	if (!device) return @"Vulkan compute device";
	const auto& capabilities = device->shaderCapabilityFeatures();
	if (!capabilities.storageBuffer8BitAccess) return @"storageBuffer8BitAccess";
	if (!capabilities.shaderInt8) return @"shaderInt8";
	if (!capabilities.shaderInt64) return @"shaderInt64";

	VkPhysicalDeviceVulkan12Features vulkan12 {};
	vulkan12.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_2_FEATURES;
	VkPhysicalDeviceFeatures2 features {};
	features.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_FEATURES_2;
	features.pNext = &vulkan12;
	Indium::DynamicVK::vkGetPhysicalDeviceFeatures2(device->physicalDevice(), &features);
	if (!vulkan12.bufferDeviceAddress) return @"bufferDeviceAddress";

	VkPhysicalDeviceFloatControlsProperties floatControls {};
	floatControls.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_FLOAT_CONTROLS_PROPERTIES;
	VkPhysicalDeviceProperties2 properties {};
	properties.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROPERTIES_2;
	properties.pNext = &floatControls;
	Indium::DynamicVK::vkGetPhysicalDeviceProperties2(device->physicalDevice(), &properties);
	if (!floatControls.shaderSignedZeroInfNanPreserveFloat32) return @"shaderSignedZeroInfNanPreserveFloat32";

	if (![self _supportsFormatlessShaderWrites:MTLPixelFormatRGBA32Float] ||
	    ![self _supportsFormatlessShaderWrites:MTLPixelFormatRG32Float] ||
	    ![self _supportsFormatlessShaderWrites:MTLPixelFormatR32Uint]) {
		return @"VK_FORMAT_FEATURE_2_STORAGE_WRITE_WITHOUT_FORMAT_BIT for MPS working textures";
	}
	return nil;
}

- (BOOL)_supportsFormatlessShaderWrites:(MTLPixelFormat)pixelFormat
{
	auto device = std::dynamic_pointer_cast<Indium::PrivateDevice>(_device);
	if (!device) return NO;
	VkFormat format;
	try {
		format = device->textureVkFormat(static_cast<Indium::PixelFormat>(pixelFormat));
	} catch (const std::exception&) {
		return NO;
	}
	if (format == VK_FORMAT_UNDEFINED) return NO;

	VkFormatProperties3 format3 {};
	format3.sType = VK_STRUCTURE_TYPE_FORMAT_PROPERTIES_3;
	VkFormatProperties2 properties {};
	properties.sType = VK_STRUCTURE_TYPE_FORMAT_PROPERTIES_2;
	properties.pNext = &format3;
	Indium::DynamicVK::vkGetPhysicalDeviceFormatProperties2(device->physicalDevice(), format, &properties);
	constexpr VkFormatFeatureFlags2 required = VK_FORMAT_FEATURE_2_STORAGE_IMAGE_BIT |
		VK_FORMAT_FEATURE_2_STORAGE_WRITE_WITHOUT_FORMAT_BIT;
	return (format3.optimalTilingFeatures & required) == required;
}

- (BOOL)_supportsReadWritePixelFormat:(MTLPixelFormat)pixelFormat
{
	return _device->supportsPixelFormatReadWrite(static_cast<Indium::PixelFormat>(pixelFormat));
}

- (MTLReadWriteTextureTier)readWriteTextureSupport
{
	for (auto format : { Indium::PixelFormat::R32Float, Indium::PixelFormat::R32Uint, Indium::PixelFormat::R32Sint }) {
		if (!_device->supportsPixelFormatReadWrite(format)) {
			return MTLReadWriteTextureTierNone;
		}
	}
	for (auto format : {
		Indium::PixelFormat::RGBA32Float, Indium::PixelFormat::RGBA32Uint, Indium::PixelFormat::RGBA32Sint,
		Indium::PixelFormat::RGBA16Float, Indium::PixelFormat::RGBA16Uint, Indium::PixelFormat::RGBA16Sint,
		Indium::PixelFormat::RGBA8Unorm, Indium::PixelFormat::RGBA8Uint, Indium::PixelFormat::RGBA8Sint,
		Indium::PixelFormat::R16Float, Indium::PixelFormat::R16Uint, Indium::PixelFormat::R16Sint,
		Indium::PixelFormat::R8Unorm, Indium::PixelFormat::R8Uint, Indium::PixelFormat::R8Sint,
	}) {
		if (!_device->supportsPixelFormatReadWrite(format)) {
			return MTLReadWriteTextureTier1;
		}
	}
	return MTLReadWriteTextureTier2;
}

- (BOOL)supportsFamily: (MTLGPUFamily)gpuFamily
{
	return MTLDeviceInfo::supportsFamily(gpuFamily);
}

- (BOOL)supportsFeatureSet: (MTLFeatureSet)featureSet
{
	if (featureSet == MTLFeatureSet_macOS_ReadWriteTextureTier2) {
		return self.readWriteTextureSupport == MTLReadWriteTextureTier2;
	}
	return MTLDeviceInfo::supportsFeatureSet(featureSet);
}

- (BOOL)supportsRasterizationRateMapWithLayerCount: (NSUInteger)layerCount
{
	// See the note in MTLDevice.h.
	return NO;
}

- (BOOL)supportsShaderBarycentricCoordinates
{
	return _device->supportsShaderBarycentricCoordinates();
}

- (BOOL)supports32BitFloatFiltering
{
	for (auto format: { Indium::PixelFormat::R32Float, Indium::PixelFormat::RG32Float, Indium::PixelFormat::RGBA32Float }) {
		if (!_device->supportsPixelFormatSampling(format, true)) {
			return NO;
		}
	}
	return YES;
}

- (BOOL)supports32BitMSAA
{
	for (auto format: { Indium::PixelFormat::R32Float, Indium::PixelFormat::RG32Float, Indium::PixelFormat::RGBA32Float }) {
		if (!_device->supportsPixelFormatMSAA(format, 4)) {
			return NO;
		}
	}
	return YES;
}

- (NSUInteger)maxArgumentBufferSamplerCount
{
	if ([self argumentBuffersSupport] == MTLArgumentBuffersTier2) {
		return 1024;
	}
	return std::min<NSUInteger>(16, _device->maxPerStageDescriptorSamplers());
}

- (NSUInteger)sparseTileSizeInBytes
{
	// the default sparse page is 16 KB
	return [self sparseTileSizeInBytesForSparsePageSize: MTLSparsePageSize16];
}

- (NSUInteger)sparseTileSizeInBytesForSparsePageSize: (MTLSparsePageSize)sparsePageSize
{
	switch (sparsePageSize) {
		case MTLSparsePageSize16:
			return 16 * 1024;
		case MTLSparsePageSize64:
			return 64 * 1024;
		case MTLSparsePageSize256:
			return 256 * 1024;
		default:
			return 16 * 1024;
	}
}

- (MTLSize)sparseTileSizeWithTextureType: (MTLTextureType)textureType pixelFormat: (MTLPixelFormat)pixelFormat sampleCount: (NSUInteger)sampleCount
{
	return [self sparseTileSizeWithTextureType: textureType pixelFormat: pixelFormat sampleCount: sampleCount sparsePageSize: MTLSparsePageSize16];
}

- (MTLSize)sparseTileSizeWithTextureType: (MTLTextureType)textureType pixelFormat: (MTLPixelFormat)pixelFormat sampleCount: (NSUInteger)sampleCount sparsePageSize: (MTLSparsePageSize)sparsePageSize
{
	// Compute tile dimensions from the requested sparse page size and pixel format byte size;
	// returns (0, 0, 0) for invalid/compressed/buffer-backed texture configurations.
	if (sampleCount > UINT32_MAX) {
		return MTLSizeMake(0, 0, 0);
	}
	NSUInteger tileBytes = [self sparseTileSizeInBytesForSparsePageSize: sparsePageSize];
	auto size = _device->sparseTileSize(
		static_cast<Indium::TextureType>(textureType),
		static_cast<Indium::PixelFormat>(pixelFormat),
		static_cast<uint32_t>(sampleCount),
		tileBytes
	);
	return MTLSizeMake(size.width, size.height, size.depth);
}

- (BOOL)shouldMaximizeConcurrentCompilation
{
	return _compilationTasks->maximized();
}

- (MTLCompilationTasks&)compilationTasks
{
	return *_compilationTasks;
}

- (void)setShouldMaximizeConcurrentCompilation: (BOOL)maximize
{
	_compilationTasks->setMaximized(maximize);
}

- (NSUInteger)maximumConcurrentCompilationTaskCount
{
	return _compilationTasks->limit();
}

- (BOOL)supportsBCTextureCompression
{
	for (auto format: {
		Indium::PixelFormat::BC1_RGBA, Indium::PixelFormat::BC2_RGBA, Indium::PixelFormat::BC3_RGBA,
		Indium::PixelFormat::BC4_RUnorm, Indium::PixelFormat::BC5_RGUnorm,
		Indium::PixelFormat::BC6H_RGBUfloat, Indium::PixelFormat::BC7_RGBAUnorm,
	}) {
		if (!_device->supportsPixelFormatSampling(format, false)) {
			return NO;
		}
	}
	return YES;
}

- (BOOL)supportsPullModelInterpolation
{
	return NO;
}

- (BOOL)areProgrammableSamplePositionsSupported
{
	return NO;
}

- (NSUInteger)maxCustomSamplePositions
{
	return 0;
}

- (BOOL)areRasterOrderGroupsSupported
{
	return _device->supportsRasterOrderGroups();
}

- (BOOL)supportsVertexAmplificationCount: (NSUInteger)count
{
	return count == 1;
}

- (BOOL)supportsDynamicLibraries
{
	const MslcApi* mslc = LoadMslc();
	return mslc != nullptr && mslc->translate_libraries != nullptr;
}

- (BOOL)supportsRenderDynamicLibraries
{
	return [self supportsDynamicLibraries];
}

- (BOOL)supportsFunctionPointers
{
	return NO;
}

- (BOOL)supportsFunctionPointersFromRender
{
	return NO;
}

- (BOOL)supportsPrimitiveMotionBlur
{
	return NO;
}

- (BOOL)supportsQueryTextureLOD
{
	auto device = std::dynamic_pointer_cast<Indium::PrivateDevice>(_device);
	return device && device->shaderCapabilityFeatures().imageCubeArray;
}

- (BOOL)supportsRaytracing
{
	return NO;
}

- (BOOL)supportsRaytracingFromRender
{
	return NO;
}

- (BOOL)supportsPlacementSparse
{
	return NO;
}

- (MTLDeviceLocation)location
{
	return static_cast<MTLDeviceLocation>(MTLDeviceInfo::locationForDeviceType(static_cast<int>(_device->deviceType())));
}

- (NSUInteger)locationNumber
{
	return MTLDeviceInfo::locationNumberForDeviceType(static_cast<int>(_device->deviceType()), _lowPower);
}

- (uint64_t)maxTransferRate
{
	return 0;
}

- (NSArray<id<MTLCounterSet>>*)counterSets
{
	NSMutableArray<id<MTLCounterSet>>* result = [NSMutableArray array];

	for (const auto& set: _device->counterSets()) {
		NSMutableArray<id<MTLCounter>>* counters = [NSMutableArray array];
		for (const auto& counter: set.counters) {
			[counters addObject: [[[MTLCounterInternal alloc] initWithName: @(counter.name.c_str())] autorelease]];
		}
		[result addObject: [[[MTLCounterSetInternal alloc] initWithName: @(set.name.c_str()) counters: counters] autorelease]];
	}

	return result;
}

- (BOOL)supportsCounterSampling: (MTLCounterSamplingPoint)samplingPoint
{
	if (samplingPoint > MTLCounterSamplingPointAtBlitBoundary) {
		return NO;
	}
	return _device->supportsCounterSampling(static_cast<Indium::CounterSamplingPoint>(samplingPoint));
}

- (id<MTLCounterSampleBuffer>)newCounterSampleBufferWithDescriptor: (MTLCounterSampleBufferDescriptor*)descriptor
                                                             error: (NSError**)error
{
	Indium::CounterSampleBufferDescriptor indiumDescriptor;
	indiumDescriptor.counterSetName = descriptor.counterSet.name.UTF8String ?: "";
	indiumDescriptor.sampleCount = descriptor.sampleCount;
	indiumDescriptor.label = descriptor.label.UTF8String ?: "";

	Indium::CounterSampleBufferFailure failure;
	auto sampleBuffer = _device->newCounterSampleBuffer(indiumDescriptor, &failure);

	if (!sampleBuffer) {
		if (error) {
			*error = [NSError errorWithDomain: MTLCounterErrorDomain
			                             code: static_cast<NSInteger>(failure.error)
			                         userInfo: @{ NSLocalizedDescriptionKey: @(failure.message.c_str()) }];
		}
		return nil;
	}

	return [[MTLCounterSampleBufferInternal alloc] initWithSampleBuffer: sampleBuffer device: self label: descriptor.label];
}

- (id<MTLBinaryArchive>)newBinaryArchiveWithDescriptor: (MTLBinaryArchiveDescriptor*)descriptor
                                                 error: (NSError**)error
{
	return [[MTLBinaryArchiveInternal alloc] initWithDevice: self url: descriptor.url error: error];
}

- (id<MTLResidencySet>)newResidencySetWithDescriptor: (MTLResidencySetDescriptor*)descriptor
                                               error: (NSError**)error
{
	if (error) {
		*error = nil;
	}
	return [[MTLResidencySetInternal alloc] initWithDevice: self label: descriptor.label initialCapacity: descriptor.initialCapacity];
}

- (MTLArgumentBuffersTier)argumentBuffersSupport
{
	return _device->supportsArgumentBuffersTier2() ? MTLArgumentBuffersTier2 : MTLArgumentBuffersTier1;
}

- (BOOL)supportsTextureSampleCount: (NSUInteger)sampleCount
{
	return sampleCount <= UINT32_MAX && _device->supportsTextureSampleCount(static_cast<uint32_t>(sampleCount));
}

- (id<MTLCommandQueue>)newCommandQueueWithMaxCommandBufferCount: (NSUInteger)maxCommandBufferCount
{
	if (maxCommandBufferCount == 0)
		return nil;
	auto queue = _device->newCommandQueue();
	if (!queue)
		return nil;
	return [[MTLCommandQueueInternal alloc] initWithQueue: queue device: self
	                              maxCommandBufferCount: maxCommandBufferCount];
}

- (id<MTLCommandQueue>)newCommandQueueWithDescriptor: (MTLCommandQueueDescriptor*)descriptor
{
	// Indium has no shader log-state backend.
	if (descriptor == nil || descriptor.logState != nil)
		return nil;
	return [self newCommandQueueWithMaxCommandBufferCount: descriptor.maxCommandBufferCount];
}

- (id<MTLComputePipelineState>)newComputePipelineStateWithDescriptor: (MTLComputePipelineDescriptor*)descriptor
                                                             options: (MTLPipelineOption)options
                                                          reflection: (MTLAutoreleasedComputePipelineReflection*)reflection
                                                               error: (NSError**)error
{
	if (error) {
		*error = nil;
	}
	if (reflection) {
		*reflection = nil;
	}
	// binary archives are this framework's: Indium compiles every pipeline and takes no archive option
	if ((options & MTLPipelineOptionFailOnBinaryArchiveMiss) && descriptor.computeFunction != nil
		&& !MTLBinaryArchivesContainFunctions(descriptor.binaryArchives, @[descriptor.computeFunction], error)) {
		return nil;
	}
	options &= ~MTLPipelineOptionFailOnBinaryArchiveMiss;
	auto pso = MTLCallIndium(error, MTLLibraryErrorInternal, [&]() {
		MTLCompilationTasks::Task task(*_compilationTasks);
		return _device->newComputePipelineState(descriptor.asIndiumDescriptor, static_cast<Indium::PipelineOption>(options), nullptr);
	});
	if (!pso) {
		if (error && !*error) {
			*error = MTLErrorWithCode(MTLLibraryErrorInternal, @"The pipeline could not be created");
		}
		return nil;
	}
	if (reflection) {
		*reflection = [[[MTLComputePipelineReflection alloc] initWithFunction: ((MTLFunctionInternal*)descriptor.computeFunction).function options: options] autorelease];
	}
	return [[MTLComputePipelineStateInternal alloc] initWithState: pso device: self label: descriptor.label];
}

- (id<MTLComputePipelineState>)newComputePipelineStateWithFunction: (id<MTLFunction>)computeFunction 
                                                             error: (NSError**)error
{
	return [self newComputePipelineStateWithFunction: computeFunction
	                                         options: MTLPipelineOptionNone
	                                      reflection: nil
	                                           error: error];
}

- (id<MTLComputePipelineState>)newComputePipelineStateWithFunction: (id<MTLFunction>)computeFunction 
                                                           options: (MTLPipelineOption)options 
                                                        reflection: (MTLAutoreleasedComputePipelineReflection*)reflection 
                                                             error: (NSError**)error
{
	if (error) {
		*error = nil;
	}
	if (reflection) {
		*reflection = nil;
	}
	// without a descriptor there are no binary archives to look in, so the pipeline is compiled
	options &= ~MTLPipelineOptionFailOnBinaryArchiveMiss;
	MTLComputePipelineDescriptor* descriptor = [[MTLComputePipelineDescriptor new] autorelease];
	descriptor.computeFunction = computeFunction;
	return [self newComputePipelineStateWithDescriptor: descriptor options: options reflection: reflection error: error];
}

- (id<MTLRenderPipelineState>)newRenderPipelineStateWithMeshDescriptor: (MTLMeshRenderPipelineDescriptor*)descriptor
                                                               options: (MTLPipelineOption)options
                                                            reflection: (MTLAutoreleasedRenderPipelineReflection*)reflection
                                                                 error: (NSError**)error
{
	if (reflection) {
		*reflection = nil;
	}
	if (error) {
		*error = nil;
	}
	if (descriptor != nil && !std::static_pointer_cast<Indium::PrivateDevice>(_device)->meshShaderEnabled()) {
		MTLSetError(error, MTLLibraryErrorUnsupported, @"Mesh render pipelines need VK_EXT_mesh_shader with taskShader and meshShader");
		return nil;
	}
	if (descriptor == nil || descriptor.meshFunction == nil) {
		if (error) {
			*error = MTLErrorWithCode(MTLLibraryErrorInternal, @"A mesh render pipeline needs a mesh function");
		}
		return nil;
	}
	if (options & MTLPipelineOptionFailOnBinaryArchiveMiss) {
		NSMutableArray<id<MTLFunction>>* functions = [NSMutableArray arrayWithObject: descriptor.meshFunction];
		if (descriptor.objectFunction != nil) [functions addObject: descriptor.objectFunction];
		if (descriptor.fragmentFunction != nil) [functions addObject: descriptor.fragmentFunction];
		if (!MTLBinaryArchivesContainFunctions(descriptor.binaryArchives, functions, error)) {
			return nil;
		}
	}
	auto pso = MTLCallIndium(error, MTLLibraryErrorInternal, [&]() {
		MTLCompilationTasks::Task task(*_compilationTasks);
		return _device->newRenderPipelineState([descriptor asIndiumDescriptor]);
	});
	if (!pso) {
		if (error && !*error) {
			*error = MTLErrorWithCode(MTLLibraryErrorInternal, @"The mesh render pipeline could not be created");
		}
		return nil;
	}
	if (reflection) {
		*reflection = [[[MTLRenderPipelineReflection alloc]
			initWithObjectFunction: ((MTLFunctionInternal*)descriptor.objectFunction).function
			meshFunction: ((MTLFunctionInternal*)descriptor.meshFunction).function
			fragmentFunction: ((MTLFunctionInternal*)descriptor.fragmentFunction).function
			options: options] autorelease];
	}
	return [[MTLRenderPipelineStateInternal alloc] initWithState: pso device: self label: descriptor.label];
}

- (id<MTLRenderPipelineState>)newRenderPipelineStateWithDescriptor: (MTLRenderPipelineDescriptor*)descriptor
                                                             error: (NSError**)error
{
	return [self newRenderPipelineStateWithDescriptor: descriptor options: MTLPipelineOptionNone reflection: nil error: error];
}

- (id<MTLRenderPipelineState>)newRenderPipelineStateWithDescriptor: (MTLRenderPipelineDescriptor*)descriptor
                                                           options: (MTLPipelineOption)options
                                                        reflection: (MTLAutoreleasedRenderPipelineReflection*)reflection
                                                             error: (NSError**)error
{
	if (reflection) {
		*reflection = nil;
	}
	if (error) {
		*error = nil;
	}
	if ((options & MTLPipelineOptionFailOnBinaryArchiveMiss) && descriptor.vertexFunction != nil) {
		NSMutableArray<id<MTLFunction>>* functions = [NSMutableArray arrayWithObject: descriptor.vertexFunction];
		if (descriptor.fragmentFunction != nil) {
			[functions addObject: descriptor.fragmentFunction];
		}
		if (!MTLBinaryArchivesContainFunctions(descriptor.binaryArchives, functions, error)) {
			return nil;
		}
	}
	auto pso = MTLCallIndium(error, MTLLibraryErrorInternal, [&]() {
		MTLCompilationTasks::Task task(*_compilationTasks);
		return _device->newRenderPipelineState([descriptor asIndiumDescriptor]);
	});
	if (!pso) {
		if (error && !*error) {
			*error = MTLErrorWithCode(MTLLibraryErrorInternal, @"The pipeline could not be created");
		}
		return nil;
	}
	if (reflection) {
		*reflection = [[[MTLRenderPipelineReflection alloc] initWithVertexFunction: ((MTLFunctionInternal*)descriptor.vertexFunction).function
		                                                         fragmentFunction: ((MTLFunctionInternal*)descriptor.fragmentFunction).function
		                                                                  options: options] autorelease];
	}
	return [[MTLRenderPipelineStateInternal alloc] initWithState: pso device: self label: descriptor.label];
}

// The asynchronous variants: the pipeline state is made on a global queue, so the handler runs on a thread other
// than the caller's, and is called exactly once whether the creation worked or not. The arguments are
// captured when the method is called (descriptors are copied, as the caller may change them right after).

- (void)newComputePipelineStateWithFunction: (id<MTLFunction>)computeFunction
                          completionHandler: (MTLNewComputePipelineStateCompletionHandler)completionHandler
{
	MTLNewComputePipelineStateCompletionHandler handler = [completionHandler copy];
	id<MTLFunction> function = [computeFunction retain];
	dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
		@autoreleasepool {
			NSError* error = nil;
			id<MTLComputePipelineState> state = [self newComputePipelineStateWithFunction: function error: &error];
			handler(state, state ? nil : error);
			[state release];
		}
		[function release];
		[handler release];
	});
}

- (void)newComputePipelineStateWithFunction: (id<MTLFunction>)computeFunction
                                    options: (MTLPipelineOption)options
                          completionHandler: (MTLNewComputePipelineStateWithReflectionCompletionHandler)completionHandler
{
	MTLNewComputePipelineStateWithReflectionCompletionHandler handler = [completionHandler copy];
	id<MTLFunction> function = [computeFunction retain];
	dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
		@autoreleasepool {
			NSError* error = nil;
			MTLAutoreleasedComputePipelineReflection reflection = nil;
			id<MTLComputePipelineState> state = [self newComputePipelineStateWithFunction: function options: options reflection: &reflection error: &error];
			handler(state, state ? reflection : nil, state ? nil : error);
			[state release];
		}
		[function release];
		[handler release];
	});
}

- (void)newComputePipelineStateWithDescriptor: (MTLComputePipelineDescriptor*)descriptor
                                      options: (MTLPipelineOption)options
                            completionHandler: (MTLNewComputePipelineStateWithReflectionCompletionHandler)completionHandler
{
	MTLNewComputePipelineStateWithReflectionCompletionHandler handler = [completionHandler copy];
	MTLComputePipelineDescriptor* copy = [descriptor copy];
	dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
		@autoreleasepool {
			NSError* error = nil;
			MTLAutoreleasedComputePipelineReflection reflection = nil;
			id<MTLComputePipelineState> state = [self newComputePipelineStateWithDescriptor: copy options: options reflection: &reflection error: &error];
			handler(state, state ? reflection : nil, state ? nil : error);
			[state release];
		}
		[copy release];
		[handler release];
	});
}

- (void)newRenderPipelineStateWithDescriptor: (MTLRenderPipelineDescriptor*)descriptor
                           completionHandler: (MTLNewRenderPipelineStateCompletionHandler)completionHandler
{
	MTLNewRenderPipelineStateCompletionHandler handler = [completionHandler copy];
	MTLRenderPipelineDescriptor* copy = [descriptor copy];
	dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
		@autoreleasepool {
			NSError* error = nil;
			id<MTLRenderPipelineState> state = [self newRenderPipelineStateWithDescriptor: copy error: &error];
			handler(state, state ? nil : error);
			[state release];
		}
		[copy release];
		[handler release];
	});
}

- (void)newRenderPipelineStateWithDescriptor: (MTLRenderPipelineDescriptor*)descriptor
                                     options: (MTLPipelineOption)options
                           completionHandler: (MTLNewRenderPipelineStateWithReflectionCompletionHandler)completionHandler
{
	MTLNewRenderPipelineStateWithReflectionCompletionHandler handler = [completionHandler copy];
	MTLRenderPipelineDescriptor* copy = [descriptor copy];
	dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
		@autoreleasepool {
			NSError* error = nil;
			MTLAutoreleasedRenderPipelineReflection reflection = nil;
			id<MTLRenderPipelineState> state = [self newRenderPipelineStateWithDescriptor: copy options: options reflection: &reflection error: &error];
			handler(state, state ? reflection : nil, state ? nil : error);
			[state release];
		}
		[copy release];
		[handler release];
	});
}

static void logTextureCreationFailure(MTLTextureDescriptor* descriptor, const char* reason) {
	MTLDeviceInfo::TextureFailureDescriptor info {};
	if (descriptor != nil) {
		info.pixelFormat = static_cast<unsigned long>(descriptor.pixelFormat);
		info.textureType = static_cast<unsigned long>(descriptor.textureType);
		info.width = static_cast<unsigned long>(descriptor.width);
		info.height = static_cast<unsigned long>(descriptor.height);
		info.depth = static_cast<unsigned long>(descriptor.depth);
		info.usage = static_cast<unsigned long>(descriptor.usage);
		info.sampleCount = static_cast<unsigned long>(descriptor.sampleCount);
		info.storageMode = static_cast<unsigned long>(descriptor.storageMode);
	}
	static std::mutex logMutex;
	static MTLDeviceInfo::TextureFailureLogGate gate;
	{
		std::lock_guard<std::mutex> lock(logMutex);
		if (!gate.shouldLog(info, reason)) {
			return;
		}
	}
	std::string message = MTLDeviceInfo::formatTextureCreationFailure(info, reason);
	@autoreleasepool {
		NSLog(@"%s", message.c_str());
	}
}

- (id<MTLTexture>)newTextureWithDescriptor: (MTLTextureDescriptor*)descriptor
{
	// indium reports a texture the device cannot make (an unsupported format, usage or sample count) by
	// throwing; the method's contract is a nil texture. Log once per distinct failure so driver gaps are visible.
	std::shared_ptr<Indium::Texture> texture;
	try {
		texture = _device->newTexture([descriptor asIndiumDescriptor]);
	} catch (const std::exception& e) {
		logTextureCreationFailure(descriptor, e.what());
		return nil;
	}
	if (!texture) {
		return nil;
	}
	return [[MTLTextureInternal alloc] initWithTexture: texture device: self resourceOptions: descriptor.resourceOptions];
}

- (id<MTLTexture>)newSharedTextureWithDescriptor: (MTLTextureDescriptor*)descriptor
{
	if (descriptor == nil || descriptor.storageMode != MTLStorageModePrivate) {
		return nil;
	}
	auto device = std::dynamic_pointer_cast<Indium::PrivateDevice>(_device);
	auto backing = device ? device->newVulkanPeerTextureWithExport([descriptor asIndiumDescriptor]) : nullptr;
	if (!backing) {
		return nil;
	}
	MTLTextureInternal* texture = [[MTLTextureInternal alloc] initWithTexture: backing
	                                                                 device: self
	                                                        resourceOptions: descriptor.resourceOptions];
	texture.sharedAllocation = YES;
	return texture;
}

- (id<MTLTexture>)newSharedTextureWithHandle: (MTLSharedTextureHandle*)handle
{
	if (![handle isKindOfClass: [MTLSharedTextureHandle class]]) {
		return nil;
	}
	id<MTLTexture> source = [handle textureForDevice: self];
	const auto& texture = MTLTextureGetIndium(source);
	if (!texture) {
		return nil;
	}
	MTLTextureInternal* alias = [[MTLTextureInternal alloc] initWithTexture: texture
	                                                                device: self
	                                                       resourceOptions: source.resourceOptions];
	alias.sharedAllocation = YES;
	alias.label = handle.label;
	return alias;
}

// The size of one pixel of the formats an IOSurface plane can back here, or 0. These are the
// uncompressed color formats whose memory layout is the same in a linear Vulkan image.
static size_t iosurfacePixelSize(MTLPixelFormat format)
{
	switch (format) {
	case MTLPixelFormatA8Unorm:
	case MTLPixelFormatR8Unorm:
	case MTLPixelFormatR8Unorm_sRGB:
	case MTLPixelFormatR8Snorm:
	case MTLPixelFormatR8Uint:
	case MTLPixelFormatR8Sint:
		return 1;
	case MTLPixelFormatR16Unorm:
	case MTLPixelFormatR16Snorm:
	case MTLPixelFormatR16Uint:
	case MTLPixelFormatR16Sint:
	case MTLPixelFormatR16Float:
	case MTLPixelFormatRG8Unorm:
	case MTLPixelFormatRG8Unorm_sRGB:
	case MTLPixelFormatRG8Snorm:
	case MTLPixelFormatRG8Uint:
	case MTLPixelFormatRG8Sint:
	case MTLPixelFormatB5G6R5Unorm:
	case MTLPixelFormatA1BGR5Unorm:
	case MTLPixelFormatBGR5A1Unorm:
	// MTLPixelFormatABGR4Unorm stays excluded until Indium maps it to VK_FORMAT_R4G4B4A4_UNORM_PACK16.
		return 2;
	case MTLPixelFormatR32Uint:
	case MTLPixelFormatR32Sint:
	case MTLPixelFormatR32Float:
	case MTLPixelFormatRG16Unorm:
	case MTLPixelFormatRG16Snorm:
	case MTLPixelFormatRG16Uint:
	case MTLPixelFormatRG16Sint:
	case MTLPixelFormatRG16Float:
	case MTLPixelFormatRGBA8Unorm:
	case MTLPixelFormatRGBA8Unorm_sRGB:
	case MTLPixelFormatRGBA8Snorm:
	case MTLPixelFormatRGBA8Uint:
	case MTLPixelFormatRGBA8Sint:
	case MTLPixelFormatBGRA8Unorm:
	case MTLPixelFormatBGRA8Unorm_sRGB:
	case MTLPixelFormatRGB10A2Unorm:
	case MTLPixelFormatRGB10A2Uint:
	case MTLPixelFormatRG11B10Float:
	case MTLPixelFormatRGB9E5Float:
	case MTLPixelFormatBGR10A2Unorm:
		return 4;
	case MTLPixelFormatRG32Uint:
	case MTLPixelFormatRG32Sint:
	case MTLPixelFormatRG32Float:
	case MTLPixelFormatRGBA16Unorm:
	case MTLPixelFormatRGBA16Snorm:
	case MTLPixelFormatRGBA16Uint:
	case MTLPixelFormatRGBA16Sint:
	case MTLPixelFormatRGBA16Float:
		return 8;
	case MTLPixelFormatRGBA32Uint:
	case MTLPixelFormatRGBA32Sint:
	case MTLPixelFormatRGBA32Float:
		return 16;
	default:
		return 0;
	}
}

// CPU writes made under an IOSurface lock are what the GPU reads, and GPU writes are what the
// CPU sees under the next lock once the command buffer that made them has completed. Where
// IOSurface exports the plane as a DMA-BUF and the device imports it, the texture uses the
// plane's memory itself. Otherwise (the host or its driver cannot share memory that way, or it
// was turned off) the texture holds a copy, which MTLIOSurfaceCopy keeps in step with the
// plane: uploaded before GPU use after CPU writes, and written back on lock.
- (id<MTLTexture>)newTextureWithDescriptor: (MTLTextureDescriptor*)descriptor
                                 iosurface: (IOSurfaceRef)iosurface
                                     plane: (NSUInteger)plane
{
	if (descriptor == nil || iosurface == NULL) {
		return nil;
	}
	if (descriptor.textureType != MTLTextureType2D || descriptor.mipmapLevelCount != 1 ||
	    descriptor.sampleCount != 1 || descriptor.arrayLength != 1 || descriptor.depth != 1) {
		return nil;
	}

	// A surface without planes has its single plane at index 0.
	size_t planeCount = IOSurfaceGetPlaneCount(iosurface);
	if (plane >= (planeCount == 0 ? 1 : planeCount)) {
		return nil;
	}

	size_t pixelSize = iosurfacePixelSize(descriptor.pixelFormat);
	if (pixelSize == 0 || IOSurfaceGetBytesPerElementOfPlane(iosurface, plane) != pixelSize ||
	    descriptor.width == 0 || descriptor.height == 0 ||
	    descriptor.width > IOSurfaceGetWidthOfPlane(iosurface, plane) ||
	    descriptor.height > IOSurfaceGetHeightOfPlane(iosurface, plane)) {
		return nil;
	}

	// The surface's users learn of GPU writes through these callbacks, whatever the storage.
	MTLIOSurfaceCopyRegisterCallbacks();

	std::shared_ptr<Indium::Texture> texture;
	_IOSurfaceDMABuf buffer {};
	buffer.version = _IOSURFACE_DMABUF_VERSION;
	// macOS aborts on an IOSurface texture whose bytes per row are not a multiple of 16, so no application depends on
	// one. Such a layout is not imported: lavapipe's rendering code faults on an image with it. The copy below has no
	// layout of its own to honour.
	const bool importable = IOSurfaceGetBytesPerRowOfPlane(iosurface, plane) % 16 == 0;
	if (importable && _device->supportsDMABufImport() && _IOSurfaceGetDMABuf(iosurface, plane, &buffer)) {
		texture = _device->newTextureWithDMABuf([descriptor asIndiumDescriptor], buffer.fd, buffer.offset, buffer.bytesPerRow);
	}

	MTLIOSurfaceCopy* copy = nullptr;
	if (!texture) {
		// The copy is read and written by the CPU, so it lives in host-visible memory whatever
		// storage mode the descriptor asks for.
		auto indiumDescriptor = [descriptor asIndiumDescriptor];
		constexpr size_t storageModeBits = 0xf << 4;
		indiumDescriptor.resourceOptions = static_cast<Indium::ResourceOptions>(
			static_cast<size_t>(indiumDescriptor.resourceOptions) & ~storageModeBits);
		try {
			texture = _device->newTexture(indiumDescriptor);
		} catch (const std::exception&) {
			return nil;
		}
		copy = texture ? MTLIOSurfaceCopyCreate(texture, iosurface, plane) : nullptr;
		if (copy == nullptr) {
			return nil;
		}
	}
	return [[MTLTextureInternal alloc] initWithTexture: texture
	                                            device: self
	                                   resourceOptions: descriptor.resourceOptions
	                                         iosurface: iosurface
	                                             plane: plane
	                                              copy: copy];
}

- (id<MTLSamplerState>)newSamplerStateWithDescriptor: (MTLSamplerDescriptor*)descriptor
{
	// Indium has no minimum or maximum reduction filter
	if (descriptor.reductionMode != MTLSamplerReductionModeWeightedAverage) {
		return nil;
	}

	auto state = _device->newSamplerState([descriptor asIndiumDescriptor]);
	if (!state) {
		return nil;
	}
	MTLSamplerStateInternal* sampler = [[MTLSamplerStateInternal alloc] initWithState: state device: self];
	sampler.label = descriptor.label;
	return sampler;
}

- (id<MTLDepthStencilState>)newDepthStencilStateWithDescriptor: (MTLDepthStencilDescriptor*)descriptor
{
	auto state = _device->newDepthStencilState([descriptor asIndiumDescriptor]);
	if (!state) {
		return nil;
	}
	return [[MTLDepthStencilStateInternal alloc] initWithState: state device: self];
}

- (id<MTLEvent>)newEvent
{
	auto event = _device->newEvent();
	if (!event) {
		return nil;
	}
	return [[MTLEventInternal alloc] initWithEvent: event device: self];
}

- (id<MTLSharedEvent>)newSharedEvent
{
	auto event = _device->newSharedEvent();
	if (!event) {
		return nil;
	}
	return [[MTLSharedEventInternal alloc] initWithEvent: event];
}

- (id<MTLSharedEvent>)newSharedEventWithHandle: (MTLSharedEventHandle*)sharedEventHandle
{
	if (!sharedEventHandle) {
		return nil;
	}
	// a handle from another process has a port, one from this process has the event itself
	auto handle = [sharedEventHandle indiumHandle];
	auto event = handle ? _device->newSharedEvent(handle) : _device->newSharedEventWithDescriptor([sharedEventHandle copyEventDescriptor]);
	if (!event) {
		return nil;
	}
	return [[MTLSharedEventInternal alloc] initWithEvent: event];
}

- (id<MTLFence>)newFence
{
	auto fence = _device->newFence();
	if (!fence) {
		return nil;
	}
	return [[MTLFenceInternal alloc] initWithFence: fence device: self];
}

- (id<MTLCommandQueue>)newCommandQueue
{
	return [self newCommandQueueWithMaxCommandBufferCount: 64];
}

- (BOOL)macroNameIsIdentifier: (NSString*)name
{
	NSCharacterSet* first = [NSCharacterSet characterSetWithCharactersInString: @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ_"];
	NSCharacterSet* rest = [NSCharacterSet characterSetWithCharactersInString: @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ_0123456789"];
	if ([name length] == 0 || ![first characterIsMember: [name characterAtIndex: 0]]) {
		return NO;
	}
	for (NSUInteger i = 1; i < [name length]; i++) {
		if (![rest characterIsMember: [name characterAtIndex: i]]) {
			return NO;
		}
	}
	return YES;
}

- (NSUInteger)minimumLinearTextureAlignmentForPixelFormat: (MTLPixelFormat)format
{
	return _device->minimumLinearTextureAlignment(static_cast<Indium::PixelFormat>(format));
}

- (void)sampleTimestamps: (MTLTimestamp*)cpuTimestamp
            gpuTimestamp: (MTLTimestamp*)gpuTimestamp
{
	uint64_t cpu = 0;
	uint64_t gpu = 0;
	_device->sampleTimestamps(&cpu, &gpu);
	if (cpuTimestamp != NULL) {
		*cpuTimestamp = cpu;
	}
	if (gpuTimestamp != NULL) {
		*gpuTimestamp = gpu;
	}
}

- (id<MTLHeap>)newHeapWithDescriptor: (MTLHeapDescriptor*)descriptor
{
	if (descriptor == nil) {
		return nil;
	}
	Indium::HeapDescriptor indiumDescriptor;
	indiumDescriptor.size = descriptor.size;
	indiumDescriptor.storageMode = static_cast<Indium::StorageMode>(descriptor.storageMode);
	indiumDescriptor.cpuCacheMode = static_cast<Indium::CPUCacheMode>(descriptor.cpuCacheMode);
	indiumDescriptor.hazardTrackingMode = static_cast<Indium::HazardTrackingMode>(descriptor.hazardTrackingMode);
	indiumDescriptor.type = static_cast<Indium::HeapType>(descriptor.type);

	// indium refuses (nil) a heap it cannot make: sparse, a storage mode other than shared and private, no
	// size, or memory the device cannot allocate
	try {
		auto heap = _device->newHeap(indiumDescriptor);
		if (!heap) {
			return nil;
		}
		return [[MTLHeapInternal alloc] initWithHeap: heap device: self];
	} catch (const std::exception&) {
		return nil;
	}
}

- (MTLSizeAndAlign)heapBufferSizeAndAlignWithLength: (NSUInteger)length
                                            options: (MTLResourceOptions)options
{
	auto sizeAndAlign = _device->heapBufferSizeAndAlign(length, static_cast<Indium::ResourceOptions>(options));
	return MTLSizeAndAlign { sizeAndAlign.size, sizeAndAlign.align };
}

- (MTLSizeAndAlign)heapTextureSizeAndAlignWithDescriptor: (MTLTextureDescriptor*)desc
{
	if (desc == nil) {
		return MTLSizeAndAlign { 0, 0 };
	}
	auto sizeAndAlign = _device->heapTextureSizeAndAlign([desc asIndiumDescriptor]);
	return MTLSizeAndAlign { sizeAndAlign.size, sizeAndAlign.align };
}

- (id<MTLBuffer>)newBufferWithLength: (NSUInteger)length
                             options: (MTLResourceOptions)options
{
	auto buf = _device->newBuffer(length, static_cast<Indium::ResourceOptions>(options));
	if (!buf) {
		return nil;
	}
	return [[MTLBufferInternal alloc] initWithBuffer: buf device: self resourceOptions: options];
}

- (id<MTLBuffer>)newBufferWithBytes: (const void*)pointer
                             length: (NSUInteger)length
                            options: (MTLResourceOptions)options
{
	auto buf = _device->newBuffer(pointer, length, static_cast<Indium::ResourceOptions>(options));
	if (!buf) {
		return nil;
	}
	return [[MTLBufferInternal alloc] initWithBuffer: buf device: self resourceOptions: options];
}

- (id<MTLBuffer>)newBufferWithBytesNoCopy: (void*)pointer
                                  length: (NSUInteger)length
                                 options: (MTLResourceOptions)options
                             deallocator: (void (^)(void* pointer, NSUInteger length))deallocator
{
	// Indium calls its deallocator once, from the thread that releases the buffer last, and drops it with the buffer;
	// the application's block lives as long as that function does and is released with it
	std::function<void(void*, size_t)> indiumDeallocator;
	if (deallocator != nil) {
		std::shared_ptr<void> block((void*)[deallocator copy], [](void* copied) {
			[(id)copied release];
		});
		indiumDeallocator = [block](void* bytes, size_t bytesLength) {
			((void (^)(void*, NSUInteger))block.get())(bytes, bytesLength);
		};
	}
	auto buf = _device->newBufferNoCopy(pointer, length, static_cast<Indium::ResourceOptions>(options), std::move(indiumDeallocator));
	if (!buf) {
		return nil;
	}
	return [[MTLBufferInternal alloc] initWithBuffer: buf device: self resourceOptions: options];
}

- (void)newLibraryWithSource: (NSString*)source
                     options: (MTLCompileOptions*)options
           completionHandler: (MTLNewLibraryCompletionHandler)completionHandler
{
	MTLNewLibraryCompletionHandler handler = [completionHandler copy];
	NSString* sourceCopy = [source copy];
	MTLCompileOptions* optionsCopy = [options copy];
	dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
		@autoreleasepool {
			NSError* error = nil;
			id<MTLLibrary> library = [self newLibraryWithSource: sourceCopy options: optionsCopy error: &error];
			handler(library, error);
			[library release];
		}
		[sourceCopy release];
		[optionsCopy release];
		[handler release];
	});
}

- (id<MTLLibrary>)newLibraryWithStitchedDescriptor: (MTLStitchedLibraryDescriptor*)descriptor
                                             error: (NSError**)error
{
#if __LP64__
	return MTLNewStitchedLibrary(self, descriptor, error);
#else
	if (error) {
		*error = MSLLibraryError(@"function stitching is not supported in a 32-bit process", MTLLibraryErrorUnsupported);
	}
	return nil;
#endif
}

- (void)newLibraryWithStitchedDescriptor: (MTLStitchedLibraryDescriptor*)descriptor
                       completionHandler: (MTLNewLibraryCompletionHandler)completionHandler
{
	MTLStitchedLibraryDescriptor* copy = [descriptor copy];
	MTLNewLibraryCompletionHandler handler = [completionHandler copy];
	dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
		@autoreleasepool {
			NSError* error = nil;
			id<MTLLibrary> library = [self newLibraryWithStitchedDescriptor: copy error: &error];
			handler(library, error);
			[library release];
		}
		[copy release];
		[handler release];
	});
}

// The devices are not connected to each other, so none is in a peer group.
- (uint64_t)peerGroupID
{
	return 0;
}

- (uint32_t)peerIndex
{
	return 0;
}

- (uint32_t)peerCount
{
	return 0;
}

- (BOOL)areBarycentricCoordsSupported
{
	return [self supportsShaderBarycentricCoordinates];
}

- (void)getDefaultSamplePositions: (MTLSamplePosition*)positions count: (NSUInteger)count
{
	// Vulkan's standard sample locations, which the device rasterizes with
	static const MTLSamplePosition one[] = { {0.5f, 0.5f} };
	static const MTLSamplePosition two[] = { {0.75f, 0.75f}, {0.25f, 0.25f} };
	static const MTLSamplePosition four[] = { {0.375f, 0.125f}, {0.875f, 0.375f}, {0.125f, 0.625f}, {0.625f, 0.875f} };
	static const MTLSamplePosition eight[] = {
		{0.5625f, 0.3125f}, {0.4375f, 0.6875f}, {0.8125f, 0.5625f}, {0.3125f, 0.1875f},
		{0.1875f, 0.8125f}, {0.0625f, 0.4375f}, {0.6875f, 0.9375f}, {0.9375f, 0.0625f},
	};
	const MTLSamplePosition* table = count == 1 ? one : count == 2 ? two : count == 4 ? four : count == 8 ? eight : NULL;
	if (!table) {
		NSLog(@"MTLDevice: there are no default sample positions for %lu samples", (unsigned long)count);
		return;
	}
	memcpy(positions, table, count * sizeof(*positions));
}

- (NSUInteger)minimumTextureBufferAlignmentForPixelFormat: (MTLPixelFormat)format
{
	// a texture buffer is made on a buffer the same way as a linear texture
	return [self minimumLinearTextureAlignmentForPixelFormat: format];
}

#if __LP64__
// An argument buffer of textures, samplers and buffers; plain data, pipeline states and nested argument buffers are
// not supported by the compiler, so no function could read them.
- (id<MTLArgumentEncoder>)newArgumentEncoderWithArguments: (NSArray<MTLArgumentDescriptor*>*)arguments
{
	std::vector<Indium::ArgumentEncoderMember> members;
	for (MTLArgumentDescriptor* argument in arguments) {
		Indium::ArgumentEncoderMember member;
		member.id = argument.index;
		member.arrayLength = argument.arrayLength ? argument.arrayLength : 1;
		if (argument.constantBlockAlignment != 0) {
			member.kind = Indium::ArgumentBufferMemberKind::Data;
			member.byteSize = argument.constantBlockAlignment;
			member.alignment = argument.constantBlockAlignment;
			members.push_back(member);
			continue;
		}
		switch (argument.dataType) {
			case MTLDataTypeTexture: member.kind = Indium::ArgumentBufferMemberKind::Texture; break;
			case MTLDataTypeSampler: member.kind = Indium::ArgumentBufferMemberKind::Sampler; break;
			case MTLDataTypePointer: member.kind = Indium::ArgumentBufferMemberKind::Pointer; break;
			default:
				NSLog(@"MTLDevice: argument %lu has the data type %lu; argument encoders take textures, samplers and pointers",
					(unsigned long)argument.index, (unsigned long)argument.dataType);
				return nil;
		}
		members.push_back(member);
	}

	auto encoder = _device->newArgumentEncoder(members);
	if (!encoder) {
		NSLog(@"MTLDevice: argument descriptors need distinct indices");
		return nil;
	}
	return [[MTLArgumentEncoderInternal alloc] initWithEncoder: encoder device: self];
}
#else
- (id<MTLArgumentEncoder>)newArgumentEncoderWithArguments: (NSArray<MTLArgumentDescriptor*>*)arguments
{
	return nil;
}
#endif

- (id<MTLIndirectCommandBuffer>)newIndirectCommandBufferWithDescriptor: (MTLIndirectCommandBufferDescriptor*)descriptor
                                                      maxCommandCount: (NSUInteger)maxCount
                                                              options: (MTLResourceOptions)options
{
#if __LP64__
	MTLIndirectCommandBufferInternal* buffer = [[MTLIndirectCommandBufferInternal alloc] initWithDescriptor: descriptor
	                                                                                       maxCommandCount: maxCount
	                                                                                               options: options
	                                                                                                device: self];
	if (buffer == nil) {
		NSLog(@"MTLDevice: indirect command buffers hold draw, indexed draw or concurrent dispatch commands, not both kinds");
	}
	return buffer;
#else
	return nil;
#endif
}

- (id<MTLLibrary>)newDefaultLibrary
{
	return [self newDefaultLibraryWithBundle: [NSBundle mainBundle] error: nil];
}

- (id<MTLLibrary>)newDefaultLibraryWithBundle: (NSBundle*)bundle
                                        error: (NSError**)error
{
	NSURL* url = [bundle URLForResource: @"default" withExtension: @"metallib"];
	if (url == nil) {
		if (error) {
			*error = MTLErrorWithCode(MTLLibraryErrorFileNotFound, @"The bundle has no default.metallib");
		}
		return nil;
	}
	return [self newLibraryWithURL: url error: error];
}

- (id<MTLLibrary>)newLibraryWithFile: (NSString*)filepath
                               error: (NSError**)error
{
	return [self newLibraryWithURL: [NSURL fileURLWithPath: filepath] error: error];
}

- (id<MTLLibrary>)newLibraryWithURL: (NSURL*)url
                              error: (NSError**)error
{
	NSData* data = [NSData dataWithContentsOfURL: url options: 0 error: error];
	if (data == nil) {
		// error was already written
		return nil;
	}
	MTLLibraryInternal* library = [self newLibraryWithBytes: data.bytes length: data.length error: error];
	[library setSourceURL: url];
	return library;
}

- (id<MTLLibrary>)newLibraryWithData: (dispatch_data_t)data
                               error: (NSError**)error
{
	if (!data) {
		MTLSetError(error, MTLLibraryErrorInternal, @"No library data");
		return nil;
	}
	// a dispatch_data_t may be made of several regions; map it to one contiguous buffer
	const void* bytes = nullptr;
	size_t length = 0;
	dispatch_data_t contiguous = dispatch_data_create_map(data, &bytes, &length);
	id<MTLLibrary> library = [self newLibraryWithBytes: bytes length: length error: error];
	dispatch_release(contiguous);
	return library;
}

- (id<MTLLibrary>)newLibraryWithBytes: (const void*)bytes
                               length: (size_t)length
                                error: (NSError**)error
{
	if (error) {
		*error = nil;
	}
	std::string reason;
	auto lib = MTLCallIndium(error, MTLLibraryErrorCompileFailure, [&]() {
		MTLCompilationTasks::Task task(*_compilationTasks);
		return _device->newLibrary(bytes, length, &reason);
	});
	if (!lib) {
		if (error && !*error) {
			NSString* detail = reason.empty() ? nil : [NSString stringWithUTF8String: reason.c_str()];
			*error = MTLErrorWithCode(MTLLibraryErrorCompileFailure,
				detail ? [@"The library could not be translated: " stringByAppendingString: detail] : @"The library could not be translated");
		}
		return nil;
	}
	return [[MTLLibraryInternal alloc] initWithLibrary: lib device: self contents: bytes length: length];
}

- (id<MTLLibrary>)newLibraryWithSource: (NSString*)source
                               options: (MTLCompileOptions*)options
                                 error: (NSError**)error
{
	if (error) {
		*error = nil;
	}
	if (source == nil) {
		if (error) {
			*error = MSLLibraryError(@"there is no source to compile",
				MTLLibraryErrorCompileFailure);
		}
		return nil;
	}
	if (options.libraryType == MTLLibraryTypeDynamic && options.installName.length == 0) {
		if (error) {
			*error = MSLLibraryError(@"a dynamic library compiled from source needs an install name",
				MTLLibraryErrorCompileFailure);
		}
		return nil;
	}

	// mslc takes the source as bytes rather than as a string, and takes the length
	// explicitly, so the encoding has to be decided here rather than inferred. A
	// string that is not representable in UTF-8 is refused instead of being
	// silently truncated at the first byte that is not part of a character, which
	// would compile to a module from a source nobody wrote.
	NSString* compilerSource = source;
	if (options.libraryType == MTLLibraryTypeDynamic) {
		compilerSource = [source stringByAppendingString:
			@"\nkernel void __darling_dynamic_library_anchor() {}\n"];
	}
	NSData* utf8 = [compilerSource dataUsingEncoding: NSUTF8StringEncoding allowLossyConversion: NO];
	if (utf8 == nil) {
		if (error) {
			*error = MSLLibraryError(@"the source is not representable in UTF-8",
				MTLLibraryErrorCompileFailure);
		}
		return nil;
	}

	const MslcApi* mslc = LoadMslc();
	if (mslc == nullptr) {
		if (error) {
			*error = MSLLibraryError(@"compiling Metal Shading Language source is not supported in this process",
				MTLLibraryErrorUnsupported);
		}
		return nil;
	}

	MslcOptions mslcOptions;
	mslc->default_options(&mslcOptions);

	// dispatchThreads: can be given a grid that is not a multiple of the threadgroup size at any time, so the
	// kernels skip the threads beyond the grid size when they can
	mslcOptions.maskGridSize = 1;
	const bool argumentBuffersTier2 = _device->supportsArgumentBuffersTier2();
	mslcOptions.argumentBuffersTier2 = argumentBuffersTier2;

	// The preprocessor macros of `options` are defined before the source, as -D would on a compiler's command
	// line. Its other properties (math mode, language version, library type and so on) are not read yet. The
	// ones mslc cannot honour have to be refused rather than ignored when they are added, in this method
	// and nowhere else: an app that asks for a language version it does not get must get an error, not a library
	// compiled at a different version than it asked for.
	NSMutableArray<NSString*>* macroNameStrings = [NSMutableArray array];
	NSMutableArray<NSString*>* macroValueStrings = [NSMutableArray array];
	NSDictionary* macros = options.preprocessorMacros;
	// in key order, so the same options always make the same library
	for (id key in [macros.allKeys sortedArrayUsingSelector: @selector(compare:)]) {
		id value = macros[key];
		NSString* text = nil;
		if ([value isKindOfClass: [NSString class]]) {
			text = value;
		} else if ([value isKindOfClass: [NSNumber class]]) {
			text = [(NSNumber*)value stringValue];
		}
		if (![key isKindOfClass: [NSString class]] || text == nil) {
			if (error) {
				*error = MSLLibraryError(@"preprocessorMacros has a key that is not a string or a value that is neither a string nor a number",
					MTLLibraryErrorCompileFailure);
			}
			return nil;
		}
		// Any name is accepted, as the Metal compiler does with -D: one that is not an identifier (or that mslc's
		// preprocessor cannot define) defines nothing a source could use, so it is dropped instead of failing.
		if (![self macroNameIsIdentifier: key]) {
			continue;
		}
		[macroNameStrings addObject: key];
		[macroValueStrings addObject: text];
	}
	std::vector<const char*> macroNames;
	std::vector<const char*> macroValues;
	std::vector<std::pair<std::string, std::string>> macroPairs;
	for (NSUInteger i = 0; i < macroNameStrings.count; i++) {
		const char* nameUtf8 = [macroNameStrings[i] UTF8String];
		const char* valueUtf8 = [macroValueStrings[i] UTF8String];
		if (nameUtf8 == nullptr || valueUtf8 == nullptr) {
			if (error) {
				*error = MSLLibraryError(@"preprocessorMacros contains a string not representable in UTF-8",
					MTLLibraryErrorCompileFailure);
			}
			return nil;
		}
		macroNames.push_back(nameUtf8);
		macroValues.push_back(valueUtf8);
		macroPairs.emplace_back(nameUtf8, valueUtf8);
	}
	if (!macroNames.empty()) {
		mslcOptions.macroNames = macroNames.data();
		mslcOptions.macroValues = macroValues.data();
		mslcOptions.macroCount = macroNames.size();
	}

	std::vector<std::unique_ptr<OwnedMslcOptions>> libraryOptions;
	std::vector<NSData*> linkedSourceBytes;
	std::vector<MslcSourceUnit> sourceUnits;
	if (options.libraries.count != 0) {
		if (mslc->translate_libraries == nullptr) {
			if (error) *error = MSLLibraryError(@"this mslc does not support source dynamic libraries", MTLLibraryErrorUnsupported);
			return nil;
		}
		sourceUnits.push_back(MslcSourceUnit {
			static_cast<const char*>(utf8.bytes), utf8.length, &mslcOptions
		});
		NSMutableArray<id<MTLDynamicLibrary>>* sourceLibraries = [NSMutableArray array];
		std::unordered_set<const void*> seenLibraries;
		std::unordered_set<const void*> libraryStack;
		std::unordered_set<const void*> checkedLibraries;
		std::function<bool(id<MTLDynamicLibrary>)> checkCycles;
		checkCycles = [&](id<MTLDynamicLibrary> dynamic) {
			if (![dynamic isKindOfClass: [MTLDynamicLibraryInternal class]]) {
				if (error) *error = MSLLibraryError(@"a compile option library was not created by Darling Metal", MTLLibraryErrorCompileFailure);
				return false;
			}
			const void* identity = dynamic;
			if (libraryStack.count(identity)) {
				if (error) *error = MSLLibraryError([NSString stringWithFormat:
					@"cyclic source dynamic library dependency involving %@", dynamic.installName],
					MTLLibraryErrorCompileFailure);
				return false;
			}
			if (checkedLibraries.count(identity)) return true;
			libraryStack.insert(identity);
			for (id<MTLDynamicLibrary> dependency in ((MTLDynamicLibraryInternal*)dynamic).metalLibrary.compileLibraries) {
				if (!checkCycles(dependency)) return false;
			}
			libraryStack.erase(identity);
			checkedLibraries.insert(identity);
			return true;
		};
		for (id<MTLDynamicLibrary> dynamic in options.libraries) {
			if (!checkCycles(dynamic)) return nil;
			if (seenLibraries.insert(dynamic).second) [sourceLibraries addObject: dynamic];
		}
		for (NSUInteger i = 0; i < sourceLibraries.count; i++) {
			MTLLibraryInternal* sourceLibrary = ((MTLDynamicLibraryInternal*)sourceLibraries[i]).metalLibrary;
			for (id<MTLDynamicLibrary> dependency in sourceLibrary.compileLibraries) {
				if (seenLibraries.insert(dependency).second) [sourceLibraries addObject: dependency];
			}
		}
		for (id<MTLDynamicLibrary> dynamic in sourceLibraries) {
			if (![dynamic isKindOfClass: [MTLDynamicLibraryInternal class]]) {
				if (error) *error = MSLLibraryError(@"a compile option library was not created by Darling Metal", MTLLibraryErrorCompileFailure);
				return nil;
			}
			MTLLibraryInternal* sourceLibrary = ((MTLDynamicLibraryInternal*)dynamic).metalLibrary;
			if (sourceLibrary.source == nil) {
				if (error) {
					*error = MSLLibraryError([NSString stringWithFormat:
						@"source and metallib dynamic libraries cannot be mixed yet (%@ has no MSL source); a cross-representation linker is missing",
						dynamic.installName], MTLLibraryErrorUnsupported);
				}
				return nil;
			}
			NSData* bytes = [sourceLibrary.source dataUsingEncoding: NSUTF8StringEncoding allowLossyConversion: NO];
			if (bytes == nil) {
				if (error) *error = MSLLibraryError(@"a source dynamic library is not representable in UTF-8", MTLLibraryErrorCompileFailure);
				return nil;
			}
			linkedSourceBytes.push_back(bytes);
			try {
				libraryOptions.push_back(std::make_unique<OwnedMslcOptions>(*mslc, sourceLibrary.sourceOptions));
			} catch (const std::exception& exception) {
				if (error) *error = MSLLibraryError([NSString stringWithUTF8String: exception.what()], MTLLibraryErrorCompileFailure);
				return nil;
			}
			sourceUnits.push_back(MslcSourceUnit {
				static_cast<const char*>(bytes.bytes), bytes.length, &libraryOptions.back()->value
			});
		}
	}

	// The same source with the same macros compiles to the same module, so a source seen before is not
	// compiled again; each call still makes a library of its own from it.
	static MTLSourceCompileCache* compiled = new MTLSourceCompileCache;
	NSString* compileFailure = nil;
	std::string cacheKey = MTLSourceCompileCache::key(
		static_cast<const char*>([utf8 bytes]), [utf8 length], macroPairs, argumentBuffersTier2);
	if (!sourceUnits.empty()) {
		std::string linkedKey;
		appendCompileField(linkedKey, cacheKey.data(), cacheKey.size());
		for (size_t i = 0; i < linkedSourceBytes.size(); i++) {
			NSData* bytes = linkedSourceBytes[i];
			appendCompileField(linkedKey, bytes.bytes, bytes.length);
			appendCompileOptions(linkedKey, *libraryOptions[i]);
		}
		cacheKey = std::move(linkedKey);
	}
	Indium::LibraryReflection libraryReflection;
	std::map<std::string, std::string> unusableFunctions;
	NSString* reflectionError = nil;
	bool reflectionRead = false;
	auto compiledSource = compiled->findOrCompile(
		cacheKey,
		[&]() -> std::shared_ptr<const MTLSourceCompileCache::Entry> {
			uint8_t* spirv = NULL;
			size_t spirvSize = 0;
			char* reflection = NULL;
			char* diagnostic = NULL;

			MTLCompilationTasks::Task task(*_compilationTasks);
			int translated = sourceUnits.empty()
				? mslc->translate(static_cast<const char*>([utf8 bytes]), [utf8 length], &mslcOptions,
					&spirv, &spirvSize, &reflection, &diagnostic)
				: mslc->translate_libraries(sourceUnits.data(), sourceUnits.size(),
					&spirv, &spirvSize, &reflection, &diagnostic);

			std::shared_ptr<MTLSourceCompileCache::Entry> entry;
			if (translated != 0) {
				compileFailure = (diagnostic != NULL)
					? [NSString stringWithUTF8String: diagnostic]
					: @"mslc reported a failure with no diagnostic";
			} else {
				entry = std::make_shared<MTLSourceCompileCache::Entry>();
				if (spirv != NULL) {
					entry->spirv.assign(spirv, spirv + spirvSize);
				}
				if (reflection != NULL) {
					entry->reflection = reflection;
				}
				reflectionRead = MTLReadMSLReflection(entry->reflection.data(), entry->reflection.size(),
					libraryReflection, unusableFunctions, reflectionError);
				if (!reflectionRead) {
					entry.reset();
				} else {
					const bool hasMeshStages = std::any_of(libraryReflection.functions.begin(), libraryReflection.functions.end(),
						[](const auto& item) {
							return item.second.functionType == Indium::FunctionType::Object
								|| item.second.functionType == Indium::FunctionType::Mesh;
						});
					const bool needsSeparateModules = hasMeshStages || (libraryReflection.functions.size() > 1
						&& sourceModuleHasInterlock(entry->spirv.data(), entry->spirv.size()));
					for (const auto& [name, function]: libraryReflection.functions) {
						if (!needsSeparateModules) break;
						if (sourceUnits.empty() ? !mslc->translate_entry_point : !mslc->translate_libraries_entry_point) {
							compileFailure = @"this mslc cannot compile separate entry points";
							entry.reset();
							break;
						}
						uint8_t* module = NULL;
						size_t moduleSize = 0;
						char* moduleReflection = NULL;
						char* moduleDiagnostic = NULL;
						int result = sourceUnits.empty()
							? mslc->translate_entry_point(static_cast<const char*>([utf8 bytes]), [utf8 length],
								name.c_str(), &mslcOptions, &module, &moduleSize, &moduleReflection, &moduleDiagnostic)
							: mslc->translate_libraries_entry_point(sourceUnits.data(), sourceUnits.size(),
								name.c_str(), &module, &moduleSize, &moduleReflection, &moduleDiagnostic);
						if (result != 0 || module == NULL) {
							compileFailure = moduleDiagnostic != NULL
								? [NSString stringWithUTF8String: moduleDiagnostic]
								: @"mslc could not compile an entry point";
							entry.reset();
						}
						if (entry) {
							entry->entryPointSpirv[name].assign(module, module + moduleSize);
						}
						mslc->free_buffer(module);
						mslc->free_buffer(moduleReflection);
						mslc->free_buffer(moduleDiagnostic);
						if (!entry) break;
					}
				}
			}

			mslc->free_buffer(spirv);
			mslc->free_buffer(reflection);
			mslc->free_buffer(diagnostic);
			return entry;
		});

	if (reflectionError != nil || (compiledSource && !reflectionRead &&
		!MTLReadMSLReflection(compiledSource->reflection.data(), compiledSource->reflection.size(),
			libraryReflection, unusableFunctions, reflectionError)))
	{
		if (error) {
			*error = MSLLibraryError(
				[NSString stringWithFormat:
					@"mslc compiled the source but its reflection cannot be used: %@",
					reflectionError],
				MTLLibraryErrorUnsupported);
		}

		return nil;
	}
	if (!compiledSource) {
		if (error) {
			*error = MSLLibraryError(
				[NSString stringWithFormat: @"mslc could not compile the source: %@", compileFailure],
				MTLLibraryErrorCompileFailure);
		}
		return nil;
	}

	// Keep the full compilation as the library's archive identity.
	const uint8_t* spirv = compiledSource->spirv.empty() ? NULL : compiledSource->spirv.data();
	size_t spirvSize = compiledSource->spirv.size();
	for (const auto& [name, module]: compiledSource->entryPointSpirv) {
		libraryReflection.entryPointModules.emplace(name, module);
	}

	std::string indiumError;
	auto library = MTLCallIndium(error, MTLLibraryErrorCompileFailure, [&]() {
		return _device->newLibrary(spirv, spirvSize, libraryReflection, &indiumError);
	});
	MTLLibraryInternal* result = library ? [[MTLLibraryInternal alloc] initWithLibrary: library device: self contents: spirv length: spirvSize] : nil;
	[result setCompileLibraries: options.libraries];
	[result setSource: source options: options];
	if (result != nil && !unusableFunctions.empty()) {
		NSMutableDictionary<NSString*, NSString*>* reasons = [NSMutableDictionary dictionary];
		for (const auto& [name, reason]: unusableFunctions) {
			reasons[[NSString stringWithUTF8String: name.c_str()]] = [NSString stringWithUTF8String: reason.c_str()];
		}
		[result setUnusableFunctions: reasons];
	}

	if (!library) {
		if (error && !*error) {
			*error = MSLLibraryError(
				[NSString stringWithFormat: @"indium refused the module mslc produced: %s",
					indiumError.empty() ? "no reason given" : indiumError.c_str()],
				MTLLibraryErrorCompileFailure);
		}
		return nil;
	}

	return result;
}

#else

MTL_UNSUPPORTED_CLASS

#endif

@end
