// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#ifndef _METALKIT_MTKMODEL_H_
#define _METALKIT_MTKMODEL_H_

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <MetalKit/MTKDefines.h>
#import <ModelIO/ModelIO.h>

typedef NSString* MTKModelError NS_STRING_ENUM;

MTK_EXTERN MTKModelError __nonnull const MTKModelErrorDomain;
MTK_EXTERN MTKModelError __nonnull const MTKModelErrorKey;

@class MTKMesh;

MTK_EXPORT
@interface MTKMeshBufferAllocator : NSObject <MDLMeshBufferAllocator>

- (nonnull instancetype)init NS_UNAVAILABLE;
- (nonnull instancetype)initWithDevice: (nonnull id<MTLDevice>)device;

@property (nonatomic, readonly, nonnull) id<MTLDevice> device;

@end

// A Metal buffer holding the vertex or index data of a mesh.
MTK_EXPORT
@interface MTKMeshBuffer : NSObject <MDLMeshBuffer, MDLNamed>

- (nonnull instancetype)init NS_UNAVAILABLE;

@property (nonatomic, readonly) NSUInteger length;
@property (nonatomic, readonly, nonnull) MTKMeshBufferAllocator* allocator;
@property (nonatomic, readonly, nullable) id<MDLMeshBufferZone> zone;
@property (nonatomic, readonly, nonnull) id<MTLBuffer> buffer;
@property (nonatomic, readonly) NSUInteger offset;
@property (nonatomic, readonly) MDLMeshBufferType type;
@property (nonatomic, copy, nonnull) NSString* name;

@end

// The index data and primitive type of one draw of a mesh.
MTK_EXPORT
@interface MTKSubmesh : NSObject

- (nonnull instancetype)init NS_UNAVAILABLE;

@property (nonatomic, readonly) MTLPrimitiveType primitiveType;
@property (nonatomic, readonly) MTLIndexType indexType;
@property (nonatomic, readonly, nonnull) MTKMeshBuffer* indexBuffer;
@property (nonatomic, readonly) NSUInteger indexCount;
#if __OBJC2__
@property (nonatomic, readonly, weak, nullable) MTKMesh* mesh;
#else
@property (nonatomic, readonly, assign, nullable) MTKMesh* mesh;
#endif
@property (nonatomic, copy, nonnull) NSString* name;

@end

MTK_EXPORT
@interface MTKMesh : NSObject

- (nonnull instancetype)init NS_UNAVAILABLE;

@property (nonatomic, readonly, nonnull) NSArray<MTKMeshBuffer*>* vertexBuffers;
@property (nonatomic, readonly, nonnull) MDLVertexDescriptor* vertexDescriptor;
@property (nonatomic, readonly, nonnull) NSArray<MTKSubmesh*>* submeshes;
@property (nonatomic, readonly) NSUInteger vertexCount;
@property (nonatomic, copy, nonnull) NSString* name;

- (nullable instancetype)initWithMesh: (nonnull MDLMesh*)mesh
                              device: (nonnull id<MTLDevice>)device
                               error: (NSError* __nullable * __nullable)error;

+ (nullable NSArray<MTKMesh*>*)newMeshesFromAsset: (nonnull MDLAsset*)asset
                                          device: (nonnull id<MTLDevice>)device
                                    sourceMeshes: (NSArray<MDLMesh*>* __nullable * __nullable)sourceMeshes
                                           error: (NSError* __nullable * __nullable)error;

@end

MTK_EXTERN MDLVertexDescriptor* __nonnull MTKModelIOVertexDescriptorFromMetal(MTLVertexDescriptor* __nonnull metalDescriptor);
MTK_EXTERN MDLVertexDescriptor* __nonnull MTKModelIOVertexDescriptorFromMetalWithError(MTLVertexDescriptor* __nonnull metalDescriptor, NSError* __nullable * __nullable error);
MTK_EXTERN MTLVertexDescriptor* __nullable MTKMetalVertexDescriptorFromModelIO(MDLVertexDescriptor* __nonnull modelIODescriptor);
MTK_EXTERN MTLVertexDescriptor* __nullable MTKMetalVertexDescriptorFromModelIOWithError(MDLVertexDescriptor* __nonnull modelIODescriptor, NSError* __nullable * __nullable error);
MTK_EXTERN MDLVertexFormat MTKModelIOVertexFormatFromMetal(MTLVertexFormat vertexFormat);
MTK_EXTERN MTLVertexFormat MTKMetalVertexFormatFromModelIO(MDLVertexFormat vertexFormat);

#endif // _METALKIT_MTKMODEL_H_
