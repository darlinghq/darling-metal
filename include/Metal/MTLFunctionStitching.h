// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#ifndef _METAL_MTLFUNCTIONSTITCHING_H_
#define _METAL_MTLFUNCTIONSTITCHING_H_

#import <Foundation/Foundation.h>

#import <Metal/MTLDefines.h>

@protocol MTLFunction;
@protocol MTLBinaryArchive;

/* Descriptions of functions made by connecting stitchable functions in a graph. The objects are complete as values;
 * no compiler here combines functions, so -[MTLDevice newLibraryWithStitchedDescriptor:error:] always fails. */

METAL_DECLARATIONS_BEGIN

@protocol MTLFunctionStitchingAttribute <NSObject>
@end

MTL_EXPORT
@interface MTLFunctionStitchingAttributeAlwaysInline : NSObject <MTLFunctionStitchingAttribute>
@end

@protocol MTLFunctionStitchingNode <NSObject, NSCopying>
@end

/* An argument of the stitched function. */
MTL_EXPORT
@interface MTLFunctionStitchingInputNode : NSObject <MTLFunctionStitchingNode>

@property(readwrite, nonatomic) NSUInteger argumentIndex;

- (instancetype)initWithArgumentIndex: (NSUInteger)argument;

@end

/* A call of a stitchable function. */
MTL_EXPORT
@interface MTLFunctionStitchingFunctionNode : NSObject <MTLFunctionStitchingNode>

@property(readwrite, copy, nonatomic) NSString* name;
@property(readwrite, copy, nonatomic) NSArray<id<MTLFunctionStitchingNode>>* arguments;
/* Nodes that have to run before this one. */
@property(readwrite, copy, nonatomic) NSArray<MTLFunctionStitchingFunctionNode*>* controlDependencies;

- (instancetype)initWithName: (NSString*)name
                   arguments: (NSArray<id<MTLFunctionStitchingNode>>*)arguments
         controlDependencies: (NSArray<MTLFunctionStitchingFunctionNode*>*)controlDependencies;

@end

MTL_EXPORT
@interface MTLFunctionStitchingGraph : NSObject <NSCopying>

@property(readwrite, copy, nonatomic) NSString* functionName;
@property(readwrite, copy, nonatomic) NSArray<MTLFunctionStitchingFunctionNode*>* nodes;
/* Its result is the result of the stitched function; nil for a function that returns nothing. */
@property(readwrite, copy, nonatomic, nullable) MTLFunctionStitchingFunctionNode* outputNode;
@property(readwrite, copy, nonatomic) NSArray<id<MTLFunctionStitchingAttribute>>* attributes;

- (instancetype)initWithFunctionName: (NSString*)functionName
                               nodes: (NSArray<MTLFunctionStitchingFunctionNode*>*)nodes
                          outputNode: (nullable MTLFunctionStitchingFunctionNode*)outputNode
                          attributes: (NSArray<id<MTLFunctionStitchingAttribute>>*)attributes;

@end

typedef NS_OPTIONS(NSUInteger, MTLStitchedLibraryOptions) {
	MTLStitchedLibraryOptionNone = 0,
	MTLStitchedLibraryOptionFailOnBinaryArchiveMiss = 1 << 0,
	MTLStitchedLibraryOptionStoreLibraryInMetalPipelinesScript = 1 << 1,
};

MTL_EXPORT
@interface MTLStitchedLibraryDescriptor : NSObject <NSCopying>

@property(readwrite, copy, nonatomic) NSArray<MTLFunctionStitchingGraph*>* functionGraphs;
/* The stitchable functions that the nodes of the graphs name. */
@property(readwrite, copy, nonatomic) NSArray<id<MTLFunction>>* functions;
@property(readwrite, copy, nonatomic) NSArray<id<MTLBinaryArchive>>* binaryArchives;
@property(readwrite, nonatomic) MTLStitchedLibraryOptions options;

@end

METAL_DECLARATIONS_END

#endif // _METAL_MTLFUNCTIONSTITCHING_H_
