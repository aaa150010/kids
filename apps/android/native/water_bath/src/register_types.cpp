#include "bath_fluid_world.h"
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/godot.hpp>

using namespace godot;

void initialize_water_bath(ModuleInitializationLevel level) {
    if (level == MODULE_INITIALIZATION_LEVEL_SCENE) {
        ClassDB::register_class<BathFluidWorld>();
    }
}

void uninitialize_water_bath(ModuleInitializationLevel level) {
    static_cast<void>(level);
}

extern "C" {
GDExtensionBool GDE_EXPORT water_bath_library_init(GDExtensionInterfaceGetProcAddress get_proc_address,
        GDExtensionClassLibraryPtr library, GDExtensionInitialization *initialization) {
    GDExtensionBinding::InitObject binding(get_proc_address, library, initialization);
    binding.register_initializer(initialize_water_bath);
    binding.register_terminator(uninitialize_water_bath);
    binding.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
    return binding.init();
}
}
