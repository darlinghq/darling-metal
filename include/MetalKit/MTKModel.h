// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#ifndef _METALKIT_MTKMODEL_H_
#define _METALKIT_MTKMODEL_H_

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <ModelIO/ModelIO.h>

@class MTKMesh;

MTL_EXPORT
@interface MTKMeshBufferAllocator : NSObject <MDLMeshBufferAllocator>

@property (nonatomic, readonly, nonnull) id<MTLDevice> device;

- (instancetype)initWithDevice: (id<MTLDevice>)device;

@end

// A Metal buffer holding the vertex or index data of a mesh.
MTL_EXPORT
@interface MTKMeshBuffer : NSObject <MDLMeshBuffer>

@property (nonatomic, readonly) NSUInteger length;
@property (nonatomic, readonly, nonnull) MTKMeshBufferAllocator* allocator;
@property (nonatomic, readonly, nonnull) id<MDLMeshBufferZone> zone;
@property (nonatomic, readonly, nonnull) id<MTLBuffer> buffer;
@property (nonatomic, readonly) NSUInteger offset;
@property (nonatomic, readonly) MDLMeshBufferType type;

@end

// The index data and primitive type of one draw of a mesh.
MTL_EXPORT
@interface MTKSubmesh : NSObject

@property (nonatomic, readonly) MTLPrimitiveType primitiveType;
@property (nonatomic, readonly) MTLIndexType indexType;
@property (nonatomic, readonly, nonnull) MTKMeshBuffer* indexBuffer;
@property (nonatomic, readonly) NSUInteger indexCount;
@property (nonatomic, readonly, assign, nullable) MTKMesh* mesh;
@property (nonatomic, copy, nonnull) NSString* name;

@end

MTL_EXPORT
@interface MTKMesh : NSObject

@property (nonatomic, readonly, nonnull) NSArray<MTKMeshBuffer*>* vertexBuffers;
@property (nonatomic, readonly, nonnull) MDLVertexDescriptor* vertexDescriptor;
@property (nonatomic, readonly, nonnull) NSArray<MTKSubmesh*>* submeshes;
@property (nonatomic, readonly) NSUInteger vertexCount;
@property (nonatomic, copy, nonnull) NSString* name;

- (instancetype)initWithMesh: (MDLMesh*)mesh
                      device: (id<MTLDevice>)device
                       error: (NSError**)error;

+ (NSArray<MTKMesh*>*)newMeshesFromAsset: (MDLAsset*)asset
                                  device: (id<MTLDevice>)device
                            sourceMeshes: (NSArray<MDLMesh*>**)sourceMeshes
                                   error: (NSError**)error NS_REFINED_FOR_SWIFT;

@end

MTL_EXPORT MTL_EXTERN NSString* const MTKModelErrorDomain;
MTL_EXPORT MTL_EXTERN NSString* const MTKModelErrorKey;

MTL_EXPORT MTL_EXTERN MDLVertexDescriptor* MTKModelIOVertexDescriptorFromMetal(MTLVertexDescriptor* metalDescriptor);
MTL_EXPORT MTL_EXTERN MDLVertexDescriptor* MTKModelIOVertexDescriptorFromMetalWithError(MTLVertexDescriptor* metalDescriptor, NSError** error) NS_REFINED_FOR_SWIFT;
MTL_EXPORT MTL_EXTERN MTLVertexDescriptor* MTKMetalVertexDescriptorFromModelIO(MDLVertexDescriptor* modelIODescriptor);
MTL_EXPORT MTL_EXTERN MTLVertexDescriptor* MTKMetalVertexDescriptorFromModelIOWithError(MDLVertexDescriptor* modelIODescriptor, NSError** error) NS_REFINED_FOR_SWIFT;

// Unknown formats map to the Invalid value of the target enum.
MTL_EXPORT MTL_EXTERN MDLVertexFormat MTKModelIOVertexFormatFromMetal(MTLVertexFormat vertexFormat);
MTL_EXPORT MTL_EXTERN MTLVertexFormat MTKMetalVertexFormatFromModelIO(MDLVertexFormat vertexFormat);

#endif // _METALKIT_MTKMODEL_H_
