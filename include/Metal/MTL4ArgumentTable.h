// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#ifndef _METAL_MTL4ARGUMENTTABLE_H_
#define _METAL_MTL4ARGUMENTTABLE_H_

#import <Foundation/Foundation.h>

#import <Metal/MTLDefines.h>

METAL_DECLARATIONS_BEGIN

// Only the descriptor is declared: Metal 4 argument tables are not implemented.
MTL_EXPORT
@interface MTL4ArgumentTableDescriptor : NSObject <NSCopying>

@property(nonatomic) NSUInteger maxBufferBindCount;
@property(nonatomic) NSUInteger maxTextureBindCount;
@property(nonatomic) NSUInteger maxSamplerStateBindCount;
@property(nonatomic) BOOL initializeBindings;
@property(nonatomic) BOOL supportAttributeStrides;
@property(nullable, nonatomic, copy) NSString* label;

@end

METAL_DECLARATIONS_END

#endif // _METAL_MTL4ARGUMENTTABLE_H_
