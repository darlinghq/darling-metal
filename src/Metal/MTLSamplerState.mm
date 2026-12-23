// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLTypesInternal.h>
#import <Metal/MTLSamplerStateInternal.h>
#import <Metal/stubs.h>

#if DARLING_METAL_ENABLED
#include <indium/argument-encoder.hpp>
#endif

@implementation MTLSamplerStateInternal

#if DARLING_METAL_ENABLED

@synthesize device = _device;
@synthesize label = _label;
@synthesize state = _state;

const std::shared_ptr<Indium::SamplerState>& MTLSamplerStateGetIndium(id<MTLSamplerState> object)
{
	static const std::shared_ptr<Indium::SamplerState> none;
	static const Class internalClass = [MTLSamplerStateInternal class];

	if (!MTLObjectIsInstanceOf(object, internalClass)) {
		return none;
	}
	return ((MTLSamplerStateInternal*)object)->_state;
}

- (instancetype)initWithState: (std::shared_ptr<Indium::SamplerState>)state
                       device: (id<MTLDevice>)device
{
	self = [super init];
	if (self != nil) {
		_state = state;
		_device = [device retain];
	}
	return self;
}

- (MTLResourceID)gpuResourceID
{
	return MTLResourceID { Indium::samplerResourceID(_state) };
}

- (void)dealloc
{
	[_device release];
	[_label release];
	[super dealloc];
}

#else

@dynamic device;
@dynamic label;
@dynamic gpuResourceID;

MTL_UNSUPPORTED_CLASS

#endif

@end
