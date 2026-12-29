// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLStageInputOutputDescriptorInternal.h>
#import <Metal/stubs.h>

#if DARLING_METAL_ENABLED

// Defaults are from a black-box probe on macOS 26.1 (P5); Apple does not document them.

@implementation MTLBufferLayoutDescriptor

@synthesize stride = _stride;
@synthesize stepFunction = _stepFunction;
@synthesize stepRate = _stepRate;

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_stepFunction = MTLStepFunctionPerVertex;
		_stepRate = 1;
	}
	return self;
}

- (id)copyWithZone: (NSZone*)zone
{
	MTLBufferLayoutDescriptor* copy = [[[self class] allocWithZone: zone] init];
	copy.stride = _stride;
	copy.stepFunction = _stepFunction;
	copy.stepRate = _stepRate;
	return copy;
}

@end

@implementation MTLAttributeDescriptor

@synthesize format = _format;
@synthesize offset = _offset;
@synthesize bufferIndex = _bufferIndex;

- (id)copyWithZone: (NSZone*)zone
{
	MTLAttributeDescriptor* copy = [[[self class] allocWithZone: zone] init];
	copy.format = _format;
	copy.offset = _offset;
	copy.bufferIndex = _bufferIndex;
	return copy;
}

@end

// Both arrays hand out an item for any index, created on first access, so that
// `descriptor.layouts[0].stride = 16` configures the descriptor.

@interface MTLBufferLayoutDescriptorArray ()
- (instancetype)initWithItems: (NSDictionary<NSNumber*, MTLBufferLayoutDescriptor*>*)items;
- (NSDictionary<NSNumber*, MTLBufferLayoutDescriptor*>*)items;
- (void)removeAllItems;
@end

@implementation MTLBufferLayoutDescriptorArray {
	NSMutableDictionary<NSNumber*, MTLBufferLayoutDescriptor*>* _items;
}

- (instancetype)init
{
	return [self initWithItems: nil];
}

- (instancetype)initWithItems: (NSDictionary<NSNumber*, MTLBufferLayoutDescriptor*>*)items
{
	self = [super init];
	if (self != nil) {
		_items = [NSMutableDictionary new];
		for (NSNumber* index in items) {
			MTLBufferLayoutDescriptor* item = [items[index] copy];
			_items[index] = item;
			[item release];
		}
	}
	return self;
}

- (void)dealloc
{
	[_items release];
	[super dealloc];
}

- (NSDictionary<NSNumber*, MTLBufferLayoutDescriptor*>*)items
{
	return _items;
}

- (void)removeAllItems
{
	[_items removeAllObjects];
}

- (MTLBufferLayoutDescriptor*)objectAtIndexedSubscript: (NSUInteger)index
{
	MTLBufferLayoutDescriptor* item = _items[@(index)];
	if (item == nil) {
		item = [MTLBufferLayoutDescriptor new];
		_items[@(index)] = item;
		[item release];
	}
	return item;
}

- (void)setObject: (MTLBufferLayoutDescriptor*)bufferDesc atIndexedSubscript: (NSUInteger)index
{
	if (bufferDesc == nil) {
		[_items removeObjectForKey: @(index)];
	} else {
		MTLBufferLayoutDescriptor* item = [bufferDesc copy];
		_items[@(index)] = item;
		[item release];
	}
}

@end

@interface MTLAttributeDescriptorArray ()
- (instancetype)initWithItems: (NSDictionary<NSNumber*, MTLAttributeDescriptor*>*)items;
- (NSDictionary<NSNumber*, MTLAttributeDescriptor*>*)items;
- (void)removeAllItems;
@end

@implementation MTLAttributeDescriptorArray {
	NSMutableDictionary<NSNumber*, MTLAttributeDescriptor*>* _items;
}

- (instancetype)init
{
	return [self initWithItems: nil];
}

- (instancetype)initWithItems: (NSDictionary<NSNumber*, MTLAttributeDescriptor*>*)items
{
	self = [super init];
	if (self != nil) {
		_items = [NSMutableDictionary new];
		for (NSNumber* index in items) {
			MTLAttributeDescriptor* item = [items[index] copy];
			_items[index] = item;
			[item release];
		}
	}
	return self;
}

- (void)dealloc
{
	[_items release];
	[super dealloc];
}

- (NSDictionary<NSNumber*, MTLAttributeDescriptor*>*)items
{
	return _items;
}

- (void)removeAllItems
{
	[_items removeAllObjects];
}

- (MTLAttributeDescriptor*)objectAtIndexedSubscript: (NSUInteger)index
{
	MTLAttributeDescriptor* item = _items[@(index)];
	if (item == nil) {
		item = [MTLAttributeDescriptor new];
		_items[@(index)] = item;
		[item release];
	}
	return item;
}

- (void)setObject: (MTLAttributeDescriptor*)attributeDesc atIndexedSubscript: (NSUInteger)index
{
	if (attributeDesc == nil) {
		[_items removeObjectForKey: @(index)];
	} else {
		MTLAttributeDescriptor* item = [attributeDesc copy];
		_items[@(index)] = item;
		[item release];
	}
}

@end

@implementation MTLStageInputOutputDescriptor

@synthesize layouts = _layouts;
@synthesize attributes = _attributes;
@synthesize indexType = _indexType;
@synthesize indexBufferIndex = _indexBufferIndex;

+ (MTLStageInputOutputDescriptor*)stageInputOutputDescriptor
{
	return [[self new] autorelease];
}

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_layouts = [MTLBufferLayoutDescriptorArray new];
		_attributes = [MTLAttributeDescriptorArray new];
	}
	return self;
}

- (void)dealloc
{
	[_layouts release];
	[_attributes release];
	[super dealloc];
}

- (id)copyWithZone: (NSZone*)zone
{
	MTLStageInputOutputDescriptor* copy = [[[self class] allocWithZone: zone] init];
	[copy->_layouts release];
	copy->_layouts = [[MTLBufferLayoutDescriptorArray alloc] initWithItems: [_layouts items]];
	[copy->_attributes release];
	copy->_attributes = [[MTLAttributeDescriptorArray alloc] initWithItems: [_attributes items]];
	copy->_indexType = _indexType;
	copy->_indexBufferIndex = _indexBufferIndex;
	return copy;
}

- (void)reset
{
	// only layouts and attributes reset; indexType and indexBufferIndex keep their values (probe P5).
	// Cleared in place so a caller holding the arrays sees the reset.
	[_layouts removeAllItems];
	[_attributes removeAllItems];
}

@end

@implementation MTLStageInputOutputDescriptor (Internal)

- (std::optional<Indium::StageInputOutputDescriptor>)asIndiumDescriptor
{
	Indium::StageInputOutputDescriptor result;
	for (NSNumber* index in [self.attributes items]) {
		MTLAttributeDescriptor* attribute = [self.attributes items][index];
		if (attribute.format == MTLAttributeFormatInvalid) continue;
		result.attributes.emplace(index.unsignedIntegerValue, Indium::AttributeDescriptor {
			attribute.bufferIndex, attribute.offset, static_cast<Indium::AttributeFormat>(attribute.format),
		});
	}
	if (result.attributes.empty()) return std::nullopt;
	for (NSNumber* index in [self.layouts items]) {
		MTLBufferLayoutDescriptor* layout = [self.layouts items][index];
		result.layouts.emplace(index.unsignedIntegerValue, Indium::BufferLayoutDescriptor {
			layout.stride, static_cast<Indium::StepFunction>(layout.stepFunction), layout.stepRate,
		});
	}
	result.indexType = static_cast<Indium::IndexType>(self.indexType);
	result.indexBufferIndex = self.indexBufferIndex;
	return result;
}

@end

#else

@implementation MTLBufferLayoutDescriptor
@dynamic stride;
@dynamic stepFunction;
@dynamic stepRate;
MTL_UNSUPPORTED_CLASS
@end

@implementation MTLBufferLayoutDescriptorArray
MTL_UNSUPPORTED_CLASS
@end

@implementation MTLAttributeDescriptor
@dynamic format;
@dynamic offset;
@dynamic bufferIndex;
MTL_UNSUPPORTED_CLASS
@end

@implementation MTLAttributeDescriptorArray
MTL_UNSUPPORTED_CLASS
@end

@implementation MTLStageInputOutputDescriptor
@dynamic layouts;
@dynamic attributes;
@dynamic indexType;
@dynamic indexBufferIndex;
MTL_UNSUPPORTED_CLASS
@end

#endif
