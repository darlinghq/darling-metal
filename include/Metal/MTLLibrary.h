// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#ifndef _METAL_MTLLIBRARY_H_
#define _METAL_MTLLIBRARY_H_

#import <Foundation/Foundation.h>
#import <Metal/MTLAPITypes.h>

#import <Metal/MTLDefines.h>
#import <Metal/MTLArgumentDescriptor.h>
#import <Metal/MTLFunctionDescriptor.h>

METAL_DECLARATIONS_BEGIN

@class MTLFunctionReflection;
@class MTLIntersectionFunctionDescriptor;

@protocol MTLLibrary;
@protocol MTLFunction;
@protocol MTLDevice;
@protocol MTLArgumentEncoder;
@protocol MTLDynamicLibrary;

@class MTLVertexAttribute;
@class MTLAttribute;
@class MTLFunctionConstant;
@class MTLFunctionConstantValues;
@class MTLArgument;

typedef __autoreleasing MTLArgument* MTLAutoreleasedArgument;

typedef NS_ENUM(NSUInteger, MTLFunctionType) {
	MTLFunctionTypeVertex = 1,
	MTLFunctionTypeFragment = 2,
	MTLFunctionTypeKernel = 3,
	MTLFunctionTypeVisible = 5,
	MTLFunctionTypeIntersection = 6,
	MTLFunctionTypeMesh = 7,
	MTLFunctionTypeObject = 8,
};

typedef NS_ENUM(NSUInteger, MTLPatchType) {
	MTLPatchTypeNone = 0,
	MTLPatchTypeTriangle = 1,
	MTLPatchTypeQuad = 2,
};

typedef NS_ENUM(NSInteger, MTLLibraryType) {
	MTLLibraryTypeExecutable = 0,
	MTLLibraryTypeDynamic = 1,
};

MTL_EXPORT MTL_EXTERN NSErrorDomain const MTLLibraryErrorDomain;

typedef NS_ENUM(NSUInteger, MTLLibraryError) {
	MTLLibraryErrorUnsupported = 1,
	MTLLibraryErrorInternal = 2,
	MTLLibraryErrorCompileFailure = 3,
	MTLLibraryErrorCompileWarning = 4,
	MTLLibraryErrorFunctionNotFound = 5,
	MTLLibraryErrorFileNotFound = 6,
};

/* A function constant ([[function_constant(n)]]) a function uses. `required` is always YES: the shader
 * compiler's output does not say whether a constant has a default. */
@interface MTLFunctionConstant : NSObject {
@private
	NSString* _name;
	MTLDataType _type;
	NSUInteger _index;
}

@property(readonly) NSString* name;
@property(readonly) MTLDataType type;
@property(readonly) NSUInteger index;
@property(readonly) BOOL required;

@end

/* One input of a vertex function, as declared with [[attribute(n)]]. */
@interface MTLVertexAttribute : NSObject {
@private
	NSString* _name;
	NSUInteger _attributeIndex;
	MTLDataType _attributeType;
}

@property(readonly) NSString* name;
@property(readonly) NSUInteger attributeIndex;
@property(readonly) MTLDataType attributeType;
/* Always YES: indium does not track whether the function reads an input. */
@property(readonly, getter=isActive) BOOL active;
@property(readonly, getter=isPatchData) BOOL patchData;
@property(readonly, getter=isPatchControlPointData) BOOL patchControlPointData;

@end

/* One stage input of a function, as declared with [[stage_in]]. Only a vertex function's inputs are
 * reflected. */
@interface MTLAttribute : NSObject {
@private
	NSString* _name;
	NSUInteger _attributeIndex;
	MTLDataType _attributeType;
}

@property(readonly) NSString* name;
@property(readonly) NSUInteger attributeIndex;
@property(readonly) MTLDataType attributeType;
/* Always YES: indium does not track whether the function reads an input. */
@property(readonly, getter=isActive) BOOL active;
@property(readonly, getter=isPatchData) BOOL patchData;
@property(readonly, getter=isPatchControlPointData) BOOL patchControlPointData;

@end

@protocol MTLFunction <NSObject>

@property(readonly) id<MTLDevice> device;
@property(readonly) MTLFunctionType functionType;
@property(readonly) NSString* name;
@property(readonly) MTLFunctionOptions options;
@property(readonly) MTLPatchType patchType;
@property(readonly) NSInteger patchControlPointCount;
/* The inputs of a vertex function, in the order the shader declares them; nil for other functions. */
@property(nullable, readonly) NSArray<MTLVertexAttribute*>* vertexAttributes;
/* The same inputs as MTLAttribute objects; nil for other functions, whose stage inputs are not reflected. */
@property(nullable, readonly) NSArray<MTLAttribute*>* stageInputAttributes;
@property(readonly) NSDictionary<NSString*, MTLFunctionConstant*>* functionConstantsDictionary;
@property(nullable, copy, nonatomic) NSString* label;

- (id<MTLArgumentEncoder>)newArgumentEncoderWithBufferIndex: (NSUInteger)bufferIndex;

- (id<MTLArgumentEncoder>)newArgumentEncoderWithBufferIndex: (NSUInteger)bufferIndex
                                                 reflection: (MTLAutoreleasedArgument*)reflection;

@end

@protocol MTLLibrary <NSObject>

@property(readonly) NSString* installName;
@property(readonly) MTLLibraryType type;
@property(readonly) NSArray<NSString*>* functionNames;
@property(readonly) id<MTLDevice> device;
@property(nullable, copy, nonatomic) NSString* label;

- (id<MTLFunction>)newFunctionWithName: (NSString*)functionName;

/* Only bool, int, uint and float constants can be given values. Values for constants the function does
 * not use are ignored. nil with MTLLibraryErrorFunctionNotFound when there is no such function, and with
 * MTLLibraryErrorCompileFailure when a value has another type than its constant. */
- (id<MTLFunction>)newFunctionWithName: (NSString*)name
                        constantValues: (MTLFunctionConstantValues*)constantValues
                                 error: (NSError**)error;

- (void)newFunctionWithName: (NSString*)name
             constantValues: (MTLFunctionConstantValues*)constantValues
          completionHandler: (void (^)(id<MTLFunction> function, NSError* error))completionHandler;

/* Errors as for -newFunctionWithName:constantValues:error:. Without constant values, the function is made as
 * -newFunctionWithName: makes it. */
- (nullable id<MTLFunction>)newFunctionWithDescriptor: (MTLFunctionDescriptor*)descriptor
                                                error: (NSError**)error;

- (void)newFunctionWithDescriptor: (MTLFunctionDescriptor*)descriptor
                completionHandler: (void (^)(id<MTLFunction> function, NSError* error))completionHandler;

// TODO: other methods

- (void)newIntersectionFunctionWithDescriptor: (MTLIntersectionFunctionDescriptor * _Nonnull)a0 completionHandler: (void (^ _Nonnull)(id<MTLFunction> _Nullable, NSError * _Nullable))a1;
- (id<MTLFunction> _Nullable)newIntersectionFunctionWithDescriptor: (MTLIntersectionFunctionDescriptor * _Nonnull)a0 error: (NSError * _Nullable * _Nullable)a1;
- (MTLFunctionReflection * _Nullable)reflectionForFunctionWithName: (NSString * _Nonnull)a0;
@end

@protocol MTLDynamicLibrary <NSObject>

@property(nullable, copy, atomic) NSString* label;
@property(readonly) id<MTLDevice> device;
@property(readonly) NSString* installName;

- (BOOL)serializeToURL: (NSURL*)url error: (NSError**)error;

@end

METAL_DECLARATIONS_END

#endif // _METAL_MTLLIBRARY_H_
