// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#ifndef _METAL_MTLLIBRARYINTERNAL_H_
#define _METAL_MTLLIBRARYINTERNAL_H_

#import <Metal/MTLLibrary.h>
#import <Metal/MTLFunctionConstantValues.h>

@class MTLCompileOptions;

#if DARLING_METAL_ENABLED
#include <indium/indium.hpp>
#endif

@interface MTLFunctionInternal : NSObject <MTLFunction>

#if DARLING_METAL_ENABLED
{
@private
	id<MTLLibrary> _metalLibrary;
	MTLFunctionConstantValues* _constantValues;
}
@property(readonly) std::shared_ptr<Indium::Function> function;
@property(readonly) id<MTLLibrary> metalLibrary;
@property(readonly) MTLFunctionConstantValues* constantValues;

// What identifies the function's code in a binary archive: a digest of its library's contents, its name and
// the values of its function constants
@property(readonly) NSData* archiveKey;

// after specialization there are no function constants left to report
- (void)_forgetFunctionConstants;

// set by -[MTLLibrary newFunctionWithDescriptor:error:] from the descriptor
- (void)setName: (NSString*)name;
- (void)setOptions: (MTLFunctionOptions)options;

- (instancetype)initWithFunction: (std::shared_ptr<Indium::Function>)function
                         library: (id<MTLLibrary>)library
                      archiveKey: (NSData*)archiveKey
                  constantValues: (MTLFunctionConstantValues*)constantValues;
#endif

@end

@interface MTLLibraryInternal : NSObject <MTLLibrary>

#if DARLING_METAL_ENABLED
{
@private
	std::shared_ptr<Indium::Library> _library;
	unsigned char _digest[32];
	NSDictionary<NSString*, NSString*>* _unusableFunctions;
	NSData* _contents;
	NSURL* _sourceURL;
	NSArray<id<MTLDynamicLibrary>>* _compileLibraries;
	NSMutableDictionary<NSString*, id<MTLDynamicLibrary>>* _loadedDynamicLibraries;
	NSString* _source;
	MTLCompileOptions* _sourceOptions;
}
@property(readonly) std::shared_ptr<Indium::Library> library;
@property(readonly) NSData* contents;
@property(readonly) NSURL* sourceURL;
@property(readonly) NSArray<id<MTLDynamicLibrary>>* compileLibraries;
@property(readonly) NSString* source;
@property(readonly) MTLCompileOptions* sourceOptions;

// `contents` are the bytes Indium made the library from: a metallib, or the SPIR-V compiled from source
- (instancetype)initWithLibrary: (std::shared_ptr<Indium::Library>)library
                         device: (id<MTLDevice>)device
                       contents: (const void*)contents
                         length: (size_t)length;

// functions of the library that cannot be made, by name, with the reason each one is refused for
- (void)setUnusableFunctions: (NSDictionary<NSString*, NSString*>*)reasons;
- (void)setSourceURL: (NSURL*)url;
- (void)setCompileLibraries: (NSArray<id<MTLDynamicLibrary>>*)libraries;
- (void)setSource: (NSString*)source options: (MTLCompileOptions*)options;
- (id<MTLDynamicLibrary>)loadedDynamicLibraryForInstallName: (NSString*)installName;
- (void)setLoadedDynamicLibrary: (id<MTLDynamicLibrary>)library forInstallName: (NSString*)installName;
#endif

@end

#if DARLING_METAL_ENABLED
@interface MTLDynamicLibraryInternal : NSObject <MTLDynamicLibrary> {
@private
	std::shared_ptr<Indium::Library> _library;
	id<MTLDevice> _device;
	NSString* _installName;
	NSString* _label;
	NSData* _contents;
	NSURL* _sourceURL;
	MTLLibraryInternal* _metalLibrary;
}

@property(readonly) std::shared_ptr<Indium::Library> library;
@property(readonly) NSURL* sourceURL;
@property(readonly) MTLLibraryInternal* metalLibrary;

- (instancetype)initWithLibrary: (MTLLibraryInternal*)library;
@end

std::vector<std::shared_ptr<Indium::Library>> MTLDynamicLibrariesToIndium(
	id<MTLFunction> function, NSArray<id<MTLDynamicLibrary>>* preloadedLibraries);
NSArray<MTLDynamicLibraryInternal*>* MTLResolveDynamicLibraries(
	id<MTLFunction> function, NSArray<id<MTLDynamicLibrary>>* preloadedLibraries);
std::shared_ptr<Indium::Function> MTLFunctionToIndium(
	id<MTLFunction> function, NSArray<id<MTLDynamicLibrary>>* preloadedLibraries);
MTLDataType MTLFunctionConstantDataType(Indium::FunctionConstantType type, size_t components,
	size_t* componentSize = nullptr);
NSData* MTLSourceDynamicLibraryData(MTLLibraryInternal* library, NSError** error);
BOOL MTLReadSourceDynamicLibraryData(NSData* data, NSString** source, MTLCompileOptions** options,
	NSArray<NSData*>** libraries, NSError** error);
#endif

/* What -[MTLFunctionConstantValues setConstantValue:...] recorded, for the library to apply. */
@interface MTLFunctionConstantValues (Internal)

/* @{ NSNumber index: @{ @"type": NSNumber(MTLDataType), @"data": NSData } } */
- (NSDictionary*)constantsByIndex;
/* The same, keyed by name. */
- (NSDictionary*)constantsByName;

@end

#endif // _METAL_MTLLIBRARYINTERNAL_H_
