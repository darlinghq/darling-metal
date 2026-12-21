// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#ifndef _METAL_MTLSTAGEINPUTOUTPUTDESCRIPTOR_H_
#define _METAL_MTLSTAGEINPUTOUTPUTDESCRIPTOR_H_

#import <Foundation/Foundation.h>

#import <Metal/MTLAccelerationStructureGeometryDescriptor.h>
#import <Metal/MTLDefines.h>
#import <Metal/MTLRenderCommandEncoder.h>

METAL_DECLARATIONS_BEGIN

typedef NS_ENUM(NSUInteger, MTLStepFunction) {
	MTLStepFunctionConstant = 0,
	MTLStepFunctionPerVertex = 1,
	MTLStepFunctionPerInstance = 2,
	MTLStepFunctionPerPatch = 3,
	MTLStepFunctionPerPatchControlPoint = 4,
	MTLStepFunctionThreadPositionInGridX = 5,
	MTLStepFunctionThreadPositionInGridY = 6,
	MTLStepFunctionThreadPositionInGridXIndexed = 7,
	MTLStepFunctionThreadPositionInGridYIndexed = 8,
};

MTL_EXPORT
@interface MTLBufferLayoutDescriptor : NSObject <NSCopying>

@property(nonatomic) NSUInteger stride;
@property(nonatomic) MTLStepFunction stepFunction;
@property(nonatomic) NSUInteger stepRate;

@end

MTL_EXPORT
@interface MTLBufferLayoutDescriptorArray : NSObject

- (MTLBufferLayoutDescriptor*)objectAtIndexedSubscript: (NSUInteger)index;
- (void)setObject: (MTLBufferLayoutDescriptor*)bufferDesc atIndexedSubscript: (NSUInteger)index;

@end

MTL_EXPORT
@interface MTLAttributeDescriptor : NSObject <NSCopying>

@property(nonatomic) MTLAttributeFormat format;
@property(nonatomic) NSUInteger offset;
@property(nonatomic) NSUInteger bufferIndex;

@end

MTL_EXPORT
@interface MTLAttributeDescriptorArray : NSObject

- (MTLAttributeDescriptor*)objectAtIndexedSubscript: (NSUInteger)index;
- (void)setObject: (MTLAttributeDescriptor*)attributeDesc atIndexedSubscript: (NSUInteger)index;

@end

MTL_EXPORT
@interface MTLStageInputOutputDescriptor : NSObject <NSCopying>

+ (MTLStageInputOutputDescriptor*)stageInputOutputDescriptor;

@property(readonly) MTLBufferLayoutDescriptorArray* layouts;
@property(readonly) MTLAttributeDescriptorArray* attributes;
@property(nonatomic) MTLIndexType indexType;
@property(nonatomic) NSUInteger indexBufferIndex;

- (void)reset;

@end

METAL_DECLARATIONS_END

#endif // _METAL_MTLSTAGEINPUTOUTPUTDESCRIPTOR_H_
