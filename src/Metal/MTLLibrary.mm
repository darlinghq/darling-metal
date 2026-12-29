// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLArgumentEncoderInternal.h>
#import <Metal/MTLArgumentInternal.h>
#import <Metal/MTLLibraryInternal.h>
#import <Metal/MTLFunctionDescriptor.h>
#import <Metal/MTLDevice.h>
#import <Metal/stubs.h>
#import <Metal/MTLIndiumErrors.h>
#import <Metal/MTLAttributeInfo.h>
#import <Metal/MTLCompileOptions.h>
#include <algorithm>
#include <cstring>
#include <vector>

#if DARLING_METAL_ENABLED
#include <CommonCrypto/CommonDigest.h>
#endif

MTL_EXTERN NSErrorDomain const MTLLibraryErrorDomain = @"MTLLibraryErrorDomain";

#if DARLING_METAL_ENABLED
// The MTLDataType of a function constant of `type` with `components` components (1 to 4), and the size of one of its
// components. In MTLDataType, the 2- to 4-component vectors of a scalar type follow it in that order. MTLDataTypeNone
// for a type Metal has no data type for.
MTLDataType MTLFunctionConstantDataType(Indium::FunctionConstantType type, size_t components, size_t* componentSize)
{
	MTLDataType scalar = MTLDataTypeNone;
	size_t size = 0;
	switch (type) {
		case Indium::FunctionConstantType::Bool: scalar = MTLDataTypeBool; size = 1; break;
		case Indium::FunctionConstantType::Char: scalar = MTLDataTypeChar; size = 1; break;
		case Indium::FunctionConstantType::UChar: scalar = MTLDataTypeUChar; size = 1; break;
		case Indium::FunctionConstantType::Int: scalar = MTLDataTypeInt; size = 4; break;
		case Indium::FunctionConstantType::UInt: scalar = MTLDataTypeUInt; size = 4; break;
		case Indium::FunctionConstantType::Float: scalar = MTLDataTypeFloat; size = 4; break;
		case Indium::FunctionConstantType::Short: scalar = MTLDataTypeShort; size = 2; break;
		case Indium::FunctionConstantType::UShort: scalar = MTLDataTypeUShort; size = 2; break;
		case Indium::FunctionConstantType::Half: scalar = MTLDataTypeHalf; size = 2; break;
		case Indium::FunctionConstantType::Long: scalar = MTLDataTypeLong; size = 8; break;
		case Indium::FunctionConstantType::ULong: scalar = MTLDataTypeULong; size = 8; break;
		default: break;
	}
	if (componentSize) {
		*componentSize = size;
	}
	if (scalar == MTLDataTypeNone || components < 1 || components > 4) {
		return MTLDataTypeNone;
	}
	return static_cast<MTLDataType>(scalar + components - 1);
}
#endif

@interface MTLFunctionConstant ()
- (instancetype)initWithName: (NSString*)name type: (MTLDataType)type index: (NSUInteger)index required: (BOOL)required;
@end

@implementation MTLFunctionConstant

@synthesize name = _name;
@synthesize type = _type;
@synthesize index = _index;

- (instancetype)initWithName: (NSString*)name type: (MTLDataType)type index: (NSUInteger)index required: (BOOL)required
{
	self = [super init];
	if (self != nil) {
		_name = [name copy];
		_type = type;
		_index = index;
		_required = required;
	}
	return self;
}

- (void)dealloc
{
	[_name release];
	[super dealloc];
}

- (BOOL)required
{
	return _required;
}

@end


// MTLVertexAttribute and MTLAttribute carry the same four facts. Their instances are only made for a
// function's reflection.
@interface MTLVertexAttribute ()
- (instancetype)initWithName: (NSString*)name index: (NSUInteger)index type: (MTLDataType)type active: (BOOL)active;
@end

@interface MTLAttribute ()
- (instancetype)initWithName: (NSString*)name index: (NSUInteger)index type: (MTLDataType)type active: (BOOL)active;
@end

@implementation MTLVertexAttribute

@synthesize name = _name;
@synthesize attributeIndex = _attributeIndex;
@synthesize attributeType = _attributeType;

- (instancetype)initWithName: (NSString*)name index: (NSUInteger)index type: (MTLDataType)type active: (BOOL)active
{
	self = [super init];
	if (self != nil) {
		_name = [name copy];
		_attributeIndex = index;
		_attributeType = type;
		_active = active;
	}
	return self;
}

- (void)dealloc
{
	[_name release];
	[super dealloc];
}

- (BOOL)isActive
{
	return _active;
}

- (BOOL)isPatchData
{
	return NO;
}

- (BOOL)isPatchControlPointData
{
	return NO;
}

@end

@implementation MTLAttribute

@synthesize name = _name;
@synthesize attributeIndex = _attributeIndex;
@synthesize attributeType = _attributeType;

- (instancetype)initWithName: (NSString*)name index: (NSUInteger)index type: (MTLDataType)type active: (BOOL)active
{
	self = [super init];
	if (self != nil) {
		_name = [name copy];
		_attributeIndex = index;
		_attributeType = type;
		_active = active;
	}
	return self;
}

- (void)dealloc
{
	[_name release];
	[super dealloc];
}

- (BOOL)isActive
{
	return _active;
}

- (BOOL)isPatchData
{
	return NO;
}

- (BOOL)isPatchControlPointData
{
	return NO;
}

@end

@implementation MTLFunctionInternal

#if DARLING_METAL_ENABLED

@synthesize function = _function;
@synthesize metalLibrary = _metalLibrary;
@synthesize constantValues = _constantValues;
@synthesize archiveKey = _archiveKey;
@synthesize device = _device;
@synthesize functionType = _functionType;
@synthesize name = _name;
@synthesize options = _options;
@synthesize patchType = _patchType;
@synthesize patchControlPointCount = _patchControlPointCount;
@synthesize vertexAttributes = _vertexAttributes;
@synthesize stageInputAttributes = _stageInputAttributes;
@synthesize functionConstantsDictionary = _functionConstantsDictionary;

// QUIRK: a function made with constant values reports no function constants. Not documented. Evidence: black-box
// observation on an Apple M2, macOS 27.3. Test: source_function_constants.
- (void)_forgetFunctionConstants
{
	[_functionConstantsDictionary release];
	_functionConstantsDictionary = [NSDictionary new];
}
@synthesize label = _label;

- (instancetype)initWithFunction: (std::shared_ptr<Indium::Function>)function
                         library: (id<MTLLibrary>)library
                      archiveKey: (NSData*)archiveKey
                  constantValues: (MTLFunctionConstantValues*)constantValues
{
	self = [super init];
	if (self != nil) {
		_function = function;
		_metalLibrary = [library retain];
		_constantValues = [constantValues copy];
		if (_constantValues == nil) _constantValues = [MTLFunctionConstantValues new];
		_device = [library.device retain];
		_archiveKey = [archiveKey copy];

		// cache the name
		_name = [[NSString alloc] initWithUTF8String: _function->name().c_str()];
		// Indium's FunctionType values are Metal's
		_functionType = static_cast<MTLFunctionType>(_function->functionType());

		NSMutableDictionary<NSString*, MTLFunctionConstant*>* constants = [NSMutableDictionary dictionary];
		for (const auto& constant: _function->functionConstants()) {
			MTLDataType type = MTLFunctionConstantDataType(constant.type, constant.componentCount());
			NSString* constantName = [NSString stringWithUTF8String: constant.name.c_str()];
			MTLFunctionConstant* object = [[MTLFunctionConstant alloc] initWithName: constantName type: type index: constant.index required: constant.required];
			constants[constantName] = object;
			[object release];
		}
		_functionConstantsDictionary = [constants copy];

		// a vertex function's [[stage_in]] attributes; the other stages' inputs are not reflected
		if (_functionType == MTLFunctionTypeVertex) {
			NSMutableArray<MTLVertexAttribute*>* vertexAttributes = [NSMutableArray array];
			NSMutableArray<MTLAttribute*>* stageInputAttributes = [NSMutableArray array];
			for (const auto& info: _function->argumentInfo()) {
				if (info.kind != Indium::ArgumentKind::VertexInput) {
					continue;
				}
				NSString* attributeName = [NSString stringWithUTF8String: info.name.c_str()] ?: @"";
				MTLDataType type = static_cast<MTLDataType>(MTLAttributeInfo::dataTypeFromName(info.typeName));
				MTLVertexAttribute* vertexAttribute = [[MTLVertexAttribute alloc] initWithName: attributeName index: info.index type: type active: info.active];
				MTLAttribute* stageInputAttribute = [[MTLAttribute alloc] initWithName: attributeName index: info.index type: type active: info.active];
				[vertexAttributes addObject: vertexAttribute];
				[stageInputAttributes addObject: stageInputAttribute];
				[vertexAttribute release];
				[stageInputAttribute release];
			}
			_vertexAttributes = [vertexAttributes copy];
			_stageInputAttributes = [stageInputAttributes copy];
		}
	}
	return self;
}

- (void)setName: (NSString*)name
{
	NSString* old = _name;
	_name = [name copy];
	[old release];
}

- (void)setOptions: (MTLFunctionOptions)options
{
	_options = options;
}

- (void)dealloc
{
	[_device release];
	[_metalLibrary release];
	[_constantValues release];
	[_archiveKey release];
	[_name release];
	[_vertexAttributes release];
	[_stageInputAttributes release];
	[_functionConstantsDictionary release];
	[_label release];
	[super dealloc];
}

- (id<MTLArgumentEncoder>)newArgumentEncoderWithBufferIndex: (NSUInteger)bufferIndex
{
	return [self newArgumentEncoderWithBufferIndex: bufferIndex reflection: nil];
}

- (id<MTLArgumentEncoder>)newArgumentEncoderWithBufferIndex: (NSUInteger)bufferIndex
                                                 reflection: (MTLAutoreleasedArgument*)reflection
{
	if (reflection) {
		*reflection = nil;
	}

	std::shared_ptr<Indium::ArgumentEncoder> encoder;
	try {
		encoder = _function->newArgumentEncoder(bufferIndex);
	} catch (const std::invalid_argument&) {
		return nil;
	}
	if (!encoder) {
		NSLog(@"MTLFunction: no argument buffer is known at buffer index %lu of '%@'", (unsigned long)bufferIndex, _name);
		return nil;
	}

	if (reflection) {
		for (const auto& info: _function->argumentInfo()) {
			if (info.kind == Indium::ArgumentKind::Buffer && info.index == bufferIndex) {
				*reflection = [[[MTLArgument alloc] initWithInfo: info options: MTLPipelineOptionBufferTypeInfo] autorelease];
				break;
			}
		}
	}
	return [[MTLArgumentEncoderInternal alloc] initWithEncoder: encoder device: _device];
}

#else

@dynamic device;
@dynamic functionType;
@dynamic name;
@dynamic options;
@dynamic patchType;
@dynamic patchControlPointCount;
@dynamic vertexAttributes;
@dynamic stageInputAttributes;
@dynamic functionConstantsDictionary;
@dynamic label;

MTL_UNSUPPORTED_CLASS

#endif

@end

@implementation MTLLibraryInternal

#if DARLING_METAL_ENABLED

@synthesize library = _library;
@synthesize contents = _contents;
@synthesize sourceURL = _sourceURL;
@synthesize compileLibraries = _compileLibraries;
@synthesize source = _source;
@synthesize sourceOptions = _sourceOptions;
@synthesize installName = _installName;
@synthesize type = _type;
@synthesize functionNames = _functionNames;
@synthesize device = _device;
@synthesize label = _label;

- (instancetype)initWithLibrary: (std::shared_ptr<Indium::Library>)library
                         device: (id<MTLDevice>)device
                       contents: (const void*)contents
                         length: (size_t)length
{
	self = [super init];
	if (self != nil) {
		_library = library;
		if (library->isDynamic()) {
			_contents = [[NSData alloc] initWithBytes: contents length: length];
		}
		CC_SHA256_CTX context;
		CC_SHA256_Init(&context);
		for (size_t offset = 0; offset < length; offset += UINT32_MAX) {
			CC_SHA256_Update(&context, static_cast<const char*>(contents) + offset, static_cast<CC_LONG>(std::min<size_t>(length - offset, UINT32_MAX)));
		}
		CC_SHA256_Final(_digest, &context);

		_installName = library->installName().empty() ? nil : [[NSString alloc] initWithUTF8String: library->installName().c_str()];
		_type = library->isDynamic() ? MTLLibraryTypeDynamic : MTLLibraryTypeExecutable;

		auto functionNames = _library->functionNames();
		NSMutableArray<NSString*>* names = [NSMutableArray arrayWithCapacity: functionNames.size()];
		for (const auto& functionName: functionNames) {
			NSString* name = [NSString stringWithUTF8String: functionName.c_str()];
			if (name) {
				[names addObject: name];
			}
		}
		_functionNames = [names copy];
		_loadedDynamicLibraries = [NSMutableDictionary new];

		_device = [device retain];
	}
	return self;
}

- (void)dealloc
{
	[_installName release];
	[_functionNames release];
	[_device release];
	[_label release];
	[_unusableFunctions release];
	[_contents release];
	[_sourceURL release];
	[_compileLibraries release];
	[_loadedDynamicLibraries release];
	[_source release];
	[_sourceOptions release];
	[super dealloc];
}

- (void)setSource: (NSString*)source options: (MTLCompileOptions*)options
{
	NSString* sourceCopy = [source copy];
	MTLCompileOptions* optionsCopy = [options copy];
	[_source release];
	[_sourceOptions release];
	_source = sourceCopy;
	_sourceOptions = optionsCopy;
	_type = options.libraryType;
	if (_type == MTLLibraryTypeDynamic) {
		NSString* installName = [options.installName copy];
		[_installName release];
		_installName = installName;
		[_functionNames release];
		_functionNames = [@[] copy];
	}
}

- (id<MTLDynamicLibrary>)loadedDynamicLibraryForInstallName: (NSString*)installName
{
	return _loadedDynamicLibraries[installName];
}

- (void)setLoadedDynamicLibrary: (id<MTLDynamicLibrary>)library forInstallName: (NSString*)installName
{
	_loadedDynamicLibraries[installName] = library;
}

- (void)setSourceURL: (NSURL*)url
{
	NSURL* copy = [url copy];
	[_sourceURL release];
	_sourceURL = copy;
}

- (void)setCompileLibraries: (NSArray<id<MTLDynamicLibrary>>*)libraries
{
	NSArray* copy = [libraries copy];
	[_compileLibraries release];
	_compileLibraries = copy;
}

- (void)setUnusableFunctions: (NSDictionary<NSString*, NSString*>*)reasons
{
	NSDictionary* copy = [reasons copy];
	[_unusableFunctions release];
	_unusableFunctions = copy;
}

// A function of this library, by its name and the values given for its constants, as the SHA-256 of the
// library's digest, the name and its terminating NUL, and each value (in the order of the constant indices)
// as a little-endian 64-bit index, the constant type's byte and the value in little-endian order (8 bytes
// for long/ulong, 4 bytes for the other types to keep existing Version 1 archive keys unchanged). A vector's
// entry is followed by its other components, each in the size of its first.
- (NSData*)archiveKeyForFunction: (NSString*)functionName
                          values: (const Indium::FunctionConstantValues&)values
{
	CC_SHA256_CTX context;
	CC_SHA256_Init(&context);
	CC_SHA256_Update(&context, _digest, sizeof(_digest));
	const char* name = functionName.UTF8String;
	CC_SHA256_Update(&context, name, static_cast<CC_LONG>(strlen(name) + 1));
	for (const auto& [index, value]: values.byIndex()) {
		const bool wide = value.type == Indium::FunctionConstantType::Long
			|| value.type == Indium::FunctionConstantType::ULong;
		const int valueBytes = wide ? 8 : 4;
		unsigned char entry[17];
		for (int i = 0; i < 8; i++) {
			entry[i] = static_cast<unsigned char>(static_cast<uint64_t>(index) >> (8 * i));
		}
		entry[8] = static_cast<unsigned char>(value.type);
		for (int i = 0; i < valueBytes; i++) {
			entry[9 + i] = static_cast<unsigned char>(value.component(0) >> (8 * i));
		}
		CC_SHA256_Update(&context, entry, static_cast<CC_LONG>(9 + valueBytes));
		for (size_t component = 1; component < value.componentCount(); component++) {
			for (int i = 0; i < valueBytes; i++) {
				entry[i] = static_cast<unsigned char>(value.component(component) >> (8 * i));
			}
			CC_SHA256_Update(&context, entry, static_cast<CC_LONG>(valueBytes));
		}
	}
	NSMutableData* key = [NSMutableData dataWithLength: CC_SHA256_DIGEST_LENGTH];
	CC_SHA256_Final(static_cast<unsigned char*>(key.mutableBytes), &context);
	return key;
}

- (id<MTLFunction>)_newFunctionWithName: (NSString*)functionName error: (NSError**)error
{
	if (!functionName) {
		MTLSetError(error, MTLLibraryErrorFunctionNotFound, @"No function name");
		return nil;
	}
	if (NSString* reason = _unusableFunctions[functionName]) {
		MTLSetError(error, MTLLibraryErrorUnsupported, [NSString stringWithFormat: @"Function '%@' cannot be used: %@", functionName, reason]);
		return nil;
	}
	auto func = MTLCallIndium(error, MTLLibraryErrorUnsupported, [&]() {
		return _library->newFunction(functionName.UTF8String);
	});
	if (!func) {
		if (error && !*error) {
			MTLSetError(error, MTLLibraryErrorFunctionNotFound, [NSString stringWithFormat: @"Function '%@' was not found in the library", functionName]);
		}
		return nil;
	}
	return [[MTLFunctionInternal alloc] initWithFunction: func library: self
		archiveKey: [self archiveKeyForFunction: functionName values: {}] constantValues: nil];
}

- (id<MTLFunction>)newFunctionWithName: (NSString*)functionName
{
	return [self _newFunctionWithName: functionName error: nullptr];
}

- (id<MTLFunction>)newFunctionWithName: (NSString*)functionName
                        constantValues: (MTLFunctionConstantValues*)constantValues
                                 error: (NSError**)error
{
	if (error) {
		*error = nil;
	}
	if (!functionName) {
		MTLSetError(error, MTLLibraryErrorFunctionNotFound, @"No function name");
		return nil;
	}
	if (NSString* reason = _unusableFunctions[functionName]) {
		MTLSetError(error, MTLLibraryErrorUnsupported, [NSString stringWithFormat: @"Function '%@' cannot be used: %@", functionName, reason]);
		return nil;
	}

	// the function's own constants say which of the values apply to it
	auto plain = MTLCallIndium(error, MTLLibraryErrorUnsupported, [&]() {
		return _library->newFunction(functionName.UTF8String);
	});
	if (!plain) {
		if (error && !*error) {
			MTLSetError(error, MTLLibraryErrorFunctionNotFound, [NSString stringWithFormat: @"Function '%@' was not found in the library", functionName]);
		}
		return nil;
	}

	Indium::FunctionConstantValues values;
	NSDictionary* byIndex = [constantValues constantsByIndex];
	NSDictionary* byName = [constantValues constantsByName];
	for (const auto& constant: plain->functionConstants()) {
		NSString* constantName = [NSString stringWithUTF8String: constant.name.c_str()];
		// a value set by index takes precedence over one set by name
		NSDictionary* entry = byIndex[@(constant.index)] ?: byName[constantName];
		if (entry == nil) {
			continue;
		}

		MTLDataType type = static_cast<MTLDataType>([entry[@"type"] unsignedIntegerValue]);
		NSData* data = entry[@"data"];
		// a vector's value is its components in order; a 3-component vector takes the space of a 4-component one
		size_t components = constant.componentCount();
		size_t componentSize = 0;
		MTLDataType expected = MTLFunctionConstantDataType(constant.type, components, &componentSize);
		if (expected == MTLDataTypeNone || type != expected || data.length != componentSize * (components == 3 ? 4 : components)) {
			MTLSetError(error, MTLLibraryErrorCompileFailure, [NSString stringWithFormat: @"The value for function constant '%@' (index %lu) does not have the constant's type", constantName, (unsigned long)constant.index]);
			return nil;
		}
		std::vector<uint64_t> bits(components, 0);
		for (size_t i = 0; i < components; i++) {
			const uint8_t* component = static_cast<const uint8_t*>(data.bytes) + i * componentSize;
			if (constant.type == Indium::FunctionConstantType::Bool) {
				bits[i] = *component != 0 ? 1 : 0;
			} else {
				memcpy(&bits[i], component, componentSize);
			}
		}
		if (components == 1) {
			values.setValue(constant.index, constant.type, bits[0]);
		} else {
			values.setVectorValue(constant.index, constant.type, bits);
		}
	}

	std::string message;
	auto func = MTLCallIndium(error, MTLLibraryErrorCompileFailure, [&]() {
		return _library->newFunction(functionName.UTF8String, values, &message);
	});
	if (!func) {
		if (error && !*error) {
			MTLSetError(error, MTLLibraryErrorCompileFailure, [NSString stringWithUTF8String: message.c_str()]);
		}
		return nil;
	}
	MTLFunctionInternal* specialized = [[MTLFunctionInternal alloc] initWithFunction: func library: self
		archiveKey: [self archiveKeyForFunction: functionName values: values] constantValues: constantValues];
	[specialized _forgetFunctionConstants];
	return specialized;
}

- (void)newFunctionWithName: (NSString*)functionName
             constantValues: (MTLFunctionConstantValues*)constantValues
          completionHandler: (void (^)(id<MTLFunction> function, NSError* error))completionHandler
{
	NSError* error = nil;
	id<MTLFunction> function = [self newFunctionWithName: functionName constantValues: constantValues error: &error];
	void (^handler)(id<MTLFunction>, NSError*) = [completionHandler copy];
	dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
		handler(function, error);
		[function release];
		[handler release];
	});
}

- (id<MTLFunction>)newFunctionWithDescriptor: (MTLFunctionDescriptor*)descriptor
                                       error: (NSError**)error
{
	if (error) {
		*error = nil;
	}
	NSString* functionName = descriptor.name;
	MTLFunctionInternal* function;
	if (descriptor.constantValues) {
		function = [self newFunctionWithName: functionName constantValues: descriptor.constantValues error: error];
	} else {
		function = [self _newFunctionWithName: functionName error: error];
	}
	if (!function) {
		return nil;
	}
	if (descriptor.specializedName) {
		function.name = descriptor.specializedName;
	}
	function.options = descriptor.options;
	return function;
}

- (void)newFunctionWithDescriptor: (MTLFunctionDescriptor*)descriptor
                completionHandler: (void (^)(id<MTLFunction> function, NSError* error))completionHandler
{
	NSError* error = nil;
	id<MTLFunction> function = [self newFunctionWithDescriptor: descriptor error: &error];
	void (^handler)(id<MTLFunction>, NSError*) = [completionHandler copy];
	dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
		handler(function, error);
		[function release];
		[handler release];
	});
}

#else

@dynamic installName;
@dynamic type;
@dynamic functionNames;
@dynamic device;
@dynamic label;

MTL_UNSUPPORTED_CLASS

#endif

@end
