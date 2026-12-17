// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLCommandQueue.h>

#if __LP64__
@implementation MTLCommandQueueDescriptor

@synthesize maxCommandBufferCount = _maxCommandBufferCount;
@synthesize logState = _logState;

- (instancetype)init
{
	self = [super init];
	if (self != nil)
		_maxCommandBufferCount = 64;
	return self;
}

- (id)copyWithZone: (NSZone*)zone
{
	MTLCommandQueueDescriptor* copy = [[MTLCommandQueueDescriptor allocWithZone: zone] init];
	copy.maxCommandBufferCount = self.maxCommandBufferCount;
	copy.logState = self.logState;
	return copy;
}

- (void)dealloc
{
	[(id)_logState release];
	[super dealloc];
}

@end
#endif
