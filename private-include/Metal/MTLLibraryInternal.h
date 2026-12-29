// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#ifndef _METAL_MTLLIBRARYINTERNAL_H_
#define _METAL_MTLLIBRARYINTERNAL_H_

#import <Metal/MTLLibrary.h>
#import <Metal/MTLFunctionConstantValues.h>

#if DARLING_METAL_ENABLED
#include <indium/indium.hpp>
#endif

@interface MTLFunctionInternal : NSObject <MTLFunction>

#if DARLING_METAL_ENABLED
{
@private
	id<MTLLibrary> _metalLibrary;
}
@property(readonly) std::shared_ptr<Indium::Function> function;
@property(readonly) id<MTLLibrary> metalLibrary;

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
                      archiveKey: (NSData*)archiveKey;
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
}
@property(readonly) std::shared_ptr<Indium::Library> library;
@property(readonly) NSData* contents;
@property(readonly) NSURL* sourceURL;
@property(readonly) NSArray<id<MTLDynamicLibrary>>* compileLibraries;

// `contents` are the bytes Indium made the library from: a metallib, or the SPIR-V compiled from source
- (instancetype)initWithLibrary: (std::shared_ptr<Indium::Library>)library
                         device: (id<MTLDevice>)device
                       contents: (const void*)contents
                         length: (size_t)length;

// functions of the library that cannot be made, by name, with the reason each one is refused for
- (void)setUnusableFunctions: (NSDictionary<NSString*, NSString*>*)reasons;
- (void)setSourceURL: (NSURL*)url;
- (void)setCompileLibraries: (NSArray<id<MTLDynamicLibrary>>*)libraries;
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
}

@property(readonly) std::shared_ptr<Indium::Library> library;
@property(readonly) NSURL* sourceURL;

- (instancetype)initWithLibrary: (MTLLibraryInternal*)library;
@end

std::vector<std::shared_ptr<Indium::Library>> MTLDynamicLibrariesToIndium(
	id<MTLFunction> function, NSArray<id<MTLDynamicLibrary>>* preloadedLibraries);
#endif

/* What -[MTLFunctionConstantValues setConstantValue:...] recorded, for the library to apply. */
@interface MTLFunctionConstantValues (Internal)

/* @{ NSNumber index: @{ @"type": NSNumber(MTLDataType), @"data": NSData } } */
- (NSDictionary*)constantsByIndex;
/* The same, keyed by name. */
- (NSDictionary*)constantsByName;

@end

#endif // _METAL_MTLLIBRARYINTERNAL_H_
