// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#ifndef _METALKIT_MTKDEFINES_H_
#define _METALKIT_MTKDEFINES_H_

#define MTK_EXPORT __attribute__((visibility("default")))

#define MTK_INLINE static __inline__

#ifdef __cplusplus
	#define MTK_EXTERN extern "C" MTK_EXPORT
#else
	#define MTK_EXTERN extern MTK_EXPORT
#endif

#endif // _METALKIT_MTKDEFINES_H_
