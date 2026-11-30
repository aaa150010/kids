#include "bath_fluid_world.h"
#include <Box2D/Box2D.h>
#include <godot_cpp/classes/marshalls.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/array.hpp>
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <limits>
#include <set>
#include <stdexcept>
#include <unordered_map>
#include <unordered_set>
#include <vector>

using namespace godot;

namespace {

constexpr int SNAPSHOT_VERSION = 1;
constexpr int MAX_PARTICLES = 8000;
constexpr int CHUNK_SIZE = 16;
constexpr double FIXED_DELTA = 1.0 / 60.0;
constexpr float GRID_EPSILON = 0.00001f;
constexpr uint8_t AIR = 0;
constexpr uint8_t DIRT = 1;
constexpr uint8_t ROCK = 2;
constexpr uint8_t ALGAE = 3;
constexpr uint8_t HEAT = 4;
constexpr uint8_t ICE = 5;

bool finite_number(const Variant &value) {
    return (value.get_type() == Variant::FLOAT || value.get_type() == Variant::INT) &&
        std::isfinite(static_cast<double>(value));
}

double number(const Dictionary &source, const char *key, double fallback, double minimum, double maximum) {
    Variant value = source.get(key, fallback);
    if (!finite_number(value)) {
        throw std::runtime_error(std::string("Non-finite numeric field: ") + key);
    }
    double result = value;
    if (result < minimum || result > maximum) {
        throw std::runtime_error(std::string("Numeric field out of bounds: ") + key);
    }
    return result;
}

int integer(const Dictionary &source, const char *key, int fallback, int minimum, int maximum) {
    double result = number(source, key, fallback, minimum, maximum);
    if (std::floor(result) != result) {
        throw std::runtime_error(std::string("Expected integer: ") + key);
    }
    return static_cast<int>(result);
}

Dictionary object(const Dictionary &source, const char *key, bool required = false) {
    Variant value = source.get(key, Dictionary());
    if (value.get_type() != Variant::DICTIONARY || (required && !source.has(key))) {
        throw std::runtime_error(std::string("Expected object: ") + key);
    }
    return value;
}

Array list(const Dictionary &source, const char *key, int maximum) {
    Variant value = source.get(key, Array());
    if (value.get_type() != Variant::ARRAY) {
        throw std::runtime_error(std::string("Expected array: ") + key);
    }
    Array result = value;
    if (result.size() > maximum) {
        throw std::runtime_error(std::string("Array too large: ") + key);
    }
    return result;
}

bool boolean(const Dictionary &source, const char *key, bool fallback) {
    Variant value = source.get(key, fallback);
    if (value.get_type() != Variant::BOOL) {
        throw std::runtime_error(std::string("Expected boolean: ") + key);
    }
    return value;
}

std::string identifier(const Dictionary &source, const char *key) {
    Variant value = source.get(key, String());
    if (value.get_type() != Variant::STRING) {
        throw std::runtime_error("Expected string identifier");
    }
    String text = value;
    if (text.is_empty() || text.length() > 128) {
        throw std::runtime_error("Invalid identifier");
    }
    return text.utf8().get_data();
}

uint8_t terrain_material(const String &name) {
    if (name == "air") return AIR;
    if (name == "dirt") return DIRT;
    if (name == "rock") return ROCK;
    if (name == "algae") return ALGAE;
    if (name == "heat") return HEAT;
    if (name == "ice") return ICE;
    throw std::runtime_error("Unknown terrain material");
}

float distance_squared(b2Vec2 first, b2Vec2 second) {
    return (first - second).LengthSquared();
}

float segment_distance_squared(b2Vec2 point, b2Vec2 start, b2Vec2 end) {
    b2Vec2 direction = end - start;
    float denominator = direction.LengthSquared();
    float amount = denominator > 0 ? b2Clamp(b2Dot(point - start, direction) / denominator, 0.0f, 1.0f) : 0;
    return distance_squared(point, start + amount * direction);
}

Array counters(const std::array<int, 5> &values) {
    Array result;
    for (int value : values) result.append(value);
    return result;
}

void read_counters(const Dictionary &source, const char *key, std::array<int, 5> &target) {
    Array values = list(source, key, 5);
    if (values.size() != 5) throw std::runtime_error("Invalid counter length");
    for (int index = 0; index < 5; ++index) {
        if (!finite_number(values[index])) throw std::runtime_error("Invalid counter");
        double value = values[index];
        if (value < 0 || value > 10000000 || std::floor(value) != value) throw std::runtime_error("Invalid counter value");
        target[index] = static_cast<int>(value);
    }
}

void write_u32(PackedByteArray &target, uint32_t value) {
    for (int shift = 0; shift < 32; shift += 8) target.append(static_cast<uint8_t>(value >> shift));
}

uint32_t read_u32(const PackedByteArray &source, int &cursor) {
    if (cursor < 0 || cursor + 4 > source.size()) throw std::runtime_error("Truncated particle buffer");
    uint32_t result = 0;
    for (int shift = 0; shift < 32; shift += 8) result |= uint32_t(source[cursor++]) << shift;
    return result;
}

void write_float(PackedByteArray &target, float value) {
    uint32_t bits;
    std::memcpy(&bits, &value, sizeof(bits));
    write_u32(target, bits);
}

float read_float(const PackedByteArray &source, int &cursor) {
    uint32_t bits = read_u32(source, cursor);
    float result;
    std::memcpy(&result, &bits, sizeof(result));
    if (!std::isfinite(result)) throw std::runtime_error("Invalid particle float");
    return result;
}

PackedByteArray decode_bytes(const Dictionary &source, const char *key, int maximum_bytes) {
    Variant value = source.get(key, String());
    if (value.get_type() != Variant::STRING) throw std::runtime_error("Expected Base64 string");
    String encoded = value;
    if (encoded.length() > ((maximum_bytes + 2) / 3) * 4) throw std::runtime_error("Base64 too large");
    PackedByteArray decoded = Marshalls::get_singleton()->base64_to_raw(encoded);
    if (decoded.size() > maximum_bytes || Marshalls::get_singleton()->raw_to_base64(decoded) != encoded) {
        throw std::runtime_error("Invalid Base64 encoding");
    }
    return decoded;
}

}

struct BathFluidWorld::State {
    struct Particle {
        int material = 0;
        uint32_t wet_until = 240;
        uint32_t pipe_until = 0;
    };

    struct Device {
        std::string id;
        std::string type;
        float x = 0;
        float y = 0;
        float width = 0;
        float height = 0;
        float target_x = 0;
        float target_y = 0;
        float strength = 1;
        bool open = true;
        b2Body *body = nullptr;
    };

    struct Sample {
        int id;
        b2ParticleSystem *system;
        int index;
        b2Vec2 position;
        b2Vec2 velocity;
    };

    Dictionary level;
    Dictionary tuning;
    float width = 12;
    float height = 18;
    int grid_width = 192;
    int grid_height = 288;
    float cell_width = 0.0625f;
    float cell_height = 0.0625f;
    float radius = 0.055f;
    int max_particles = 6000;
    float dig_radius = 0.24f;
    float reaction_radius = 0.14f;
    float tool_radius = 0.65f;
    int dropper_count = 24;
    int mud_dry_ticks = 240;
    int max_catchup_steps = 6;
    int particle_iterations = 2;
    int velocity_iterations = 8;
    int position_iterations = 3;
    int vacuum_ticks = 45;
    float vacuum_strength = 18;
    uint32_t tick = 0;
    int next_id = 1;
    int terrain_revision = 0;
    int transformed = 0;
    int external_added = 0;
    double accumulator = 0;
    std::array<int, 5> reservoir{};
    std::array<int, 5> removed_by_reaction{};
    std::array<int, 5> removed_by_tool{};
    std::array<int, 5> initial_counts{};
    std::vector<uint8_t> terrain;
    std::set<int> dirty_chunks;
    std::unordered_map<int, b2Body *> chunks;
    std::unordered_map<int, Particle> particles;
    std::vector<Device> devices;
    std::unique_ptr<b2World> world;
    b2ParticleSystem *liquid = nullptr;
    b2ParticleSystem *steam = nullptr;
    b2Vec2 vacuum_point{0, 0};
    uint32_t vacuum_until = 0;
    std::vector<int> last_teleported_ids;

    bool in_world(b2Vec2 point) const {
        return std::isfinite(point.x) && std::isfinite(point.y) &&
            point.x >= 0 && point.y >= 0 && point.x <= width && point.y <= height;
    }

    bool contains(const Device &device, b2Vec2 point) const {
        return point.x >= device.x && point.x <= device.x + device.width &&
            point.y >= device.y && point.y <= device.y + device.height;
    }

    int offset(int column, int row) const {
        return row * grid_width + column;
    }

    bool valid_cell(int column, int row) const {
        return column >= 0 && row >= 0 && column < grid_width && row < grid_height;
    }

    uint8_t cell(int column, int row) const {
        return valid_cell(column, row) ? terrain[offset(column, row)] : ROCK;
    }

    void mark_dirty(int column, int row) {
        int chunk_columns = (grid_width + CHUNK_SIZE - 1) / CHUNK_SIZE;
        for (int row_delta = -1; row_delta <= 1; ++row_delta) {
            for (int column_delta = -1; column_delta <= 1; ++column_delta) {
                int neighbor_column = column + column_delta;
                int neighbor_row = row + row_delta;
                if (valid_cell(neighbor_column, neighbor_row)) {
                    dirty_chunks.insert((neighbor_row / CHUNK_SIZE) * chunk_columns + neighbor_column / CHUNK_SIZE);
                }
            }
        }
    }

    bool change_cell(int column, int row, uint8_t material) {
        if (!valid_cell(column, row) || terrain[offset(column, row)] == material) return false;
        terrain[offset(column, row)] = material;
        mark_dirty(column, row);
        ++terrain_revision;
        return true;
    }

    void rebuild_collisions() {
        int chunk_columns = (grid_width + CHUNK_SIZE - 1) / CHUNK_SIZE;
        for (int chunk : dirty_chunks) {
            auto previous = chunks.find(chunk);
            if (previous != chunks.end()) {
                world->DestroyBody(previous->second);
                chunks.erase(previous);
            }
            int start_column = (chunk % chunk_columns) * CHUNK_SIZE;
            int start_row = (chunk / chunk_columns) * CHUNK_SIZE;
            int end_column = std::min(grid_width, start_column + CHUNK_SIZE);
            int end_row = std::min(grid_height, start_row + CHUNK_SIZE);
            b2Body *body = nullptr;
            auto edge = [&](b2Vec2 start, b2Vec2 end) {
                if (!body) {
                    b2BodyDef definition;
                    body = world->CreateBody(&definition);
                }
                b2EdgeShape shape;
                shape.Set(start, end);
                body->CreateFixture(&shape, 0);
            };
            for (int row = start_row; row < end_row; ++row) {
                for (int side = 0; side < 2; ++side) {
                    int column = start_column;
                    while (column < end_column) {
                        auto boundary = [&](int value) {
                            return cell(value, row) != AIR && cell(value, row + (side == 0 ? -1 : 1)) == AIR;
                        };
                        if (!boundary(column)) { ++column; continue; }
                        int first = column++;
                        while (column < end_column && boundary(column)) ++column;
                        float line = (row + side) * cell_height;
                        edge(b2Vec2(first * cell_width, line), b2Vec2(column * cell_width, line));
                    }
                }
            }
            for (int column = start_column; column < end_column; ++column) {
                for (int side = 0; side < 2; ++side) {
                    int row = start_row;
                    while (row < end_row) {
                        auto boundary = [&](int value) {
                            return cell(column, value) != AIR && cell(column + (side == 0 ? -1 : 1), value) == AIR;
                        };
                        if (!boundary(row)) { ++row; continue; }
                        int first = row++;
                        while (row < end_row && boundary(row)) ++row;
                        float line = (column + side) * cell_width;
                        edge(b2Vec2(line, first * cell_height), b2Vec2(line, row * cell_height));
                    }
                }
            }
            if (body) chunks[chunk] = body;
        }
        dirty_chunks.clear();
    }

    void create_world() {
        float gravity = static_cast<float>(number(tuning, "gravity", 9.8, -30, 30));
        if (std::abs(gravity) < 0.1f) throw std::runtime_error("Gravity must not be zero");
        world = std::make_unique<b2World>(b2Vec2(0, gravity));
        b2ParticleSystemDef liquid_definition;
        liquid_definition.radius = radius;
        liquid_definition.maxCount = max_particles;
        liquid_definition.destroyByAge = false;
        liquid_definition.strictContactCheck = true;
        liquid_definition.density = static_cast<float>(number(tuning, "density", 1, 0.1, 10));
        liquid_definition.dampingStrength = static_cast<float>(number(tuning, "damping", 0.2, 0, 1));
        liquid_definition.viscousStrength = 0.4f;
        liquid_definition.surfaceTensionPressureStrength = static_cast<float>(number(tuning, "surfaceTension", 0.15, 0, 1));
        liquid_definition.surfaceTensionNormalStrength = liquid_definition.surfaceTensionPressureStrength;
        liquid = world->CreateParticleSystem(&liquid_definition);
        b2ParticleSystemDef steam_definition = liquid_definition;
        steam_definition.gravityScale = -0.35f;
        steam_definition.dampingStrength = 0.8f;
        steam = world->CreateParticleSystem(&steam_definition);
        b2BodyDef boundary_definition;
        b2Body *boundary = world->CreateBody(&boundary_definition);
        b2PolygonShape wall;
        wall.SetAsBox(0.1f, height / 2 + 0.2f, b2Vec2(-0.1f, height / 2), 0);
        boundary->CreateFixture(&wall, 0);
        wall.SetAsBox(0.1f, height / 2 + 0.2f, b2Vec2(width + 0.1f, height / 2), 0);
        boundary->CreateFixture(&wall, 0);
        wall.SetAsBox(width / 2 + 0.2f, 0.1f, b2Vec2(width / 2, -0.1f), 0);
        boundary->CreateFixture(&wall, 0);
        wall.SetAsBox(width / 2 + 0.2f, 0.1f, b2Vec2(width / 2, height + 0.1f), 0);
        boundary->CreateFixture(&wall, 0);
        int chunk_columns = (grid_width + CHUNK_SIZE - 1) / CHUNK_SIZE;
        int chunk_rows = (grid_height + CHUNK_SIZE - 1) / CHUNK_SIZE;
        for (int chunk = 0; chunk < chunk_columns * chunk_rows; ++chunk) dirty_chunks.insert(chunk);
        rebuild_collisions();
        for (Device &device : devices) {
            if (device.type != "gate") continue;
            b2BodyDef gate_definition;
            device.body = world->CreateBody(&gate_definition);
            b2PolygonShape gate_shape;
            gate_shape.SetAsBox(device.width / 2, device.height / 2,
                b2Vec2(device.x + device.width / 2, device.y + device.height / 2), 0);
            device.body->CreateFixture(&gate_shape, 0);
            device.body->SetActive(!device.open);
        }
    }

    uint32_t material_flags(int material) const {
        if (material == 2) return b2_waterParticle;
        return material == 3 || material == 4 ? b2_viscousParticle | b2_tensileParticle : b2_tensileParticle;
    }

    b2ParticleColor material_color(int material) const {
        static const std::array<b2ParticleColor, 5> colors = {
            b2ParticleColor(43, 150, 230, 255), b2ParticleColor(146, 70, 191, 255),
            b2ParticleColor(211, 226, 242, 210), b2ParticleColor(100, 165, 49, 255),
            b2ParticleColor(156, 111, 67, 255)};
        return colors[material];
    }

    bool add_particle(int id, int material, b2Vec2 position, b2Vec2 velocity, uint32_t wet_until, uint32_t pipe_until) {
        if ((static_cast<int>(particles.size()) >= max_particles && particles.count(id) == 0) || !in_world(position) || id < 1 || id > 16000000) return false;
        b2ParticleDef definition;
        definition.position = position;
        definition.velocity = velocity;
        definition.flags = material_flags(material);
        definition.color = material_color(material);
        definition.userData = reinterpret_cast<void *>(static_cast<uintptr_t>(id));
        b2ParticleSystem *system = material == 2 ? steam : liquid;
        int index = system->CreateParticle(definition);
        if (index == b2_invalidParticleIndex) return false;
        particles[id] = Particle{material, wet_until, pipe_until};
        next_id = std::max(next_id, id + 1);
        return true;
    }

    std::vector<Sample> samples() const {
        std::vector<Sample> result;
        result.reserve(particles.size());
        for (b2ParticleSystem *system : {liquid, steam}) {
            const b2Vec2 *positions = system->GetPositionBuffer();
            const b2Vec2 *velocities = system->GetVelocityBuffer();
            void *const *user_data = system->GetUserDataBuffer();
            const uint32 *flags = system->GetFlagsBuffer();
            for (int index = 0; index < system->GetParticleCount(); ++index) {
                int id = static_cast<int>(reinterpret_cast<uintptr_t>(user_data[index]));
                auto found = particles.find(id);
                if ((flags[index] & b2_zombieParticle) != 0 || found == particles.end()) continue;
                if ((found->second.material == 2) != (system == steam)) continue;
                result.push_back(Sample{id, system, index, positions[index], velocities[index]});
            }
        }
        std::sort(result.begin(), result.end(), [](const Sample &first, const Sample &second) { return first.id < second.id; });
        return result;
    }

    void erase_sample(const Sample &sample, int reason) {
        auto found = particles.find(sample.id);
        if (found == particles.end()) return;
        int material = found->second.material;
        if (reason == 1) ++removed_by_reaction[material];
        if (reason == 2) ++removed_by_tool[material];
        if (reason == 3) ++reservoir[material];
        sample.system->DestroyParticle(sample.index, false);
        particles.erase(found);
    }

    bool convert_sample(const Sample &sample, int material) {
        auto found = particles.find(sample.id);
        if (found == particles.end() || found->second.material == material) return false;
        if ((material == 2) == (found->second.material == 2)) {
            found->second.material = material;
            found->second.wet_until = tick + mud_dry_ticks;
            sample.system->SetParticleFlags(sample.index, material_flags(material));
            sample.system->GetColorBuffer()[sample.index] = material_color(material);
        } else {
            Particle previous = found->second;
            if (!add_particle(sample.id, material, sample.position, sample.velocity, tick + mud_dry_ticks, previous.pipe_until)) return false;
            sample.system->DestroyParticle(sample.index, false);
        }
        ++transformed;
        return true;
    }

    void explode(b2Vec2 center) {
        float blast_radius = 0.55f;
        int start_column = std::max(0, static_cast<int>((center.x - blast_radius) / cell_width));
        int end_column = std::min(grid_width - 1, static_cast<int>((center.x + blast_radius) / cell_width));
        int start_row = std::max(0, static_cast<int>((center.y - blast_radius) / cell_height));
        int end_row = std::min(grid_height - 1, static_cast<int>((center.y + blast_radius) / cell_height));
        for (int row = start_row; row <= end_row; ++row) {
            for (int column = start_column; column <= end_column; ++column) {
                b2Vec2 point((column + 0.5f) * cell_width, (row + 0.5f) * cell_height);
                if (cell(column, row) == DIRT && distance_squared(point, center) < blast_radius * blast_radius) change_cell(column, row, AIR);
            }
        }
        for (const Sample &sample : samples()) {
            b2Vec2 displacement = sample.position - center;
            float distance = displacement.Normalize();
            if (distance > 0.001f && distance < 1.0f) {
                sample.system->ParticleApplyLinearImpulse(sample.index, (0.018f * (1.0f - distance)) * displacement);
            }
        }
    }

    void react() {
        std::vector<Sample> current = samples();
        std::unordered_map<int64_t, std::vector<size_t>> neighbors;
        std::vector<b2Vec2> blasts;
        float interaction = std::max(reaction_radius, radius * 2.2f);
        auto spatial_key = [](int column, int row) { return (int64_t(row) << 32) | uint32_t(column); };
        for (size_t index = 0; index < current.size(); ++index) {
            b2Vec2 point = current[index].position;
            neighbors[spatial_key(static_cast<int>(point.x / interaction), static_cast<int>(point.y / interaction))].push_back(index);
        }
        for (size_t first_index = 0; first_index < current.size(); ++first_index) {
            const Sample &first = current[first_index];
            int column = static_cast<int>(first.position.x / interaction);
            int row = static_cast<int>(first.position.y / interaction);
            for (int row_delta = -1; row_delta <= 1; ++row_delta) {
                for (int column_delta = -1; column_delta <= 1; ++column_delta) {
                    auto bucket = neighbors.find(spatial_key(column + column_delta, row + row_delta));
                    if (bucket == neighbors.end()) continue;
                    for (size_t second_index : bucket->second) {
                        if (second_index <= first_index) continue;
                        const Sample &second = current[second_index];
                        auto first_meta = particles.find(first.id);
                        auto second_meta = particles.find(second.id);
                        if (first_meta == particles.end() || second_meta == particles.end()) continue;
                        if (distance_squared(first.position, second.position) > interaction * interaction) continue;
                        int first_material = first_meta->second.material;
                        int second_material = second_meta->second.material;
                        if ((first_material == 0 && second_material == 1) || (first_material == 1 && second_material == 0)) {
                            convert_sample(first_material == 0 ? first : second, 1);
                        } else if ((first_material == 3 && (second_material == 0 || second_material == 1 || second_material == 4)) ||
                                (second_material == 3 && (first_material == 0 || first_material == 1 || first_material == 4))) {
                            bool blast = first_material == 1 || second_material == 1;
                            erase_sample(first, 1);
                            erase_sample(second, 1);
                            if (blast) {
                                b2Vec2 center = 0.5f * (first.position + second.position);
                                bool overlapping = std::any_of(blasts.begin(), blasts.end(), [&](b2Vec2 previous) {
                                    return distance_squared(previous, center) < 0.16f;
                                });
                                if (!overlapping) blasts.push_back(center);
                            }
                        } else if (first_material == 4 && (second_material == 0 || second_material == 1 || second_material == 2)) {
                            first_meta->second.wet_until = tick + mud_dry_ticks;
                        } else if (second_material == 4 && (first_material == 0 || first_material == 1 || first_material == 2)) {
                            second_meta->second.wet_until = tick + mud_dry_ticks;
                        }
                    }
                }
            }
        }
        for (b2Vec2 center : blasts) explode(center);
        for (const Sample &sample : current) {
            auto found = particles.find(sample.id);
            if (found == particles.end()) continue;
            int material = found->second.material;
            int column = static_cast<int>(sample.position.x / cell_width);
            int row = static_cast<int>(sample.position.y / cell_height);
            bool reacted = false;
            int columns = std::min(4, static_cast<int>(std::ceil(radius * 1.5f / cell_width)));
            int rows = std::min(4, static_cast<int>(std::ceil(radius * 1.5f / cell_height)));
            for (int row_delta = -rows; row_delta <= rows && !reacted; ++row_delta) {
                for (int column_delta = -columns; column_delta <= columns && !reacted; ++column_delta) {
                    int target_column = column + column_delta;
                    int target_row = row + row_delta;
                    if (!valid_cell(target_column, target_row)) continue;
                    uint8_t solid = cell(target_column, target_row);
                    if (solid == HEAT && (material == 0 || material == 1)) {
                        reacted = convert_sample(sample, 2);
                    } else if (solid == ICE && material == 2) {
                        reacted = convert_sample(sample, 0);
                    } else if ((solid == DIRT || solid == HEAT) && material == 3 && tick % 4 == static_cast<uint32_t>(sample.id % 4)) {
                        change_cell(target_column, target_row, AIR);
                        reacted = true;
                    } else if (solid == ALGAE && (material == 1 || material == 3)) {
                        change_cell(target_column, target_row, material == 3 ? ROCK : AIR);
                        erase_sample(sample, 1);
                        reacted = true;
                    } else if (solid == ALGAE && material == 0 && tick % 18 == static_cast<uint32_t>(sample.id % 18)) {
                        static const int offsets[4][2] = {{0, -1}, {-1, 0}, {1, 0}, {0, 1}};
                        for (const auto &direction : offsets) {
                            int growth_column = target_column + direction[0];
                            int growth_row = target_row + direction[1];
                            if (cell(growth_column, growth_row) == AIR) {
                                change_cell(growth_column, growth_row, ALGAE);
                                erase_sample(sample, 1);
                                reacted = true;
                                break;
                            }
                        }
                    }
                }
            }
            found = particles.find(sample.id);
            if (found != particles.end() && found->second.material == 4 && tick >= found->second.wet_until &&
                    sample.velocity.LengthSquared() < 0.25f && cell(column, row) == AIR) {
                change_cell(column, row, DIRT);
                erase_sample(sample, 1);
            }
        }
    }

    void fixed_step() {
        rebuild_collisions();
        for (const Sample &sample : samples()) {
            auto found = particles.find(sample.id);
            if (found == particles.end()) continue;
            for (const Device &device : devices) {
                if (!device.open || !contains(device, sample.position)) continue;
                if (device.type == "fan") {
                    b2Vec2 direction(device.target_x - device.x - device.width / 2,
                        device.target_y - device.y - device.height / 2);
                    if (direction.Normalize() < 0.001f) direction.Set(0, -1);
                    sample.system->ParticleApplyForce(sample.index, (device.strength * 0.015f) * direction);
                } else if (device.type == "pipe" && tick >= found->second.pipe_until) {
                    sample.system->GetPositionBuffer()[sample.index].Set(device.target_x, device.target_y);
                    found->second.pipe_until = tick + 30;
                    last_teleported_ids.push_back(sample.id);
                }
            }
            if (tick < vacuum_until) {
                b2Vec2 direction = vacuum_point - sample.position;
                float distance = direction.Normalize();
                if (distance < radius * 2) {
                    erase_sample(sample, 3);
                } else if (distance < tool_radius * 2) {
                    sample.system->ParticleApplyForce(sample.index, (vacuum_strength * 0.006666667f * (1.0f - distance / (tool_radius * 2))) * direction);
                }
            }
        }
        world->Step(static_cast<float>(FIXED_DELTA), velocity_iterations, position_iterations, particle_iterations);
        ++tick;
        react();
    }
};

namespace {

void validate_rectangle(const Dictionary &rectangle, float world_width, float world_height,
        float &position_x, float &position_y, float &rectangle_width, float &rectangle_height) {
    position_x = static_cast<float>(number(rectangle, "x", 0, 0, world_width));
    position_y = static_cast<float>(number(rectangle, "y", 0, 0, world_height));
    rectangle_width = static_cast<float>(number(rectangle, "width", 0, 0.001, world_width));
    rectangle_height = static_cast<float>(number(rectangle, "height", 0, 0.001, world_height));
    if (position_x + rectangle_width > world_width + 0.0001f || position_y + rectangle_height > world_height + 0.0001f) {
        throw std::runtime_error("Rectangle extends outside the world");
    }
}

std::unique_ptr<BathFluidWorld::State> prepare_state(const Dictionary &level, const Dictionary &tuning, bool spawn) {
    auto candidate = std::make_unique<BathFluidWorld::State>();
    candidate->level = level.duplicate(true);
    candidate->tuning = tuning.duplicate(true);
    Dictionary dimensions = object(level, "world", true);
    candidate->width = static_cast<float>(number(dimensions, "width", 12, 4, 40));
    candidate->height = static_cast<float>(number(dimensions, "height", 18, 4, 80));
    candidate->grid_width = integer(dimensions, "gridWidth", 192, 32, 512);
    candidate->grid_height = integer(dimensions, "gridHeight", 288, 32, 1024);
    if (candidate->grid_width * candidate->grid_height > 262144) throw std::runtime_error("Terrain grid too large");
    candidate->cell_width = candidate->width / candidate->grid_width;
    candidate->cell_height = candidate->height / candidate->grid_height;
    candidate->radius = static_cast<float>(number(tuning, "particleRadius", 0.055, 0.025, 0.16));
    candidate->max_particles = integer(tuning, "maxParticles", 6000, 64, MAX_PARTICLES);
    candidate->dig_radius = static_cast<float>(number(tuning, "digRadius", 0.24, 0.05, 1.5));
    candidate->reaction_radius = static_cast<float>(number(tuning, "reactionRadius", 0.14, 0.05, 0.4));
    candidate->tool_radius = static_cast<float>(number(tuning, "toolRadius", 0.65, 0.15, 2));
    candidate->dropper_count = integer(tuning, "dropperCount", 24, 1, 120);
    candidate->mud_dry_ticks = integer(tuning, "mudDryTicks", 240, 60, 1800);
    candidate->max_catchup_steps = integer(tuning, "maxCatchupSteps", 6, 1, 12);
    candidate->particle_iterations = integer(tuning, "particleIterations", 2, 1, 8);
    candidate->velocity_iterations = integer(tuning, "velocityIterations", 8, 1, 20);
    candidate->position_iterations = integer(tuning, "positionIterations", 3, 1, 20);
    candidate->vacuum_ticks = static_cast<int>(number(tuning, "vacuumSeconds", 0.75, 0.1, 5) * 60);
    candidate->vacuum_strength = static_cast<float>(number(tuning, "vacuumStrength", 18, 0.1, 100));
    if (integer(tuning, "physicsHz", 60, 60, 60) != 60) throw std::runtime_error("Unsupported physics tick");
    Dictionary terrain = object(level, "terrain", true);
    uint8_t fill = terrain_material(terrain.get("fill", "dirt"));
    candidate->terrain.assign(candidate->grid_width * candidate->grid_height, fill);
    Array rectangles = list(terrain, "rectangles", 512);
    for (int rectangle_index = 0; rectangle_index < rectangles.size(); ++rectangle_index) {
        Variant raw = rectangles[rectangle_index];
        if (raw.get_type() != Variant::DICTIONARY) throw std::runtime_error("Invalid terrain rectangle");
        Dictionary rectangle = raw;
        float position_x, position_y, rectangle_width, rectangle_height;
        validate_rectangle(rectangle, candidate->width, candidate->height, position_x, position_y, rectangle_width, rectangle_height);
        uint8_t material = terrain_material(rectangle.get("material", "air"));
        int first_column = std::max(0, static_cast<int>(std::floor((position_x + GRID_EPSILON) / candidate->cell_width)));
        int last_column = std::min(candidate->grid_width, static_cast<int>(std::ceil((position_x + rectangle_width - GRID_EPSILON) / candidate->cell_width)));
        int first_row = std::max(0, static_cast<int>(std::floor((position_y + GRID_EPSILON) / candidate->cell_height)));
        int last_row = std::min(candidate->grid_height, static_cast<int>(std::ceil((position_y + rectangle_height - GRID_EPSILON) / candidate->cell_height)));
        for (int row = first_row; row < last_row; ++row) {
            for (int column = first_column; column < last_column; ++column) candidate->terrain[candidate->offset(column, row)] = material;
        }
    }
    std::unordered_set<std::string> identifiers;
    Array devices = list(level, "devices", 128);
    for (int device_index = 0; device_index < devices.size(); ++device_index) {
        Variant raw = devices[device_index];
        if (raw.get_type() != Variant::DICTIONARY) throw std::runtime_error("Invalid device");
        Dictionary definition = raw;
        BathFluidWorld::State::Device device;
        device.id = identifier(definition, "id");
        if (!identifiers.insert(device.id).second) throw std::runtime_error("Duplicate device id");
        device.type = identifier(definition, "type");
        if (device.type != "gate" && device.type != "fan" && device.type != "pipe") throw std::runtime_error("Unknown device type");
        validate_rectangle(definition, candidate->width, candidate->height, device.x, device.y, device.width, device.height);
        device.target_x = static_cast<float>(number(definition, "toX", device.x + device.width / 2, 0, candidate->width));
        device.target_y = static_cast<float>(number(definition, "toY", device.y + device.height / 2, 0, candidate->height));
        device.strength = static_cast<float>(number(definition, "strength", 1, 0, 40));
        device.open = boolean(definition, "open", device.type != "gate");
        candidate->devices.push_back(device);
    }
    candidate->create_world();
    int total = 0;
    identifiers.clear();
    Array sources = list(level, "sources", 64);
    for (int source_index = 0; source_index < sources.size(); ++source_index) {
        Variant raw = sources[source_index];
        if (raw.get_type() != Variant::DICTIONARY) throw std::runtime_error("Invalid source");
        Dictionary source = raw;
        std::string id = identifier(source, "id");
        if (!identifiers.insert(id).second) throw std::runtime_error("Duplicate source id");
        float position_x, position_y, source_width, source_height;
        validate_rectangle(source, candidate->width, candidate->height, position_x, position_y, source_width, source_height);
        int count = integer(source, "count", 0, 1, candidate->max_particles);
        int material = integer(source, "material", 0, 0, 4);
        total += count;
        if (total > candidate->max_particles) throw std::runtime_error("Too many source particles");
        if (!spawn) continue;
        int columns = std::max(1, static_cast<int>(std::ceil(std::sqrt(count * source_width / source_height))));
        int rows = (count + columns - 1) / columns;
        if (source_width / columns < candidate->radius * 1.1f || source_height / rows < candidate->radius * 1.1f) {
            throw std::runtime_error("Source particles are too densely packed");
        }
        for (int index = 0; index < count; ++index) {
            b2Vec2 point(position_x + ((index % columns) + 0.5f) * source_width / columns,
                position_y + ((index / columns) + 0.5f) * source_height / rows);
            int column = static_cast<int>(point.x / candidate->cell_width);
            int row = static_cast<int>(point.y / candidate->cell_height);
            if (candidate->cell(column, row) != AIR) throw std::runtime_error("Source overlaps solid terrain");
            if (!candidate->add_particle(candidate->next_id, material, point, b2Vec2(0, 0), candidate->mud_dry_ticks, 0)) {
                throw std::runtime_error("Particle allocation failed");
            }
            ++candidate->initial_counts[material];
        }
    }
    return candidate;
}

}

BathFluidWorld::BathFluidWorld() = default;
BathFluidWorld::~BathFluidWorld() = default;

void BathFluidWorld::_bind_methods() {
    ClassDB::bind_method(D_METHOD("configure", "level", "tuning"), &BathFluidWorld::configure);
    ClassDB::bind_method(D_METHOD("cut_segment", "from", "to", "radius", "drill"), &BathFluidWorld::cut_segment, DEFVAL(false));
    ClassDB::bind_method(D_METHOD("step", "delta"), &BathFluidWorld::step);
    ClassDB::bind_method(D_METHOD("clear_accumulator"), &BathFluidWorld::clear_accumulator);
    ClassDB::bind_method(D_METHOD("get_particles"), &BathFluidWorld::get_particles);
    ClassDB::bind_method(D_METHOD("remove_particles", "ids"), &BathFluidWorld::remove_particles);
    ClassDB::bind_method(D_METHOD("set_material", "ids", "material"), &BathFluidWorld::set_material);
    ClassDB::bind_method(D_METHOD("set_gate", "id", "open"), &BathFluidWorld::set_gate);
    ClassDB::bind_method(D_METHOD("apply_tool", "kind", "point"), &BathFluidWorld::apply_tool);
    ClassDB::bind_method(D_METHOD("export_state"), &BathFluidWorld::export_state);
    ClassDB::bind_method(D_METHOD("import_state", "snapshot"), &BathFluidWorld::import_state);
    ClassDB::bind_method(D_METHOD("get_terrain"), &BathFluidWorld::get_terrain);
    ClassDB::bind_method(D_METHOD("get_terrain_size"), &BathFluidWorld::get_terrain_size);
    ClassDB::bind_method(D_METHOD("get_status"), &BathFluidWorld::get_status);
}

Dictionary BathFluidWorld::configure(const Dictionary &level, const Dictionary &tuning) {
    Dictionary result;
    try {
        auto candidate = prepare_state(level, tuning, true);
        state.swap(candidate);
        result["ok"] = true;
        result["message"] = "";
    } catch (const std::exception &failure) {
        result["ok"] = false;
        result["message"] = String::utf8(failure.what());
    }
    return result;
}

bool BathFluidWorld::cut_segment(Vector2 from, Vector2 to, double radius, bool drill) {
    if (!state || !std::isfinite(radius) || radius < 0.025 || radius > 1.5) return false;
    b2Vec2 start(from.x, from.y);
    b2Vec2 end(to.x, to.y);
    if (!state->in_world(start) || !state->in_world(end)) return false;
    int first_column = std::max(0, static_cast<int>((std::min(from.x, to.x) - radius) / state->cell_width));
    int last_column = std::min(state->grid_width - 1, static_cast<int>((std::max(from.x, to.x) + radius) / state->cell_width));
    int first_row = std::max(0, static_cast<int>((std::min(from.y, to.y) - radius) / state->cell_height));
    int last_row = std::min(state->grid_height - 1, static_cast<int>((std::max(from.y, to.y) + radius) / state->cell_height));
    bool changed = false;
    for (int row = first_row; row <= last_row; ++row) {
        for (int column = first_column; column <= last_column; ++column) {
            uint8_t material = state->cell(column, row);
            if (material != DIRT && !(drill && material == ROCK)) continue;
            b2Vec2 point((column + 0.5f) * state->cell_width, (row + 0.5f) * state->cell_height);
            if (segment_distance_squared(point, start, end) <= radius * radius) changed = state->change_cell(column, row, AIR) || changed;
        }
    }
    return changed;
}

void BathFluidWorld::step(double delta) {
    if (!state || !std::isfinite(delta) || delta <= 0 || delta > 0.25) return;
    state->accumulator += delta;
    state->last_teleported_ids.clear();
    int iterations = 0;
    while (state->accumulator + 1e-9 >= FIXED_DELTA && iterations < state->max_catchup_steps) {
        state->fixed_step();
        state->accumulator -= FIXED_DELTA;
        ++iterations;
    }
}

void BathFluidWorld::clear_accumulator() {
    if (state) state->accumulator = 0;
}

PackedFloat32Array BathFluidWorld::get_particles() const {
    PackedFloat32Array result;
    if (!state) return result;
    std::vector<State::Sample> current = state->samples();
    result.resize(static_cast<int64_t>(current.size()) * 5);
    float *output = result.ptrw();
    for (size_t index = 0; index < current.size(); ++index) {
        const State::Sample &sample = current[index];
        output[index * 5] = sample.position.x;
        output[index * 5 + 1] = sample.position.y;
        output[index * 5 + 2] = static_cast<float>(state->particles.at(sample.id).material);
        output[index * 5 + 3] = static_cast<float>(sample.id);
        output[index * 5 + 4] = state->radius;
    }
    return result;
}

void BathFluidWorld::remove_particles(const PackedInt32Array &ids) {
    if (!state || ids.size() > MAX_PARTICLES) return;
    std::unordered_set<int> requested;
    for (int index = 0; index < ids.size(); ++index) requested.insert(ids[index]);
    for (const State::Sample &sample : state->samples()) if (requested.count(sample.id)) state->erase_sample(sample, 0);
}

void BathFluidWorld::set_material(const PackedInt32Array &ids, int material) {
    if (!state || material < 0 || material > 4 || ids.size() > MAX_PARTICLES) return;
    std::unordered_set<int> requested;
    for (int index = 0; index < ids.size(); ++index) requested.insert(ids[index]);
    for (const State::Sample &sample : state->samples()) if (requested.count(sample.id)) state->convert_sample(sample, material);
}

void BathFluidWorld::set_gate(const String &id, bool open) {
    if (!state) return;
    std::string requested = id.utf8().get_data();
    for (State::Device &device : state->devices) {
        if (device.id != requested) continue;
        device.open = open;
        if (device.body) device.body->SetActive(!open);
        return;
    }
}

bool BathFluidWorld::apply_tool(const String &kind, Vector2 point) {
    if (!state) return false;
    b2Vec2 position(point.x, point.y);
    if (!state->in_world(position)) return false;
    if (kind == "vacuum") {
        state->vacuum_point = position;
        state->vacuum_until = state->tick + state->vacuum_ticks;
        return true;
    }
    if (kind == "absorber") {
        bool removed = false;
        for (const State::Sample &sample : state->samples()) {
            if (distance_squared(sample.position, position) <= state->tool_radius * state->tool_radius) {
                state->erase_sample(sample, 2);
                removed = true;
            }
        }
        return removed;
    }
    if (kind != "dropper") return false;
    int available = state->max_particles - static_cast<int>(state->particles.size());
    int count = std::min(available, state->dropper_count);
    if (state->reservoir[0] > 0) count = std::min(count, state->reservoir[0]);
    bool from_reservoir = state->reservoir[0] > 0;
    int created = 0;
    for (int index = 0; index < count; ++index) {
        b2Vec2 spawn(position.x + ((index % 6) - 2.5f) * state->radius * 1.5f,
            position.y + ((index / 6) - 2.0f) * state->radius * 1.5f);
        int column = static_cast<int>(spawn.x / state->cell_width);
        int row = static_cast<int>(spawn.y / state->cell_height);
        if (!state->in_world(spawn) || state->cell(column, row) != AIR) continue;
        if (!state->add_particle(state->next_id, 0, spawn, b2Vec2(0, 0.1f), state->tick + state->mud_dry_ticks, 0)) break;
        ++created;
    }
    if (from_reservoir) state->reservoir[0] -= created;
    else state->external_added += created;
    return created > 0;
}

Dictionary BathFluidWorld::export_state() const {
    Dictionary result;
    if (!state) return result;
    result["version"] = SNAPSHOT_VERSION;
    result["level"] = state->level.duplicate(true);
    result["tuning"] = state->tuning.duplicate(true);
    result["tick"] = static_cast<int64_t>(state->tick);
    result["nextId"] = state->next_id;
    result["terrainRevision"] = state->terrain_revision;
    result["transformed"] = state->transformed;
    result["externalAdded"] = state->external_added;
    result["reservoir"] = counters(state->reservoir);
    result["removedByReaction"] = counters(state->removed_by_reaction);
    result["removedByTool"] = counters(state->removed_by_tool);
    result["initialCounts"] = counters(state->initial_counts);
    result["vacuumX"] = state->vacuum_point.x;
    result["vacuumY"] = state->vacuum_point.y;
    result["vacuumUntil"] = static_cast<int64_t>(state->vacuum_until);
    PackedByteArray terrain;
    terrain.resize(state->terrain.size());
    std::memcpy(terrain.ptrw(), state->terrain.data(), state->terrain.size());
    result["terrain"] = Marshalls::get_singleton()->raw_to_base64(terrain);
    PackedByteArray particles;
    for (const State::Sample &sample : state->samples()) {
        const State::Particle &metadata = state->particles.at(sample.id);
        write_u32(particles, sample.id);
        write_u32(particles, metadata.material);
        write_float(particles, sample.position.x);
        write_float(particles, sample.position.y);
        write_float(particles, sample.velocity.x);
        write_float(particles, sample.velocity.y);
        write_u32(particles, metadata.wet_until);
        write_u32(particles, metadata.pipe_until);
    }
    result["particles"] = Marshalls::get_singleton()->raw_to_base64(particles);
    Array devices;
    for (const State::Device &device : state->devices) {
        Dictionary entry;
        entry["id"] = String::utf8(device.id.c_str());
        entry["open"] = device.open;
        devices.append(entry);
    }
    result["devices"] = devices;
    return result;
}

bool BathFluidWorld::import_state(const Dictionary &snapshot) {
    try {
        if (integer(snapshot, "version", 0, 1, SNAPSHOT_VERSION) != SNAPSHOT_VERSION) return false;
        auto candidate = prepare_state(object(snapshot, "level", true), object(snapshot, "tuning", true), false);
        candidate->tick = integer(snapshot, "tick", 0, 0, 2000000000);
        candidate->next_id = integer(snapshot, "nextId", 1, 1, 16000001);
        candidate->terrain_revision = integer(snapshot, "terrainRevision", 0, 0, 2000000000);
        candidate->transformed = integer(snapshot, "transformed", 0, 0, 10000000);
        candidate->external_added = integer(snapshot, "externalAdded", 0, 0, 10000000);
        read_counters(snapshot, "reservoir", candidate->reservoir);
        read_counters(snapshot, "removedByReaction", candidate->removed_by_reaction);
        read_counters(snapshot, "removedByTool", candidate->removed_by_tool);
        read_counters(snapshot, "initialCounts", candidate->initial_counts);
        candidate->vacuum_point.Set(static_cast<float>(number(snapshot, "vacuumX", 0, 0, candidate->width)),
            static_cast<float>(number(snapshot, "vacuumY", 0, 0, candidate->height)));
        candidate->vacuum_until = integer(snapshot, "vacuumUntil", 0, 0, 2000001000);
        if (candidate->vacuum_until > candidate->tick + candidate->vacuum_ticks) return false;
        PackedByteArray terrain = decode_bytes(snapshot, "terrain", candidate->grid_width * candidate->grid_height);
        if (terrain.size() != candidate->grid_width * candidate->grid_height) return false;
        for (int index = 0; index < terrain.size(); ++index) {
            if (terrain[index] > ICE) return false;
            candidate->terrain[index] = terrain[index];
        }
        int chunk_columns = (candidate->grid_width + CHUNK_SIZE - 1) / CHUNK_SIZE;
        int chunk_rows = (candidate->grid_height + CHUNK_SIZE - 1) / CHUNK_SIZE;
        for (int chunk = 0; chunk < chunk_columns * chunk_rows; ++chunk) candidate->dirty_chunks.insert(chunk);
        candidate->rebuild_collisions();
        PackedByteArray particles = decode_bytes(snapshot, "particles", candidate->max_particles * 32);
        if (particles.size() % 32 != 0) return false;
        int cursor = 0;
        int previous_id = 0;
        int saved_next_id = candidate->next_id;
        while (cursor < particles.size()) {
            uint32_t id = read_u32(particles, cursor);
            uint32_t material = read_u32(particles, cursor);
            float position_x = read_float(particles, cursor);
            float position_y = read_float(particles, cursor);
            float velocity_x = read_float(particles, cursor);
            float velocity_y = read_float(particles, cursor);
            uint32_t wet_until = read_u32(particles, cursor);
            uint32_t pipe_until = read_u32(particles, cursor);
            if (id <= static_cast<uint32_t>(previous_id) || id >= static_cast<uint32_t>(saved_next_id) || material > 4 ||
                    std::abs(velocity_x) > 100 || std::abs(velocity_y) > 100 || wet_until > candidate->tick + candidate->mud_dry_ticks ||
                    pipe_until > candidate->tick + 30) return false;
            if (!candidate->add_particle(id, material, b2Vec2(position_x, position_y), b2Vec2(velocity_x, velocity_y), wet_until, pipe_until)) return false;
            previous_id = id;
        }
        Array devices = list(snapshot, "devices", 128);
        if (devices.size() != static_cast<int64_t>(candidate->devices.size())) return false;
        std::unordered_set<std::string> seen;
        for (int device_index = 0; device_index < devices.size(); ++device_index) {
            Variant raw = devices[device_index];
            if (raw.get_type() != Variant::DICTIONARY) return false;
            Dictionary entry = raw;
            std::string id = identifier(entry, "id");
            if (!seen.insert(id).second) return false;
            auto found = std::find_if(candidate->devices.begin(), candidate->devices.end(), [&](const State::Device &device) { return device.id == id; });
            if (found == candidate->devices.end()) return false;
            found->open = boolean(entry, "open", false);
            if (found->body) found->body->SetActive(!found->open);
        }
        state.swap(candidate);
        return true;
    } catch (const std::exception &) {
        return false;
    }
}

PackedByteArray BathFluidWorld::get_terrain() const {
    PackedByteArray result;
    if (!state) return result;
    result.resize(state->terrain.size());
    std::memcpy(result.ptrw(), state->terrain.data(), state->terrain.size());
    return result;
}

Vector2i BathFluidWorld::get_terrain_size() const {
    return state ? Vector2i(state->grid_width, state->grid_height) : Vector2i();
}

Dictionary BathFluidWorld::get_status() const {
    Dictionary result;
    if (!state) { result["ok"] = false; return result; }
    result["ok"] = true;
    result["tick"] = static_cast<int64_t>(state->tick);
    result["activeCount"] = static_cast<int64_t>(state->particles.size());
    result["terrainRevision"] = state->terrain_revision;
    result["initialCounts"] = counters(state->initial_counts);
    Dictionary stored;
    for (int material = 0; material < 5; ++material) stored[String::num_int64(material)] = state->reservoir[material];
    result["reservoir"] = stored;
    result["removedByReaction"] = counters(state->removed_by_reaction);
    result["removedByTool"] = counters(state->removed_by_tool);
    result["externalAdded"] = state->external_added;
    result["transformed"] = state->transformed;
    result["vacuumActive"] = state->tick < state->vacuum_until;
    Array teleported;
    for (int id : state->last_teleported_ids) teleported.append(id);
    result["lastTeleportedIDs"] = teleported;
    return result;
}
