; SPDX-FileCopyrightText: 2022 Ella Stanforth
; SPDX-FileCopyrightText: 2022 Darling developers
; SPDX-FileCopyrightText: 2015 Warren Moore
; SPDX-FileCopyrightText: 2026 Darling Developers
; SPDX-License-Identifier: ISC AND MIT

; ModuleID = '/home/cristi/.local/share/agent-tmp/metal-gaps/shaders/air_texturing/vertex_project.air'
source_filename = "vertex_project"
target datalayout = "e-p:64:64:64-i1:8:8-i8:8:8-i16:16:16-i32:32:32-i64:64:64-f32:32:32-f64:64:64-v16:16:16-v24:32:32-v32:32:32-v48:64:64-v64:64:64-v96:128:128-v128:128:128-v192:256:256-v256:256:256-v512:512:512-v1024:1024:1024-n8:16:32"
target triple = "air64-apple-macosx10.15.0"

%struct.ProjectedVertex.packed = type <{ <4 x float>, <3 x float>, <3 x float>, <2 x float> }>
%struct.Vertex = type { [4 x float], [4 x float], [2 x float] }
%struct.Uniforms = type { %"struct.metal::matrix", %"struct.metal::matrix", %"struct.metal::matrix.0" }
%"struct.metal::matrix" = type { [4 x <4 x float>] }
%"struct.metal::matrix.0" = type { [3 x <3 x float>] }

; Function Attrs: norecurse nounwind memory(read)
define %struct.ProjectedVertex.packed @vertex_project(ptr addrspace(1) noalias readonly captures(none) %0, ptr addrspace(2) noalias readonly captures(none) dereferenceable(176) %1, i32 %2) local_unnamed_addr #0 {
  %4 = zext i32 %2 to i64
  %5 = getelementptr inbounds %struct.Vertex, ptr addrspace(1) %0, i64 %4, i32 0, i64 0
  %6 = load float, ptr addrspace(1) %5, align 4
  %7 = getelementptr inbounds %struct.Vertex, ptr addrspace(1) %0, i64 %4, i32 0, i64 1
  %8 = load float, ptr addrspace(1) %7, align 4
  %9 = getelementptr inbounds %struct.Vertex, ptr addrspace(1) %0, i64 %4, i32 0, i64 2
  %10 = load float, ptr addrspace(1) %9, align 4
  %11 = getelementptr inbounds %struct.Vertex, ptr addrspace(1) %0, i64 %4, i32 0, i64 3
  %12 = load float, ptr addrspace(1) %11, align 4
  %13 = getelementptr inbounds %struct.Vertex, ptr addrspace(1) %0, i64 %4, i32 1, i64 0
  %14 = load float, ptr addrspace(1) %13, align 4
  %15 = getelementptr inbounds %struct.Vertex, ptr addrspace(1) %0, i64 %4, i32 1, i64 1
  %16 = load float, ptr addrspace(1) %15, align 4
  %17 = getelementptr inbounds %struct.Vertex, ptr addrspace(1) %0, i64 %4, i32 1, i64 2
  %18 = load float, ptr addrspace(1) %17, align 4
  %19 = getelementptr inbounds %struct.Uniforms, ptr addrspace(2) %1, i64 0, i32 0, i32 0, i64 0
  %20 = load <4 x float>, ptr addrspace(2) %19, align 16, !tbaa !20
  %21 = insertelement <4 x float> undef, float %6, i32 0
  %22 = shufflevector <4 x float> %21, <4 x float> undef, <4 x i32> zeroinitializer
  %23 = fmul fast <4 x float> %20, %22
  %24 = getelementptr inbounds %struct.Uniforms, ptr addrspace(2) %1, i64 0, i32 0, i32 0, i64 1
  %25 = load <4 x float>, ptr addrspace(2) %24, align 16, !tbaa !20
  %26 = insertelement <4 x float> undef, float %8, i32 0
  %27 = shufflevector <4 x float> %26, <4 x float> undef, <4 x i32> zeroinitializer
  %28 = fmul fast <4 x float> %25, %27
  %29 = fadd fast <4 x float> %28, %23
  %30 = getelementptr inbounds %struct.Uniforms, ptr addrspace(2) %1, i64 0, i32 0, i32 0, i64 2
  %31 = load <4 x float>, ptr addrspace(2) %30, align 16, !tbaa !20
  %32 = insertelement <4 x float> undef, float %10, i32 0
  %33 = shufflevector <4 x float> %32, <4 x float> undef, <4 x i32> zeroinitializer
  %34 = fmul fast <4 x float> %31, %33
  %35 = fadd fast <4 x float> %29, %34
  %36 = getelementptr inbounds %struct.Uniforms, ptr addrspace(2) %1, i64 0, i32 0, i32 0, i64 3
  %37 = load <4 x float>, ptr addrspace(2) %36, align 16, !tbaa !20
  %38 = insertelement <4 x float> undef, float %12, i32 0
  %39 = shufflevector <4 x float> %38, <4 x float> undef, <4 x i32> zeroinitializer
  %40 = fmul fast <4 x float> %37, %39
  %41 = fadd fast <4 x float> %35, %40
  %42 = getelementptr inbounds %struct.Uniforms, ptr addrspace(2) %1, i64 0, i32 1, i32 0, i64 0
  %43 = load <4 x float>, ptr addrspace(2) %42, align 16, !tbaa !20
  %44 = fmul fast <4 x float> %43, %22
  %45 = getelementptr inbounds %struct.Uniforms, ptr addrspace(2) %1, i64 0, i32 1, i32 0, i64 1
  %46 = load <4 x float>, ptr addrspace(2) %45, align 16, !tbaa !20
  %47 = fmul fast <4 x float> %46, %27
  %48 = fadd fast <4 x float> %47, %44
  %49 = getelementptr inbounds %struct.Uniforms, ptr addrspace(2) %1, i64 0, i32 1, i32 0, i64 2
  %50 = load <4 x float>, ptr addrspace(2) %49, align 16, !tbaa !20
  %51 = fmul fast <4 x float> %50, %33
  %52 = fadd fast <4 x float> %48, %51
  %53 = getelementptr inbounds %struct.Uniforms, ptr addrspace(2) %1, i64 0, i32 1, i32 0, i64 3
  %54 = load <4 x float>, ptr addrspace(2) %53, align 16, !tbaa !20
  %55 = fmul fast <4 x float> %54, %39
  %56 = fadd fast <4 x float> %52, %55
  %57 = shufflevector <4 x float> %56, <4 x float> undef, <3 x i32> <i32 0, i32 1, i32 2>
  %58 = fsub fast <3 x float> splat (float -0.000000e+00), %57
  %59 = getelementptr inbounds %struct.Uniforms, ptr addrspace(2) %1, i64 0, i32 2
  %60 = bitcast ptr addrspace(2) %59 to ptr addrspace(2)
  %61 = load <4 x float>, ptr addrspace(2) %60, align 16
  %62 = shufflevector <4 x float> %61, <4 x float> undef, <3 x i32> <i32 0, i32 1, i32 2>
  %63 = insertelement <3 x float> undef, float %14, i32 0
  %64 = shufflevector <3 x float> %63, <3 x float> undef, <3 x i32> zeroinitializer
  %65 = fmul fast <3 x float> %62, %64
  %66 = getelementptr inbounds %struct.Uniforms, ptr addrspace(2) %1, i64 0, i32 2, i32 0, i64 1
  %67 = bitcast ptr addrspace(2) %66 to ptr addrspace(2)
  %68 = load <4 x float>, ptr addrspace(2) %67, align 16
  %69 = shufflevector <4 x float> %68, <4 x float> undef, <3 x i32> <i32 0, i32 1, i32 2>
  %70 = insertelement <3 x float> undef, float %16, i32 0
  %71 = shufflevector <3 x float> %70, <3 x float> undef, <3 x i32> zeroinitializer
  %72 = fmul fast <3 x float> %69, %71
  %73 = fadd fast <3 x float> %72, %65
  %74 = getelementptr inbounds %struct.Uniforms, ptr addrspace(2) %1, i64 0, i32 2, i32 0, i64 2
  %75 = bitcast ptr addrspace(2) %74 to ptr addrspace(2)
  %76 = load <4 x float>, ptr addrspace(2) %75, align 16
  %77 = shufflevector <4 x float> %76, <4 x float> undef, <3 x i32> <i32 0, i32 1, i32 2>
  %78 = insertelement <3 x float> undef, float %18, i32 0
  %79 = shufflevector <3 x float> %78, <3 x float> undef, <3 x i32> zeroinitializer
  %80 = fmul fast <3 x float> %77, %79
  %81 = fadd fast <3 x float> %73, %80
  %82 = getelementptr inbounds %struct.Vertex, ptr addrspace(1) %0, i64 %4, i32 2, i64 0
  %83 = load float, ptr addrspace(1) %82, align 4
  %84 = insertelement <2 x float> undef, float %83, i32 0
  %85 = getelementptr inbounds %struct.Vertex, ptr addrspace(1) %0, i64 %4, i32 2, i64 1
  %86 = load float, ptr addrspace(1) %85, align 4
  %87 = insertelement <2 x float> %84, float %86, i32 1
  %88 = insertvalue %struct.ProjectedVertex.packed undef, <4 x float> %41, 0
  %89 = insertvalue %struct.ProjectedVertex.packed %88, <3 x float> %58, 1
  %90 = insertvalue %struct.ProjectedVertex.packed %89, <3 x float> %81, 2
  %91 = insertvalue %struct.ProjectedVertex.packed %90, <2 x float> %87, 3
  ret %struct.ProjectedVertex.packed %91
}

attributes #0 = { norecurse nounwind memory(read) "correctly-rounded-divide-sqrt-fp-math"="false" "disable-tail-calls"="false" "frame-pointer"="all" "less-precise-fpmad"="false" "no-infs-fp-math"="true" "no-jump-tables"="false" "no-nans-fp-math"="true" "no-signed-zeros-fp-math"="true" "no-trapping-math"="true" "stack-protector-buffer-size"="8" "unsafe-fp-math"="true" "use-soft-float"="false" }

!llvm.module.flags = !{!0, !1}
!llvm.ident = !{!2}
!air.version = !{!3}
!air.language_version = !{!4}
!air.compile_options = !{!5, !6, !7}
!air.vertex = !{!8}

!0 = !{i32 2, !"SDK Version", [3 x i32] [i32 10, i32 15, i32 6]}
!1 = !{i32 1, !"wchar_size", i32 4}
!2 = !{!"Apple LLVM version 902.14 (metalfe-902.14.12)"}
!3 = !{i32 2, i32 2, i32 0}
!4 = !{!"Metal", i32 2, i32 2, i32 0}
!5 = !{!"air.compile.denorms_disable"}
!6 = !{!"air.compile.fast_math_enable"}
!7 = !{!"air.compile.framebuffer_fetch_disable"}
!8 = !{ptr @vertex_project, !9, !14}
!9 = !{!10, !11, !12, !13}
!10 = !{!"air.position", !"air.arg_type_name", !"float4", !"air.arg_name", !"position"}
!11 = !{!"air.vertex_output", !"generated(11eyePositionDv3_f)", !"air.arg_type_name", !"float3", !"air.arg_name", !"eyePosition"}
!12 = !{!"air.vertex_output", !"generated(6normalDv3_f)", !"air.arg_type_name", !"float3", !"air.arg_name", !"normal"}
!13 = !{!"air.vertex_output", !"generated(9texCoordsDv2_f)", !"air.arg_type_name", !"float2", !"air.arg_name", !"texCoords"}
!14 = !{!15, !17, !19}
!15 = !{i32 0, !"air.buffer", !"air.location_index", i32 0, i32 1, !"air.read", !"air.struct_type_info", !16, !"air.arg_type_size", i32 40, !"air.arg_type_align_size", i32 4, !"air.arg_type_name", !"Vertex", !"air.arg_name", !"vertices"}
!16 = !{i32 0, i32 16, i32 0, !"packed_float4", !"position", i32 16, i32 16, i32 0, !"packed_float4", !"normal", i32 32, i32 8, i32 0, !"packed_float2", !"texCoords"}
!17 = !{i32 1, !"air.buffer", !"air.buffer_size", i32 176, !"air.location_index", i32 1, i32 1, !"air.read", !"air.struct_type_info", !18, !"air.arg_type_size", i32 176, !"air.arg_type_align_size", i32 16, !"air.arg_type_name", !"Uniforms", !"air.arg_name", !"uniforms"}
!18 = !{i32 0, i32 64, i32 0, !"float4x4", !"modelViewProjectionMatrix", i32 64, i32 64, i32 0, !"float4x4", !"modelViewMatrix", i32 128, i32 48, i32 0, !"float3x3", !"normalMatrix"}
!19 = !{i32 2, !"air.vertex_id", !"air.arg_type_name", !"uint", !"air.arg_name", !"vid"}
!20 = !{!21, !21, i64 0}
!21 = !{!"omnipotent char", !22, i64 0}
!22 = !{!"Simple C++ TBAA"}
