// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#include <algorithm>
#include <array>
#import <Metal/MTLMSLReflection.h>
#import <Metal/stubs.h>
#import <CoreFoundation/CoreFoundation.h>
#import <stdarg.h>
#include <cmath>
#include <initializer_list>
#include <map>
#include <numeric>
#include <set>
#include <vector>

#if DARLING_METAL_ENABLED

// Schema: mslc c745234 src/sema.cpp resource and embedded sampler emission.
// Descriptor sets are stage-owned in Indium; embedded sampler indices are local
// to each entry point. Buffer-only version 2 documents remain supported.

static NSString* MTLReflectionError(NSString* format, ...) {
	va_list args;
	va_start(args, format);
	NSString* reason = [[NSString alloc] initWithFormat: format arguments: args];
	va_end(args);
	return [reason autorelease];
}

// A JSON number that is not an integer. Reading 2.5 as 2 would put a binding at
// an index the shader never asked for, so it is refused rather than rounded.
static bool MTLReadIndex(id value, size_t& outIndex) {
	if (![value isKindOfClass: [NSNumber class]] ||
		value == (id)kCFBooleanTrue || value == (id)kCFBooleanFalse) {
		return false;
	}

	if (CFNumberIsFloatType((CFNumberRef)value)) {
		return false;
	}

	long long read = [value longLongValue];

	if (read < 0) {
		return false;
	}

	outIndex = (size_t)read;
	return true;
}

static bool MTLReadString(NSDictionary* object, NSString* key, NSString*& outValue) {
	id value = [object objectForKey: key];

	if (![value isKindOfClass: [NSString class]]) {
		return false;
	}

	outValue = (NSString*)value;
	return true;
}

static bool MTLReadOptionalString(NSDictionary* object, NSString* key, std::string& outValue) {
	id value = [object objectForKey: key];

	if (value == nil) {
		outValue.clear();
		return true;
	}

	if (![value isKindOfClass: [NSString class]]) {
		return false;
	}

	outValue = [(NSString*)value UTF8String];
	return true;
}

static bool MTLReadOptionalBool(NSDictionary* object, NSString* key, bool defaultValue, bool& outValue) {
	id value = [object objectForKey: key];
	if (value == nil) {
		outValue = defaultValue;
		return true;
	}
	if (value != (id)kCFBooleanTrue && value != (id)kCFBooleanFalse) {
		return false;
	}
	outValue = value == (id)kCFBooleanTrue;
	return true;
}

static bool MTLReadStageType(NSString* stage, Indium::FunctionType& outType) {
	if ([stage isEqualToString: @"compute"] || [stage isEqualToString: @"kernel"]) {
		outType = Indium::FunctionType::Kernel;
	} else if ([stage isEqualToString: @"vertex"]) {
		outType = Indium::FunctionType::Vertex;
	} else if ([stage isEqualToString: @"fragment"]) {
		outType = Indium::FunctionType::Fragment;
	} else if ([stage isEqualToString: @"object"]) {
		outType = Indium::FunctionType::Object;
	} else if ([stage isEqualToString: @"mesh"]) {
		outType = Indium::FunctionType::Mesh;
	} else {
		return false;
	}

	return true;
}

template<typename T>
static bool MTLReadEnum(NSDictionary* object, NSString* key, T& value,
	std::initializer_list<std::pair<NSString*, T>> names)
{
	NSString* name = nil;
	if (!MTLReadString(object, key, name)) return false;
	for (const auto& item : names) {
		if ([name isEqualToString: item.first]) {
			value = item.second;
			return true;
		}
	}
	return false;
}

static bool MTLReadLOD(id value, float& outValue) {
	if (![value isKindOfClass: [NSNumber class]] ||
		value == (id)kCFBooleanTrue || value == (id)kCFBooleanFalse) return false;
	double number = [value doubleValue];
	outValue = (float)number;
	return std::isfinite(number) && std::isfinite(outValue) && number >= 0;
}

static bool MTLReadReflectionAccess(NSString* value, Indium::ArgumentMemberInfo::Access& access) {
	if ([value isEqualToString: @"Read"]) access = Indium::ArgumentMemberInfo::Access::ReadOnly;
	else if ([value isEqualToString: @"ReadWrite"]) access = Indium::ArgumentMemberInfo::Access::ReadWrite;
	else if ([value isEqualToString: @"Write"]) access = Indium::ArgumentMemberInfo::Access::WriteOnly;
	else return false;
	return true;
}

static bool MTLReadReflectionType(id value, Indium::ArgumentMemberInfo& outInfo) {
	if (![value isKindOfClass: [NSDictionary class]]) return false;
	NSDictionary* object = value;
	NSString* kind = nil;
	NSString* type = nil;
	if (!MTLReadString(object, @"kind", kind) || !MTLReadString(object, @"type", type)
		|| !MTLReadIndex([object objectForKey: @"size"], outInfo.size)
		|| !MTLReadIndex([object objectForKey: @"alignment"], outInfo.alignment)) {
		return false;
	}
	outInfo.typeName = type.UTF8String;
	using Kind = Indium::ArgumentMemberInfo::Kind;
	if ([kind isEqualToString: @"Value"]) outInfo.kind = Kind::Value;
	else if ([kind isEqualToString: @"Struct"]) outInfo.kind = Kind::Struct;
	else if ([kind isEqualToString: @"Array"]) outInfo.kind = Kind::Array;
	else if ([kind isEqualToString: @"Pointer"]) outInfo.kind = Kind::Pointer;
	else if ([kind isEqualToString: @"Texture"]) outInfo.kind = Kind::Texture;
	else if ([kind isEqualToString: @"Sampler"]) outInfo.kind = Kind::Sampler;
	else return false;

	if (outInfo.kind == Kind::Array) {
		Indium::ArgumentMemberInfo element;
		if (!MTLReadIndex([object objectForKey: @"array_length"], outInfo.arrayLength)
			|| !MTLReadIndex([object objectForKey: @"stride"], outInfo.stride)
			|| !MTLReadReflectionType([object objectForKey: @"element"], element)) return false;
		id indexStride = [object objectForKey: @"argument_index_stride"];
		if (indexStride != nil && !MTLReadIndex(indexStride, outInfo.argumentIndexStride)) return false;
		outInfo.children.push_back(std::move(element));
	} else if (outInfo.kind == Kind::Pointer) {
		Indium::ArgumentMemberInfo element;
		NSString* access = nil;
		if (!MTLReadString(object, @"access", access) || !MTLReadReflectionAccess(access, outInfo.access)
			|| !MTLReadOptionalBool(object, @"argument_buffer", false, outInfo.argumentBuffer)
			|| !MTLReadReflectionType([object objectForKey: @"element"], element)) return false;
		outInfo.size = element.size;
		outInfo.alignment = element.alignment;
		outInfo.children.push_back(std::move(element));
	} else if (outInfo.kind == Kind::Texture) {
		NSString* access = nil;
		if (!MTLReadString(object, @"access", access) || !MTLReadReflectionAccess(access, outInfo.access)) return false;
	} else if (outInfo.kind == Kind::Struct) {
		id members = [object objectForKey: @"members"];
		if (![members isKindOfClass: [NSArray class]]) return false;
		for (id rawMember in (NSArray*)members) {
			if (![rawMember isKindOfClass: [NSDictionary class]]) return false;
			Indium::ArgumentMemberInfo member;
			NSString* name = nil;
			if (!MTLReadString(rawMember, @"name", name)
				|| !MTLReadIndex([rawMember objectForKey: @"offset"], member.offset)
				|| !MTLReadReflectionType([rawMember objectForKey: @"type_info"], member)) return false;
			member.name = name.UTF8String;
			id index = [rawMember objectForKey: @"argument_index"];
			if (index != nil && !MTLReadIndex(index, member.argumentIndex)) return false;
			outInfo.children.push_back(std::move(member));
		}
	}
	return true;
}

static bool MTLReadEmbeddedSamplers(id entries, Indium::FunctionReflection& function,
	NSString*& error)
{
	if (entries == nil) return true;
	if (![entries isKindOfClass: [NSArray class]]) {
		error = MTLReflectionError(@"embedded_samplers is not an array");
		return false;
	}
	using Sampler = Indium::EmbeddedSamplerDescriptor;
	for (id entry in (NSArray*)entries) {
		if (![entry isKindOfClass: [NSDictionary class]]) {
			error = MTLReflectionError(@"an embedded sampler is not an object");
			return false;
		}
		NSDictionary* object = entry;
		Sampler sampler;
		auto address = [&](NSString* key, Sampler::AddressMode& mode) {
			return MTLReadEnum(object, key, mode, {
				{@"ClampToZero", Sampler::AddressMode::ClampToZero},
				{@"ClampToEdge", Sampler::AddressMode::ClampToEdge},
				{@"Repeat", Sampler::AddressMode::Repeat},
				{@"MirrorRepeat", Sampler::AddressMode::MirrorRepeat}});
		};
		auto filter = [&](NSString* key, Sampler::Filter& mode) {
			return MTLReadEnum(object, key, mode, {
				{@"Nearest", Sampler::Filter::Nearest}, {@"Linear", Sampler::Filter::Linear}});
		};
		id normalized = [object objectForKey: @"normalized_coordinates"];
		size_t anisotropy = 0;
		NSString* border = nil;
		if (!address(@"s_address", sampler.widthAddressMode) ||
			!address(@"t_address", sampler.heightAddressMode) ||
			!address(@"r_address", sampler.depthAddressMode) ||
			!filter(@"mag_filter", sampler.magnificationFilter) ||
			!filter(@"min_filter", sampler.minificationFilter) ||
			!MTLReadEnum(object, @"mip_filter", sampler.mipmapFilter, {
				{@"None", Sampler::MipFilter::None}, {@"Nearest", Sampler::MipFilter::Nearest},
				{@"Linear", Sampler::MipFilter::Linear}}) ||
			(normalized != (id)kCFBooleanTrue && normalized != (id)kCFBooleanFalse) ||
			!MTLReadEnum(object, @"compare_function", sampler.compareFunction, {
				{@"Never", Sampler::CompareFunction::Never}, {@"Less", Sampler::CompareFunction::Less},
				{@"LessEqual", Sampler::CompareFunction::LessEqual}, {@"Greater", Sampler::CompareFunction::Greater},
				{@"GreaterEqual", Sampler::CompareFunction::GreaterEqual}, {@"Equal", Sampler::CompareFunction::Equal},
				{@"NotEqual", Sampler::CompareFunction::NotEqual}, {@"Always", Sampler::CompareFunction::Always}}) ||
			!MTLReadString(object, @"border_color", border) || ![border isEqualToString: @"TransparentBlack"] ||
			!MTLReadIndex([object objectForKey: @"anisotropy"], anisotropy) || anisotropy != 1 ||
			!MTLReadLOD([object objectForKey: @"lod_min"], sampler.lodMin) ||
			!MTLReadLOD([object objectForKey: @"lod_max"], sampler.lodMax) || sampler.lodMin > sampler.lodMax)
		{
			error = MTLReflectionError(@"an embedded sampler has missing or unsupported state");
			return false;
		}
		sampler.usesNormalizedCoordinates = normalized == (id)kCFBooleanTrue;
		sampler.borderColor = Sampler::BorderColor::TransparentBlack;
		sampler.anisotropyLevel = (uint8_t)anisotropy;
		function.embeddedSamplers.push_back(sampler);
	}
	return true;
}

static bool MTLReadNestedArgumentBuffer(NSDictionary* object, std::shared_ptr<Indium::ArgumentBufferInfo>& result,
	NSString*& outError) {
	using Kind = Indium::ArgumentBufferMemberKind;
	auto info = std::make_shared<Indium::ArgumentBufferInfo>();
	id members = [object objectForKey: @"members"];
	if (!MTLReadIndex([object objectForKey: @"encoded_length"], info->encodedLength) ||
		!MTLReadIndex([object objectForKey: @"alignment"], info->alignment) ||
		![members isKindOfClass: [NSArray class]]) {
		outError = MTLReflectionError(@"invalid nested argument buffer entry");
		return false;
	}
	for (NSDictionary* entry in (NSArray*)members) {
		Indium::ArgumentBufferMember member;
		if (![entry isKindOfClass: [NSDictionary class]] ||
			!MTLReadOptionalString(entry, @"name", member.name) ||
			!MTLReadEnum(entry, @"kind", member.kind, {{@"Texture", Kind::Texture}, {@"Sampler", Kind::Sampler},
				{@"Pointer", Kind::Pointer}, {@"Data", Kind::Data}}) ||
			!MTLReadIndex([entry objectForKey: @"id"], member.id) ||
			!MTLReadIndex([entry objectForKey: @"array_length"], member.arrayLength) || member.arrayLength == 0 ||
			!MTLReadIndex([entry objectForKey: @"offset"], member.offset)) {
			outError = MTLReflectionError(@"invalid nested argument buffer member");
			return false;
		}
		if (member.kind == Kind::Data) {
			if (!MTLReadIndex([entry objectForKey: @"size"], member.byteSize) || member.byteSize == 0
				|| member.byteSize % member.arrayLength != 0) {
				outError = MTLReflectionError(@"invalid nested argument buffer data member");
				return false;
			}
			member.byteSize /= member.arrayLength;
		} else if (member.kind == Kind::Pointer) {
			NSString* access = nil;
			if (!MTLReadString(entry, @"access", access)) {
				outError = MTLReflectionError(@"invalid nested argument buffer pointer member");
				return false;
			}
			member.writable = ![access isEqualToString: @"Read"];
			id nested = [entry objectForKey: @"nested"];
			if (nested && (![nested isKindOfClass: [NSDictionary class]] ||
				!MTLReadNestedArgumentBuffer((NSDictionary*)nested, member.nestedArgumentBuffer, outError))) {
				return false;
			}
		} else if (member.kind == Kind::Texture &&
			!MTLReadEnum(entry, @"texture_access", member.textureAccessType, {
				{@"Sample", Indium::TextureAccessType::Sample}, {@"Write", Indium::TextureAccessType::Write},
				{@"Read", Indium::TextureAccessType::Fetch}, {@"ReadWrite", Indium::TextureAccessType::ReadWrite}})) {
			outError = MTLReflectionError(@"invalid nested argument buffer texture member");
			return false;
		}
		info->members.push_back(std::move(member));
	}
	result = std::move(info);
	return true;
}

// An ArgumentBuffer entry (mslc's docs/argument-buffers.md): a parameter whose members indium binds one by one from
// what the app encoded with an MTLArgumentEncoder.
static bool MTLReadArgumentBuffer(NSDictionary* object, Indium::FunctionReflection& function, NSString*& outError) {
	using Kind = Indium::ArgumentBufferMemberKind;

	Indium::ArgumentBufferInfo info;
	id members = [object objectForKey: @"members"];
	if (!MTLReadOptionalString(object, @"name", info.name) ||
		!MTLReadIndex([object objectForKey: @"metal_index"], info.index) ||
		!MTLReadIndex([object objectForKey: @"encoded_length"], info.encodedLength) ||
		!MTLReadIndex([object objectForKey: @"alignment"], info.alignment) ||
		![members isKindOfClass: [NSArray class]])
	{
		outError = MTLReflectionError(@"invalid argument buffer entry");
		return false;
	}
	id requires = [object objectForKey: @"requires"];
	// mslc lists what the host has to do beyond binding the members' descriptors, and a host has to refuse what it
	// does not know. "buffer_memory" asks for the argument buffer to be bound as the buffer at its index, which
	// -setBuffer:offset:atIndex: does.
	if (requires != nil && ![requires isKindOfClass: [NSArray class]]) {
		outError = MTLReflectionError(@"argument buffer has unsupported requires entry");
		return false;
	}
	for (id requirement in (NSArray*)requires) {
		if ([requirement isEqual: @"resource_heap"]) {
			function.usesResourceHeap = true;
		} else if (![requirement isEqual: @"buffer_memory"]) {
			outError = MTLReflectionError(@"argument buffer has unsupported requires entry");
			return false;
		}
	}

	for (id entry in (NSArray*)members) {
		if (![entry isKindOfClass: [NSDictionary class]]) {
			outError = MTLReflectionError(@"invalid argument buffer member");
			return false;
		}
		Indium::ArgumentBufferMember member;
		if (!MTLReadOptionalString(entry, @"name", member.name) ||
			!MTLReadEnum((NSDictionary*)entry, @"kind", member.kind, {
				{@"Texture", Kind::Texture}, {@"Sampler", Kind::Sampler}, {@"Pointer", Kind::Pointer}, {@"Data", Kind::Data}}) ||
			!MTLReadIndex([entry objectForKey: @"id"], member.id) ||
			!MTLReadIndex([entry objectForKey: @"array_length"], member.arrayLength) || member.arrayLength == 0 ||
			!MTLReadIndex([entry objectForKey: @"offset"], member.offset))
		{
			outError = MTLReflectionError(@"invalid argument buffer member");
			return false;
		}

		if (member.kind == Kind::Data) {
			if (!MTLReadIndex([entry objectForKey: @"size"], member.byteSize) || member.byteSize == 0) {
				outError = MTLReflectionError(@"invalid argument buffer data member");
				return false;
			}
			if (member.byteSize % member.arrayLength != 0) {
				outError = MTLReflectionError(@"argument buffer data member size does not match its array length");
				return false;
			}
			member.byteSize /= member.arrayLength;
		} else if (member.kind == Kind::Pointer) {
			// without a member of the address block, the function reads the address from the argument buffer's memory
			NSString* access = nil;
			id blockMember = [entry objectForKey: @"member"];
			size_t blockMemberIndex = 0;
			if ((blockMember != nil && !MTLReadIndex(blockMember, blockMemberIndex)) ||
				!MTLReadString(entry, @"access", access))
			{
				outError = MTLReflectionError(@"invalid argument buffer pointer member");
				return false;
			}
			if (blockMember != nil) {
				member.addressBlockMember = blockMemberIndex;
			}
			member.writable = ![access isEqualToString: @"Read"];
			id nested = [entry objectForKey: @"nested"];
			if (nested && (![nested isKindOfClass: [NSDictionary class]] ||
				!MTLReadNestedArgumentBuffer((NSDictionary*)nested, member.nestedArgumentBuffer, outError))) {
				return false;
			}
		} else if (!function.usesResourceHeap) {
			id descriptor = [entry objectForKey: @"descriptor"];
			if (![descriptor isKindOfClass: [NSDictionary class]] ||
				!MTLReadIndex([(NSDictionary*)descriptor objectForKey: @"binding"], member.internalIndex))
			{
				outError = MTLReflectionError(@"argument buffer member has no descriptor binding");
				return false;
			}
			size_t set = 0;
			size_t expected = function.functionType == Indium::FunctionType::Fragment ? 1 : 0;
			if (!MTLReadIndex([(NSDictionary*)descriptor objectForKey: @"set"], set) || set != expected) {
				outError = MTLReflectionError(@"argument buffer member descriptor set does not match its stage");
				return false;
			}
			if (member.kind == Kind::Texture) {
				NSString* type = nil;
				if (!MTLReadString(entry, @"descriptor_type", type) ||
					!MTLReadEnum((NSDictionary*)entry, @"texture_access", member.textureAccessType, {
						{@"Sample", Indium::TextureAccessType::Sample}, {@"Write", Indium::TextureAccessType::Write},
						{@"Read", Indium::TextureAccessType::Fetch},
						{@"ReadWrite", Indium::TextureAccessType::ReadWrite}}))
				{
					outError = MTLReflectionError(@"argument buffer texture has missing or unsupported texture_access");
					return false;
				}
				const bool isStorage = member.textureAccessType == Indium::TextureAccessType::Write
					|| member.textureAccessType == Indium::TextureAccessType::ReadWrite;
				const bool validType = isStorage
					? ([type isEqualToString: @"StorageImage"] || [type isEqualToString: @"StorageTexelBuffer"])
					: ([type isEqualToString: @"SampledImage"]
						|| ([type isEqualToString: @"UniformTexelBuffer"]
							&& member.textureAccessType == Indium::TextureAccessType::Fetch));
				if (!validType) {
					outError = MTLReflectionError(@"argument buffer texture descriptor_type '%@' does not match texture_access", type);
					return false;
				}
				member.texelBuffer = [type hasSuffix: @"TexelBuffer"];
			}
		} else if (member.kind == Kind::Texture) {
			if (!MTLReadEnum((NSDictionary*)entry, @"texture_access", member.textureAccessType, {
				{@"Sample", Indium::TextureAccessType::Sample}, {@"Write", Indium::TextureAccessType::Write},
				{@"Read", Indium::TextureAccessType::Fetch},
				{@"ReadWrite", Indium::TextureAccessType::ReadWrite}}))
			{
				outError = MTLReflectionError(@"argument buffer texture has missing or unsupported texture_access");
				return false;
			}
		}
		info.members.push_back(std::move(member));
	}

	function.argumentBuffers.push_back(std::move(info));
	return true;
}

static bool MTLReadBindings(NSArray* bindings, Indium::FunctionReflection& outFunction,
	NSString*& outError)
{
	static constexpr size_t textureTableSize = 128;
	static constexpr size_t samplerTableSize = 16;
	std::array<bool, textureTableSize> usedTextures {};
	std::array<bool, textureTableSize> arrayTextures {};
	std::array<bool, samplerTableSize> usedSamplers {};
	std::array<bool, samplerTableSize> arraySamplers {};

	// The function lists its arguments in the order it declares its parameters, as Metal does, although mslc lists
	// the buffers first. argumentOrder holds the sort key of each argument added here: a vertex input first, then
	// the parameter position mslc gives, then (without one) the order of the document.
	const size_t firstArgument = outFunction.arguments.size();
	std::vector<size_t> argumentOrder;
	std::map<std::pair<Indium::ArgumentKind, size_t>, size_t> argumentByParameter;
	for (id entry in bindings) {
		if (![entry isKindOfClass: [NSDictionary class]]) {
			outError = MTLReflectionError(@"a reflection binding is not an object");
			return false;
		}

		NSDictionary* object = (NSDictionary*)entry;
		Indium::BindingDescriptor binding;

		NSString* kind = nil;
		if (!MTLReadString(object, @"kind", kind)) {
			outError = MTLReflectionError(@"a reflection binding has no string kind");
			return false;
		}
		id tileAttachmentValue = [object objectForKey: @"tile_attachment"];
		const bool tileAttachment = tileAttachmentValue == (id)kCFBooleanTrue;
		if (tileAttachmentValue != nil && !tileAttachment) {
			outError = MTLReflectionError(@"binding '%@' has invalid tile_attachment", kind);
			return false;
		}

		// mslc names every buffer, texture, sampler and vertex input it lists. It gives no type: indium takes
		// the type of a texture or a vertex input from the module.
		std::string argName;
		if (!MTLReadOptionalString(object, @"name", argName)) {
			outError = MTLReflectionError(@"binding '%@' has a name that is not a string", kind);
			return false;
		}

		// The position of the parameter in the function declaration, which mslc gives for buffers, textures and samplers.
		size_t paramIndex = SIZE_MAX;
		id rawParamIndex = [object objectForKey: @"param_index"];
		if (rawParamIndex != nil && (!MTLReadIndex(rawParamIndex, paramIndex) || paramIndex == SIZE_MAX)) {
			outError = MTLReflectionError(@"binding '%@' has a param_index that is not an index", kind);
			return false;
		}
		if ([kind isEqualToString: @"ArgumentType"]) {
			NSString* argumentKind = nil;
			Indium::ArgumentKind expected;
			if (!MTLReadString(object, @"argument_kind", argumentKind)) {
				outError = MTLReflectionError(@"invalid argument type entry");
				return false;
			}
			if ([argumentKind isEqualToString: @"Buffer"]) expected = Indium::ArgumentKind::Buffer;
			else if ([argumentKind isEqualToString: @"ThreadgroupMemory"]) expected = Indium::ArgumentKind::ThreadgroupMemory;
			else {
				outError = MTLReflectionError(@"unsupported argument type kind '%@'", argumentKind);
				return false;
			}
			auto found = outFunction.arguments.end();
			id legacyIndex = [object objectForKey: @"metal_index"];
			if (legacyIndex != nil) {
				if (!MTLReadIndex(legacyIndex, binding.index)) {
					outError = MTLReflectionError(@"invalid argument type index");
					return false;
				}
				found = std::find_if(outFunction.arguments.begin() + firstArgument, outFunction.arguments.end(),
					[&](const Indium::ArgumentInfo& argument) {
						return argument.kind == expected && argument.index == binding.index;
					});
			} else if (auto match = argumentByParameter.find({expected, paramIndex});
				match != argumentByParameter.end()) {
				found = outFunction.arguments.begin() + match->second;
			}
			Indium::ArgumentMemberInfo data;
			NSString* access = nil;
			id rawAccess = [object objectForKey: @"access"];
			if (found == outFunction.arguments.end()
				|| !MTLReadReflectionType([object objectForKey: @"buffer_type"], data)
				|| (rawAccess != nil && (!MTLReadString(object, @"access", access)
					|| !MTLReadReflectionAccess(access, found->access)))) {
				outError = MTLReflectionError(@"argument type has no matching argument or valid type information");
				return false;
			}
			data.argumentBuffer = found->bufferData.argumentBuffer;
			found->bufferData = std::move(data);
			found->typeName = found->bufferData.typeName;
			found->size = found->bufferData.size;
			found->alignment = found->bufferData.alignment;
			found->members = found->bufferData.kind == Indium::ArgumentMemberInfo::Kind::Struct
				? found->bufferData.children : std::vector<Indium::ArgumentMemberInfo>();
			continue;
		}

		// Parameters gated by [[function_constant]] may share a Metal index, and each has a binding of its own;
		// the function declares one argument for the index, which indium rejects a second of.
		auto pushArgument = [&](Indium::ArgumentKind argKind) {
			const bool isArgumentBuffer = [kind isEqualToString: @"ArgumentBuffer"];
			for (size_t position = firstArgument; position < outFunction.arguments.size(); ++position) {
				auto& existing = outFunction.arguments[position];
				if (existing.kind == argKind && existing.index == binding.index) {
					existing.bufferData.argumentBuffer |= isArgumentBuffer;
					if (paramIndex != SIZE_MAX) {
						argumentByParameter[{argKind, paramIndex}] = position;
					}
					return;
				}
			}
			Indium::ArgumentInfo info;
			info.kind = argKind;
			info.index = binding.index;
			info.arrayLength = binding.arrayLength;
			info.name = std::move(argName);
			using Access = Indium::ArgumentMemberInfo::Access;
			if (argKind == Indium::ArgumentKind::Texture) {
				const auto textureAccess = binding.textureAccessType;
				info.access = textureAccess == Indium::TextureAccessType::ReadWrite ? Access::ReadWrite
					: textureAccess == Indium::TextureAccessType::Write ? Access::WriteOnly : Access::ReadOnly;
			} else if (argKind == Indium::ArgumentKind::Sampler) {
				info.access = Access::ReadOnly;
			}
			info.bufferData.argumentBuffer = isArgumentBuffer;
			if (paramIndex != SIZE_MAX) {
				argumentByParameter[{argKind, paramIndex}] = outFunction.arguments.size();
			}
			outFunction.arguments.push_back(std::move(info));
			argumentOrder.push_back(argKind == Indium::ArgumentKind::VertexInput ? 0 : paramIndex == SIZE_MAX ? SIZE_MAX : paramIndex + 1);
		};

		if ([kind isEqualToString: @"ArgumentBuffer"]) {
			// It takes no descriptor of its own, but the function declares a buffer argument for its index.
			if (!MTLReadArgumentBuffer(object, outFunction, outError)) {
				return false;
			}
			binding.index = outFunction.argumentBuffers.back().index;
			pushArgument(Indium::ArgumentKind::Buffer);
			continue;
		}
		if ([kind isEqualToString: @"PatchControlPointInput"] || [kind isEqualToString: @"PatchInput"]) {
			size_t metalIndex = 0, location = 0;
			if (outFunction.functionType != Indium::FunctionType::PostTessellationVertex ||
				!MTLReadIndex([object objectForKey: @"metal_index"], metalIndex) ||
				!MTLReadIndex([object objectForKey: @"location"], location) || metalIndex != location || location > UINT32_MAX)
			{
				outError = MTLReflectionError(@"invalid patch input binding");
				return false;
			}
			continue;
		}
		if ([kind isEqualToString: @"PatchBuiltin"]) {
			size_t location = 0;
			NSString* builtin = nil;
			if (outFunction.functionType != Indium::FunctionType::PostTessellationVertex ||
				!MTLReadIndex([object objectForKey: @"location"], location) || location > UINT32_MAX ||
				!MTLReadString(object, @"builtin", builtin))
			{
				outError = MTLReflectionError(@"invalid patch builtin binding");
				return false;
			}
			if ([builtin isEqualToString: @"patch_id"]) {
				outFunction.patchIDPatchLocation = (uint32_t)location;
			} else if ([builtin isEqualToString: @"instance_id"]) {
				outFunction.instanceIDPatchLocation = (uint32_t)location;
			} else if ([builtin isEqualToString: @"base_instance"]) {
				outFunction.baseInstancePatchLocation = (uint32_t)location;
			} else {
				outError = MTLReflectionError(@"unsupported patch builtin '%@'", builtin);
				return false;
			}
			continue;
		}

		const bool textureArray = [kind isEqualToString: @"TextureArray"] || [kind isEqualToString: @"TextureBufferArray"];
		const bool samplerArray = [kind isEqualToString: @"SamplerArray"];
		const bool resourceArray = textureArray || samplerArray;
		if ([kind isEqualToString: @"Buffer"]) binding.type = Indium::BindingType::Buffer;
		else if ([kind isEqualToString: @"Texture"] || [kind isEqualToString: @"TextureArray"]) binding.type = Indium::BindingType::Texture;
		else if ([kind isEqualToString: @"TextureBuffer"] || [kind isEqualToString: @"TextureBufferArray"]) {
			NSString* descriptorType = nil;
			if (!MTLReadString(object, @"descriptor_type", descriptorType) ||
				!MTLReadEnum(object, @"texture_access", binding.textureAccessType, {
					{@"Read", Indium::TextureAccessType::Fetch},
					{@"Write", Indium::TextureAccessType::Write},
					{@"ReadWrite", Indium::TextureAccessType::ReadWrite}}))
			{
				outError = MTLReflectionError(@"texture buffer binding has missing or unsupported descriptor_type or texture_access");
				return false;
			}
			const bool isStorage = binding.textureAccessType != Indium::TextureAccessType::Fetch;
			NSString* expectedType = isStorage ? @"StorageTexelBuffer" : @"UniformTexelBuffer";
			if (![descriptorType isEqualToString: expectedType]) {
				outError = MTLReflectionError(@"texture buffer binding descriptor_type '%@' does not match texture_access", descriptorType);
				return false;
			}
			binding.type = Indium::BindingType::Texture;
			binding.texelBuffer = true;
		}
		else if ([kind isEqualToString: @"Sampler"] || samplerArray) binding.type = Indium::BindingType::Sampler;
		else if ([kind isEqualToString: @"InputAttachment"]) {
			// A fragment function's framebuffer fetch input, [[color(n)]]. metal_index is the color attachment n, and
			// the module's InputAttachmentIndex is n as well: indium takes the attachment from the render pass
			// and has no way to map another index to it, so a document that says otherwise is not usable. Like
			// a texture, it has a descriptor binding in the fragment stage's set, read below.
			size_t attachment = 0;
			if (outFunction.functionType != Indium::FunctionType::Fragment ||
				!MTLReadIndex([object objectForKey: @"metal_index"], binding.index) || binding.index >= 8 ||
				!MTLReadIndex([object objectForKey: @"input_attachment_index"], attachment) || attachment != binding.index)
			{
				outError = MTLReflectionError(@"invalid input attachment binding");
				return false;
			}
			binding.type = Indium::BindingType::InputAttachment;
		}
		else if ([kind isEqualToString: @"VertexInput"]) {
			// A [[stage_in]] field of a vertex function. Its metal_index is the
			// field's attribute index, which is also the location of the shader
			// input, and it has no descriptor: indium keys the vertex descriptor
			// by that index and ignores the internal index.
			if (outFunction.functionType != Indium::FunctionType::Vertex ||
				!MTLReadIndex([object objectForKey: @"metal_index"], binding.index))
			{
				outError = MTLReflectionError(@"invalid vertex input binding");
				return false;
			}
			binding.type = Indium::BindingType::VertexInput;
			outFunction.bindings.push_back(binding);
			pushArgument(Indium::ArgumentKind::VertexInput);
			continue;
		}
		else if ([kind isEqualToString: @"StageOutput"] || [kind isEqualToString: @"StageInput"]) {
			// A varying of a vertex function's returned struct, or of a fragment function's stage-in struct.
			// It is no resource: indium pairs the fragment inputs with the vertex outputs by name when it
			// makes a pipeline, so the entry only gives name, type and Location.
			const bool output = [kind isEqualToString: @"StageOutput"];
			Indium::StageInterfaceField field;
			size_t location = 0;
			NSString* name = nil;
			NSString* type = nil;
			const bool validStage = output
				? (outFunction.functionType == Indium::FunctionType::Vertex
					|| outFunction.functionType == Indium::FunctionType::PostTessellationVertex
					|| outFunction.functionType == Indium::FunctionType::Mesh)
				: outFunction.functionType == Indium::FunctionType::Fragment;
			if (!validStage ||
				!MTLReadIndex([object objectForKey: @"location"], location) || location > UINT32_MAX ||
				!MTLReadString(object, @"name", name) || !MTLReadString(object, @"type", type))
			{
				outError = MTLReflectionError(@"invalid stage interface entry");
				return false;
			}
			field.name = name.UTF8String;
			field.type = type.UTF8String;
			field.location = (uint32_t)location;
			id perPrimitive = [object objectForKey: @"per_primitive"];
			if (perPrimitive != nil && perPrimitive != (id)kCFBooleanTrue && perPrimitive != (id)kCFBooleanFalse) {
				outError = MTLReflectionError(@"invalid per_primitive stage interface flag");
				return false;
			}
			field.perPrimitive = perPrimitive == (id)kCFBooleanTrue;
			outFunction.stageInterface.push_back(field);
			continue;
		}
		else if ([kind isEqualToString: @"ThreadgroupMemory"]) {
			// A kernel's [[threadgroup(n)]] argument. It is no resource either: the module declares it as an
			// array whose length, in elements of element_size bytes, is the specialization constant spec_id,
			// which indium sets from setThreadgroupMemoryLength:atIndex: when it creates a pipeline.
			Indium::ThreadgroupArgumentInfo argument;
			size_t specializationID = 0;
			if ((outFunction.functionType != Indium::FunctionType::Kernel
				&& outFunction.functionType != Indium::FunctionType::Object) ||
				!MTLReadIndex([object objectForKey: @"metal_index"], argument.index) ||
				!MTLReadIndex([object objectForKey: @"spec_id"], specializationID) || specializationID > UINT32_MAX ||
				!MTLReadIndex([object objectForKey: @"element_size"], argument.elementSize))
			{
				outError = MTLReflectionError(@"invalid threadgroup memory entry");
				return false;
			}
			argument.specializationID = (uint32_t)specializationID;
			outFunction.threadgroupArguments.push_back(argument);
			binding.index = argument.index;
			pushArgument(Indium::ArgumentKind::ThreadgroupMemory);
			continue;
		}
		else {
			outError = MTLReflectionError(@"unsupported reflection binding kind '%@'", kind);
			return false;
		}

		// Which member of the address block a buffer's address goes to; argument buffers with pointers share the block.
		id blockMember = [object objectForKey: @"member"];
		if (binding.type == Indium::BindingType::Buffer && blockMember != nil) {
			size_t member = 0;
			if (!MTLReadIndex(blockMember, member)) {
				outError = MTLReflectionError(@"buffer binding has a member that is not an index");
				return false;
			}
			binding.addressBlockMember = member;
		}

		id embedded = [object objectForKey: @"embedded_sampler"];
		if (embedded != nil) {
			if (binding.type != Indium::BindingType::Sampler ||
				[object objectForKey: @"metal_index"] != nil ||
				!MTLReadIndex(embedded, binding.embeddedSamplerIndex) ||
				binding.embeddedSamplerIndex >= outFunction.embeddedSamplers.size())
			{
				outError = MTLReflectionError(@"invalid embedded sampler binding");
				return false;
			}
			binding.index = SIZE_MAX;
		} else if (!MTLReadIndex([object objectForKey: @"metal_index"], binding.index)) {
			outError = MTLReflectionError(@"binding '%@' has no integer metal_index", kind);
			return false;
		}
		if (resourceArray) {
			size_t length = 0;
			const size_t limit = textureArray ? textureTableSize : samplerTableSize;
			if (!MTLReadIndex([object objectForKey: @"array_length"], length) || length == 0 || length > limit) {
				outError = MTLReflectionError(@"binding '%@' has an array_length outside 1 to %lu", kind, (unsigned long)limit);
				return false;
			}
			binding.arrayLength = (uint32_t)length;
			binding.resourceArray = true;
		}
		// An access::read texture ("Read") is fetched from by coordinate and lod: indium binds it as a sampled image
		// of every level, and a cube as the 2D array of its faces, which is how mslc declares it.
		if (binding.type == Indium::BindingType::Texture && !binding.texelBuffer &&
			!MTLReadEnum(object, @"texture_access", binding.textureAccessType, {
				{@"Sample", Indium::TextureAccessType::Sample}, {@"Write", Indium::TextureAccessType::Write},
				{@"Read", Indium::TextureAccessType::Fetch},
				{@"ReadWrite", Indium::TextureAccessType::ReadWrite}}))
		{
			outError = MTLReflectionError(@"texture binding has missing or unsupported texture_access");
			return false;
		}
		// A texture the function samples through a coord::pixel sampler is read at its base level only; Vulkan wants a
		// single-level view for an unnormalized sampler, so indium binds a view of its first level and layer.
		id pixelSampled = [object objectForKey: @"pixel_sampled"];
		if (pixelSampled != nil) {
			if (binding.type != Indium::BindingType::Texture || binding.texelBuffer || pixelSampled != (id)kCFBooleanTrue) {
				outError = MTLReflectionError(@"invalid pixel_sampled in binding '%@'", kind);
				return false;
			}
			binding.pixelSampled = true;
		}

		id descriptor = [object objectForKey: @"descriptor"];
		if (![descriptor isKindOfClass: [NSDictionary class]]) {
			outError = MTLReflectionError(@"binding '%@' has no descriptor object", kind);
			return false;
		}

		// Only the binding number is read. The set is not, because indium builds
		// the descriptor set layout for the function's stage itself and ignores
		// it for buffers, whose addresses all arrive through the one uniform
		// buffer it binds for the stage.
		if (!MTLReadIndex([(NSDictionary*)descriptor objectForKey: @"binding"],
			binding.internalIndex))
		{
			outError = MTLReflectionError(@"binding '%@' has no integer descriptor binding number", kind);
			return false;
		}

		if (binding.type != Indium::BindingType::Buffer) {
			size_t set = 0;
			size_t expected = outFunction.functionType == Indium::FunctionType::Fragment ? 1 : 0;
			if (!MTLReadIndex([(NSDictionary*)descriptor objectForKey: @"set"], set) || set != expected) {
				outError = MTLReflectionError(@"resource descriptor set does not match its stage");
				return false;
			}
		}
		if (binding.type == Indium::BindingType::Texture || (binding.type == Indium::BindingType::Sampler && embedded == nil)) {
			const size_t limit = binding.type == Indium::BindingType::Texture ? textureTableSize : samplerTableSize;
			if (binding.index >= limit || binding.arrayLength > limit - binding.index) {
				outError = MTLReflectionError(@"binding '%@' takes indices %lu to %lu, outside the table of %lu",
					kind, (unsigned long)binding.index,
					(unsigned long)(binding.index + binding.arrayLength - 1), (unsigned long)limit);
				return false;
			}

			bool* used = binding.type == Indium::BindingType::Texture ? usedTextures.data() : usedSamplers.data();
			bool* arrays = binding.type == Indium::BindingType::Texture ? arrayTextures.data() : arraySamplers.data();
			for (size_t index = binding.index; index < binding.index + binding.arrayLength; ++index) {
				if ((resourceArray && used[index]) || (!resourceArray && arrays[index])) {
					outError = MTLReflectionError(@"binding '%@' overlaps another entry at index %lu", kind, (unsigned long)index);
					return false;
				}
			}
			for (size_t index = binding.index; index < binding.index + binding.arrayLength; ++index) {
				used[index] = true;
				arrays[index] = arrays[index] || resourceArray;
			}
		}
		outFunction.bindings.push_back(binding);
		if (tileAttachment) {
			Indium::FunctionReflection::TileAttachmentInfo attachment;
			NSString* typeName = nil;
			NSString* memberName = nil;
			if (binding.type != Indium::BindingType::Texture ||
				!MTLReadIndex([object objectForKey: @"attachment"], attachment.attachment) || attachment.attachment >= 8 ||
				!MTLReadIndex([object objectForKey: @"offset"], attachment.offset) ||
				!MTLReadIndex([object objectForKey: @"size"], attachment.size) || !attachment.size ||
				!MTLReadString(object, @"type", typeName) || !MTLReadString(object, @"name", memberName)) {
				outError = MTLReflectionError(@"invalid tile attachment binding");
				return false;
			}
			attachment.textureIndex = binding.index;
			attachment.typeName = typeName.UTF8String;
			attachment.name = memberName.UTF8String;
			outFunction.tileAttachments.push_back(std::move(attachment));
		} else if (binding.type == Indium::BindingType::Buffer) {
			pushArgument(Indium::ArgumentKind::Buffer);
		} else if (binding.type == Indium::BindingType::Texture) {
			pushArgument(Indium::ArgumentKind::Texture);
		} else if (binding.type == Indium::BindingType::Sampler && embedded == nil) {
			pushArgument(Indium::ArgumentKind::Sampler);
		}
	}

	// An argument buffer whose memory the function reads (data members, or pointer members without an address block
	// member) is also listed as a Buffer at its index: that buffer is its memory, and both stand for one argument.
	for (auto& argumentBuffer: outFunction.argumentBuffers) {
		argumentBuffer.readsMemory = std::any_of(outFunction.bindings.begin(), outFunction.bindings.end(), [&](const Indium::BindingDescriptor& binding) {
			return binding.type == Indium::BindingType::Buffer && binding.index == argumentBuffer.index;
		});
	}
	for (size_t i = firstArgument; i < outFunction.arguments.size(); ) {
		const auto& argument = outFunction.arguments[i];
		const bool repeated = argument.kind == Indium::ArgumentKind::Buffer && std::any_of(outFunction.arguments.begin() + firstArgument, outFunction.arguments.begin() + i,
			[&](const Indium::ArgumentInfo& earlier) { return earlier.kind == argument.kind && earlier.index == argument.index; });
		if (repeated) {
			outFunction.arguments.erase(outFunction.arguments.begin() + i);
			argumentOrder.erase(argumentOrder.begin() + (i - firstArgument));
		} else {
			++i;
		}
	}

	std::vector<size_t> order(argumentOrder.size());
	std::iota(order.begin(), order.end(), 0);
	std::stable_sort(order.begin(), order.end(), [&](size_t x, size_t y) { return argumentOrder[x] < argumentOrder[y]; });
	std::vector<Indium::ArgumentInfo> sorted;
	sorted.reserve(order.size());
	for (size_t position: order) {
		sorted.push_back(std::move(outFunction.arguments[firstArgument + position]));
	}
	std::move(sorted.begin(), sorted.end(), outFunction.arguments.begin() + firstArgument);

	return true;
}

bool MTLReadMSLReflection(const char* document, size_t length,
	Indium::LibraryReflection& outReflection, NSString*& outError)
{
	std::map<std::string, std::string> unusable;
	if (!MTLReadMSLReflection(document, length, outReflection, unusable, outError)) {
		return false;
	}
	if (!unusable.empty()) {
		outError = MTLReflectionError(@"function '%s' cannot be used: %s", unusable.begin()->first.c_str(), unusable.begin()->second.c_str());
		return false;
	}
	return true;
}

bool MTLReadMSLReflection(const char* document, size_t length,
	Indium::LibraryReflection& outReflection, std::map<std::string, std::string>& outUnusable,
	NSString*& outError)
{
	outError = nil;
	outUnusable.clear();
	outReflection.metalTextureLodQueries = true;

	if (document == NULL || length == 0) {
		outError = MTLReflectionError(@"mslc returned an empty reflection document");
		return false;
	}

	NSData* data = [NSData dataWithBytes: document length: length];
	NSError* parseError = nil;

	// No NSJSONReadingAllowFragments: a reflection document that is not an
	// object is not a reflection, and the flag would let a bare array through.
	id root = [NSJSONSerialization JSONObjectWithData: data options: 0 error: &parseError];

	if (root == nil) {
		outError = MTLReflectionError(@"mslc's reflection is not JSON: %@",
			[parseError localizedDescription]);
		return false;
	}

	if (![root isKindOfClass: [NSDictionary class]]) {
		outError = MTLReflectionError(@"mslc's reflection is not a JSON object");
		return false;
	}

	NSDictionary* object = (NSDictionary*)root;

	size_t version = 0;
	if (!MTLReadIndex([object objectForKey: @"reflection_version"], version) || (version != 1 && version != 2)) {
		outError = MTLReflectionError(@"mslc's reflection is version %lu, not a supported version (1 or 2)", (unsigned long)version);
		return false;
	}

	NSArray* entryPoints = nil;
	if (version == 1) {
		entryPoints = [NSArray arrayWithObject: object];
	} else {
		id ep = [object objectForKey: @"entry_points"];
		if (![ep isKindOfClass: [NSArray class]]) {
			outError = MTLReflectionError(@"mslc's reflection has no entry_points array");
			return false;
		}
		entryPoints = (NSArray*)ep;
	}

	for (id entry in entryPoints) {
		if (![entry isKindOfClass: [NSDictionary class]]) {
			outError = MTLReflectionError(@"mslc's reflection has an entry point that is not an object");
			return false;
		}

		NSDictionary* entryObject = (NSDictionary*)entry;
		Indium::FunctionReflection functionReflection;

		NSString* stage = nil;
		if (!MTLReadString(entryObject, @"stage", stage)) {
			outError = MTLReflectionError(@"mslc's reflection has no string stage");
			return false;
		}

		if (!MTLReadStageType(stage, functionReflection.functionType)) {
			outError = MTLReflectionError(@"mslc reported the stage '%@', which indium cannot run", stage);
			return false;
		}
		id patchType = [entryObject objectForKey: @"patch_type"];
		if (patchType != nil) {
			if (functionReflection.functionType != Indium::FunctionType::Vertex ||
				![patchType isKindOfClass: [NSString class]] ||
				(![patchType isEqual: @"triangle"] && ![patchType isEqual: @"quad"]))
			{
				outError = MTLReflectionError(@"mslc reported invalid patch_type");
				return false;
			}
			functionReflection.functionType = Indium::FunctionType::PostTessellationVertex;
			functionReflection.patchType = [patchType isEqual: @"triangle"]
				? Indium::PatchType::Triangle : Indium::PatchType::Quad;
			id count = [entryObject objectForKey: @"patch_control_point_count"];
			if (count != nil) {
				size_t value = 0;
				if (!MTLReadIndex(count, value) || value < 1 || value > 32) {
					outError = MTLReflectionError(@"mslc reported patch_control_point_count outside 1 to 32");
					return false;
				}
				functionReflection.patchControlPointCount = (uint32_t)value;
			}
		}

		id implicitImageblock = [entryObject objectForKey: @"implicit_imageblock"];
		if (implicitImageblock != nil) {
			if (implicitImageblock != (id)kCFBooleanTrue && implicitImageblock != (id)kCFBooleanFalse) {
				outError = MTLReflectionError(@"mslc's reflection has implicit_imageblock that is not a boolean");
				return false;
			}
			functionReflection.implicitImageblock = implicitImageblock == (id)kCFBooleanTrue;
		}
		id fragmentImageblock = [entryObject objectForKey: @"fragment_imageblock"];
		if (fragmentImageblock != nil) {
			if (fragmentImageblock != (id)kCFBooleanTrue && fragmentImageblock != (id)kCFBooleanFalse) {
				outError = MTLReflectionError(@"mslc's reflection has fragment_imageblock that is not a boolean");
				return false;
			}
			functionReflection.fragmentImageblock = fragmentImageblock == (id)kCFBooleanTrue;
		}
		id imageblockSampleLength = [entryObject objectForKey: @"imageblock_sample_length"];
		if (imageblockSampleLength != nil) {
			size_t length = 0;
			if (!MTLReadIndex(imageblockSampleLength, length) || !length) {
				outError = MTLReflectionError(@"mslc's reflection has invalid imageblock_sample_length");
				return false;
			}
		}

		id imageblock = [entryObject objectForKey: @"imageblock"];
		if (imageblock != nil) {
			size_t width = 0, height = 0, words = 0, sampleLength = 0, storageElementSize = 0;
			if (![imageblock isKindOfClass: [NSDictionary class]] ||
				!MTLReadIndex([imageblock objectForKey: @"width_spec_id"], width) || width > UINT32_MAX ||
				!MTLReadIndex([imageblock objectForKey: @"height_spec_id"], height) || height > UINT32_MAX ||
				!MTLReadIndex([imageblock objectForKey: @"word_count_spec_id"], words) || words > UINT32_MAX ||
				!MTLReadIndex([imageblock objectForKey: @"sample_length"], sampleLength) || !sampleLength ||
				!MTLReadIndex([imageblock objectForKey: @"storage_element_size"], storageElementSize) || !storageElementSize) {
				outError = MTLReflectionError(@"mslc's reflection has invalid explicit imageblock metadata");
				return false;
			}
			functionReflection.imageblock = Indium::FunctionReflection::ImageblockInfo {
				(uint32_t)width, (uint32_t)height, (uint32_t)words, sampleLength, storageElementSize
			};
		}

		size_t staticThreadgroupMemoryLength = 0;
		id staticThreadgroupMemory = [entryObject objectForKey: @"static_threadgroup_memory_length"];
		if (staticThreadgroupMemory != nil) {
			if (!MTLReadIndex(staticThreadgroupMemory, staticThreadgroupMemoryLength)) {
				outError = MTLReflectionError(@"mslc's reflection has an invalid static threadgroup memory length");
				return false;
			}
			functionReflection.staticThreadgroupMemoryLength = staticThreadgroupMemoryLength;
		}

		const auto readOptionalSize = [&](NSString* key, size_t& value) {
			id number = [entryObject objectForKey: key];
			return number == nil || MTLReadIndex(number, value);
		};
		if (!readOptionalSize(@"max_total_threads_per_threadgroup", functionReflection.maxTotalThreadsPerThreadgroup) ||
			!readOptionalSize(@"max_total_threadgroups_per_mesh_grid", functionReflection.maxTotalThreadgroupsPerMeshGrid) ||
			!readOptionalSize(@"payload_memory_length", functionReflection.payloadMemoryLength) ||
			!readOptionalSize(@"payload_memory_alignment", functionReflection.payloadMemoryAlignment) ||
			!readOptionalSize(@"mesh_shared_memory_length", functionReflection.meshSharedMemoryLength))
		{
			outError = MTLReflectionError(@"mslc's reflection has an invalid mesh limit or payload layout");
			return false;
		}

		id bindings = [entryObject objectForKey: @"bindings"];
		if (![bindings isKindOfClass: [NSArray class]]) {
			outError = MTLReflectionError(@"mslc's reflection has no bindings array");
			return false;
		}

		id argumentTypes = [entryObject objectForKey: @"argument_types"];
		if (argumentTypes != nil) {
			if (![argumentTypes isKindOfClass: [NSArray class]]) {
				outError = MTLReflectionError(@"mslc's reflection has an invalid argument_types array");
				return false;
			}
			for (id record in argumentTypes) {
				if (![record isKindOfClass: [NSDictionary class]] || ![[record objectForKey: @"kind"] isEqual: @"ArgumentType"]) {
					outError = MTLReflectionError(@"mslc's reflection has an invalid argument type record");
					return false;
				}
			}
			bindings = [bindings arrayByAddingObjectsFromArray: argumentTypes];
		}

		if (!MTLReadEmbeddedSamplers([entryObject objectForKey: @"embedded_samplers"],
			functionReflection, outError) ||
			!MTLReadBindings((NSArray*)bindings, functionReflection, outError)) {
			return false;
		}

		// the specialization constants that hold the grid size of a kernel that skips the threads beyond it
		id gridSizeIDs = [entryObject objectForKey: @"grid_size_spec_ids"];
		if (gridSizeIDs != nil) {
			if (![gridSizeIDs isKindOfClass: [NSArray class]] || [(NSArray*)gridSizeIDs count] != 3) {
				outError = MTLReflectionError(@"mslc's reflection has grid_size_spec_ids that is not an array of three numbers");
				return false;
			}
			std::array<uint32_t, 3> ids;
			for (NSUInteger i = 0; i < 3; i++) {
				id number = [(NSArray*)gridSizeIDs objectAtIndex: i];
				if (![number isKindOfClass: [NSNumber class]] || [number longLongValue] < 3 || [number longLongValue] > UINT32_MAX) {
					outError = MTLReflectionError(@"mslc's reflection has grid_size_spec_ids that is not an array of three numbers");
					return false;
				}
				ids[i] = (uint32_t)[number longLongValue];
			}
			functionReflection.gridSizeSpecializationIDs = ids;
		}

		// the specialization constant that holds a fragment function's sample count, get_num_samples()
		id numSamplesID = [entryObject objectForKey: @"num_samples_spec_id"];
		if (numSamplesID != nil) {
			if (![numSamplesID isKindOfClass: [NSNumber class]] || [numSamplesID longLongValue] < 0 || [numSamplesID longLongValue] > UINT32_MAX) {
				outError = MTLReflectionError(@"mslc's reflection has a num_samples_spec_id that is not a specialization ID");
				return false;
			}
			functionReflection.numSamplesSpecializationID = (uint32_t)[numSamplesID longLongValue];
		}

		// where the function reads the per-draw texture flags (is_null_texture, sRGB writes), which the encoders write
		id textureFlags = [entryObject objectForKey: @"texture_flags"];
		if (textureFlags != nil) {
			size_t offset = 0, size = 0, nullMask = 0, srgbMask = 0;
			if (![textureFlags isKindOfClass: [NSDictionary class]] ||
				!MTLReadIndex([textureFlags objectForKey: @"push_constant_offset"], offset) || offset > UINT32_MAX ||
				!MTLReadIndex([textureFlags objectForKey: @"push_constant_size"], size) || size > UINT32_MAX ||
				!MTLReadIndex([textureFlags objectForKey: @"null_mask_offset"], nullMask) || nullMask > UINT32_MAX ||
				!MTLReadIndex([textureFlags objectForKey: @"srgb_write_mask_offset"], srgbMask) || srgbMask > UINT32_MAX)
			{
				outError = MTLReflectionError(@"mslc's reflection has texture_flags that is not a push constant range with two mask offsets");
				return false;
			}
			functionReflection.textureFlags = Indium::FunctionReflection::TextureFlags {
				(uint32_t)offset, (uint32_t)size, (uint32_t)nullMask, (uint32_t)srgbMask
			};
		}

		// the function constants the entry point reads: the SpecIds of each one's value and of the flag that says
		// whether it was given one (is_function_constant_defined)
		id constants = [entryObject objectForKey: @"function_constants"];
		std::set<size_t> optionalFunctionConstants;
		id optionalIndices = [entryObject objectForKey: @"optional_function_constant_indices"];
		if (optionalIndices != nil) {
			if (![optionalIndices isKindOfClass: [NSArray class]]) {
				outError = MTLReflectionError(@"mslc's reflection has optional_function_constant_indices that is not an array");
				return false;
			}
			for (id value in (NSArray*)optionalIndices) {
				size_t index = 0;
				if (!MTLReadIndex(value, index)) {
					outError = MTLReflectionError(@"mslc's reflection has an invalid optional function constant index");
					return false;
				}
				optionalFunctionConstants.insert(index);
			}
		}
		NSString* unusableReason = nil;
		if (constants != nil) {
			if (![constants isKindOfClass: [NSArray class]]) {
				outError = MTLReflectionError(@"mslc's reflection has function_constants that is not an array");
				return false;
			}
			for (id object in (NSArray*)constants) {
				Indium::FunctionConstantInfo constant;
				NSString* name = nil;
				NSString* type = nil;
				size_t specializationID = 0;
				size_t definedSpecializationID = 0;
				bool required = true;
				if (![object isKindOfClass: [NSDictionary class]] ||
					!MTLReadString(object, @"name", name) || !MTLReadString(object, @"type", type) ||
					!MTLReadIndex([object objectForKey: @"index"], constant.index) ||
					!MTLReadIndex([object objectForKey: @"spec_id"], specializationID) || specializationID > UINT32_MAX ||
					!MTLReadIndex([object objectForKey: @"defined_spec_id"], definedSpecializationID) || definedSpecializationID > UINT32_MAX ||
					!MTLReadOptionalBool(object, @"required",
						optionalFunctionConstants.count(constant.index) == 0, required))
				{
					outError = MTLReflectionError(@"invalid function constant entry");
					return false;
				}
				if ([type isEqualToString: @"bool"]) {
					constant.type = Indium::FunctionConstantType::Bool;
				} else if ([type isEqualToString: @"char"]) {
					constant.type = Indium::FunctionConstantType::Char;
				} else if ([type isEqualToString: @"uchar"]) {
					constant.type = Indium::FunctionConstantType::UChar;
				} else if ([type isEqualToString: @"short"]) {
					constant.type = Indium::FunctionConstantType::Short;
				} else if ([type isEqualToString: @"ushort"]) {
					constant.type = Indium::FunctionConstantType::UShort;
				} else if ([type isEqualToString: @"int"]) {
					constant.type = Indium::FunctionConstantType::Int;
				} else if ([type isEqualToString: @"uint"]) {
					constant.type = Indium::FunctionConstantType::UInt;
				} else if ([type isEqualToString: @"long"]) {
					constant.type = Indium::FunctionConstantType::Long;
				} else if ([type isEqualToString: @"ulong"]) {
					constant.type = Indium::FunctionConstantType::ULong;
				} else if ([type isEqualToString: @"half"]) {
					constant.type = Indium::FunctionConstantType::Half;
				} else if ([type isEqualToString: @"float"]) {
					constant.type = Indium::FunctionConstantType::Float;
				} else {
					// Implementation limit: only the 11 scalar types above are supported (not vectors, bfloat, or double).
					// Only the functions that read another constant type are unusable, so the library is still made and
					// they are refused by name.
					if (unusableReason == nil) {
						unusableReason = [NSString stringWithFormat: @"function constant '%@' has the type %@, which is not supported yet; bool, char, uchar, short, ushort, int, uint, long, ulong, half and float are", name, type];
					}
					continue;
				}
				constant.name = name.UTF8String;
				constant.specializationID = (uint32_t)specializationID;
				constant.definedSpecializationID = (uint32_t)definedSpecializationID;
				constant.required = required;
				functionReflection.functionConstants.push_back(constant);
			}
		}

		NSString* entryPoint = nil;
		if (!MTLReadString(entryObject, @"name", entryPoint) || [entryPoint length] == 0) {
			if (!MTLReadString(entryObject, @"entry_point", entryPoint) || [entryPoint length] == 0) {
				outError = MTLReflectionError(@"mslc's reflection has no entry point name");
				return false;
			}
		}

		if (unusableReason != nil) {
			outUnusable[std::string([entryPoint UTF8String])] = std::string([unusableReason UTF8String]);
		}
		outReflection.functions.emplace(
			std::string([entryPoint UTF8String]), std::move(functionReflection));
	}

	if (outReflection.functions.empty()) {
		outError = MTLReflectionError(@"mslc's reflection describes no entry point");
		return false;
	}

	return true;
}

#endif // DARLING_METAL_ENABLED
