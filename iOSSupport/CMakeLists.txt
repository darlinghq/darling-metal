# SPDX-FileCopyrightText: 2026 Lubos Dolezel
# SPDX-License-Identifier: MPL-2.0

project(MetalKit_iOSSupport)

# The Mac Catalyst MetalKit, where MTKView is a UIView.  Catalyst binaries load it from /System/iOSSupport.
darling_iossupport_twin(MetalKit
	DEPENDENCIES
		system
		objc
		Foundation
		AppKit
		Metal
		ModelIO
		QuartzCore
		CoreGraphics
		ImageIO
)
target_compile_definitions(MetalKit_iOSSupport PRIVATE DARLING_IOSSUPPORT=1)
