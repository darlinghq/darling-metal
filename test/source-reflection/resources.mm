// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <Foundation/Foundation.h>
#import <Metal/MTLMSLReflection.h>
#include <cstdio>
#include <cstring>
int main() {
 NSAutoreleasePool* pool=[NSAutoreleasePool new];
 const char* bindings[]={
 "{\"kind\":\"Buffer\",\"metal_index\":2,\"descriptor\":{\"set\":1,\"binding\":0}}",
 "{\"kind\":\"Texture\",\"metal_index\":3,\"texture_access\":\"Sample\",\"descriptor\":{\"set\":1,\"binding\":1}}",
 "{\"kind\":\"Texture\",\"metal_index\":3,\"texture_access\":\"Write\",\"descriptor\":{\"set\":1,\"binding\":1}}",
 "{\"kind\":\"Sampler\",\"metal_index\":4,\"descriptor\":{\"set\":1,\"binding\":2}}",
 "{\"kind\":\"Texture\",\"metal_index\":3,\"texture_access\":\"Read\",\"descriptor\":{\"set\":1,\"binding\":1}}",
 "{\"kind\":\"Texture\",\"metal_index\":3,\"texture_access\":\"ReadWrite\",\"descriptor\":{\"set\":1,\"binding\":1}}"};
 int failures=0;
 for (int i=0;i<6;i++) {
  NSString* json=[NSString stringWithFormat:@"{\"reflection_version\":2,\"entry_points\":[{\"name\":\"f\",\"stage\":\"fragment\",\"bindings\":[%s]}]}",bindings[i]];
  Indium::LibraryReflection result; NSString* error=nil;
  bool ok=MTLReadMSLReflection([json UTF8String],strlen([json UTF8String]),result,error);
  bool match=ok && result.functions.at("f").bindings.size()==1 && result.functions.at("f").arguments.size()==1;
  if(match) { const auto& f=result.functions.at("f"); const auto& b=f.bindings[0]; const auto& a=f.arguments[0]; match=f.functionType==Indium::FunctionType::Fragment && b.index==(i==0?2:i==3?4:3) && b.internalIndex==(i==0?0:i==3?2:1) && b.type==(i==0?Indium::BindingType::Buffer:i==3?Indium::BindingType::Sampler:Indium::BindingType::Texture) && a.index==b.index && a.kind==(i==0?Indium::ArgumentKind::Buffer:i==3?Indium::ArgumentKind::Sampler:Indium::ArgumentKind::Texture) && a.name.empty() && a.typeName.empty(); }
  if(match && i==1) match=result.functions.at("f").bindings[0].textureAccessType==Indium::TextureAccessType::Sample;
  if(match && i==2) match=result.functions.at("f").bindings[0].textureAccessType==Indium::TextureAccessType::Write;
  if(match && i==4) match=result.functions.at("f").bindings[0].textureAccessType==Indium::TextureAccessType::Fetch;
  if(match && i==5) match=result.functions.at("f").bindings[0].textureAccessType==Indium::TextureAccessType::ReadWrite;
  printf("case%d %s%s%s\n",i,match?"PASS":"FAIL",error?": ":"",error?[error UTF8String]:"");
  failures+=!match;
 }
 const char* sampler="{\"s_address\":\"Repeat\",\"t_address\":\"ClampToEdge\",\"r_address\":\"ClampToZero\",\"mag_filter\":\"Linear\",\"min_filter\":\"Nearest\",\"mip_filter\":\"None\",\"normalized_coordinates\":true,\"compare_function\":\"Never\",\"anisotropy\":1,\"border_color\":\"TransparentBlack\",\"lod_min\":0,\"lod_max\":65504}";
 NSString* json=[NSString stringWithFormat:@"{\"reflection_version\":2,\"entry_points\":[{\"name\":\"f\",\"stage\":\"fragment\",\"bindings\":[{\"kind\":\"Sampler\",\"embedded_sampler\":0,\"descriptor\":{\"set\":1,\"binding\":2}}],\"embedded_samplers\":[%s]}]}",sampler];
 Indium::LibraryReflection result; NSString* error=nil;
 bool ok=MTLReadMSLReflection([json UTF8String],strlen([json UTF8String]),result,error);
 bool match=ok && result.functions.at("f").embeddedSamplers.size()==1 && result.functions.at("f").bindings[0].index==SIZE_MAX && result.functions.at("f").bindings[0].embeddedSamplerIndex==0 && result.functions.at("f").arguments.empty();
 if(match) { const auto& state=result.functions.at("f").embeddedSamplers[0]; match=state.widthAddressMode==Indium::EmbeddedSamplerDescriptor::AddressMode::Repeat && state.magnificationFilter==Indium::EmbeddedSamplerDescriptor::Filter::Linear && state.lodMax==65504 && state.lodMin==0 && state.heightAddressMode==Indium::EmbeddedSamplerDescriptor::AddressMode::ClampToEdge && state.depthAddressMode==Indium::EmbeddedSamplerDescriptor::AddressMode::ClampToZero && state.minificationFilter==Indium::EmbeddedSamplerDescriptor::Filter::Nearest && state.mipmapFilter==Indium::EmbeddedSamplerDescriptor::MipFilter::None && state.usesNormalizedCoordinates && state.compareFunction==Indium::EmbeddedSamplerDescriptor::CompareFunction::Never && state.anisotropyLevel==1 && state.borderColor==Indium::EmbeddedSamplerDescriptor::BorderColor::TransparentBlack && result.functions.at("f").bindings[0].type==Indium::BindingType::Sampler && result.functions.at("f").bindings[0].internalIndex==2; }
 printf("embedded %s%s%s\n",match?"PASS":"FAIL",error?": ":"",error?[error UTF8String]:""); failures+=!match;
 const char* from[]={"Sample", "embedded_sampler\":0", "Repeat", "normalized_coordinates\":true", "lod_max\":65504", "embedded_samplers", "anisotropy\":1", "lod_min\":0", "set\":1", "embedded_sampler\":0"};
 const char* to[]={"Unknown", "embedded_sampler\":1", "Unknown", "normalized_coordinates\":7", "lod_max\":null", "unused", "anisotropy\":true", "lod_min\":65505", "set\":0", "embedded_sampler\":0,\"metal_index\":2"};
 for(int i=0;i<10;i++) {
  NSString* invalid=i==0?[NSString stringWithFormat:@"{\"reflection_version\":2,\"entry_points\":[{\"name\":\"f\",\"stage\":\"fragment\",\"bindings\":[%s]}]}",bindings[1]]:json;
  invalid=[invalid stringByReplacingOccurrencesOfString:[NSString stringWithUTF8String:from[i]] withString:[NSString stringWithUTF8String:to[i]]];
  Indium::LibraryReflection rejected; error=nil;
  bool rejects=!MTLReadMSLReflection([invalid UTF8String],strlen([invalid UTF8String]),rejected,error) && error!=nil;
  printf("invalid%d %s\n",i,rejects?"PASS":"FAIL"); failures+=!rejects;
 }
 {
  const char* vertJson="{\"reflection_version\":2,\"entry_points\":[{\"name\":\"v\",\"stage\":\"vertex\",\"bindings\":["
   "{\"kind\":\"VertexInput\",\"metal_index\":0,\"location\":0,\"name\":\"pos\"},"
   "{\"kind\":\"VertexInput\",\"metal_index\":2,\"location\":2,\"name\":\"uv\"},"
   "{\"kind\":\"Buffer\",\"metal_index\":1,\"name\":\"uniforms\",\"descriptor\":{\"set\":0,\"binding\":0}}"
  "]}]}";
  Indium::LibraryReflection vertRes; error=nil;
  bool ok=MTLReadMSLReflection(vertJson,strlen(vertJson),vertRes,error);
  bool match=ok && vertRes.functions.at("v").arguments.size()==3;
  if(match) {
   const auto& args=vertRes.functions.at("v").arguments;
   match=args[0].kind==Indium::ArgumentKind::VertexInput && args[0].index==0 && args[0].name=="pos" && args[0].typeName.empty()
    && args[1].kind==Indium::ArgumentKind::VertexInput && args[1].index==2 && args[1].name=="uv" && args[1].typeName.empty()
    && args[2].kind==Indium::ArgumentKind::Buffer && args[2].index==1 && args[2].name=="uniforms" && args[2].typeName.empty();
  }
  printf("vertexArgs %s%s%s\n",match?"PASS":"FAIL",error?": ":"",error?[error UTF8String]:""); failures+=!match;
 }
 {
  NSString* fragJson=[NSString stringWithFormat:@"{\"reflection_version\":2,\"entry_points\":[{\"name\":\"f\",\"stage\":\"fragment\",\"bindings\":["
   "{\"kind\":\"Texture\",\"metal_index\":0,\"texture_access\":\"Sample\",\"name\":\"colorTex\",\"descriptor\":{\"set\":1,\"binding\":0}},"
   "{\"kind\":\"Sampler\",\"metal_index\":1,\"name\":\"samp\",\"descriptor\":{\"set\":1,\"binding\":1}},"
   "{\"kind\":\"Sampler\",\"embedded_sampler\":0,\"name\":\"embSamp\",\"descriptor\":{\"set\":1,\"binding\":2}}"
   "],\"embedded_samplers\":[%s]}]}",sampler];
  Indium::LibraryReflection fragRes; error=nil;
  bool ok=MTLReadMSLReflection([fragJson UTF8String],strlen([fragJson UTF8String]),fragRes,error);
  bool match=ok && fragRes.functions.at("f").bindings.size()==3 && fragRes.functions.at("f").arguments.size()==2;
  if(match) {
   const auto& args=fragRes.functions.at("f").arguments;
   match=args[0].kind==Indium::ArgumentKind::Texture && args[0].index==0 && args[0].name=="colorTex" && args[0].typeName.empty()
    && args[1].kind==Indium::ArgumentKind::Sampler && args[1].index==1 && args[1].name=="samp" && args[1].typeName.empty();
  }
  printf("fragArgs %s%s%s\n",match?"PASS":"FAIL",error?": ":"",error?[error UTF8String]:""); failures+=!match;
 }
 {
  const char* gatedJson="{\"reflection_version\":2,\"entry_points\":[{\"name\":\"f\",\"stage\":\"fragment\",\"bindings\":["
   "{\"kind\":\"Texture\",\"metal_index\":0,\"texture_access\":\"Sample\",\"name\":\"flat\",\"descriptor\":{\"set\":1,\"binding\":1}},"
   "{\"kind\":\"Texture\",\"metal_index\":0,\"texture_access\":\"Read\",\"name\":\"layered\",\"descriptor\":{\"set\":1,\"binding\":2}}"
  "]}]}";
  Indium::LibraryReflection gatedRes; error=nil;
  bool ok=MTLReadMSLReflection(gatedJson,strlen(gatedJson),gatedRes,error);
  bool match=ok && gatedRes.functions.at("f").bindings.size()==2 && gatedRes.functions.at("f").arguments.size()==1;
  if(match) {
   const auto& arg=gatedRes.functions.at("f").arguments[0];
   match=arg.kind==Indium::ArgumentKind::Texture && arg.index==0 && arg.name=="flat";
  }
  printf("sharedIndexArgs %s%s%s\n",match?"PASS":"FAIL",error?": ":"",error?[error UTF8String]:""); failures+=!match;
 }
 {
  // mslc lists the buffers first; the function lists its arguments in the order of its parameters (param_index), a vertex input first.
  const char* orderJson="{\"reflection_version\":2,\"entry_points\":[{\"name\":\"f\",\"stage\":\"fragment\",\"bindings\":["
   "{\"kind\":\"Buffer\",\"metal_index\":0,\"param_index\":3,\"name\":\"tint\",\"descriptor\":{\"set\":1,\"binding\":0}},"
   "{\"kind\":\"Texture\",\"metal_index\":0,\"texture_access\":\"Sample\",\"param_index\":1,\"name\":\"colorTex\",\"descriptor\":{\"set\":1,\"binding\":1}},"
   "{\"kind\":\"Sampler\",\"metal_index\":1,\"param_index\":2,\"name\":\"samp\",\"descriptor\":{\"set\":1,\"binding\":2}}"
  "]},{\"name\":\"v\",\"stage\":\"vertex\",\"bindings\":["
   "{\"kind\":\"Buffer\",\"metal_index\":1,\"param_index\":1,\"name\":\"params\",\"descriptor\":{\"set\":0,\"binding\":0}},"
   "{\"kind\":\"Buffer\",\"metal_index\":3,\"param_index\":2,\"name\":\"extra\",\"descriptor\":{\"set\":0,\"binding\":0}},"
   "{\"kind\":\"VertexInput\",\"metal_index\":0,\"location\":0,\"name\":\"pos\"}"
  "]}]}";
  Indium::LibraryReflection orderRes; error=nil;
  bool ok=MTLReadMSLReflection(orderJson,strlen(orderJson),orderRes,error);
  bool match=ok && orderRes.functions.at("f").arguments.size()==3 && orderRes.functions.at("v").arguments.size()==3;
  if(match) {
   const auto& f=orderRes.functions.at("f").arguments;
   const auto& v=orderRes.functions.at("v").arguments;
   match=f[0].name=="colorTex" && f[0].kind==Indium::ArgumentKind::Texture && f[0].index==0
    && f[1].name=="samp" && f[1].kind==Indium::ArgumentKind::Sampler && f[1].index==1
    && f[2].name=="tint" && f[2].kind==Indium::ArgumentKind::Buffer && f[2].index==0
    && v[0].name=="pos" && v[0].kind==Indium::ArgumentKind::VertexInput
    && v[1].name=="params" && v[1].index==1 && v[2].name=="extra" && v[2].index==3;
  }
  printf("parameterOrderArgs %s%s%s\n",match?"PASS":"FAIL",error?": ":"",error?[error UTF8String]:""); failures+=!match;
 }
 const char* badArgs[]={
  "{\"reflection_version\":2,\"entry_points\":[{\"name\":\"f\",\"stage\":\"fragment\",\"bindings\":[{\"kind\":\"Buffer\",\"metal_index\":0,\"param_index\":\"one\",\"name\":\"a\",\"descriptor\":{\"set\":1,\"binding\":0}}]}]}",
  "{\"reflection_version\":2,\"entry_points\":[{\"name\":\"f\",\"stage\":\"fragment\",\"bindings\":[{\"kind\":\"Buffer\",\"metal_index\":0,\"param_index\":true,\"name\":\"a\",\"descriptor\":{\"set\":1,\"binding\":0}}]}]}",
  "{\"reflection_version\":2,\"entry_points\":[{\"name\":\"f\",\"stage\":\"fragment\",\"bindings\":[{\"kind\":\"Buffer\",\"metal_index\":0,\"name\":123,\"descriptor\":{\"set\":1,\"binding\":0}}]}]}",
  "{\"reflection_version\":2,\"entry_points\":[{\"name\":\"f\",\"stage\":\"fragment\",\"bindings\":[{\"kind\":\"Texture\",\"metal_index\":0,\"texture_access\":\"Sample\",\"name\":true,\"descriptor\":{\"set\":1,\"binding\":0}}]}]}",
  "{\"reflection_version\":2,\"entry_points\":[{\"name\":\"v\",\"stage\":\"vertex\",\"bindings\":[{\"kind\":\"VertexInput\",\"metal_index\":0,\"location\":0,\"name\":[]}]}]}"
 };
 for(int i=0;i<5;i++) {
  Indium::LibraryReflection rejected; error=nil;
  bool rejects=!MTLReadMSLReflection(badArgs[i],strlen(badArgs[i]),rejected,error) && error!=nil;
  printf("badArg%d %s\n",i,rejects?"PASS":"FAIL"); failures+=!rejects;
 }
 {
  const char* argBufJson="{\"reflection_version\":2,\"entry_points\":[{\"name\":\"k\",\"stage\":\"kernel\",\"bindings\":["
   "{\"kind\":\"ArgumentBuffer\",\"metal_index\":0,\"name\":\"ab\",\"encoded_length\":8,\"alignment\":8,\"members\":["
   "{\"name\":\"t\",\"kind\":\"Texture\",\"id\":0,\"array_length\":1,\"offset\":0,\"descriptor\":{\"set\":0,\"binding\":1},"
   "\"descriptor_type\":\"StorageImage\",\"texture_access\":\"ReadWrite\"}]}]}]}";
  Indium::LibraryReflection abRes; error=nil;
  bool ok=MTLReadMSLReflection(argBufJson,strlen(argBufJson),abRes,error);
  bool match=ok && abRes.functions.at("k").argumentBuffers.size()==1
   && abRes.functions.at("k").argumentBuffers[0].members.size()==1
   && abRes.functions.at("k").argumentBuffers[0].members[0].textureAccessType==Indium::TextureAccessType::ReadWrite;
  printf("argBufReadWrite %s%s%s\n",match?"PASS":"FAIL",error?": ":"",error?[error UTF8String]:"");
  failures+=!match;
  const char* badAbTex[]={
   "{\"reflection_version\":2,\"entry_points\":[{\"name\":\"k\",\"stage\":\"kernel\",\"bindings\":["
   "{\"kind\":\"ArgumentBuffer\",\"metal_index\":0,\"name\":\"ab\",\"encoded_length\":8,\"alignment\":8,\"members\":["
   "{\"name\":\"t\",\"kind\":\"Texture\",\"id\":0,\"array_length\":1,\"offset\":0,\"descriptor\":{\"set\":0,\"binding\":1},"
   "\"descriptor_type\":\"SampledImage\",\"texture_access\":\"ReadWrite\"}]}]}]}",
   "{\"reflection_version\":2,\"entry_points\":[{\"name\":\"k\",\"stage\":\"kernel\",\"bindings\":["
   "{\"kind\":\"ArgumentBuffer\",\"metal_index\":0,\"name\":\"ab\",\"encoded_length\":8,\"alignment\":8,\"members\":["
   "{\"name\":\"t\",\"kind\":\"Texture\",\"id\":0,\"array_length\":1,\"offset\":0,\"descriptor\":{\"set\":0,\"binding\":1},"
   "\"descriptor_type\":\"UniformTexelBuffer\",\"texture_access\":\"ReadWrite\"}]}]}]}",
   "{\"reflection_version\":2,\"entry_points\":[{\"name\":\"k\",\"stage\":\"kernel\",\"bindings\":["
   "{\"kind\":\"ArgumentBuffer\",\"metal_index\":0,\"name\":\"ab\",\"encoded_length\":8,\"alignment\":8,\"members\":["
   "{\"name\":\"t\",\"kind\":\"Texture\",\"id\":0,\"array_length\":1,\"offset\":0,\"descriptor\":{\"set\":0,\"binding\":1},"
   "\"descriptor_type\":\"StorageImage\",\"texture_access\":\"Sample\"}]}]}]}",
   "{\"reflection_version\":2,\"entry_points\":[{\"name\":\"k\",\"stage\":\"kernel\",\"bindings\":["
   "{\"kind\":\"ArgumentBuffer\",\"metal_index\":0,\"name\":\"ab\",\"encoded_length\":8,\"alignment\":8,\"members\":["
   "{\"name\":\"t\",\"kind\":\"Texture\",\"id\":0,\"array_length\":1,\"offset\":0,\"descriptor\":{\"set\":0,\"binding\":1},"
   "\"descriptor_type\":\"UniformTexelBuffer\",\"texture_access\":\"Sample\"}]}]}]}"
  };
  for(int i=0;i<4;i++) {
   Indium::LibraryReflection rejected; error=nil;
   bool rejects=!MTLReadMSLReflection(badAbTex[i],strlen(badAbTex[i]),rejected,error) && error!=nil;
   printf("badArgBufTex%d %s\n",i,rejects?"PASS":"FAIL"); failures+=!rejects;
  }
 }
 {
  const char* tbBindings[]={
   "{\"kind\":\"TextureBuffer\",\"metal_index\":0,\"descriptor_type\":\"UniformTexelBuffer\",\"texture_access\":\"Read\",\"descriptor\":{\"set\":0,\"binding\":1}}",
   "{\"kind\":\"TextureBuffer\",\"metal_index\":2,\"descriptor_type\":\"StorageTexelBuffer\",\"texture_access\":\"Write\",\"descriptor\":{\"set\":0,\"binding\":3}}",
   "{\"kind\":\"TextureBuffer\",\"metal_index\":4,\"descriptor_type\":\"StorageTexelBuffer\",\"texture_access\":\"ReadWrite\",\"descriptor\":{\"set\":0,\"binding\":5}}"
  };
  const Indium::TextureAccessType tbAccess[]={
   Indium::TextureAccessType::Fetch,
   Indium::TextureAccessType::Write,
   Indium::TextureAccessType::ReadWrite
  };
  for(int i=0;i<3;i++) {
   NSString* tbJson=[NSString stringWithFormat:@"{\"reflection_version\":2,\"entry_points\":[{\"name\":\"k\",\"stage\":\"kernel\",\"bindings\":[%s]}]}",tbBindings[i]];
   Indium::LibraryReflection tbRes; error=nil;
   bool ok=MTLReadMSLReflection([tbJson UTF8String],strlen([tbJson UTF8String]),tbRes,error);
   bool match=ok && tbRes.functions.at("k").bindings.size()==1 && tbRes.functions.at("k").arguments.size()==1;
   if(match) {
    const auto& b=tbRes.functions.at("k").bindings[0];
    const auto& a=tbRes.functions.at("k").arguments[0];
    match=b.type==Indium::BindingType::Texture && b.texelBuffer
     && b.textureAccessType==tbAccess[i]
     && b.index==(size_t)(i*2) && b.internalIndex==(size_t)(i*2+1)
     && a.kind==Indium::ArgumentKind::Texture && a.index==b.index;
   }
   printf("texBuf%d %s%s%s\n",i,match?"PASS":"FAIL",error?": ":"",error?[error UTF8String]:"");
   failures+=!match;
  }
  const char* badTb[]={
   "{\"reflection_version\":2,\"entry_points\":[{\"name\":\"k\",\"stage\":\"kernel\",\"bindings\":[{\"kind\":\"TextureBuffer\",\"metal_index\":0,\"descriptor_type\":\"UniformTexelBuffer\",\"texture_access\":\"Sample\",\"descriptor\":{\"set\":0,\"binding\":1}}]}]}",
   "{\"reflection_version\":2,\"entry_points\":[{\"name\":\"k\",\"stage\":\"kernel\",\"bindings\":[{\"kind\":\"TextureBuffer\",\"metal_index\":0,\"descriptor_type\":\"StorageTexelBuffer\",\"texture_access\":\"Read\",\"descriptor\":{\"set\":0,\"binding\":1}}]}]}",
   "{\"reflection_version\":2,\"entry_points\":[{\"name\":\"k\",\"stage\":\"kernel\",\"bindings\":[{\"kind\":\"TextureBuffer\",\"metal_index\":0,\"descriptor_type\":\"UniformTexelBuffer\",\"texture_access\":\"Write\",\"descriptor\":{\"set\":0,\"binding\":1}}]}]}",
   "{\"reflection_version\":2,\"entry_points\":[{\"name\":\"k\",\"stage\":\"kernel\",\"bindings\":[{\"kind\":\"TextureBuffer\",\"metal_index\":0,\"descriptor_type\":\"UniformTexelBuffer\",\"texture_access\":\"ReadWrite\",\"descriptor\":{\"set\":0,\"binding\":1}}]}]}",
   "{\"reflection_version\":2,\"entry_points\":[{\"name\":\"k\",\"stage\":\"kernel\",\"bindings\":[{\"kind\":\"TextureBuffer\",\"metal_index\":0,\"texture_access\":\"Read\",\"descriptor\":{\"set\":0,\"binding\":1}}]}]}",
   "{\"reflection_version\":2,\"entry_points\":[{\"name\":\"k\",\"stage\":\"kernel\",\"bindings\":[{\"kind\":\"TextureBuffer\",\"metal_index\":0,\"descriptor_type\":\"SampledImage\",\"texture_access\":\"Read\",\"descriptor\":{\"set\":0,\"binding\":1}}]}]}",
   "{\"reflection_version\":2,\"entry_points\":[{\"name\":\"k\",\"stage\":\"kernel\",\"bindings\":[{\"kind\":\"TextureBuffer\",\"metal_index\":0,\"descriptor_type\":\"UniformTexelBuffer\",\"texture_access\":\"Read\",\"descriptor\":{\"set\":1,\"binding\":1}}]}]}",
   "{\"reflection_version\":2,\"entry_points\":[{\"name\":\"k\",\"stage\":\"kernel\",\"bindings\":[{\"kind\":\"TextureBuffer\",\"embedded_sampler\":0,\"descriptor_type\":\"UniformTexelBuffer\",\"texture_access\":\"Read\",\"descriptor\":{\"set\":0,\"binding\":1}}],\"embedded_samplers\":[{\"s_address\":\"Repeat\",\"t_address\":\"ClampToEdge\",\"r_address\":\"ClampToZero\",\"mag_filter\":\"Linear\",\"min_filter\":\"Nearest\",\"mip_filter\":\"None\",\"normalized_coordinates\":true,\"compare_function\":\"Never\",\"anisotropy\":1,\"border_color\":\"TransparentBlack\",\"lod_min\":0,\"lod_max\":65504}]}]}",
   "{\"reflection_version\":2,\"entry_points\":[{\"name\":\"k\",\"stage\":\"kernel\",\"bindings\":[{\"kind\":\"TextureBuffer\",\"metal_index\":0,\"descriptor_type\":\"UniformTexelBuffer\",\"texture_access\":\"Read\"}]}]}"
  };
  for(int i=0;i<9;i++) {
   Indium::LibraryReflection rejected; error=nil;
   bool rejects=!MTLReadMSLReflection(badTb[i],strlen(badTb[i]),rejected,error) && error!=nil;
   printf("badTexBuf%d %s\n",i,rejects?"PASS":"FAIL"); failures+=!rejects;
  }
 }
 {
  const char* goodAb[]={
   "{\"reflection_version\":2,\"entry_points\":[{\"name\":\"k\",\"stage\":\"kernel\",\"bindings\":["
   "{\"kind\":\"ArgumentBuffer\",\"metal_index\":0,\"name\":\"ab\",\"encoded_length\":8,\"alignment\":8,\"members\":["
   "{\"name\":\"t\",\"kind\":\"Texture\",\"id\":0,\"array_length\":1,\"offset\":0,\"descriptor\":{\"set\":0,\"binding\":1},"
   "\"descriptor_type\":\"SampledImage\",\"texture_access\":\"Sample\"}]}]}]}",
   "{\"reflection_version\":2,\"entry_points\":[{\"name\":\"k\",\"stage\":\"kernel\",\"bindings\":["
   "{\"kind\":\"ArgumentBuffer\",\"metal_index\":0,\"name\":\"ab\",\"encoded_length\":8,\"alignment\":8,\"requires\":[],\"members\":["
   "{\"name\":\"t\",\"kind\":\"Texture\",\"id\":0,\"array_length\":1,\"offset\":0,\"descriptor\":{\"set\":0,\"binding\":1},"
   "\"descriptor_type\":\"SampledImage\",\"texture_access\":\"Sample\"}]}]}]}",
   "{\"reflection_version\":2,\"entry_points\":[{\"name\":\"k\",\"stage\":\"fragment\",\"bindings\":["
   "{\"kind\":\"ArgumentBuffer\",\"metal_index\":0,\"name\":\"ab\",\"encoded_length\":8,\"alignment\":8,\"members\":["
   "{\"name\":\"t\",\"kind\":\"Texture\",\"id\":0,\"array_length\":1,\"offset\":0,\"descriptor\":{\"set\":1,\"binding\":1},"
   "\"descriptor_type\":\"SampledImage\",\"texture_access\":\"Sample\"}]}]}]}",
   "{\"reflection_version\":2,\"entry_points\":[{\"name\":\"k\",\"stage\":\"kernel\",\"bindings\":["
   "{\"kind\":\"ArgumentBuffer\",\"metal_index\":0,\"name\":\"ab\",\"encoded_length\":8,\"alignment\":8,\"requires\":[\"buffer_memory\"],\"members\":["
   "{\"name\":\"t\",\"kind\":\"Texture\",\"id\":0,\"array_length\":1,\"offset\":0,\"descriptor\":{\"set\":0,\"binding\":1},"
   "\"descriptor_type\":\"SampledImage\",\"texture_access\":\"Sample\"}]}]}]}"
  };
  for(int i=0;i<4;i++) {
   Indium::LibraryReflection abRes; error=nil;
   bool ok=MTLReadMSLReflection(goodAb[i],strlen(goodAb[i]),abRes,error);
   bool match=ok && abRes.functions.at("k").argumentBuffers.size()==1
    && abRes.functions.at("k").argumentBuffers[0].members.size()==1;
   printf("argBufOk%d %s%s%s\n",i,match?"PASS":"FAIL",error?": ":"",error?[error UTF8String]:"");
   failures+=!match;
  }
  const char* badAb[]={
   "{\"reflection_version\":2,\"entry_points\":[{\"name\":\"k\",\"stage\":\"kernel\",\"bindings\":["
   "{\"kind\":\"ArgumentBuffer\",\"metal_index\":0,\"name\":\"ab\",\"encoded_length\":8,\"alignment\":8,\"requires\":[\"unknown\"],\"members\":["
   "{\"name\":\"t\",\"kind\":\"Texture\",\"id\":0,\"array_length\":1,\"offset\":0,\"descriptor\":{\"set\":0,\"binding\":1},"
   "\"descriptor_type\":\"SampledImage\",\"texture_access\":\"Sample\"}]}]}]}",
   "{\"reflection_version\":2,\"entry_points\":[{\"name\":\"k\",\"stage\":\"kernel\",\"bindings\":["
   "{\"kind\":\"ArgumentBuffer\",\"metal_index\":0,\"name\":\"ab\",\"encoded_length\":8,\"alignment\":8,\"requires\":\"buffer_memory\",\"members\":["
   "{\"name\":\"t\",\"kind\":\"Texture\",\"id\":0,\"array_length\":1,\"offset\":0,\"descriptor\":{\"set\":0,\"binding\":1},"
   "\"descriptor_type\":\"SampledImage\",\"texture_access\":\"Sample\"}]}]}]}",
   "{\"reflection_version\":2,\"entry_points\":[{\"name\":\"k\",\"stage\":\"kernel\",\"bindings\":["
   "{\"kind\":\"ArgumentBuffer\",\"metal_index\":0,\"name\":\"ab\",\"encoded_length\":8,\"alignment\":8,\"members\":["
   "{\"name\":\"t\",\"kind\":\"Texture\",\"id\":0,\"array_length\":1,\"offset\":0,\"descriptor\":{\"set\":1,\"binding\":1},"
   "\"descriptor_type\":\"SampledImage\",\"texture_access\":\"Sample\"}]}]}]}",
   "{\"reflection_version\":2,\"entry_points\":[{\"name\":\"k\",\"stage\":\"fragment\",\"bindings\":["
   "{\"kind\":\"ArgumentBuffer\",\"metal_index\":0,\"name\":\"ab\",\"encoded_length\":8,\"alignment\":8,\"members\":["
   "{\"name\":\"t\",\"kind\":\"Texture\",\"id\":0,\"array_length\":1,\"offset\":0,\"descriptor\":{\"set\":0,\"binding\":1},"
   "\"descriptor_type\":\"SampledImage\",\"texture_access\":\"Sample\"}]}]}]}",
   "{\"reflection_version\":2,\"entry_points\":[{\"name\":\"k\",\"stage\":\"kernel\",\"bindings\":["
   "{\"kind\":\"ArgumentBuffer\",\"metal_index\":0,\"name\":\"ab\",\"encoded_length\":8,\"alignment\":8,\"requires\":null,\"members\":["
   "{\"name\":\"t\",\"kind\":\"Texture\",\"id\":0,\"array_length\":1,\"offset\":0,\"descriptor\":{\"set\":0,\"binding\":1},"
   "\"descriptor_type\":\"SampledImage\",\"texture_access\":\"Sample\"}]}]}]}"
  };
  for(int i=0;i<5;i++) {
   Indium::LibraryReflection rejected; error=nil;
   bool rejects=!MTLReadMSLReflection(badAb[i],strlen(badAb[i]),rejected,error) && error!=nil;
   printf("badArgBuf%d %s\n",i,rejects?"PASS":"FAIL"); failures+=!rejects;
  }
 }
 {
  // pixel_sampled: a texture sampled through a coord::pixel sampler, bound through a view of its first level
  const char* pixelJson="{\"reflection_version\":2,\"entry_points\":[{\"name\":\"f\",\"stage\":\"fragment\",\"bindings\":["
   "{\"kind\":\"Texture\",\"metal_index\":0,\"texture_access\":\"Sample\",\"descriptor\":{\"set\":1,\"binding\":0},\"pixel_sampled\":true},"
   "{\"kind\":\"Texture\",\"metal_index\":1,\"texture_access\":\"Sample\",\"descriptor\":{\"set\":1,\"binding\":1}}"
  "]}]}";
  Indium::LibraryReflection pixelRes; error=nil;
  bool ok=MTLReadMSLReflection(pixelJson,strlen(pixelJson),pixelRes,error);
  bool match=ok && pixelRes.functions.at("f").bindings.size()==2
   && pixelRes.functions.at("f").bindings[0].pixelSampled && !pixelRes.functions.at("f").bindings[1].pixelSampled;
  printf("pixelSampled %s%s%s\n",match?"PASS":"FAIL",error?": ":"",error?[error UTF8String]:""); failures+=!match;
  const char* badPixel[]={
   "{\"reflection_version\":2,\"entry_points\":[{\"name\":\"f\",\"stage\":\"fragment\",\"bindings\":[{\"kind\":\"Texture\",\"metal_index\":0,\"texture_access\":\"Sample\",\"descriptor\":{\"set\":1,\"binding\":0},\"pixel_sampled\":1}]}]}",
   "{\"reflection_version\":2,\"entry_points\":[{\"name\":\"f\",\"stage\":\"fragment\",\"bindings\":[{\"kind\":\"Sampler\",\"metal_index\":0,\"descriptor\":{\"set\":1,\"binding\":0},\"pixel_sampled\":true}]}]}",
   "{\"reflection_version\":2,\"entry_points\":[{\"name\":\"k\",\"stage\":\"kernel\",\"bindings\":[{\"kind\":\"TextureBuffer\",\"metal_index\":0,\"descriptor_type\":\"UniformTexelBuffer\",\"texture_access\":\"Read\",\"descriptor\":{\"set\":0,\"binding\":1},\"pixel_sampled\":true}]}]}"
  };
  for(int i=0;i<3;i++) {
   Indium::LibraryReflection rejected; error=nil;
   bool rejects=!MTLReadMSLReflection(badPixel[i],strlen(badPixel[i]),rejected,error) && error!=nil;
   printf("badPixelSampled%d %s\n",i,rejects?"PASS":"FAIL"); failures+=!rejects;
  }
 }
 [pool drain]; return failures?1:0;
}
