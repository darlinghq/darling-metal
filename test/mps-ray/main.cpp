// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#include <indium/indium.hpp>
#include "../../src/MPSRayLayout.h"
#include "../../src/MPSRayImageInternal.h"

#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <cstring>
#include <fstream>
#include <iostream>
#include <iterator>
#include <limits>
#include <map>
#include <random>
#include <stdexcept>
#include <thread>
#include <vector>

using namespace Indium;

static void check(bool passed, const std::string& message) {
    if (!passed) throw std::runtime_error(message);
}

using Buf = std::shared_ptr<Buffer>;
using Tex = std::shared_ptr<Texture>;
using Cmd = std::shared_ptr<CommandBuffer>;

struct Binding {
    unsigned index;
    Buf buffer;
    size_t offset = 0;
};

class Fixture {
public:
    explicit Fixture(std::string directory) : directory(std::move(directory)),
        device(createSystemDefaultDevice()), queue(device ? device->newCommandQueue() : nullptr) {
        check(queue != nullptr, "no Vulkan device or queue");
        events = std::thread([this] {
            while (running) device->pollEvents(UINT64_MAX);
        });
    }

    ~Fixture() {
        running = false;
        device->wakeupEventLoop();
        events.join();
    }

    Buf buffer(size_t size, const void* data = nullptr) const {
        auto result = device->newBuffer(size, ResourceOptions::StorageModeShared);
        check(result != nullptr, "unable to allocate GPU buffer");
        if (data) std::memcpy(result->contents(), data, size);
        return result;
    }

    Tex texture(PixelFormat format, unsigned width, unsigned height, unsigned slices = 0) const {
        auto desc = TextureDescriptor::texture2DDescriptor(format, width, height, false);
        desc.usage = TextureUsage::ShaderRead | TextureUsage::ShaderWrite;
        desc.resourceOptions = ResourceOptions::StorageModeShared;
        if (slices) {
            desc.textureType = TextureType::e2DArray;
            desc.arrayLength = slices;
        }
        auto result = device->newTexture(desc);
        check(result != nullptr, "unable to allocate GPU texture");
        return result;
    }

    std::shared_ptr<ComputePipelineState> load(const std::string& name) {
        const auto cached = pipelines.find(name);
        if (cached != pipelines.end()) return cached->second;
        std::ifstream binary(directory + "/" + name + ".spv", std::ios::binary);
        std::ifstream bindings(directory + "/" + name + ".bindings");
        std::vector<char> spirv{std::istreambuf_iterator<char>(binary), {}};
        check(!spirv.empty() && bindings.good(), "missing shader fixture " + name);
        LibraryReflection reflection;
        auto& function = reflection.functions[name];
        function.functionType = FunctionType::Kernel;
        uint32_t offset, size, nullMask, srgbMask;
        check(bool(bindings >> offset >> size >> nullMask >> srgbMask), "missing texture flags");
        if (size) function.textureFlags = FunctionReflection::TextureFlags{offset, size, nullMask, srgbMask};
        const std::map<std::string, TextureAccessType> access{
            {"Read", TextureAccessType::Fetch}, {"Write", TextureAccessType::Write},
            {"ReadWrite", TextureAccessType::ReadWrite}, {"Sample", TextureAccessType::Sample},
        };
        std::string kind;
        while (bindings >> kind) {
            BindingDescriptor binding;
            std::string mode;
            check(bool(bindings >> binding.index >> binding.internalIndex >> mode), "invalid binding record");
            binding.type = kind == "Texture" ? BindingType::Texture : BindingType::Buffer;
            binding.textureAccessType = access.at(mode);
            function.bindings.push_back(binding);
        }
        std::string error;
        auto library = device->newLibrary(spirv.data(), spirv.size(), reflection, &error);
        check(library != nullptr, name + " library: " + error);
        auto kernel = library->newFunction(name, FunctionConstantValues{}, &error);
        check(kernel != nullptr, name + " function: " + error);
        auto pipeline = device->newComputePipelineState(kernel);
        check(pipeline != nullptr, "unable to create pipeline " + name);
        return pipelines.emplace(name, pipeline).first->second;
    }

    template<typename Parameters>
    void encode(const Cmd& command, const std::string& name, const Parameters& p, unsigned width,
                unsigned height, std::initializer_list<Binding> buffers, std::initializer_list<Tex> textures = {}) {
        auto encoder = command->computeCommandEncoder();
        encoder->setComputePipelineState(load(name));
        encoder->setBytes(&p, sizeof(p), 0);
        for (const auto& b : buffers) encoder->setBuffer(b.buffer, b.offset, b.index);
        unsigned i = 0;
        for (const auto& t : textures) encoder->setTexture(t, i++);
        encoder->dispatchThreadgroups(Size{(width + 15) / 16, height, 1}, Size{16, 1, 1});
        encoder->endEncoding();
    }

    static void complete(const Cmd& command) {
        command->commit();
        command->waitUntilCompleted();
    }

    std::string directory;
    std::shared_ptr<Device> device;
    std::shared_ptr<CommandQueue> queue;
private:
    std::map<std::string, std::shared_ptr<ComputePipelineState>> pipelines;
    std::atomic<bool> running{true};
    std::thread events;
};

template<typename Pixel>
static void upload(const Tex& texture, unsigned width, unsigned height, unsigned channels,
                   const std::vector<Pixel>& pixels, unsigned slice = 0) {
    const size_t row = width * channels * sizeof(Pixel);
    texture->replaceRegion(Region::make2D(0, 0, width, height), 0, slice, pixels.data(), row, row * height);
}

template<typename Pixel>
static std::vector<Pixel> read(const Tex& texture, unsigned width, unsigned height, unsigned channels, unsigned slice = 0) {
    std::vector<Pixel> pixels(width * height * channels);
    const size_t row = width * channels * sizeof(Pixel);
    texture->getBytes(Region::make2D(0, 0, width, height), 0, slice, pixels.data(), row, row * height);
    return pixels;
}

struct V {
    double x, y, z;
    V operator+(V b) const { return {x + b.x, y + b.y, z + b.z}; }
    V operator-(V b) const { return {x - b.x, y - b.y, z - b.z}; }
    V operator*(double s) const { return {x * s, y * s, z * s}; }
    double dot(V b) const { return x * b.x + y * b.y + z * b.z; }
    V cross(V b) const { return {y * b.z - z * b.y, z * b.x - x * b.z, x * b.y - y * b.x}; }
};

struct Triangle { V a, b, c; };
struct Ray { V origin, direction; float minimum, maximum; };
struct Expected {
    double distance = -1;
    unsigned primitive = 0;
    double u = 0, v = 0;
};

static Expected bruteForce(const std::vector<Triangle>& triangles, Ray ray) {
    Expected hit;
    if (!std::isfinite(ray.origin.x + ray.origin.y + ray.origin.z) ||
        !std::isfinite(ray.direction.x + ray.direction.y + ray.direction.z) ||
        !(ray.maximum >= ray.minimum && ray.maximum >= 0)) return hit;
    double far = ray.maximum;
    for (unsigned i = 0; i < triangles.size(); ++i) {
        auto [a, b, c] = triangles[i];
        V ab = b - a, ac = c - a;
        V normal = ab.cross(ac);
        double slope = normal.dot(ray.direction);
        if (slope == 0) continue;
        double t = normal.dot(a - ray.origin) / slope;
        if (t < ray.minimum || t > far || t >= ray.maximum) continue;
        V p = ray.origin + ray.direction * t;
        // Project subtriangle areas onto the parent normal.
        double area = normal.dot(normal);
        double wa = (b - p).cross(c - p).dot(normal) / area;
        double wb = (c - p).cross(a - p).dot(normal) / area;
        double wc = (a - p).cross(b - p).dot(normal) / area;
        if (std::min({wa, wb, wc}) < -1e-12) continue;
        far = t;
        hit = {t, i, wa, wb};
    }
    return hit;
}

static void near(float actual, double expected, double tolerance, const std::string& what) {
    check(std::isfinite(actual) && std::abs(actual - expected) <= tolerance,
          what + " expected " + std::to_string(expected) + ", got " + std::to_string(actual));
}

struct BVH {
    unsigned count, leaves = 1;
    Buf geometry, bounds, order;

    BVH(Fixture& f, unsigned n, bool top = false) : count(n) {
        while (leaves < n) leaves *= 2;
        geometry = f.buffer(leaves * (top ? sizeof(MPSRayBounds) : sizeof(MPSRayPrimitive)));
        bounds = f.buffer(leaves * 2 * sizeof(MPSRayBounds));
        order = f.buffer(leaves * sizeof(MPSRayOrder));
    }

    void update(Fixture& f, const Cmd& cb, bool sorted, bool top) const {
        MPSRayBuild p{leaves, count, 0, leaves, 0, 0, top, sorted};
        f.encode(cb, "mpsRayLeaves", p, p.gridWidth, 1, {{1, geometry}, {2, geometry}, {3, order}, {4, bounds}});
        for (p.base = leaves / 2; p.base; p.base /= 2) {
            p.gridWidth = p.base;
            f.encode(cb, "mpsRayLevel", p, p.gridWidth, 1, {{4, bounds}});
        }
    }

    void build(Fixture& f, const Cmd& cb, bool top = false) const {
        update(f, cb, false, top);
        MPSRayBuild p{leaves, count, 0, leaves, 0, 0, top, 0};
        f.encode(cb, "mpsRayMorton", p, p.gridWidth, 1, {{3, order}, {4, bounds}});
        for (p.span = 2; p.span <= leaves; p.span *= 2) {
            for (p.distance = p.span / 2; p.distance; p.distance /= 2) {
                f.encode(cb, "mpsRaySort", p, p.gridWidth, 1, {{3, order}});
            }
        }
        update(f, cb, true, top);
    }

    void gather(Fixture& f, const Cmd& cb, const Buf& vertices, const Buf& indices, const Buf& masks,
                unsigned n, unsigned vertexCount, unsigned indexSize, unsigned verticesPerPolygon = 3,
                unsigned slot = 0, unsigned base = 0, unsigned byteOffset = 0) const {
        MPSRayGather p{n, n, base, slot, vertexCount, 4, verticesPerPolygon, indexSize, masks != nullptr};
        f.encode(cb, "mpsRayGather", p, n, 1, {{1, vertices, byteOffset}, {2, indices ? indices : vertices},
            {3, masks ? masks : vertices}, {4, geometry}});
    }
};

struct InputRay {
    float x, y, z, minimum, dx, dy, dz, maximum;
};

static InputRay input(Ray r) {
    return {float(r.origin.x), float(r.origin.y), float(r.origin.z), r.minimum,
            float(r.direction.x), float(r.direction.y), float(r.direction.z), r.maximum};
}

struct Result {
    float distance;
    unsigned primitive, buffer, instance;
    float u, v;
    unsigned padding[2];
};

static void encodeQuery(Fixture& f, const Cmd& cb, const BVH& geometry, MPSRayQuery q,
                        const Buf& rays, const Buf& results, const Buf& indices = nullptr, const Buf& count = nullptr,
                        const BVH* top = nullptr, const Buf& instances = nullptr) {
    f.encode(cb, "mpsRayQuery", q, q.width, q.height,
             {{1, rays, q.rayStride * 4}, {2, results, q.resultStride * 4}, {3, indices ? indices : rays, indices ? q.indexSize : 0},
              {4, count ? count : rays, count ? 4u : 0u}, {5, geometry.geometry}, {6, geometry.bounds}, {7, geometry.order},
              {8, instances ? instances : geometry.geometry}, {9, top ? top->bounds : geometry.bounds},
              {10, top ? top->order : geometry.order}});
}

static void randomIntersections(Fixture& f) {
    constexpr unsigned triangleCount = 1027, rayCount = 10003;
    std::mt19937 rng(410819);
    auto random = [&rng](int lo, int hi) {
        return std::uniform_int_distribution<int>(lo, hi)(rng) / 16.0;
    };
    std::vector<Triangle> triangles{{{40, 40, 2}, {42, 40, 2}, {40, 42, 2}},
                                    {{42, 42, 2}, {40, 42, 2}, {42, 40, 2}}};
    while (triangles.size() < triangleCount) {
        V a{random(-256, 256), random(-256, 256), random(0, 128)};
        V b = a + V{random(2, 36), random(-16, 16), random(-16, 16)};
        V c = a + V{random(-16, 16), random(2, 36), random(-16, 16)};
        if (triangles.size() % 23 == 0) c = b;
        if (triangles.size() % 29 == 0) c = a + (b - a) * 0.5;
        triangles.push_back({a, b, c});
    }

    std::vector<float> vertexWords(4, -999);
    std::vector<uint16_t> indexWords;
    unsigned index = 0;
    for (auto [a, b, c] : triangles) {
        for (V v : {a, b, c}) {
            vertexWords.insert(vertexWords.end(), {float(v.x), float(v.y), float(v.z), -777});
            indexWords.push_back(index++);
        }
    }
    const Buf vertices = f.buffer(vertexWords.size() * sizeof(float), vertexWords.data());
    const Buf indices = f.buffer(indexWords.size() * sizeof(uint16_t), indexWords.data());
    BVH bvh(f, triangleCount);
    auto cb = f.queue->commandBuffer();
    bvh.gather(f, cb, vertices, indices, nullptr, triangleCount, triangleCount * 3, 2, 3, 0, 0, 16);
    bvh.build(f, cb);
    Fixture::complete(cb);
    const auto* sort = static_cast<const MPSRayOrder*>(bvh.order->contents());
    for (unsigned i = 1; i < bvh.leaves; ++i) {
        check(sort[i - 1].key <= sort[i].key, "GPU Morton ordering");
    }
    const auto* bounds = static_cast<const MPSRayBounds*>(bvh.bounds->contents());
    near(bounds[1].hi[0], 42, 0, "root x bound");

    const float nan = std::numeric_limits<float>::quiet_NaN(), inf = std::numeric_limits<float>::infinity();
    std::vector<Ray> rays{{{41, 41, 10}, {0, 0, -2}, 4, 4},
                          {{41, 41, 10}, {0, 0, -2}, 4.01f, 20},
                          {{41, 41, 10}, {0, 0, -2}, 0, 3.99f},
                          {{40, 40, 10}, {0, 0, -2}, 0, 4},
                          {{41, 41, inf}, {0, 0, -2}, 0, 5},
                          {{41, 41, 10}, {0, 0, -inf}, 0, 5},
                          {{41, 41, 10}, {0, 0, -2}, nan, 5},
                          {{41, 41, 10}, {0, 0, -2}, 0, nan},
                          {{41, 41, 10}, {0, 0, -2}, 3, 2}};
    while (rays.size() < rayCount) {
        float minimum = rays.size() % 7 == 0 ? 1 : 0;
        float maximum = rays.size() % 3 == 0 ? 6 : 20;
        V direction = rays.size() % 2 ? V{0, 0, -2} : V{random(-8, 8), random(-8, 8), -2};
        rays.push_back({{random(-288, 288), random(-288, 288), 12}, direction, minimum, maximum});
    }
    const auto getExpected = [&](unsigned i) { return bruteForce(triangles, rays[i]); };
    std::vector<InputRay> inputs(1);
    for (auto ray : rays) inputs.push_back(input(ray));
    auto rayBuffer = f.buffer(inputs.size() * sizeof(InputRay), inputs.data());
    auto resultBuffer = f.buffer(inputs.size() * sizeof(Result));
    std::memset(resultBuffer->contents(), 0x5a, resultBuffer->length());
    MPSRayQuery q{rayCount, 1, rayCount, rayCount, rayCount, bvh.leaves, 0, 0, 8, 8, 1, 8, 0, UINT32_MAX};
    cb = f.queue->commandBuffer();
    encodeQuery(f, cb, bvh, q, rayBuffer, resultBuffer);
    Fixture::complete(cb);
    const auto* results = static_cast<const Result*>(resultBuffer->contents()) + 1;
    unsigned hits = 0;
    std::vector<bool> expectedHit;
    for (unsigned i = 0; i < rayCount; ++i) {
        Expected e = getExpected(i);
        expectedHit.push_back(e.distance >= 0);
        const Result& h = results[i];
        check(h.padding[0] == 0x5a5a5a5a && h.padding[1] == 0x5a5a5a5a, "result stride padding");
        if (e.distance < 0) {
            check(h.distance < 0, "ray " + std::to_string(i) + " should miss");
        } else {
            ++hits;
            near(h.distance, e.distance, 2e-5, "ray " + std::to_string(i) + " distance");
            if (h.primitive == e.primitive) {
                near(h.u, e.u, 2e-5, "first barycentric");
                near(h.v, e.v, 2e-5, "second barycentric");
            } else {
                check(h.primitive < triangles.size(), "primitive index range");
                const auto& g = triangles[h.primitive];
                V reconstructed = g.a * h.u + g.b * h.v + g.c * (1 - h.u - h.v);
                V at = rays[i].origin + rays[i].direction * h.distance;
                near(float((at - reconstructed).dot(at - reconstructed)), 0, 1e-8, "position of tied primitive");
            }
        }
    }
    check(hits > 1000, "random rays cover enough hits");

    q.any = 1;
    cb = f.queue->commandBuffer();
    encodeQuery(f, cb, bvh, q, rayBuffer, resultBuffer);
    Fixture::complete(cb);
    for (unsigned i = 0; i < rayCount; ++i) {
        check(expectedHit[i] ? results[i].distance > 0 : results[i].distance < 0,
              "any-hit result " + std::to_string(i));
    }
    std::cout << "PASS 1027 triangles and 10003 rays against brute force, nearest and any hit (" << hits << " hits)\n";
}

static void instanceIntersections(Fixture& f);
static void imageFilters(Fixture& f);

int main(int argc, char** argv) {
    if (argc != 2) return 2;
    Indium::init(nullptr, 0, false);
    int status = 0;
    try {
        Fixture f(argv[1]);
        randomIntersections(f);
        instanceIntersections(f);
        imageFilters(f);
    } catch (const std::exception& error) {
        std::cerr << "FAIL " << error.what() << '\n';
        status = 1;
    }
    Indium::finit();
    return status;
}

static void instanceIntersections(Fixture& f) {
    const std::array<float, 16> vertices{0, 0, 2, 0, 2, 0, 2, 0, 2, 2, 2, 0, 0, 2, 2, 0};
    const uint32_t mask = 8;
    auto vertexBuffer = f.buffer(sizeof(vertices), vertices.data());
    auto primitiveMask = f.buffer(sizeof(mask), &mask);
    BVH bvh(f, 1);
    auto cb = f.queue->commandBuffer();
    bvh.gather(f, cb, vertexBuffer, nullptr, primitiveMask, 1, 4, 0, 4, 3);
    bvh.build(f, cb);

    const uint32_t childIndex[] = {0, 0};
    const MPSRayChild childData{0, 0, 0, bvh.leaves};
    const float matrix[] = {2, 0, 0, 0, 0, 3, 0, 0, 0, 0, 2, 0, 10, 4, 1, 1,
                           -2, 0, 0, 0, 0, 3, 0, 0, 0, 0, 2, 0, 30, 4, 1, 1};
    const uint32_t masks[] = {4, 8};
    auto indexBuffer = f.buffer(sizeof(childIndex), childIndex);
    auto transformBuffer = f.buffer(sizeof(matrix), matrix);
    auto instanceMask = f.buffer(sizeof(masks), masks);
    auto child = f.buffer(sizeof(childData), &childData);
    auto instances = f.buffer(2 * sizeof(MPSRayInstance));
    BVH top(f, 2, true);
    MPSRayGatherInstances gather{2, 2, 1, 0, 1};
    f.encode(cb, "mpsRayGatherInstances", gather, 2, 1, {{1, indexBuffer}, {2, transformBuffer},
        {3, instanceMask}, {4, child}, {5, bvh.bounds}, {6, instances}, {7, top.geometry}});
    top.build(f, cb, true);
    Fixture::complete(cb);

    std::array<InputRay, 4> inputs{{{}, {11, 8.5f, 11, 0, 0, 0, -2, 10},
                                        {29, 8.5f, 11, 0, 0, 0, -2, 10},
                                        {11, 8.5f, 11, 0, 0, 0, 0, 10}}};
    auto rays = f.buffer(sizeof(inputs), inputs.data());
    auto results = f.buffer(4 * sizeof(Result));
    MPSRayQuery q{3, 1, 3, 3, 3, top.leaves, 1, 2, 8, 8, 1, 8, 0, 12, 3};
    auto run = [&] {
        auto command = f.queue->commandBuffer();
        encodeQuery(f, command, bvh, q, rays, results, nullptr, nullptr, &top, instances);
        Fixture::complete(command);
        return static_cast<const Result*>(results->contents()) + 1;
    };
    auto hits = run();
    const auto world = [](V p, bool reflected) {
        return V{(reflected ? -2 : 2) * p.x + (reflected ? 30 : 10), 3 * p.y + 4, 2 * p.z + 1};
    };
    for (unsigned i = 0; i < 2; ++i) {
        auto transform = [&, i](V p) { return world(p, i != 0); };
        const V v0{0, 0, 2}, v2{2, 2, 2}, v3{0, 2, 2};
        const auto expected = bruteForce({{transform(v0), transform(v2), transform(v3)}},
                                         {{inputs[i + 1].x, 8.5, 11}, {0, 0, -2}, 0, 10});
        near(hits[i].distance, expected.distance, 1e-6, "instance distance");
        near(hits[i].u, 1 - expected.u, 1e-6, "quad coordinate U");
        near(hits[i].v, 1 - expected.v, 1e-6, "quad coordinate V");
        check(hits[i].instance == i && hits[i].buffer == 3 && hits[i].primitive == 0, "quad instance metadata");
    }
    check(hits[2].distance < 0, "zero direction rejected");
    q.cull = 2;
    hits = run();
    check(hits[0].distance < 0 && hits[1].distance < 0, "object-space winding with a reflected instance");

    q.cull = 0;
    for (uint32_t op = 0; op < 12; ++op) {
        q.maskOperator = op;
        auto passes = [&](uint32_t a) {
            uint32_t b = q.mask;
            const bool values[] = {bool(a & b), bool(~(a & b)), bool(a | b), bool(~(a | b)),
                bool(a ^ b), bool(~(a ^ b)), a < b, a <= b, a > b, a >= b, a == b, a != b};
            return values[op];
        };
        hits = run();
        for (unsigned i = 0; i < 2; ++i) {
            check((hits[i].distance >= 0) == (passes(masks[i]) && passes(mask)), "ray mask operator");
        }
    }

    // Refit both levels on one command buffer after moving the quad one unit.
    auto* mapped = static_cast<float*>(vertexBuffer->contents());
    for (unsigned i = 0; i < 4; ++i) mapped[4 * i + 2] += 1;
    cb = f.queue->commandBuffer();
    bvh.gather(f, cb, vertexBuffer, nullptr, primitiveMask, 1, 4, 0, 4, 3);
    bvh.update(f, cb, true, false);
    f.encode(cb, "mpsRayGatherInstances", gather, 2, 1, {{1, indexBuffer}, {2, transformBuffer},
        {3, instanceMask}, {4, child}, {5, bvh.bounds}, {6, instances}, {7, top.geometry}});
    top.update(f, cb, true, true);
    q.maskOperator = 0;
    encodeQuery(f, cb, bvh, q, rays, results, nullptr, nullptr, &top, instances);
    Fixture::complete(cb);
    near((static_cast<const Result*>(results->contents()) + 1)->distance, 2, 1e-6, "refit distance");

    const uint16_t selected[] = {65535, 1, 1, 0};
    const uint32_t count[] = {999, 2};
    auto selectedBuffer = f.buffer(sizeof(selected), selected);
    auto countBuffer = f.buffer(sizeof(count), count);
    q.indirect = 1;
    q.indexSize = 2;
    for (uint32_t type = 0; type < 4; ++type) {
        q.rayType = type;
        uint32_t words[24] = {};
        for (unsigned i = 0; i < 2; ++i) {
            auto* r = &words[8 * (i + 1)];
            std::memcpy(r, &inputs[i + 1], sizeof(InputRay));
            if (type == 2) r[3] = 8;
            if (type == 3) std::memmove(r + 3, r + 4, 3 * sizeof(uint32_t));
        }
        auto formatRays = f.buffer(sizeof(words), words);
        for (uint32_t format = 0; format < 9; ++format) {
            q.resultType = format;
            std::memset(results->contents(), 0x5a, results->length());
            cb = f.queue->commandBuffer();
            encodeQuery(f, cb, bvh, q, formatRays, results, selectedBuffer, countBuffer, &top, instances);
            Fixture::complete(cb);
            const auto* wordsOut = static_cast<const uint32_t*>(results->contents()) + 16;
            const auto* result = reinterpret_cast<const Result*>(wordsOut);
            near(result->distance, 2, 1e-6, "ray and result format distance");
            if (format > 0) check(wordsOut[1] == 0, "result primitive");
            if (format == 3 || format == 4) check(wordsOut[2] == 1, "result instance");
            if (format >= 5) check(wordsOut[2] == 3, "result buffer");
            if (format >= 7) check(wordsOut[3] == 1, "result buffer and instance");
            if (format == 2) {
                float uv[2];
                std::memcpy(uv, wordsOut + 2, sizeof(uv));
                near(uv[0], 0.75, 1e-6, "packed result U");
                near(uv[1], 0.75, 1e-6, "packed result V");
            }
            if (format == 4 || format == 6 || format == 8) near(result->u, 0.75, 1e-6, "result U");
            check(wordsOut[-8] == 0x5a5a5a5a && wordsOut[6] == 0x5a5a5a5a, "indexed write slot and stride");
        }
    }

    constexpr unsigned width = 3, height = 1;
    auto rayTexture = f.texture(PixelFormat::RGBA32Float, width, height, 2);
    auto resultTexture = f.texture(PixelFormat::RGBA32Float, width, height, 2);
    const uint32_t rayMask = 12;
    float packedMask;
    std::memcpy(&packedMask, &rayMask, 4);
    upload(rayTexture, width, height, 4, std::vector<float>{11, 8.5, 11, packedMask,
        29, 8.5, 11, packedMask, 0, 0, 11, packedMask});
    upload(rayTexture, width, height, 4, std::vector<float>{0, 0, -2, 10, 0, 0, -2, 10, 0, 0, -2, 10}, 1);
    q.width = width;
    q.height = height;
    q.rayType = 2;
    q.rayTextureChannels = 4;
    q.outputTextureChannels = 4;
    q.resultType = 8;
    cb = f.queue->commandBuffer();
    f.encode(cb, "mpsRayQueryTexture", q, width, height, {{5, bvh.geometry}, {6, bvh.bounds}, {7, bvh.order},
        {8, instances}, {9, top.bounds}, {10, top.order}}, {rayTexture, resultTexture});
    auto blit = cb->blitCommandEncoder();
    blit->synchronize(resultTexture);
    blit->endEncoding();
    Fixture::complete(cb);
    auto hits0 = read<float>(resultTexture, width, height, 4);
    auto hits1 = read<float>(resultTexture, width, height, 4, 1);
    near(hits0[0], 2, 1e-6, "texture hit");
    near(hits0[4], 2, 1e-6, "texture reflected hit");
    near(hits1[4], 0.75, 1e-6, "texture barycentrics");
    uint32_t instance;
    std::memcpy(&instance, &hits0[7], sizeof(instance));
    check(instance == 1 && hits0[8] < 0, "texture integer fields and miss");
    std::cout << "PASS transformed and reflected instances, refits, masks, indexed queries, four ray formats, nine result formats and array textures\n";
}

template<typename Pixel>
static void filtersForFormat(Fixture& f, PixelFormat colourFormat, unsigned channels) {
    constexpr unsigned width = 5, height = 3, pixels = width * height;
    auto tex = [&](PixelFormat format) { return f.texture(format, width, height); };
    auto source = tex(colourFormat), previous = tex(colourFormat), destination = tex(colourFormat);
    auto motion = tex(PixelFormat::RG32Float), depth = tex(PixelFormat::RGBA32Float), previousDepth = tex(PixelFormat::RGBA32Float);
    auto oldMoments = tex(PixelFormat::RG32Float), moments = tex(PixelFormat::RG32Float);
    auto oldCount = tex(PixelFormat::R32Uint), count = tex(PixelFormat::R32Uint);
    auto reprojected = tex(PixelFormat::RGBA32Float), variance = tex(PixelFormat::RGBA32Float), filtered = tex(PixelFormat::RGBA32Float);
    std::vector<Pixel> current(pixels * 4), history(pixels * 4);
    std::vector<float> velocity(pixels * 2), guide(pixels * 4), oldGuide(pixels * 4), historyMoments(pixels * 2);
    std::vector<uint32_t> historyCount(pixels, 4);
    for (unsigned i = 0; i < pixels; ++i) {
        for (unsigned c = 0; c < 4; ++c) {
            current[i * 4 + c] = Pixel((i + c + 1) / 16.0f);
            history[i * 4 + c] = Pixel((i + c + 5) / 16.0f);
        }
        velocity[i * 2] = 0.75f / width;
        guide[i * 4] = float(i % 3);
        guide[i * 4 + 3] = 1.0f;
        historyMoments[i * 2] = 0.25f;
        historyMoments[i * 2 + 1] = 0.125f;
    }
    oldGuide = guide;
    oldGuide[4 * 3] += 10;
    historyCount[5] = 0;
    historyCount[6] = 2;
    historyCount[8] = 7;
    velocity[2] = 0.25f / width;
    velocity[6] = 0.25f / width;
    upload(source, width, height, 4, current);
    upload(previous, width, height, 4, history);
    upload(motion, width, height, 2, velocity);
    upload(depth, width, height, 4, guide);
    upload(previousDepth, width, height, 4, oldGuide);
    upload(oldMoments, width, height, 2, historyMoments);
    upload(oldCount, width, height, 1, historyCount);

    auto cb = f.queue->commandBuffer();
    MPSTemporalAAParameters aa{width, height, 3, 0.1f};
    f.encode(cb, "mpsTemporalAA", aa, width, height, {}, {source, previous, motion, depth, destination});
    const bool exponential = channels != 2;
    MPSSVGFParameters p{width, height, exponential ? 3u : 1u, channels, 4, 1, 1, 2, 2, 1, 8, 4, 0.2f, 0.01f, 2, 1.33f, 1.2f};
    f.encode(cb, "mpsSVGFReproject", p, width, height, {}, {source, previous, oldMoments, oldCount, motion, depth,
        previousDepth, reprojected, moments, count});
    f.encode(cb, "mpsSVGFVariance", p, width, height, {}, {reprojected, moments, count, depth, variance});
    f.encode(cb, "mpsSVGFBilateral", p, width, height, {}, {variance, depth, filtered});
    auto blit = cb->blitCommandEncoder();
    for (auto texture : {destination, reprojected, moments, count, variance, filtered}) blit->synchronize(texture);
    blit->endEncoding();
    Fixture::complete(cb);

    auto taa = read<Pixel>(destination, width, height, 4);
    auto repro = read<float>(reprojected, width, height, 4);
    auto frame = read<uint32_t>(count, width, height, 1);
    auto lum = read<float>(moments, width, height, 2);
    auto var = read<float>(variance, width, height, 4);
    auto bilat = read<float>(filtered, width, height, 4);
    using Colour = std::array<double, 4>;
    std::array<Colour, pixels> reference{}, estimated{};
    std::array<std::array<double, 2>, pixels> referenceMoments{};
    std::array<unsigned, pixels> frames{};
    auto luminance = [channels](Colour colour) {
        if (channels == 1) return colour[0];
        return 0.2126 * colour[0] + 0.7152 * colour[1] + (channels == 3 ? 0.0722 * colour[2] : 0);
    };
    auto neighbours = [=](unsigned i, int radius, int spacing, auto body) {
        for (int dy = -radius; dy <= radius; ++dy) {
            for (int dx = -radius; dx <= radius; ++dx) {
                int x = int(i % width) + dx * spacing, y = int(i / width) + dy * spacing;
                if (0 <= x && x < int(width) && 0 <= y && y < int(height)) body(unsigned(y * width + x), dx, dy);
            }
        }
    };
    // The variance estimate and the bilateral filter repeat the border.
    auto clampedNeighbours = [=](unsigned i, int radius, int spacing, auto body) {
        for (int dy = -radius; dy <= radius; ++dy) {
            for (int dx = -radius; dx <= radius; ++dx) {
                int x = std::clamp(int(i % width) + dx * spacing, 0, int(width) - 1);
                int y = std::clamp(int(i / width) + dy * spacing, 0, int(height) - 1);
                body(unsigned(y * width + x), dx, dy);
            }
        }
    };
    auto gaussian = [](int dx, int dy, double sigma) { return std::exp(-(dx * dx + dy * dy) / (2 * sigma * sigma)); };
    auto depthWeight = [&](unsigned a, unsigned b) { return std::exp(-std::abs(double(guide[4 * a] - guide[4 * b]))); };
    for (unsigned i = 0; i < pixels; ++i) {
        unsigned x = i % width, nearest = i;
        neighbours(i, 1, 1, [&](unsigned j, int, int) {
            if (guide[4 * j] < guide[4 * nearest]) nearest = j;
        });
        double motionX = x ? double(velocity[2 * nearest]) * width : 0;
        for (unsigned c = 0; c < 4; ++c) {
            double before = history[4 * (x ? i - 1 : i) + c];
            double expected = c == 3 ? 1 : 0.1 * double(current[4 * i + c]) +
                0.9 * (motionX * before + (1 - motionX) * double(history[4 * i + c]));
            near(float(taa[4 * i + c]), float(Pixel(expected)), 1.1e-3, "temporal AA");
        }
        const double shift = double(velocity[2 * i]) * width;
        bool inside = x != 0 || shift <= 0.5;
        const unsigned old = x && shift > 0.5 ? i - 1 : i;
        bool valid = inside && historyCount[old] && std::exp(-std::abs(double(guide[4 * i] - oldGuide[4 * old]))) > 0.01;
        frames[i] = valid ? historyCount[old] + 1 : 1;
        double alpha = valid ? (exponential ? 0.2 : 1.0 / frames[i]) : 1;
        Colour value{};
        for (unsigned c = 0; c < channels; ++c) {
            value[c] = current[4 * i + c];
            const double before = x ? shift * double(history[4 * (i - 1) + c]) + (1 - shift) * double(history[4 * i + c])
                                    : double(history[4 * i + c]);
            reference[i][c] = alpha * value[c] + (1 - alpha) * before;
        }
        reference[i][3] = 1;
        double l = luminance(value);
        referenceMoments[i] = {alpha * l + (1 - alpha) * historyMoments[2 * old],
                              alpha * l * l + (1 - alpha) * historyMoments[2 * old + 1]};
        check(frame[i] == frames[i], "reprojected count");
        for (unsigned c = 0; c < 4; ++c) near(repro[4 * i + c], reference[i][c], 2e-6, "reprojected colour");
        for (unsigned c = 0; c < 2; ++c) near(lum[2 * i + c], referenceMoments[i][c], 2e-6, "reprojected moments");
    }
    for (unsigned i = 0; i < pixels; ++i) {
        auto m = referenceMoments[i];
        if (frames[i] < p.minimumFrames) {
            m = {};
            double total = 0;
            clampedNeighbours(i, 1, 1, [&](unsigned j, int dx, int dy) {
                double w = gaussian(dx, dy, 2) * depthWeight(i, j);
                total += w;
                for (unsigned c = 0; c < 2; ++c) m[c] += w * referenceMoments[j][c];
            });
            for (double& v : m) v /= total;
        }
        estimated[i] = reference[i];
        estimated[i][3] = 0;
        estimated[i][channels] = std::max(0.0, m[1] - m[0] * m[0]);
        for (unsigned c = 0; c < 4; ++c) near(var[4 * i + c], estimated[i][c], 2e-6, "estimated variance");
    }
    for (unsigned i = 0; i < pixels; ++i) {
        double smoothed = 0, scale = 0;
        clampedNeighbours(i, 1, 1, [&](unsigned j, int dx, int dy) {
            double w = gaussian(dx, dy, 1.33);
            scale += w;
            smoothed += w * estimated[j][channels];
        });
        double denominator = 4 * std::sqrt(smoothed / scale) + 1e-6;
        Colour sum{};
        double total = 0;
        clampedNeighbours(i, 2, 2, [&](unsigned j, int dx, int dy) {
            double difference = std::abs(luminance(estimated[i]) - luminance(estimated[j]));
            double w = gaussian(dx, dy, 1.2) * depthWeight(i, j) * std::exp(-difference / denominator);
            total += w;
            for (unsigned c = 0; c < channels; ++c) sum[c] += w * estimated[j][c];
            sum[channels] += w * w * estimated[j][channels];
        });
        for (unsigned c = 0; c < 4; ++c) {
            near(bilat[4 * i + c], sum[c] / (c == channels ? total * total : total), 2e-6, "bilateral filter");
        }
    }
    for (bool reset : {false, true}) {
        p.flags = reset ? 12 : 8;
        cb = f.queue->commandBuffer();
        f.encode(cb, "mpsSVGFReproject", p, width, height, {}, {source, previous, oldMoments, oldCount, motion, depth,
            previousDepth, reprojected, moments, count});
        blit = cb->blitCommandEncoder();
        for (auto texture : {reprojected, moments, count}) blit->synchronize(texture);
        blit->endEncoding();
        Fixture::complete(cb);
        auto carried = read<float>(reprojected, width, height, 4);
        auto carriedMoments = read<float>(moments, width, height, 2);
        auto carriedCount = read<uint32_t>(count, width, height, 1);
        for (unsigned i = 0; i < pixels; ++i) {
            check(carriedCount[i] == (reset ? 0 : historyCount[i]), "skipped pass frame history");
            for (unsigned c = 0; c < 4; ++c) near(carried[4 * i + c], reset ? 0 : history[4 * i + c], 0, "carried colour");
            for (unsigned c = 0; c < 2; ++c) near(carriedMoments[2 * i + c], reset ? 0 : historyMoments[2 * i + c], 0, "carried moments");
        }
    }
}

static void imageFilters(Fixture& f) {
    for (unsigned channels = 1; channels <= 3; ++channels) {
        filtersForFormat<float>(f, PixelFormat::RGBA32Float, channels);
        filtersForFormat<_Float16>(f, PixelFormat::RGBA16Float, channels);
    }
    std::cout << "PASS temporal AA, SVGF reprojection, variance and bilateral passes on 5x3 float32 and float16 textures\n";
}
