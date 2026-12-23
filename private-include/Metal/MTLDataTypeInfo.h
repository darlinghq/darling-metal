// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#ifndef _METAL_MTLDATATYPEINFO_H_
#define _METAL_MTLDATATYPEINFO_H_

// MTLDataTypeString() and MTLDataTypeGetAlignment() are exported by Metal without a declaration in its public headers. The signature and results come from
// black-box observation of macOS 15.8.4 on arm64 and on x86_64 (Rosetta), which agree; see the
// implementation for details.

#import <Foundation/Foundation.h>
#import <Metal/MTLDefines.h>

MTL_EXTERN MTL_EXPORT NSString* MTLDataTypeString(NSUInteger dataType);
MTL_EXTERN MTL_EXPORT NSUInteger MTLDataTypeGetAlignment(NSUInteger dataType);

#endif // _METAL_MTLDATATYPEINFO_H_
