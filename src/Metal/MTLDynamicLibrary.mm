// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLLibraryInternal.h>
#import <Metal/MTLDevice.h>

#include <algorithm>
#include <stdexcept>
#include <unordered_set>

#if DARLING_METAL_ENABLED

@implementation MTLDynamicLibraryInternal

@synthesize library = _library;
@synthesize device = _device;
@synthesize installName = _installName;
@synthesize label = _label;
@synthesize sourceURL = _sourceURL;

- (instancetype)initWithLibrary: (MTLLibraryInternal*)library
{
	self = [super init];
	if (self != nil) {
		_library = library.library;
		_device = [library.device retain];
		_installName = [library.installName copy];
		_contents = [library.contents copy];
		_sourceURL = [library.sourceURL copy];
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
	[super dealloc];
}

- (BOOL)serializeToURL: (NSURL*)url error: (NSError**)error
{
	if (error) *error = nil;
	if (url == nil || !url.isFileURL || _contents == nil) {
		if (error) {
			*error = [NSError errorWithDomain: MTLDynamicLibraryDomain
				code: MTLDynamicLibraryErrorInvalidFile
				userInfo: @{ NSLocalizedDescriptionKey: @"The dynamic library has no serializable file contents" }];
		}
		return NO;
	}
	return [_contents writeToURL: url options: NSDataWritingAtomic error: error];
}

@end

namespace {

std::string text(NSString* value) {
	const char* utf8 = value.UTF8String;
	return utf8 ? utf8 : "";
}

NSURL* dependencyURL(NSString* installName, NSURL* ownerURL) {
	if (installName.length == 0 || ownerURL == nil || !ownerURL.isFileURL) return nil;
	NSString* directory = ownerURL.path.stringByDeletingLastPathComponent;
	NSString* path = installName;
	for (NSString* prefix in @[ @"@loader_path/", @"@executable_path/" ]) {
		if ([path hasPrefix: prefix]) {
			path = [directory stringByAppendingPathComponent: [path substringFromIndex: prefix.length]];
			return [NSURL fileURLWithPath: path.stringByStandardizingPath];
		}
	}
	if (!path.isAbsolutePath) path = [directory stringByAppendingPathComponent: path];
	return [NSURL fileURLWithPath: path.stringByStandardizingPath];
}

void appendLibrary(MTLDynamicLibraryInternal* dynamicLibrary,
	std::vector<std::shared_ptr<Indium::Library>>& result,
	std::vector<std::string>& dependencyStack,
	std::unordered_set<const void*>& expanded)
{
	if (dynamicLibrary == nil || !dynamicLibrary.library) {
		throw std::invalid_argument("A preloaded library is not a Darling Metal dynamic library");
	}
	result.push_back(dynamicLibrary.library);
	const void* identity = dynamicLibrary.library.get();
	if (!expanded.insert(identity).second) return;

	for (const auto& dependency: dynamicLibrary.library->dynamicDependencies()) {
		if (std::find(dependencyStack.begin(), dependencyStack.end(), dependency) != dependencyStack.end()) {
			throw std::invalid_argument("Cyclic dynamic library dependency involving " + dependency);
		}
		NSString* name = [NSString stringWithUTF8String: dependency.c_str()];
		NSURL* url = dependencyURL(name, dynamicLibrary.sourceURL);
		if (url == nil) {
			throw std::invalid_argument("Dynamic library " + dependency + " cannot be resolved without its file URL");
		}
		NSError* error = nil;
		id<MTLDynamicLibrary> loaded = [dynamicLibrary.device newDynamicLibraryWithURL: url error: &error];
		if (loaded == nil) {
			std::string reason = error.localizedDescription ? ": " + text(error.localizedDescription) : "";
			throw std::invalid_argument("Missing dynamic library " + dependency + reason);
		}
		dependencyStack.push_back(dependency);
		appendLibrary((MTLDynamicLibraryInternal*)loaded, result, dependencyStack, expanded);
		dependencyStack.pop_back();
		[loaded release];
	}
}

}

std::vector<std::shared_ptr<Indium::Library>> MTLDynamicLibrariesToIndium(
	id<MTLFunction> function, NSArray<id<MTLDynamicLibrary>>* preloadedLibraries)
{
	std::vector<std::shared_ptr<Indium::Library>> result;
	if (function == nil) return result;
	auto internalFunction = (MTLFunctionInternal*)function;
	auto owner = (MTLLibraryInternal*)internalFunction.metalLibrary;
	if (owner == nil || !owner.library) return result;
	std::vector<std::string> stack;
	std::unordered_set<const void*> expanded;

	NSMutableArray<id<MTLDynamicLibrary>>* ordered = [NSMutableArray array];
	if (preloadedLibraries != nil) [ordered addObjectsFromArray: preloadedLibraries];
	if (owner.compileLibraries != nil) [ordered addObjectsFromArray: owner.compileLibraries];
	for (id<MTLDynamicLibrary> library in ordered) {
		if (![library isKindOfClass: [MTLDynamicLibraryInternal class]]) {
			throw std::invalid_argument("A preloaded library is not a Darling Metal dynamic library");
		}
		appendLibrary((MTLDynamicLibraryInternal*)library, result, stack, expanded);
	}

	for (const auto& dependency: owner.library->dynamicDependencies()) {
		NSString* name = [NSString stringWithUTF8String: dependency.c_str()];
		NSURL* url = dependencyURL(name, owner.sourceURL);
		if (url == nil) {
			throw std::invalid_argument("Dynamic library " + dependency + " cannot be resolved without the metallib's file URL");
		}
		NSError* error = nil;
		id<MTLDynamicLibrary> loaded = [owner.device newDynamicLibraryWithURL: url error: &error];
		if (loaded == nil) {
			std::string reason = error.localizedDescription ? ": " + text(error.localizedDescription) : "";
			throw std::invalid_argument("Missing dynamic library " + dependency + reason);
		}
		stack.push_back(dependency);
		appendLibrary((MTLDynamicLibraryInternal*)loaded, result, stack, expanded);
		stack.pop_back();
		[loaded release];
	}
	return result;
}

#endif
