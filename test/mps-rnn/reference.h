// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#ifndef MPS_RNN_REFERENCE_H
#define MPS_RNN_REFERENCE_H

#include "../../src/MPSRNNShaderTypes.h"

#include <algorithm>
#include <cmath>
#include <numeric>
#include <vector>

using Values = std::vector<double>;
using Sequence = std::vector<Values>;

struct Model {
    RNNConfig config{};
    Values weights;

    Model(unsigned cell, unsigned input, unsigned output, bool half = false, bool diagonal = false,
          bool flip = false, unsigned spatial = 1, bool unit = false, bool minimal = false) {
        config.cell = cell;
        config.input = input;
        config.output = output;
        config.diagonal = diagonal;
        config.flip = flip;
        config.unitInput = unit;
        config.pnorm = cell == RNNGRU ? 1.65f : 1.0f;
        for (auto& weight : config.weights) weight.offset = UINT32_MAX;
        std::fill_n(config.slopes, 4, UINT32_MAX);
        unsigned gates = cell == RNNSingleGate ? 1 : cell + 2;
        for (unsigned g = 0; g < gates; ++g) {
            unsigned type = cell == RNNSingleGate || g == 2 ? 5 : 3;
            config.activation[g] = {type, 0.9f, 0.8f, 0.0f};
            for (unsigned kind = 0; kind < 4; ++kind) {
                if (kind == RNNWeightMemory && (cell == RNNSingleGate || (cell == RNNGRU && g != 2))) continue;
                if (kind == RNNWeightRecurrent && cell == RNNGRU && g == 2 && minimal) continue;
                unsigned taps = kind == RNNWeightBias || (kind == RNNWeightMemory && diagonal) ? 1 : spatial;
                unsigned columns = kind == RNNWeightBias || (kind == RNNWeightMemory && diagonal) ? 1 :
                    (kind == RNNWeightInput ? input : output) * taps * taps;
                config.weights[4 * g + kind] = {unsigned(weights.size()), columns, taps, taps, 1, 1, 1};
                for (unsigned j = 0; j < output * columns; ++j) {
                    double value = float(0.018 + double((17 * j + 7 * g + 11 * kind) % 21) / 340);
                    if (half) value = float(_Float16(value));
                    weights.push_back(value);
                }
            }
        }
        config.activation[4] = {5, 1.1f, 0.85f, 0.0f};
        config.count = unsigned(weights.size());
    }
};

struct RecurrentValue {
    Values hidden, cell;
};

static double neuron(CNNActivation a, double v) {
    switch (a.type) {
    case 3: return 1.0 / (1.0 + std::exp(-v));
    case 5: return a.a * std::tanh(a.b * v);
    default: return v;
    }
}

struct Geometry {
    unsigned width, height, images;
    unsigned sites() const { return width * height * images; }
};

static Values transform(const Model& m, unsigned slot, const Values& input, Geometry shape, unsigned features,
                        bool diagonal = false) {
    const auto& w = m.config.weights[slot];
    unsigned count = shape.sites(), output = m.config.output;
    Values result(count * output);
    if (w.offset == UINT32_MAX) return result;
    for (unsigned image = 0; image < shape.images; ++image) {
        for (unsigned y = 0; y < shape.height; ++y) {
            for (unsigned x = 0; x < shape.width; ++x) {
                unsigned sample = (image * shape.height + y) * shape.width + x;
                for (unsigned channel = 0; channel < output; ++channel) {
                    unsigned filter = w.offset + channel * w.columns;
                    if (diagonal) {
                        result[sample * output + channel] = input[sample * features + channel] * m.weights[filter];
                        continue;
                    }
                    for (unsigned ky = 0; ky < w.height; ++ky) {
                        for (unsigned kx = 0; kx < w.width; ++kx) {
                            int iy = int(y + ky) - int(w.height / 2);
                            int ix = int(x + kx) - int(w.width / 2);
                            if (ix < 0 || iy < 0 || ix >= int(shape.width) || iy >= int(shape.height)) continue;
                            unsigned neighbor = (image * shape.height + unsigned(iy)) * shape.width + unsigned(ix);
                            unsigned tap = filter + (ky * w.width + kx) * features;
                            result[sample * output + channel] += std::inner_product(
                                input.begin() + neighbor * features, input.begin() + (neighbor + 1) * features,
                                m.weights.begin() + tap, 0.0);
                        }
                    }
                }
            }
        }
    }
    return result;
}

static RecurrentValue referenceStep(const Model& m, const Values& x, const RecurrentValue& old, Geometry shape, unsigned active) {
    unsigned out = m.config.output;
    auto gate = [&](unsigned g, const Values& h, const Values* memory, const Values* gatedInput = nullptr) {
        Values v = m.config.unitInput ? x : transform(m, 4 * g, x, shape, m.config.input);
        auto u = transform(m, 4 * g + 1, h, shape, out);
        Values p(v.size());
        if (memory) p = transform(m, 4 * g + 2, *memory, shape, out, m.config.diagonal);
        else if (gatedInput) p = transform(m, 4 * g + 2, *gatedInput, shape, out);
        unsigned bias = m.config.weights[4 * g + 3].offset;
        for (unsigned i = 0; i < v.size(); ++i) {
            v[i] = neuron(m.config.activation[g], v[i] + u[i] + p[i] +
                (bias == UINT32_MAX ? 0 : m.weights[bias + i % out]));
        }
        return v;
    };

    RecurrentValue next = old;
    if (m.config.cell == RNNSingleGate) {
        auto h = gate(0, old.hidden, nullptr);
        std::copy_n(h.begin(), active * out, next.hidden.begin());
    } else if (m.config.cell == RNNGRU) {
        auto z = gate(0, old.hidden, nullptr), r = gate(1, old.hidden, nullptr);
        auto reset = old.hidden, update = old.hidden;
        for (unsigned i = 0; i < reset.size(); ++i) {
            reset[i] *= r[i];
            update[i] *= z[i];
        }
        auto h = gate(2, reset, nullptr, &update);
        for (unsigned i = 0; i < active * out; ++i) {
            double coefficient = std::pow(1 - std::pow(z[i], m.config.pnorm), 1.0 / m.config.pnorm);
            next.hidden[i] = m.config.flip ? z[i] * h[i] + coefficient * old.hidden[i]
                                           : coefficient * h[i] + z[i] * old.hidden[i];
        }
    } else {
        auto input = gate(0, old.hidden, &old.cell), forget = gate(1, old.hidden, &old.cell);
        auto candidate = gate(2, old.hidden, &old.cell);
        for (unsigned i = 0; i < active * out; ++i) next.cell[i] = forget[i] * old.cell[i] + input[i] * candidate[i];
        auto output = gate(3, old.hidden, &next.cell);
        for (unsigned i = 0; i < active * out; ++i) next.hidden[i] = output[i] * neuron(m.config.activation[4], next.cell[i]);
    }
    return next;
}

static std::vector<RecurrentValue> reference(const Model& m, const Sequence& inputs, Geometry shape,
                                             const std::vector<unsigned>& active, bool reverse = false,
                                             RecurrentValue state = {}) {
    unsigned size = shape.sites() * m.config.output;
    if (state.hidden.empty()) state = {Values(size), Values(size)};
    std::vector<RecurrentValue> output(inputs.size());
    for (unsigned i = 0; i < inputs.size(); ++i) {
        unsigned t = reverse ? unsigned(inputs.size()) - i - 1 : i;
        state = referenceStep(m, inputs[t], state, shape, active[t]);
        output[t] = state;
    }
    return output;
}
#endif
