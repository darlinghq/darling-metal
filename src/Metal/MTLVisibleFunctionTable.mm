// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLVisibleFunctionTable.h>

#if __LP64__

@implementation MTLVisibleFunctionTableDescriptor

@synthesize functionCount = _functionCount;

+ (MTLVisibleFunctionTableDescriptor*)visibleFunctionTableDescriptor
{
	return [[self new] autorelease];
}

- (id)copyWithZone: (NSZone*)zone
{
	MTLVisibleFunctionTableDescriptor* copy = [[MTLVisibleFunctionTableDescriptor allocWithZone: zone] init];
	copy.functionCount = _functionCount;
	return copy;
}

@end

#endif // __LP64__
