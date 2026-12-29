// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

// Inline constructors, compatibility resource-option names and texture swizzle fields from Metal 1 through Metal 2.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

int main(void)
{
	MTLIndirectCommandBufferExecutionRange range = MTLIndirectCommandBufferExecutionRangeMake(3, 7);
	MTLSamplePosition position = MTLSamplePositionMake(0.25f, 0.75f);
	MTLTextureSwizzleChannels swizzle = MTLTextureSwizzleChannelsMake(MTLTextureSwizzleBlue,
		MTLTextureSwizzleGreen, MTLTextureSwizzleRed, MTLTextureSwizzleOne);
	BOOL good = range.location == 3 && range.length == 7
		&& position.x == 0.25f && position.y == 0.75f
		&& swizzle.red == MTLTextureSwizzleBlue && swizzle.green == MTLTextureSwizzleGreen
		&& swizzle.blue == MTLTextureSwizzleRed && swizzle.alpha == MTLTextureSwizzleOne
		&& MTLResourceOptionCPUCacheModeDefault == MTLResourceCPUCacheModeDefaultCache
		&& MTLResourceOptionCPUCacheModeWriteCombined == MTLResourceCPUCacheModeWriteCombined;
	printf(good ? "OK\n" : "FAILED\n");
	return good ? 0 : 1;
}
