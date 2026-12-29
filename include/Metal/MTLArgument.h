// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#ifndef _METAL_MTLARGUMENT_H_
#define _METAL_MTLARGUMENT_H_

#import <Foundation/Foundation.h>
#include <os/availability.h>

#import <Metal/MTLDefines.h>
#import <Metal/MTLArgumentDescriptor.h>

METAL_DECLARATIONS_BEGIN

typedef NS_ENUM(NSUInteger, MTLArgumentType) {
	MTLArgumentTypeBuffer = 0,
	MTLArgumentTypeThreadgroupMemory = 1,
	MTLArgumentTypeTexture = 2,
	MTLArgumentTypeSampler = 3,
	MTLArgumentTypeImageblockData = 16,
	MTLArgumentTypeImageblock = 17,
	MTLArgumentTypeVisibleFunctionTable = 24,
	MTLArgumentTypePrimitiveAccelerationStructure = 25,
	MTLArgumentTypeInstanceAccelerationStructure = 26,
	MTLArgumentTypeIntersectionFunctionTable = 27,
};

typedef NS_ENUM(NSInteger, MTLBindingType) {
	MTLBindingTypeBuffer = 0,
	MTLBindingTypeThreadgroupMemory = 1,
	MTLBindingTypeTexture = 2,
	MTLBindingTypeSampler = 3,
	MTLBindingTypeImageblockData = 16,
	MTLBindingTypeImageblock = 17,
	MTLBindingTypeVisibleFunctionTable = 24,
	MTLBindingTypePrimitiveAccelerationStructure = 25,
	MTLBindingTypeInstanceAccelerationStructure = 26,
	MTLBindingTypeIntersectionFunctionTable = 27,
	MTLBindingTypeObjectPayload = 34,
	MTLBindingTypeTensor = 37,
};

@class MTLArrayType;
@class MTLPointerType;
@class MTLStructType;
@class MTLTextureReferenceType;

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MTLType : NSObject {
@protected
	MTLDataType _dataType;
}

@property(readonly) MTLDataType dataType;

@end

@interface MTLStructMember : NSObject {
@private
	NSString* _name;
	NSUInteger _offset;
	MTLDataType _dataType;
	NSUInteger _argumentIndex;
	MTLType* _reflectionType;
}

@property(readonly) NSString* name;
@property(readonly) NSUInteger offset;
@property(readonly) MTLDataType dataType;
@property(readonly) NSUInteger argumentIndex API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));

- (nullable MTLArrayType*)arrayType;
- (nullable MTLPointerType*)pointerType API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));
- (nullable MTLStructType*)structType;
- (nullable MTLTextureReferenceType*)textureReferenceType API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));

@end

@interface MTLStructType : MTLType {
@private
	NSArray<MTLStructMember*>* _members;
}

@property(readonly) NSArray<MTLStructMember*>* members;

- (nullable MTLStructMember*)memberByName: (NSString*)name;

@end

@interface MTLArrayType : MTLType {
@private
	NSUInteger _arrayLength;
	NSUInteger _stride;
	NSUInteger _argumentIndexStride;
	MTLType* _elementTypeInfo;
}

@property(readonly) NSUInteger arrayLength;
@property(readonly) MTLDataType elementType;
@property(readonly) NSUInteger stride;
@property(readonly) NSUInteger argumentIndexStride API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));

- (nullable MTLArrayType*)elementArrayType;
- (nullable MTLPointerType*)elementPointerType API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));
- (nullable MTLStructType*)elementStructType;
- (nullable MTLTextureReferenceType*)elementTextureReferenceType API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MTLPointerType : MTLType {
@private
	MTLType* _elementTypeInfo;
	MTLBindingAccess _access;
	NSUInteger _alignment;
	NSUInteger _dataSize;
	BOOL _elementIsArgumentBuffer;
}

@property(readonly) MTLDataType elementType;
@property(readonly) MTLBindingAccess access;
@property(readonly) NSUInteger alignment;
@property(readonly) NSUInteger dataSize;
@property(readonly) BOOL elementIsArgumentBuffer;

- (nullable MTLArrayType*)elementArrayType;
- (nullable MTLStructType*)elementStructType;

@end

API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0))
@interface MTLTextureReferenceType : MTLType {
@private
	MTLBindingAccess _access;
	MTLTextureType _textureType;
	MTLDataType _textureDataType;
	BOOL _depthTexture;
}

@property(readonly) MTLBindingAccess access;
@property(readonly) MTLTextureType textureType;
@property(readonly) MTLDataType textureDataType;
@property(readonly, getter=isDepthTexture) BOOL depthTexture;

@end

@class MTLTensorExtents;

MTL_EXPORT
API_AVAILABLE(macos(26.0), ios(26.0), tvos(26.0), visionos(26.0))
@interface MTLTensorReferenceType : MTLType {
@private
	MTLTensorDataType _tensorDataType;
	MTLDataType _indexType;
	MTLTensorExtents* _dimensions;
	MTLBindingAccess _access;
}

@property(readonly) MTLTensorDataType tensorDataType;
@property(readonly) MTLDataType indexType;
@property(nullable, readonly) MTLTensorExtents* dimensions;
@property(readonly) MTLBindingAccess access;

@end

@interface MTLArgument : NSObject {
@private
	BOOL _active;
	MTLPointerType* _bufferPointerType;
	NSUInteger _threadgroupMemoryAlignment;
	NSUInteger _threadgroupMemoryDataSize;
}

@property(readonly) NSString* name;
@property(readonly) MTLArgumentType type;
@property(readonly) NSUInteger index;
@property(readonly, getter=isActive) BOOL active;
@property(readonly) NSUInteger bufferAlignment;
@property(readonly) NSUInteger bufferDataSize;
@property(readonly, nullable) MTLStructType* bufferStructType;
@property(readonly) MTLDataType bufferDataType;
@property(readonly, nullable) MTLPointerType* bufferPointerType API_AVAILABLE(macos(10.13), ios(11.0), tvos(11.0));
@property(readonly) MTLBindingAccess access;
@property(readonly) MTLTextureType textureType;
@property(readonly) MTLDataType textureDataType;
@property(readonly) BOOL isDepthTexture;
@property(readonly) NSUInteger arrayLength;
@property(readonly) NSUInteger threadgroupMemoryAlignment;
@property(readonly) NSUInteger threadgroupMemoryDataSize;

@end

@protocol MTLBinding <NSObject>

@property(readonly, nonnull) NSString* name;
@property(readonly) MTLBindingType type;
@property(readonly) MTLBindingAccess access;
@property(readonly) NSUInteger index;
@property(readonly, getter=isUsed) BOOL used;
@property(readonly, getter=isArgument) BOOL argument;

@end

@protocol MTLBufferBinding <MTLBinding>

@property(readonly) NSUInteger bufferAlignment;
@property(readonly) NSUInteger bufferDataSize;
@property(readonly) MTLDataType bufferDataType;
@property(readonly, nullable) MTLStructType* bufferStructType;
@property(readonly, nullable) MTLPointerType* bufferPointerType;

@end

@protocol MTLTextureBinding <MTLBinding>

@property(readonly) MTLTextureType textureType;
@property(readonly) MTLDataType textureDataType;
@property(readonly, getter=isDepthTexture) BOOL depthTexture;
@property(readonly) NSUInteger arrayLength;

@end

@interface MTLComputePipelineReflection : NSObject

@property(readonly, nonnull) NSArray<id<MTLBinding>>* bindings;
@property(readonly) NSArray<MTLArgument*>* arguments;

@end

@interface MTLRenderPipelineReflection : NSObject

@property(readonly, nonnull) NSArray<id<MTLBinding>>* vertexBindings;
@property(readonly, nonnull) NSArray<id<MTLBinding>>* fragmentBindings;
@property(readonly) NSArray<MTLArgument*>* vertexArguments;
@property(readonly) NSArray<MTLArgument*>* fragmentArguments;
@property(readonly, nonnull) NSArray<id<MTLBinding>>* objectBindings;
@property(readonly, nonnull) NSArray<id<MTLBinding>>* meshBindings;
@property(readonly, nonnull) NSArray<id<MTLBinding>>* tileBindings;
@property(readonly, nullable) NSArray<MTLArgument*>* tileArguments;

@end

METAL_DECLARATIONS_END

#endif // _METAL_MTLARGUMENT_H_
