// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Metal/Metal.h>
#include "old_api_argbuf_metallib.h"

int main(void)
{
	@autoreleasepool {
		id<MTLDevice> device = [MTLCreateSystemDefaultDevice() autorelease];
		if (!device) return 77;
		dispatch_data_t bytes = dispatch_data_create(old_api_argbuf_metallib, old_api_argbuf_metallib_len,
			NULL, DISPATCH_DATA_DESTRUCTOR_DEFAULT);
		NSError* error = nil;
		id<MTLLibrary> library = [[device newLibraryWithData: bytes error: &error] autorelease];
		dispatch_release(bytes);
		if (!library) {
			printf("FAIL: %s\n", error.localizedDescription.UTF8String);
			return 1;
		}
		id<MTLFunction> function = [[library newFunctionWithName: @"nested"] autorelease];
		MTLArgument* argument = nil;
		id<MTLArgumentEncoder> scene = [[function newArgumentEncoderWithBufferIndex: 0 reflection: &argument] autorelease];
		id<MTLArgumentEncoder> node = [[scene newArgumentEncoderForBufferAtIndex: 0] autorelease];
		id<MTLArgumentEncoder> material = [[node newArgumentEncoderForBufferAtIndex: 2] autorelease];
		BOOL ok = scene.encodedLength == 48 && node.encodedLength == 24 && material.encodedLength == 32;
		ok &= argument.isActive && argument.bufferPointerType.elementIsArgumentBuffer;
		MTLStructType* sceneType = argument.bufferStructType;
		MTLPointerType* nodes = [[sceneType memberByName: @"nodes"] pointerType];
		ok &= nodes.alignment == 8 && nodes.dataSize == 24 && nodes.elementIsArgumentBuffer;
		MTLArrayType* textures = [[sceneType memberByName: @"textures"] arrayType];
		MTLTextureReferenceType* texture = textures.elementTextureReferenceType;
		ok &= textures.arrayLength == 4 && textures.stride == 8 && textures.argumentIndexStride == 1;
		ok &= texture.textureType == MTLTextureType2D && texture.textureDataType == MTLDataTypeFloat
			&& texture.access == MTLBindingAccessReadOnly && !texture.isDepthTexture;
		puts(ok ? "PASS" : "FAIL: nested AIR argument buffer reflection");
		return ok ? 0 : 1;
	}
}
