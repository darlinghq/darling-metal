// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#pragma once

#include <indium/command-buffer.private.hpp>

using IndiumCommandBufferError = Indium::PrivateCommandBuffer::Error;
using IndiumCommandBufferErrorCode = IndiumCommandBufferError::Code;

inline std::optional<IndiumCommandBufferError> MTLGetIndiumCommandBufferError(
	const std::shared_ptr<Indium::CommandBuffer>& buffer)
{
	auto nativeBuffer = std::dynamic_pointer_cast<Indium::PrivateCommandBuffer>(buffer);
	return nativeBuffer ? nativeBuffer->error() : std::nullopt;
}

inline bool MTLCommandBufferSubmittedWork(const std::optional<IndiumCommandBufferError>& error)
{
	// Export follows queue submission. The command buffer may have written buffers,
	// textures and IOSurfaces even though publishing its release synchronization failed.
	return !error || error->code == IndiumCommandBufferErrorCode::ExportPeerSignal;
}
