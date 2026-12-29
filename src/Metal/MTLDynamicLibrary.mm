// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLLibraryInternal.h>
#import <Metal/MTLDevice.h>
#import <Metal/MTLCompileOptions.h>
#import <mach-o/dyld.h>

#include <algorithm>
#include <cstring>
#include <stdexcept>
#include <unordered_map>
#include <unordered_set>
#include <vector>

#if DARLING_METAL_ENABLED

namespace {
const uint8_t sourceLibraryHeader[] = { 'D', 'M', 'S', 'L', 1, 0, 0, 0 };

NSData* sourceLibraryData(MTLLibraryInternal* library, NSMutableSet<NSValue*>* stack, NSError** error)
{
	NSValue* identity = [NSValue valueWithPointer: library];
	if ([stack containsObject: identity]) {
		if (error) *error = [NSError errorWithDomain: MTLDynamicLibraryDomain
			code: MTLDynamicLibraryErrorInvalidFile
			userInfo: @{ NSLocalizedDescriptionKey: [NSString stringWithFormat:
				@"Cyclic source dynamic library dependency involving %@", library.installName] }];
		return nil;
	}
	[stack addObject: identity];
	NSMutableArray<NSData*>* libraries = [NSMutableArray array];
	for (id<MTLDynamicLibrary> dependency in library.compileLibraries) {
		if (![dependency isKindOfClass: [MTLDynamicLibraryInternal class]]
			|| ((MTLDynamicLibraryInternal*)dependency).metalLibrary.source == nil) {
			if (error) *error = [NSError errorWithDomain: MTLDynamicLibraryDomain
				code: MTLDynamicLibraryErrorInvalidFile
				userInfo: @{ NSLocalizedDescriptionKey: [NSString stringWithFormat:
					@"Source dynamic library %@ has a non-source dependency", library.installName] }];
			[stack removeObject: identity];
			return nil;
		}
		NSData* data = sourceLibraryData(((MTLDynamicLibraryInternal*)dependency).metalLibrary, stack, error);
		if (data == nil) {
			[stack removeObject: identity];
			return nil;
		}
		[libraries addObject: data];
	}
	NSDictionary* document = @{
		@"source": library.source,
		@"installName": library.installName,
		@"preprocessorMacros": library.sourceOptions.preprocessorMacros ?: @{},
		@"libraries": libraries
	};
	NSData* propertyList = [NSPropertyListSerialization dataWithPropertyList: document
		format: NSPropertyListBinaryFormat_v1_0 options: 0 error: error];
	[stack removeObject: identity];
	if (propertyList == nil) return nil;
	NSMutableData* result = [NSMutableData dataWithBytes: sourceLibraryHeader length: sizeof(sourceLibraryHeader)];
	[result appendData: propertyList];
	return result;
}
}

NSData* MTLSourceDynamicLibraryData(MTLLibraryInternal* library, NSError** error)
{
	if (error) *error = nil;
	if (library.source == nil || library.installName.length == 0) {
		if (error) *error = [NSError errorWithDomain: MTLDynamicLibraryDomain
			code: MTLDynamicLibraryErrorInvalidFile
			userInfo: @{ NSLocalizedDescriptionKey: @"The source dynamic library has no source or install name" }];
		return nil;
	}
	return sourceLibraryData(library, [NSMutableSet set], error);
}

BOOL MTLReadSourceDynamicLibraryData(NSData* data, NSString** source, MTLCompileOptions** options,
	NSArray<NSData*>** libraries, NSError** error)
{
	if (error) *error = nil;
	if (data.length < sizeof(sourceLibraryHeader)
		|| memcmp(data.bytes, sourceLibraryHeader, sizeof(sourceLibraryHeader)) != 0) {
		if (error) *error = [NSError errorWithDomain: MTLDynamicLibraryDomain
			code: MTLDynamicLibraryErrorInvalidFile
			userInfo: @{ NSLocalizedDescriptionKey: @"The source dynamic library container has an unsupported version" }];
		return NO;
	}
	NSData* propertyList = [data subdataWithRange: NSMakeRange(sizeof(sourceLibraryHeader),
		data.length - sizeof(sourceLibraryHeader))];
	id document = [NSPropertyListSerialization propertyListWithData: propertyList options: NSPropertyListImmutable
		format: nullptr error: error];
	if (![document isKindOfClass: [NSDictionary class]]) {
		if (error && !*error) *error = [NSError errorWithDomain: MTLDynamicLibraryDomain
			code: MTLDynamicLibraryErrorInvalidFile
			userInfo: @{ NSLocalizedDescriptionKey: @"The source dynamic library container has no property dictionary" }];
		return NO;
	}
	NSString* sourceValue = document[@"source"];
	NSString* installName = document[@"installName"];
	NSDictionary* macros = document[@"preprocessorMacros"];
	NSArray* libraryValues = document[@"libraries"];
	if (![sourceValue isKindOfClass: [NSString class]] || ![installName isKindOfClass: [NSString class]]
		|| installName.length == 0 || ![macros isKindOfClass: [NSDictionary class]]
		|| ![libraryValues isKindOfClass: [NSArray class]]) {
		if (error) *error = [NSError errorWithDomain: MTLDynamicLibraryDomain
			code: MTLDynamicLibraryErrorInvalidFile
			userInfo: @{ NSLocalizedDescriptionKey: @"The source dynamic library container is missing required fields" }];
		return NO;
	}
	for (id libraryData in libraryValues) {
		if (![libraryData isKindOfClass: [NSData class]]) {
			if (error) *error = [NSError errorWithDomain: MTLDynamicLibraryDomain
				code: MTLDynamicLibraryErrorInvalidFile
				userInfo: @{ NSLocalizedDescriptionKey: @"The source dynamic library container has an invalid dependency" }];
			return NO;
		}
	}
	MTLCompileOptions* compileOptions = [[[MTLCompileOptions alloc] init] autorelease];
	compileOptions.libraryType = MTLLibraryTypeDynamic;
	compileOptions.installName = installName;
	compileOptions.preprocessorMacros = macros;
	if (source) *source = sourceValue;
	if (options) *options = compileOptions;
	if (libraries) *libraries = libraryValues;
	return YES;
}

@implementation MTLDynamicLibraryInternal

@synthesize library = _library;
@synthesize device = _device;
@synthesize installName = _installName;
@synthesize label = _label;
@synthesize sourceURL = _sourceURL;
@synthesize metalLibrary = _metalLibrary;

- (instancetype)initWithLibrary: (MTLLibraryInternal*)library
{
	self = [super init];
	if (self != nil) {
		_library = library.library;
		_device = [library.device retain];
		_installName = [library.installName copy];
		_contents = [library.contents copy];
		_sourceURL = [library.sourceURL copy];
		_metalLibrary = [library retain];
	}
	return self;
}

- (void)dealloc
{
	[_device release];
	[_installName release];
	[_label release];
	[_contents release];
	[_sourceURL release];
	[_metalLibrary release];
	[super dealloc];
}

- (BOOL)serializeToURL: (NSURL*)url error: (NSError**)error
{
	if (error) *error = nil;
	NSData* serializable = _metalLibrary.source != nil
		? MTLSourceDynamicLibraryData(_metalLibrary, error) : _contents;
	if (url == nil || !url.isFileURL || serializable == nil) {
		if (error) {
			if (*error == nil) *error = [NSError errorWithDomain: MTLDynamicLibraryDomain
				code: MTLDynamicLibraryErrorInvalidFile
				userInfo: @{ NSLocalizedDescriptionKey: @"The dynamic library has no serializable file contents" }];
		}
		return NO;
	}
	return [serializable writeToURL: url options: NSDataWritingAtomic error: error];
}

@end

namespace {

std::string text(NSString* value) {
	const char* utf8 = value.UTF8String;
	return utf8 ? utf8 : "";
}

NSURL* dependencyURL(NSString* installName, NSURL* ownerURL) {
	if (installName.length == 0) return nil;
	NSString* path = installName;
	if ([path hasPrefix: @"@loader_path/"]) {
		if (ownerURL == nil || !ownerURL.isFileURL) return nil;
		NSString* directory = ownerURL.path.stringByDeletingLastPathComponent;
		path = [directory stringByAppendingPathComponent: [path substringFromIndex: 13]];
		return [NSURL fileURLWithPath: path.stringByStandardizingPath];
	}
	if ([path hasPrefix: @"@executable_path/"]) {
		NSString* executable = [NSBundle mainBundle].executablePath;
		if (executable.length == 0) {
			uint32_t size = 0;
			_NSGetExecutablePath(nullptr, &size);
			std::vector<char> buffer(size);
			if (size == 0 || _NSGetExecutablePath(buffer.data(), &size) != 0) return nil;
			executable = [NSString stringWithUTF8String: buffer.data()];
		}
		if (executable.length == 0) return nil;
		NSString* directory = executable.stringByDeletingLastPathComponent;
		path = [directory stringByAppendingPathComponent: [path substringFromIndex: 17]];
		return [NSURL fileURLWithPath: path.stringByStandardizingPath];
	}
	if (!path.isAbsolutePath) {
		if (ownerURL == nil || !ownerURL.isFileURL) return nil;
		path = [ownerURL.path.stringByDeletingLastPathComponent stringByAppendingPathComponent: path];
	}
	return [NSURL fileURLWithPath: path.stringByStandardizingPath];
}

class LibraryResolver {
public:
	explicit LibraryResolver(id<MTLDevice> device): _device(device) {}

	void addProvided(MTLDynamicLibraryInternal* library) {
		checkLibrary(library);
		const std::string name = text(library.installName);
		if (!name.empty()) _provided.try_emplace(name, library);
		append(library);
	}

	void expandProvided(MTLDynamicLibraryInternal* library) {
		const std::string name = text(library.installName);
		if (!name.empty()) _stack.push_back(name);
		expand(library);
		if (!name.empty()) _stack.pop_back();
	}

	void expandOwner(MTLLibraryInternal* owner) {
		for (const auto& dependency: owner.library->dynamicDependencies()) {
			resolve(dependency, owner);
		}
	}

	std::vector<std::shared_ptr<Indium::Library>> takeResult() {
		return std::move(_result);
	}

	NSArray<MTLDynamicLibraryInternal*>* objects() const {
		NSMutableArray* result = [NSMutableArray arrayWithCapacity: _objects.size()];
		for (MTLDynamicLibraryInternal* library: _objects) [result addObject: library];
		return result;
	}

private:
	void checkLibrary(MTLDynamicLibraryInternal* library) {
		if (library == nil || ![library isKindOfClass: [MTLDynamicLibraryInternal class]]
			|| library.device != _device || !library.library) {
			throw std::invalid_argument("A preloaded library is not a dynamic library of this device");
		}
	}

	void append(MTLDynamicLibraryInternal* library) {
		const void* identity = library.library.get();
		if (_appended.insert(identity).second) {
			_result.push_back(library.library);
			_objects.push_back(library);
		}
	}

	MTLDynamicLibraryInternal* load(const std::string& dependency, MTLLibraryInternal* owner) {
		NSString* name = [NSString stringWithUTF8String: dependency.c_str()];
		@synchronized(owner) {
			if (id<MTLDynamicLibrary> cached = [owner loadedDynamicLibraryForInstallName: name]) {
				return (MTLDynamicLibraryInternal*)cached;
			}
			NSURL* url = dependencyURL(name, owner.sourceURL);
			if (url == nil) {
				throw std::invalid_argument("Dynamic library " + dependency + " cannot be resolved without a usable loader path");
			}
			NSError* error = nil;
			id<MTLDynamicLibrary> loaded = [_device newDynamicLibraryWithURL: url error: &error];
			if (loaded == nil) {
				std::string reason = error.localizedDescription ? ": " + text(error.localizedDescription) : "";
				throw std::invalid_argument("Missing dynamic library " + dependency + reason);
			}
			[owner setLoadedDynamicLibrary: loaded forInstallName: name];
			[loaded release];
			return (MTLDynamicLibraryInternal*)[owner loadedDynamicLibraryForInstallName: name];
		}
	}

	void resolve(const std::string& dependency, MTLLibraryInternal* owner) {
		if (std::find(_stack.begin(), _stack.end(), dependency) != _stack.end()) {
			throw std::invalid_argument("Cyclic dynamic library dependency involving " + dependency);
		}
		auto provided = _provided.find(dependency);
		MTLDynamicLibraryInternal* library = provided != _provided.end() ? provided->second : load(dependency, owner);
		checkLibrary(library);
		if (provided == _provided.end()) {
			_provided.emplace(dependency, library);
			const std::string actualName = text(library.installName);
			if (!actualName.empty()) _provided.try_emplace(actualName, library);
		}
		append(library);
		_stack.push_back(dependency);
		expand(library);
		_stack.pop_back();
	}

	void expand(MTLDynamicLibraryInternal* library) {
		const void* identity = library.library.get();
		if (!_expanded.insert(identity).second) return;
		for (const auto& dependency: library.library->dynamicDependencies()) {
			resolve(dependency, library.metalLibrary);
		}
		for (id<MTLDynamicLibrary> dependency in library.metalLibrary.compileLibraries) {
			MTLDynamicLibraryInternal* sourceDependency = (MTLDynamicLibraryInternal*)dependency;
			checkLibrary(sourceDependency);
			const std::string name = text(sourceDependency.installName);
			if (std::find(_stack.begin(), _stack.end(), name) != _stack.end()) {
				throw std::invalid_argument("Cyclic dynamic library dependency involving " + name);
			}
			if (!name.empty()) _provided.try_emplace(name, sourceDependency);
			append(sourceDependency);
			if (!name.empty()) _stack.push_back(name);
			expand(sourceDependency);
			if (!name.empty()) _stack.pop_back();
		}
	}

	id<MTLDevice> _device;
	std::unordered_map<std::string, MTLDynamicLibraryInternal*> _provided;
	std::unordered_set<const void*> _appended;
	std::unordered_set<const void*> _expanded;
	std::vector<std::string> _stack;
	std::vector<std::shared_ptr<Indium::Library>> _result;
	std::vector<MTLDynamicLibraryInternal*> _objects;
};

}

NSArray<MTLDynamicLibraryInternal*>* MTLResolveDynamicLibraries(
	id<MTLFunction> function, NSArray<id<MTLDynamicLibrary>>* preloadedLibraries)
{
	if (function == nil) return @[];
	auto internalFunction = (MTLFunctionInternal*)function;
	auto owner = (MTLLibraryInternal*)internalFunction.metalLibrary;
	if (owner == nil || !owner.library) return @[];
	LibraryResolver resolver(owner.device);

	NSMutableArray<id<MTLDynamicLibrary>>* ordered = [NSMutableArray array];
	if (preloadedLibraries != nil) [ordered addObjectsFromArray: preloadedLibraries];
	if (owner.compileLibraries != nil) [ordered addObjectsFromArray: owner.compileLibraries];
	for (id<MTLDynamicLibrary> library in ordered) {
		resolver.addProvided((MTLDynamicLibraryInternal*)library);
	}
	for (id<MTLDynamicLibrary> library in ordered) {
		resolver.expandProvided((MTLDynamicLibraryInternal*)library);
	}
	resolver.expandOwner(owner);
	return resolver.objects();
}

std::vector<std::shared_ptr<Indium::Library>> MTLDynamicLibrariesToIndium(
	id<MTLFunction> function, NSArray<id<MTLDynamicLibrary>>* preloadedLibraries)
{
	std::vector<std::shared_ptr<Indium::Library>> result;
	MTLLibraryInternal* owner = function ? (MTLLibraryInternal*)((MTLFunctionInternal*)function).metalLibrary : nil;
	for (MTLDynamicLibraryInternal* library in MTLResolveDynamicLibraries(function, preloadedLibraries)) {
		if (owner.source != nil) continue;
		if (library.metalLibrary.source != nil) {
			throw std::invalid_argument("source and metallib dynamic libraries cannot be mixed yet (" +
				text(library.installName) + " is source); a cross-representation linker is missing");
		}
		result.push_back(library.library);
	}
	return result;
}

#endif
