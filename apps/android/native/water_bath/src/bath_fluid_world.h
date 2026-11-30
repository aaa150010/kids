#ifndef BATH_FLUID_WORLD_H
#define BATH_FLUID_WORLD_H

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/vector2.hpp>
#include <godot_cpp/variant/vector2i.hpp>
#include <memory>

namespace godot {

class BathFluidWorld : public RefCounted {
    GDCLASS(BathFluidWorld, RefCounted)

public:
    struct State;
    BathFluidWorld();
    ~BathFluidWorld();
    Dictionary configure(const Dictionary &level, const Dictionary &tuning);
    bool cut_segment(Vector2 from, Vector2 to, double radius, bool drill = false);
    void step(double delta);
    void clear_accumulator();
    PackedFloat32Array get_particles() const;
    void remove_particles(const PackedInt32Array &ids);
    void set_material(const PackedInt32Array &ids, int material);
    void set_gate(const String &id, bool open);
    bool apply_tool(const String &kind, Vector2 point);
    Dictionary export_state() const;
    bool import_state(const Dictionary &snapshot);
    PackedByteArray get_terrain() const;
    Vector2i get_terrain_size() const;
    Dictionary get_status() const;

protected:
    static void _bind_methods();

private:
    std::unique_ptr<State> state;
};

}

#endif
