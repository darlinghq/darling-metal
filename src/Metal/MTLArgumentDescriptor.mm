// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLArgumentDescriptor.h>

@implementation MTLArgumentDescriptor

@synthesize index = _index;
@synthesize dataType = _dataType;
@synthesize access = _access;
@synthesize arrayLength = _arrayLength;
@synthesize textureType = _textureType;
@synthesize constantBlockAlignment = _constantBlockAlignment;

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_textureType = MTLTextureType2D;
	}
	return self;
}

+ (MTLArgumentDescriptor*)argumentDescriptor
{
	return [[[self alloc] init] autorelease];
}

- (id)copyWithZone: (NSZone*)zone
{
	MTLArgumentDescriptor* copy = [[MTLArgumentDescriptor allocWithZone: zone] init];

	copy.index = _index;
	copy.dataType = _dataType;
	copy.access = _access;
	copy.arrayLength = _arrayLength;
	copy.textureType = _textureType;
	copy.constantBlockAlignment = _constantBlockAlignment;

	return copy;
}

@end
