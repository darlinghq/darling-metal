// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLVisibleFunctionTableInternal.h>
#import <Metal/MTLLibraryInternal.h>
#import <Metal/MTLTypesInternal.h>
#import <Metal/MTLDevice.h>
#import <Metal/stubs.h>

#if __LP64__

@implementation MTLVisibleFunctionTableDescriptor

@synthesize functionCount = _functionCount;

+ (MTLVisibleFunctionTableDescriptor*)visibleFunctionTableDescriptor
{
	return [[[self alloc] init] autorelease];
}

- (id)copyWithZone: (NSZone*)zone
{
	MTLVisibleFunctionTableDescriptor* copy = [[MTLVisibleFunctionTableDescriptor allocWithZone: zone] init];
	copy.functionCount = _functionCount;
	return copy;
}

@end

#endif // __LP64__

@implementation MTLFunctionHandleInternal

#if DARLING_METAL_ENABLED

@synthesize handle = _handle;
@synthesize device = _device;

- (instancetype)initWithHandle: (std::shared_ptr<Indium::FunctionHandle>)handle
                        device: (id<MTLDevice>)device
{
	self = [super init];
	if (self != nil) {
		_handle = handle;
		_device = [device retain];
	}
	return self;
}

- (void)dealloc
{
	[_device release];
	[super dealloc];
}

- (MTLFunctionType)functionType
{
	// Indium's FunctionType values are Metal's
	return static_cast<MTLFunctionType>(_handle->functionType());
}

- (NSString*)name
{
	return [NSString stringWithUTF8String: _handle->name().c_str()];
}

// what a table entry holds for the function, which is also what an argument buffer takes for it
- (MTLResourceID)gpuResourceID
{
	return MTLResourceID { _handle->tableValue() };
}

#else

@dynamic functionType;
@dynamic name;
@dynamic device;
@dynamic gpuResourceID;

MTL_UNSUPPORTED_CLASS

#endif

@end

@implementation MTLVisibleFunctionTableInternal

#if DARLING_METAL_ENABLED

{
	std::shared_ptr<Indium::VisibleFunctionTable> _table;
}

- (instancetype)initWithTable: (std::shared_ptr<Indium::VisibleFunctionTable>)table
                       device: (id<MTLDevice>)device
{
	self = [super initWithBuffer: table->buffer() device: device resourceOptions: MTLResourceStorageModeShared];
	if (self != nil) {
		_table = table;
	}
	return self;
}

static std::shared_ptr<Indium::FunctionHandle> handleOf(id<MTLFunctionHandle> function)
{
	if (function == nil || !MTLObjectIsInstanceOf(function, [MTLFunctionHandleInternal class])) {
		return nullptr;
	}
	return ((MTLFunctionHandleInternal*)function).handle;
}

- (void)setFunction: (id<MTLFunctionHandle>)function
            atIndex: (NSUInteger)index
{
	_table->setFunction(handleOf(function), index);
}

- (void)setFunctions: (const id<MTLFunctionHandle>*)functions
           withRange: (NSRange)range
{
	for (NSUInteger i = 0; i < range.length; ++i) {
		_table->setFunction(handleOf(functions[i]), range.location + i);
	}
}

// the address of the entries, which is what an argument buffer holds for a table
- (MTLResourceID)gpuResourceID
{
	return MTLResourceID { self.gpuAddress };
}

#else

@dynamic gpuResourceID;

MTL_UNSUPPORTED_CLASS

#endif

@end

#if DARLING_METAL_ENABLED

std::shared_ptr<Indium::LinkedFunctions> MTLLinkedFunctionsToIndium(MTLLinkedFunctions* linkedFunctions)
{
	if (linkedFunctions == nil) {
		return nullptr;
	}
	auto convert = [](NSArray* functions) {
		std::vector<std::shared_ptr<Indium::Function>> result;
		for (id function in functions) {
			if (MTLObjectIsInstanceOf(function, [MTLFunctionInternal class])) {
				result.push_back(((MTLFunctionInternal*)function).function);
			}
		}
		return result;
	};
	auto result = std::make_shared<Indium::LinkedFunctions>();
	result->functions = convert(linkedFunctions.functions);
	result->binaryFunctions = convert((NSArray*)linkedFunctions.binaryFunctions);
	result->privateFunctions = convert(linkedFunctions.privateFunctions);
	for (NSString* name in linkedFunctions.groups) {
		result->groups[name.UTF8String] = convert(linkedFunctions.groups[name]);
	}
	if (result->functions.empty() && result->binaryFunctions.empty() && result->privateFunctions.empty() && result->groups.empty()) {
		return nullptr;
	}
	return result;
}

#endif
