// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLValidation.h>
#include <stdlib.h>

// QUIRK: MTLValidationEnabled() is exported by Metal but not declared in any public header. The signature and
// results come from black-box observation of macOS 15.8.4 (24H322) on an Apple M1, natively (arm64) and
// under Rosetta (x86_64), with identical results. Evidence tier 2 (reproducible observation).
// Test: test/guest/validation_enabled.m.
//
// MTLValidationEnabled() was observed to return NO with MTL_DEBUG_LAYER unset or "0", and YES with
// "1"; that variable is how Apple documents turning on Metal API validation outside Xcode.
BOOL MTLValidationEnabled(void)
{
	const char* value = getenv("MTL_DEBUG_LAYER");
	return value != NULL && strtol(value, NULL, 10) != 0;
}
