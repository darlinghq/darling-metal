#!/bin/bash
# SPDX-FileCopyrightText: 2026 Lubos Dolezel
# SPDX-License-Identifier: MPL-2.0

# Cross-compiles the guest tests against the headers of a Metal worktree.
# usage: build.sh <metal worktree> <outdir>
set -eu
W=$1; O=$2; mkdir -p "$O"
for t in compile_options library_file dynamic_libraries resource_api fill_mode_depth_clip tessellation mesh_shader indirect_draw_dispatch pixel_format_views a8unorm_write nonuniform_dispatch command_buffer_status command_buffer_handler_pool command_queue_descriptor command_buffer_encoder_info_key command_encoder_debug_groups device_queries device_feature_queries device_capability_queries vertex_attributes function_constants vector_function_constants stub_signatures sampler_defaults render_pass_defaults msl_math_builtin_edges stencil_descriptor stage_input_output_descriptor render_encoder_store_actions pipeline_sample_count compressed_texture_usage drawable_present_handler present_drawable_lifetime heaps buffer_zero events_fences visibility_results texture_uploads hazard_tracking command_buffer_submission parallel_render_encoder buffer_no_copy air_coverage air_coverage_2 air_coverage_3 air_coverage_4 pipeline_cache translation_cache current_allocated_size buffer_allocated_size diagnostics_settings counters iosurface_seed iosurface_row_stride iosurface_pixel_formats iosurface_gpu_write iosurface_shared_gpu_write iosurface_render_resolve sample_offset stage_interface_names pipeline_bindings binary_archive required_threads threadgroup_arguments residency_sets function_descriptor texture_view_parent source_function_constants framebuffer_fetch mslc_unity_constructs render_pipeline_vertex_descriptor function_arguments device_registry_entry registry_device_lookup texture_failure_log texture_size_limits msl_embedded_sampler_compare texture_flags depth_texture_get_bytes mtl_sim_implementation texture_level_write srgb_shader_write library_errors encoder_hint_methods device_optional_queries argument_encoder indirect_command_buffer dynamic_vertex_stride resolve_counters visible_function_tables readwrite_texture texture_buffer_source texture_sampler_arrays mtl4_argument_table_descriptor mtl4_render_pass_descriptor function_stitching texture_creation_busy_queue validation_enabled shader_cache_path data_type_info pixel_format_info descriptor_api blit_texture_copies msl_pixel_sampler device_certification msl_struct_opaque_members log_state_descriptor normalized_packing imageblock_slices imageblock_api tile_functions integer_saturation64 metal_private_fail_loud; do
	~/darling-skills/darling-guest-testing/scripts/guest-cc.sh -o "$O/$t" "$(dirname "$0")/$t.m" \
		-I "$W/include" -fno-objc-arc -framework Foundation -framework Metal -framework CoreVideo -framework IOSurface -framework IOKit -Wno-deprecated-declarations -Wno-nullability-completeness
done
cp "$(dirname "$0")/dynlib-main.metallib" "$(dirname "$0")/dynlib-lib.metallib" "$O/"
cp "$(dirname "$0")/dynlib-lib.metallib" "$O/dynlib.metallib"
cp "$(dirname "$0")/mesh.metallib" "$(dirname "$0")/stitch.metallib" "$O/"

~/darling-skills/darling-guest-testing/scripts/guest-cc.sh -o "$O/pixel_features" "$(dirname "$0")/pixel_features.mm" \
	-I "$W/include" -fno-objc-arc -framework Foundation -framework Metal -Wno-deprecated-declarations -Wno-nullability-completeness

~/darling-skills/darling-guest-testing/scripts/guest-cc.sh -o "$O/texture_atomics" "$(dirname "$0")/texture_atomics.m" \
	-I "$W/include" -fno-objc-arc -framework Foundation -framework Metal -Wno-deprecated-declarations -Wno-nullability-completeness
cp "$W/deps/indium/test/texture-atomics/texture-atomics-3.2.metallib" "$O/"

~/darling-skills/darling-guest-testing/scripts/guest-cc.sh -o "$O/command_buffer_gpu_timing" "$(dirname "$0")/command_buffer_gpu_timing.m" \
	-I "$W/include" -fno-objc-arc -framework Foundation -framework Metal -framework QuartzCore -Wno-nullability-completeness

for t in old_api_declarations encoder_compatibility capture_api; do
	~/darling-skills/darling-guest-testing/scripts/guest-cc.sh -o "$O/$t" "$(dirname "$0")/$t.m" \
		-I "$W/include" -fno-objc-arc -framework Foundation -framework Metal -Wno-deprecated-declarations -Wno-nullability-completeness
done

xxd -i -n old_api_stage_region_metallib "$W/deps/indium/test/stage-in-region/stage-in-region.metallib" "$O/old_api_stage_region_metallib.h"
xxd -i -n old_api_argbuf_metallib "$W/deps/indium/test/reflection-types/argbuf.metallib" "$O/old_api_argbuf_metallib.h"
for t in compute_stage_region argument_buffer_reflection_air; do
	~/darling-skills/darling-guest-testing/scripts/guest-cc.sh -o "$O/$t" "$(dirname "$0")/$t.m" \
		-I "$W/include" -I "$O" -fno-objc-arc -framework Foundation -framework Metal -Wno-deprecated-declarations -Wno-nullability-completeness
done

# 32-bit programs get the descriptor classes but no device
for arch in i386 x86_64; do
	~/darling-skills/darling-guest-testing/scripts/guest-cc.sh -a $arch -o "$O/i386_surface_$arch" "$(dirname "$0")/i386_surface.m" \
		-I "$W/include" -fno-objc-arc -framework Foundation -framework Metal -lobjc -Wno-deprecated-declarations -Wno-nullability-completeness
done

# need MetalPerformanceShaders
for t in mps_image_histogram mps_image_scale mps_matrix_multiply mps_image_gaussian_blur mps_ndarray mps_image_add mps_image_tent mps_image_area_max mps_image_gaussian_pyramid mps_image_guided_filter mps_core mps_measured mps_cpu_raytracing_classes; do
	~/darling-skills/darling-guest-testing/scripts/guest-cc.sh -o "$O/$t" "$(dirname "$0")/$t.m" \
		-I "$W/include" -fno-objc-arc -framework Foundation -framework Metal -framework MetalPerformanceShaders -Wno-deprecated-declarations -Wno-nullability-completeness
done

for t in mps_filters mps_filters_surface mps_ndarray_kernel_surface mps_ndarray_kernels; do
	~/darling-skills/darling-guest-testing/scripts/guest-cc.sh -o "$O/$t" "$(dirname "$0")/$t.m" \
		-I "$W/include" -fno-objc-arc -framework Foundation -framework Metal -framework MetalPerformanceShaders -Wno-deprecated-declarations -Wno-nullability-completeness
done

~/darling-skills/darling-guest-testing/scripts/guest-cc.sh -o "$O/mps_matrix_kernels" "$(dirname "$0")/mps_matrix_kernels.m" \
	-I "$W/include" -fno-objc-arc -framework Foundation -framework Metal -framework MetalPerformanceShaders -Wno-deprecated-declarations -Wno-nullability-completeness

~/darling-skills/darling-guest-testing/scripts/guest-cc.sh -o "$O/mps_ray" "$(dirname "$0")/mps_ray.m" \
	-I "$W/include" -fblocks -fno-objc-arc -framework Foundation -framework Metal -framework MetalPerformanceShaders -Wno-deprecated-declarations -Wno-nullability-completeness

# need QuartzCore and MetalFX
for t in unsupported_api; do
	~/darling-skills/darling-guest-testing/scripts/guest-cc.sh -o "$O/$t" "$(dirname "$0")/$t.m" \
		-I "$W/include" -fno-objc-arc -framework Foundation -framework AppKit -framework Metal -framework QuartzCore -framework MetalFX -Wno-deprecated-declarations -Wno-nullability-completeness
done

# need a window system
for t in metal_layer_window metal_layer_framebuffer_only metal_layer_hidden_pacing; do
	~/darling-skills/darling-guest-testing/scripts/guest-cc.sh -o "$O/$t" "$(dirname "$0")/$t.m" \
		-I "$W/include" -fno-objc-arc -framework Foundation -framework AppKit -framework QuartzCore -framework Metal -Wno-deprecated-declarations -Wno-nullability-completeness
done

# need MetalKit and QuartzCore
for t in texture_loader_async texture_loader_cube metalkit_mesh_api metalkit_vertex_descriptor metalkit_mesh_buffers metalkit_vertex_formats texture_loader_private_storage texture_loader_mipmaps texture_loader_mdltexture metalkit_view_properties metalkit_view_attachments metalkit_view_resize metalkit_view_depth_readback metalkit_view_depth_storage metalkit_view_layer metalkit_view_pause; do
	~/darling-skills/darling-guest-testing/scripts/guest-cc.sh -o "$O/$t" "$(dirname "$0")/$t.m" \
		-I "$W/include" -fno-objc-arc -framework Foundation -framework AppKit -framework CoreGraphics -framework ImageIO -framework Metal -framework QuartzCore -framework MetalKit -framework ModelIO -framework MetalPerformanceShaders -Wno-deprecated-declarations -Wno-nullability-completeness
done

for t in mps_cnn1 mps_cnn1_api; do
	~/darling-skills/darling-guest-testing/scripts/guest-cc.sh -o "$O/$t" "$(dirname "$0")/$t.m" \
		-I "$W/include" -fno-objc-arc -framework Foundation -framework Metal -framework MetalPerformanceShaders -Wno-deprecated-declarations -Wno-nullability-completeness
done

for t in mps_rnn mps_rnn_api mps_cnn2 mps_cnn2_api; do
	~/darling-skills/darling-guest-testing/scripts/guest-cc.sh -o "$O/$t" "$(dirname "$0")/$t.m" \
		-I "$W/include" -fno-objc-arc -framework Foundation -framework Metal -framework MetalPerformanceShaders -Wno-deprecated-declarations -Wno-nullability-completeness
done

for t in mps_graph mps_graph_api; do
	~/darling-skills/darling-guest-testing/scripts/guest-cc.sh -o "$O/$t" "$(dirname "$0")/$t.m" \
		-I "$W/include" -fblocks -fno-objc-arc -framework Foundation -framework Metal -framework MetalPerformanceShaders -Wno-deprecated-declarations -Wno-nullability-completeness
done
