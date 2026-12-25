// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#ifndef _METAL_MTLVALIDATION_H_
#define _METAL_MTLVALIDATION_H_

// MTLValidationEnabled() is exported by Metal without a declaration in its public headers. The signature and results come from
// black-box observation of macOS 15.8.4 on arm64 and on x86_64 (Rosetta), which agree; see the
// implementation for details.

#import <Foundation/Foundation.h>
#import <Metal/MTLDefines.h>

MTL_EXTERN MTL_EXPORT BOOL MTLValidationEnabled(void);

#endif // _METAL_MTLVALIDATION_H_
