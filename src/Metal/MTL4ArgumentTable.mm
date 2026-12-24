// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTL4ArgumentTable.h>
#import <Metal/stubs.h>

@implementation MTL4ArgumentTableDescriptor

#if DARLING_METAL_ENABLED

@synthesize maxBufferBindCount = _maxBufferBindCount;
@synthesize maxTextureBindCount = _maxTextureBindCount;
@synthesize maxSamplerStateBindCount = _maxSamplerStateBindCount;
@synthesize initializeBindings = _initializeBindings;
@synthesize supportAttributeStrides = _supportAttributeStrides;
@synthesize label = _label;

- (void)dealloc
{
	[_label release];
	[super dealloc];
}

- (id)copyWithZone: (NSZone*)zone
{
	MTL4ArgumentTableDescriptor* copy = [[MTL4ArgumentTableDescriptor allocWithZone: zone] init];
	copy.maxBufferBindCount = _maxBufferBindCount;
	copy.maxTextureBindCount = _maxTextureBindCount;
	copy.maxSamplerStateBindCount = _maxSamplerStateBindCount;
	copy.initializeBindings = _initializeBindings;
	copy.supportAttributeStrides = _supportAttributeStrides;
	copy.label = _label;
	return copy;
}

#else

@dynamic maxBufferBindCount;
@dynamic maxTextureBindCount;
@dynamic maxSamplerStateBindCount;
@dynamic initializeBindings;
@dynamic supportAttributeStrides;
@dynamic label;

MTL_UNSUPPORTED_CLASS

#endif

@end
