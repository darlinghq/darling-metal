// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLArgumentInternal.h>
#import <Metal/MTLAttributeInfo.h>
#import <Metal/stubs.h>

#if DARLING_METAL_ENABLED

// MTLDataTypeNone for anything but a scalar, vector or matrix type name. A packed vector has the
// data type of the vector; its size and alignment are reported separately.
static MTLDataType dataTypeForName(const std::string& name)
{
	static const std::string packed = "packed_";
	if (name.compare(0, packed.size(), packed) == 0) {
		std::string vector = name.substr(packed.size());
		bool isVector = !vector.empty() && vector.back() >= '2' && vector.back() <= '4' && vector.find('x') == std::string::npos;
		return isVector ? static_cast<MTLDataType>(MTLAttributeInfo::dataTypeFromName(vector)) : MTLDataTypeNone;
	}
	return static_cast<MTLDataType>(MTLAttributeInfo::dataTypeFromName(name));
}

// A texture argument as its MSL type describes it, e.g. "texture2d<float, read>"
struct TextureDescription {
	MTLTextureType type;
	BOOL depth;
	MTLDataType dataType;
	MTLBindingAccess access;
};

static bool describeTexture(const std::string& typeName, TextureDescription& description)
{
	auto open = typeName.find('<');
	auto comma = typeName.find(',', open);
	auto close = typeName.find('>', comma);
	if (open == std::string::npos || comma == std::string::npos || close == std::string::npos) {
		return false;
	}

	std::string className = typeName.substr(0, open);
	description.depth = className.compare(0, 5, "depth") == 0;
	if (description.depth) {
		className.replace(0, 5, "texture");
	}
	static const struct { const char* name; MTLTextureType type; } classes[] = {
		{ "texture1d", MTLTextureType1D },
		{ "texture1d_array", MTLTextureType1DArray },
		{ "texture2d", MTLTextureType2D },
		{ "texture2d_array", MTLTextureType2DArray },
		{ "texture2d_ms", MTLTextureType2DMultisample },
		{ "texture2d_ms_array", MTLTextureType2DMultisampleArray },
		{ "texturecube", MTLTextureTypeCube },
		{ "texturecube_array", MTLTextureTypeCubeArray },
		{ "texture3d", MTLTextureType3D },
		{ "texture_buffer", MTLTextureTypeTextureBuffer },
	};
	bool found = false;
	for (const auto& entry: classes) {
		if (className == entry.name) {
			description.type = entry.type;
			found = true;
			break;
		}
	}

	auto sampleStart = typeName.find_first_not_of(" \t", open + 1);
	auto sampleEnd = typeName.find_last_not_of(" \t", comma - 1);
	auto accessStart = typeName.find_first_not_of(" \t", comma + 1);
	auto accessEnd = typeName.find_last_not_of(" \t", close - 1);
	if (!found || sampleStart >= comma || accessStart >= close) {
		return false;
	}
	description.dataType = dataTypeForName(typeName.substr(sampleStart, sampleEnd + 1 - sampleStart));

	std::string access = typeName.substr(accessStart, accessEnd + 1 - accessStart);
	if (access.compare(0, 8, "access::") == 0) {
		access.erase(0, 8);
	}
	if (access == "sample" || access == "read") {
		description.access = MTLBindingAccessReadOnly;
	} else if (access == "write") {
		description.access = MTLBindingAccessWriteOnly;
	} else if (access == "read_write") {
		description.access = MTLBindingAccessReadWrite;
	} else {
		return false;
	}
	return true;
}

@interface MTLStructMember ()
- (instancetype)initWithInfo: (const Indium::ArgumentMemberInfo&)info;
@end

@interface MTLType ()
- (instancetype)initWithDataType: (MTLDataType)dataType;
@end

@interface MTLStructType ()
- (instancetype)initWithMembers: (NSArray<MTLStructMember*>*)members;
- (instancetype)initWithInfo: (const Indium::ArgumentMemberInfo&)info;
@end

@interface MTLArrayType ()
- (instancetype)initWithInfo: (const Indium::ArgumentMemberInfo&)info;
@end

@interface MTLPointerType ()
- (instancetype)initWithInfo: (const Indium::ArgumentMemberInfo&)info;
@end

@interface MTLTextureReferenceType ()
- (instancetype)initWithInfo: (const Indium::ArgumentMemberInfo&)info;
@end

@interface MTLArgument ()
- (instancetype)initWithInfo: (const Indium::ArgumentInfo&)info options: (MTLPipelineOption)options;
@end

static MTLType* reflectionTypeForInfo(const Indium::ArgumentMemberInfo& info);

@implementation MTLType

@synthesize dataType = _dataType;

- (instancetype)initWithDataType: (MTLDataType)dataType
{
	self = [super init];
	if (self != nil) {
		_dataType = dataType;
	}
	return self;
}

@end

@implementation MTLArrayType

@synthesize arrayLength = _arrayLength;
@synthesize stride = _stride;
@synthesize argumentIndexStride = _argumentIndexStride;

- (instancetype)initWithInfo: (const Indium::ArgumentMemberInfo&)info
{
	self = [super initWithDataType: MTLDataTypeArray];
	if (self != nil) {
		_arrayLength = info.arrayLength;
		_stride = info.stride;
		_argumentIndexStride = info.argumentIndexStride;
		if (!info.children.empty()) {
			_elementTypeInfo = [reflectionTypeForInfo(info.children.front()) retain];
		}
	}
	return self;
}

- (void)dealloc
{
	[_elementTypeInfo release];
	[super dealloc];
}

- (MTLDataType)elementType { return _elementTypeInfo ? _elementTypeInfo.dataType : MTLDataTypeNone; }
- (MTLArrayType*)elementArrayType { return self.elementType == MTLDataTypeArray ? (MTLArrayType*)_elementTypeInfo : nil; }
- (MTLPointerType*)elementPointerType { return self.elementType == MTLDataTypePointer ? (MTLPointerType*)_elementTypeInfo : nil; }
- (MTLStructType*)elementStructType { return self.elementType == MTLDataTypeStruct ? (MTLStructType*)_elementTypeInfo : nil; }
- (MTLTextureReferenceType*)elementTextureReferenceType { return self.elementType == MTLDataTypeTexture ? (MTLTextureReferenceType*)_elementTypeInfo : nil; }

@end


@implementation MTLPointerType

@synthesize access = _access;
@synthesize alignment = _alignment;
@synthesize dataSize = _dataSize;
@synthesize elementIsArgumentBuffer = _elementIsArgumentBuffer;

- (instancetype)initWithInfo: (const Indium::ArgumentMemberInfo&)info
{
	self = [super initWithDataType: MTLDataTypePointer];
	if (self != nil) {
		_access = static_cast<MTLBindingAccess>(info.access);
		_alignment = info.alignment;
		_dataSize = info.size;
		_elementIsArgumentBuffer = info.argumentBuffer;
		if (!info.children.empty()) {
			_elementTypeInfo = [reflectionTypeForInfo(info.children.front()) retain];
		}
	}
	return self;
}

- (void)dealloc
{
	[_elementTypeInfo release];
	[super dealloc];
}

- (MTLDataType)elementType { return _elementTypeInfo ? _elementTypeInfo.dataType : MTLDataTypeNone; }
- (MTLArrayType*)elementArrayType { return self.elementType == MTLDataTypeArray ? (MTLArrayType*)_elementTypeInfo : nil; }
- (MTLStructType*)elementStructType { return self.elementType == MTLDataTypeStruct ? (MTLStructType*)_elementTypeInfo : nil; }

@end

@implementation MTLTextureReferenceType

@synthesize access = _access;
@synthesize textureType = _textureType;
@synthesize textureDataType = _textureDataType;
@synthesize depthTexture = _depthTexture;

- (instancetype)initWithInfo: (const Indium::ArgumentMemberInfo&)info
{
	self = [super initWithDataType: MTLDataTypeTexture];
	if (self != nil) {
		_access = static_cast<MTLBindingAccess>(info.access);
		TextureDescription description {};
		if (describeTexture(info.typeName, description)) {
			_textureType = description.type;
			_textureDataType = description.dataType;
			_depthTexture = description.depth;
		}
	}
	return self;
}

@end

@implementation MTLTensorReferenceType

@synthesize tensorDataType = _tensorDataType;
@synthesize indexType = _indexType;
@synthesize dimensions = _dimensions;
@synthesize access = _access;

- (instancetype)init
{
	[self release];
	[NSException raise: NSGenericException format: @"Metal tensor shader reflection is unavailable"];
	return nil;
}

- (void)dealloc
{
	[_dimensions release];
	[super dealloc];
}

@end

@implementation MTLStructMember

@synthesize name = _name;
@synthesize offset = _offset;
@synthesize dataType = _dataType;
@synthesize argumentIndex = _argumentIndex;

- (instancetype)initWithInfo: (const Indium::ArgumentMemberInfo&)info
{
	self = [super init];
	if (self != nil) {
		_name = [[NSString alloc] initWithUTF8String: info.name.c_str()];
		_offset = info.offset;
		_argumentIndex = info.argumentIndex;
		_reflectionType = [reflectionTypeForInfo(info) retain];
		_dataType = _reflectionType.dataType;
	}
	return self;
}

- (void)dealloc
{
	[_name release];
	[_reflectionType release];
	[super dealloc];
}

- (MTLArrayType*)arrayType { return _dataType == MTLDataTypeArray ? (MTLArrayType*)_reflectionType : nil; }
- (MTLPointerType*)pointerType { return _dataType == MTLDataTypePointer ? (MTLPointerType*)_reflectionType : nil; }
- (MTLStructType*)structType { return _dataType == MTLDataTypeStruct ? (MTLStructType*)_reflectionType : nil; }
- (MTLTextureReferenceType*)textureReferenceType { return _dataType == MTLDataTypeTexture ? (MTLTextureReferenceType*)_reflectionType : nil; }

@end

@implementation MTLStructType

@synthesize members = _members;

- (instancetype)initWithMembers: (NSArray<MTLStructMember*>*)members
{
	self = [super initWithDataType: MTLDataTypeStruct];
	if (self != nil) {
		_members = [members copy];
	}
	return self;
}

- (instancetype)initWithInfo: (const Indium::ArgumentMemberInfo&)info
{
	NSMutableArray<MTLStructMember*>* members = [NSMutableArray arrayWithCapacity: info.children.size()];
	for (const auto& memberInfo: info.children) {
		MTLStructMember* member = [[MTLStructMember alloc] initWithInfo: memberInfo];
		[members addObject: member];
		[member release];
	}
	return [self initWithMembers: members];
}

- (void)dealloc
{
	[_members release];
	[super dealloc];
}

- (MTLStructMember*)memberByName: (NSString*)name
{
	for (MTLStructMember* member in _members) {
		if ([member.name isEqualToString: name]) {
			return member;
		}
	}
	return nil;
}

@end


static MTLType* reflectionTypeForInfo(const Indium::ArgumentMemberInfo& info)
{
	using Kind = Indium::ArgumentMemberInfo::Kind;
	MTLType* result = nil;
	switch (info.kind) {
		case Kind::Struct:
			result = [[MTLStructType alloc] initWithInfo: info];
			break;
		case Kind::Array:
			result = [[MTLArrayType alloc] initWithInfo: info];
			break;
		case Kind::Pointer:
			result = [[MTLPointerType alloc] initWithInfo: info];
			break;
		case Kind::Texture:
			result = [[MTLTextureReferenceType alloc] initWithInfo: info];
			break;
		case Kind::Sampler:
			result = [[MTLType alloc] initWithDataType: MTLDataTypeSampler];
			break;
		case Kind::Value:
			result = [[MTLType alloc] initWithDataType: dataTypeForName(info.typeName)];
			break;
	}
	return [result autorelease];
}

// The layout of a buffer's pointee, or nil when Indium has no members for it
static MTLStructType* structTypeForArgument(const Indium::ArgumentInfo& info)
{
	if (info.bufferData.kind == Indium::ArgumentMemberInfo::Kind::Struct) {
		return (MTLStructType*)reflectionTypeForInfo(info.bufferData);
	}
	if (info.members.empty()) {
		return nil;
	}
	NSMutableArray<MTLStructMember*>* members = [NSMutableArray arrayWithCapacity: info.members.size()];
	for (const auto& memberInfo: info.members) {
		MTLStructMember* member = [[MTLStructMember alloc] initWithInfo: memberInfo];
		[members addObject: member];
		[member release];
	}
	return [[[MTLStructType alloc] initWithMembers: members] autorelease];
}

static MTLPointerType* pointerTypeForArgument(const Indium::ArgumentInfo& info)
{
	Indium::ArgumentMemberInfo pointer;
	pointer.kind = Indium::ArgumentMemberInfo::Kind::Pointer;
	pointer.typeName = info.typeName;
	pointer.size = info.size;
	pointer.alignment = info.alignment;
	pointer.access = info.access;
	pointer.argumentBuffer = info.bufferData.argumentBuffer;
	if (!info.bufferData.typeName.empty() || info.bufferData.kind != Indium::ArgumentMemberInfo::Kind::Value) {
		pointer.children.push_back(info.bufferData);
	} else {
		Indium::ArgumentMemberInfo element;
		element.kind = info.members.empty() ? Indium::ArgumentMemberInfo::Kind::Value : Indium::ArgumentMemberInfo::Kind::Struct;
		element.typeName = info.typeName;
		element.size = info.size;
		element.alignment = info.alignment;
		element.children = info.members;
		pointer.children.push_back(std::move(element));
	}
	return (MTLPointerType*)reflectionTypeForInfo(pointer);
}

static MTLArgumentType argumentTypeForKind(Indium::ArgumentKind kind)
{
	switch (kind) {
		case Indium::ArgumentKind::ThreadgroupMemory:
			return MTLArgumentTypeThreadgroupMemory;
		case Indium::ArgumentKind::Texture:
			return MTLArgumentTypeTexture;
		case Indium::ArgumentKind::Sampler:
			return MTLArgumentTypeSampler;
		case Indium::ArgumentKind::Buffer:
		default:
			return MTLArgumentTypeBuffer;
	}
}

@implementation MTLArgument

@synthesize name = _name;
@synthesize type = _type;
@synthesize index = _index;
@synthesize bufferAlignment = _bufferAlignment;
@synthesize bufferDataSize = _bufferDataSize;
@synthesize bufferStructType = _bufferStructType;
@synthesize bufferDataType = _bufferDataType;
@synthesize access = _access;
@synthesize textureType = _textureType;
@synthesize textureDataType = _textureDataType;
@synthesize isDepthTexture = _isDepthTexture;
@synthesize arrayLength = _arrayLength;

- (instancetype)initWithInfo: (const Indium::ArgumentInfo&)info options: (MTLPipelineOption)options
{
	self = [super init];
	if (self != nil) {
		_name = [[NSString alloc] initWithUTF8String: info.name.c_str()];
		_type = argumentTypeForKind(info.kind);
		_index = info.index;
		_arrayLength = info.arrayLength;
		_access = static_cast<MTLBindingAccess>(info.access);
		_active = info.active;
		if (_type == MTLArgumentTypeBuffer) {
			_bufferDataType = info.bufferData.typeName.empty()
				? (info.members.empty() ? dataTypeForName(info.typeName) : MTLDataTypeStruct)
				: reflectionTypeForInfo(info.bufferData).dataType;
			_bufferAlignment = info.alignment;
			_bufferDataSize = info.size;

			// the layout of the pointee is only reported when it was asked for
			if (options & MTLPipelineOptionBufferTypeInfo) {
				_bufferStructType = [structTypeForArgument(info) retain];
				_bufferPointerType = [pointerTypeForArgument(info) retain];
			}
		} else if (_type == MTLArgumentTypeThreadgroupMemory) {
			_threadgroupMemoryAlignment = info.alignment;
			_threadgroupMemoryDataSize = info.size;
		} else if (_type == MTLArgumentTypeTexture) {
			TextureDescription description;
			if (describeTexture(info.typeName, description)) {
				_textureType = description.type;
				_textureDataType = description.dataType;
				_isDepthTexture = description.depth;
				_access = description.access;
			}
		}
	}
	return self;
}

- (void)dealloc
{
	[_name release];
	[_bufferStructType release];
	[_bufferPointerType release];
	[super dealloc];
}

- (MTLPointerType*)bufferPointerType
{
	return _bufferPointerType;
}

- (NSUInteger)threadgroupMemoryAlignment
{
	return _threadgroupMemoryAlignment;
}

- (NSUInteger)threadgroupMemoryDataSize
{
	return _threadgroupMemoryDataSize;
}

- (BOOL)isActive
{
	return _active;
}

@end

@interface MTLBindingInternal : NSObject <MTLBinding> {
	NSString* _name;
	MTLBindingType _type;
	MTLBindingAccess _access;
	NSUInteger _index;
}
- (instancetype)initWithInfo: (const Indium::ArgumentInfo&)info type: (MTLBindingType)type access: (MTLBindingAccess)access;
@end

@implementation MTLBindingInternal

@synthesize name = _name;
@synthesize type = _type;
@synthesize access = _access;
@synthesize index = _index;

- (instancetype)initWithInfo: (const Indium::ArgumentInfo&)info type: (MTLBindingType)type access: (MTLBindingAccess)access
{
	self = [super init];
	if (self != nil) {
		_name = [[NSString alloc] initWithUTF8String: info.name.c_str()];
		_type = type;
		_access = access;
		_index = info.index;
	}
	return self;
}

- (void)dealloc
{
	[_name release];
	[super dealloc];
}

- (BOOL)isUsed
{
	return YES;
}

// every binding Indium reports is a parameter of the function
- (BOOL)isArgument
{
	return YES;
}

@end

@interface MTLBufferBindingInternal : MTLBindingInternal <MTLBufferBinding>
{
	MTLPointerType* _bufferPointerType;
}
- (instancetype)initWithInfo: (const Indium::ArgumentInfo&)info options: (MTLPipelineOption)options;
@end

@implementation MTLBufferBindingInternal

@synthesize bufferAlignment = _bufferAlignment;
@synthesize bufferDataSize = _bufferDataSize;
@synthesize bufferDataType = _bufferDataType;
@synthesize bufferStructType = _bufferStructType;

- (instancetype)initWithInfo: (const Indium::ArgumentInfo&)info options: (MTLPipelineOption)options
{
	self = [super initWithInfo: info type: MTLBindingTypeBuffer access: static_cast<MTLBindingAccess>(info.access)];
	if (self != nil) {
		_bufferAlignment = info.alignment;
		_bufferDataSize = info.size;
		_bufferDataType = info.bufferData.typeName.empty()
			? (info.members.empty() ? dataTypeForName(info.typeName) : MTLDataTypeStruct)
			: reflectionTypeForInfo(info.bufferData).dataType;
		// the layout of the pointee is only reported when it was asked for
		if (options & MTLPipelineOptionBufferTypeInfo) {
			_bufferStructType = [structTypeForArgument(info) retain];
			_bufferPointerType = [pointerTypeForArgument(info) retain];
		}
	}
	return self;
}

- (void)dealloc
{
	[_bufferStructType release];
	[_bufferPointerType release];
	[super dealloc];
}

- (MTLPointerType*)bufferPointerType
{
	return _bufferPointerType;
}

@end

@interface MTLTextureBindingInternal : MTLBindingInternal <MTLTextureBinding> {
	NSUInteger _arrayLength;
}
- (instancetype)initWithInfo: (const Indium::ArgumentInfo&)info description: (const TextureDescription&)description;
@end

@implementation MTLTextureBindingInternal

@synthesize textureType = _textureType;
@synthesize textureDataType = _textureDataType;
@synthesize depthTexture = _depthTexture;

- (instancetype)initWithInfo: (const Indium::ArgumentInfo&)info description: (const TextureDescription&)description
{
	self = [super initWithInfo: info type: MTLBindingTypeTexture access: description.access];
	if (self != nil) {
		_arrayLength = info.arrayLength;
		_textureType = description.type;
		_textureDataType = description.dataType;
		_depthTexture = description.depth;
	}
	return self;
}

- (NSUInteger)arrayLength
{
	return _arrayLength;
}

@end

static id<MTLBinding> bindingForArgument(const Indium::ArgumentInfo& info, MTLPipelineOption options)
{
	switch (info.kind) {
		case Indium::ArgumentKind::Texture: {
			TextureDescription description;
			// a type name describeTexture can't parse: report the texture without its details
			if (describeTexture(info.typeName, description)) {
				return [[[MTLTextureBindingInternal alloc] initWithInfo: info description: description] autorelease];
			}
			return [[[MTLBindingInternal alloc] initWithInfo: info type: MTLBindingTypeTexture access: MTLBindingAccessReadOnly] autorelease];
		}
		case Indium::ArgumentKind::Sampler:
			return [[[MTLBindingInternal alloc] initWithInfo: info type: MTLBindingTypeSampler access: MTLBindingAccessReadOnly] autorelease];
		case Indium::ArgumentKind::ThreadgroupMemory:
			return [[[MTLBindingInternal alloc] initWithInfo: info type: MTLBindingTypeThreadgroupMemory access: MTLBindingAccessReadWrite] autorelease];
		case Indium::ArgumentKind::Buffer:
		default:
			return [[[MTLBufferBindingInternal alloc] initWithInfo: info options: options] autorelease];
	}
}

// Arguments are only reported when the pipeline was created with MTLPipelineOptionArgumentInfo
// or MTLPipelineOptionBufferTypeInfo; otherwise the reflection lists none.
static NSArray<MTLArgument*>* argumentsForFunction(const std::shared_ptr<Indium::Function>& function, MTLPipelineOption options)
{
	NSMutableArray<MTLArgument*>* result = [NSMutableArray array];

	if (!function || !(options & (MTLPipelineOptionArgumentInfo | MTLPipelineOptionBufferTypeInfo))) {
		return result;
	}

	for (const auto& info: function->argumentInfo()) {
		// vertex inputs are not arguments: MTLFunction reports them as attributes
		if (info.kind == Indium::ArgumentKind::VertexInput) {
			continue;
		}
		MTLArgument* argument = [[MTLArgument alloc] initWithInfo: info options: options];
		[result addObject: argument];
		[argument release];
	}

	return result;
}

// The same arguments as argumentsForFunction, in declaration order, as bindings
static NSArray<id<MTLBinding>>* bindingsForFunction(const std::shared_ptr<Indium::Function>& function, MTLPipelineOption options)
{
	NSMutableArray<id<MTLBinding>>* result = [NSMutableArray array];

	if (!function || !(options & (MTLPipelineOptionBindingInfo | MTLPipelineOptionBufferTypeInfo))) {
		return result;
	}

	for (const auto& info: function->argumentInfo()) {
		if (info.kind != Indium::ArgumentKind::VertexInput) {
			[result addObject: bindingForArgument(info, options)];
		}
	}

	return result;
}

@implementation MTLComputePipelineReflection

@synthesize bindings = _bindings;
@synthesize arguments = _arguments;

- (instancetype)initWithFunction: (std::shared_ptr<Indium::Function>)function
                         options: (MTLPipelineOption)options
{
	self = [super init];
	if (self != nil) {
		_bindings = [bindingsForFunction(function, options) copy];
		_arguments = [argumentsForFunction(function, options) copy];
	}
	return self;
}

- (void)dealloc
{
	[_bindings release];
	[_arguments release];
	[super dealloc];
}

@end

@implementation MTLRenderPipelineReflection

@synthesize vertexBindings = _vertexBindings;
@synthesize fragmentBindings = _fragmentBindings;
@synthesize objectBindings = _objectBindings;
@synthesize meshBindings = _meshBindings;
@synthesize vertexArguments = _vertexArguments;
@synthesize fragmentArguments = _fragmentArguments;
@synthesize tileBindings = _tileBindings;
@synthesize tileArguments = _tileArguments;

- (instancetype)initWithVertexFunction: (std::shared_ptr<Indium::Function>)vertexFunction
                      fragmentFunction: (std::shared_ptr<Indium::Function>)fragmentFunction
                               options: (MTLPipelineOption)options
{
	self = [super init];
	if (self != nil) {
		_vertexBindings = [bindingsForFunction(vertexFunction, options) copy];
		_fragmentBindings = [bindingsForFunction(fragmentFunction, options) copy];
		_objectBindings = [@[] copy];
		_meshBindings = [@[] copy];
		_vertexArguments = [argumentsForFunction(vertexFunction, options) copy];
		_fragmentArguments = [argumentsForFunction(fragmentFunction, options) copy];
	}
	return self;
}

- (instancetype)initWithTileFunction: (std::shared_ptr<Indium::Function>)tileFunction
                            options: (MTLPipelineOption)options
{
	self = [super init];
	if (self != nil) {
		_vertexBindings = [@[] copy];
		_fragmentBindings = [@[] copy];
		_vertexArguments = [@[] copy];
		_fragmentArguments = [@[] copy];
		_tileBindings = [bindingsForFunction(tileFunction, options) copy];
		_tileArguments = [argumentsForFunction(tileFunction, options) copy];
	}
	return self;
}

- (instancetype)initWithObjectFunction: (std::shared_ptr<Indium::Function>)objectFunction
                          meshFunction: (std::shared_ptr<Indium::Function>)meshFunction
                      fragmentFunction: (std::shared_ptr<Indium::Function>)fragmentFunction
                               options: (MTLPipelineOption)options
{
	self = [super init];
	if (self != nil) {
		_vertexBindings = [@[] copy];
		_fragmentBindings = [bindingsForFunction(fragmentFunction, options) copy];
		_objectBindings = [bindingsForFunction(objectFunction, options) copy];
		_meshBindings = [bindingsForFunction(meshFunction, options) copy];
		_vertexArguments = [@[] copy];
		_fragmentArguments = [argumentsForFunction(fragmentFunction, options) copy];
	}
	return self;
}

- (void)dealloc
{
	[_vertexBindings release];
	[_fragmentBindings release];
	[_objectBindings release];
	[_meshBindings release];
	[_vertexArguments release];
	[_fragmentArguments release];
	[_tileBindings release];
	[_tileArguments release];
	[super dealloc];
}

- (NSArray<id<MTLBinding>>*)objectBindings
{
	return _objectBindings ?: @[];
}

- (NSArray<id<MTLBinding>>*)meshBindings
{
	return _meshBindings ?: @[];
}

- (NSArray<id<MTLBinding>>*)tileBindings
{
	return _tileBindings ?: @[];
}

- (NSArray<MTLArgument*>*)tileArguments
{
	return _tileArguments ?: @[];
}

@end

#else

@implementation MTLType
@dynamic dataType;
MTL_UNSUPPORTED_CLASS
@end

@implementation MTLArrayType
@dynamic arrayLength;
@dynamic elementType;
@dynamic stride;
@dynamic argumentIndexStride;
MTL_UNSUPPORTED_CLASS
@end

@implementation MTLPointerType
@dynamic elementType;
@dynamic access;
@dynamic alignment;
@dynamic dataSize;
@dynamic elementIsArgumentBuffer;
MTL_UNSUPPORTED_CLASS
@end

@implementation MTLTextureReferenceType
@dynamic access;
@dynamic textureType;
@dynamic textureDataType;
@dynamic depthTexture;
MTL_UNSUPPORTED_CLASS
@end

@implementation MTLTensorReferenceType

@synthesize tensorDataType = _tensorDataType;
@synthesize indexType = _indexType;
@synthesize dimensions = _dimensions;
@synthesize access = _access;

- (instancetype)init
{
	[self release];
	[NSException raise: NSGenericException format: @"Metal tensor shader reflection is unavailable"];
	return nil;
}

- (void)dealloc
{
	[_dimensions release];
	[super dealloc];
}

@end

@implementation MTLStructMember
@dynamic name;
@dynamic offset;
@dynamic dataType;
@dynamic argumentIndex;
MTL_UNSUPPORTED_CLASS
@end

@implementation MTLStructType
@dynamic members;
MTL_UNSUPPORTED_CLASS
@end

@implementation MTLArgument
@dynamic name;
@dynamic type;
@dynamic index;
@dynamic active;
@dynamic bufferAlignment;
@dynamic bufferDataSize;
@dynamic bufferStructType;
@dynamic bufferPointerType;
@dynamic bufferDataType;
@dynamic access;
@dynamic textureType;
@dynamic textureDataType;
@dynamic isDepthTexture;
@dynamic arrayLength;
@dynamic threadgroupMemoryAlignment;
@dynamic threadgroupMemoryDataSize;
MTL_UNSUPPORTED_CLASS
@end

@implementation MTLComputePipelineReflection
@dynamic bindings;
@dynamic arguments;
MTL_UNSUPPORTED_CLASS
@end

@implementation MTLRenderPipelineReflection
@dynamic vertexBindings;
@dynamic fragmentBindings;
@dynamic vertexArguments;
@dynamic fragmentArguments;
MTL_UNSUPPORTED_CLASS
@end

#endif
