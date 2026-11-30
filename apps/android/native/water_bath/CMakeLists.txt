cmake_minimum_required(VERSION 3.22)
project(kids_water_bath LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)
set(GODOTCPP_ENABLE_TESTING OFF CACHE BOOL "" FORCE)
set(GODOTCPP_DISABLE_EXCEPTIONS OFF CACHE BOOL "" FORCE)
set(GODOTCPP_USE_HOT_RELOAD OFF CACHE BOOL "" FORCE)
set(GODOTCPP_BUILD_PROFILE "${CMAKE_CURRENT_SOURCE_DIR}/build_profile.json" CACHE PATH "" FORCE)

if(NOT EXISTS "${GODOT_CPP_SOURCE}/CMakeLists.txt" OR NOT EXISTS "${LIQUIDFUN_SOURCE}/liquidfun/Box2D/Box2D/Box2D.h")
  message(FATAL_ERROR "Run scripts/native/build-water-bath.sh --bootstrap before building.")
endif()

add_subdirectory("${GODOT_CPP_SOURCE}" "${CMAKE_BINARY_DIR}/godot-cpp" EXCLUDE_FROM_ALL)
file(GLOB_RECURSE LIQUIDFUN_SOURCES CONFIGURE_DEPENDS
  "${LIQUIDFUN_SOURCE}/liquidfun/Box2D/Box2D/Collision/*.cpp"
  "${LIQUIDFUN_SOURCE}/liquidfun/Box2D/Box2D/Common/*.cpp"
  "${LIQUIDFUN_SOURCE}/liquidfun/Box2D/Box2D/Dynamics/*.cpp"
  "${LIQUIDFUN_SOURCE}/liquidfun/Box2D/Box2D/Particle/*.cpp"
  "${LIQUIDFUN_SOURCE}/liquidfun/Box2D/Box2D/Rope/*.cpp")
add_library(bath_liquidfun STATIC ${LIQUIDFUN_SOURCES})
target_include_directories(bath_liquidfun PUBLIC "${LIQUIDFUN_SOURCE}/liquidfun/Box2D")
target_compile_definitions(bath_liquidfun PRIVATE NDEBUG)

add_library(water_bath SHARED src/bath_fluid_world.cpp src/register_types.cpp)
if(CMAKE_BUILD_TYPE STREQUAL "Debug")
  target_link_libraries(water_bath PRIVATE godot-cpp::template_debug bath_liquidfun)
else()
  target_link_libraries(water_bath PRIVATE godot-cpp::template_release bath_liquidfun)
endif()
if(ANDROID)
  target_link_options(water_bath PRIVATE "-Wl,-z,max-page-size=16384" "-Wl,-z,common-page-size=16384")
endif()
target_include_directories(water_bath PRIVATE src)
set_target_properties(water_bath PROPERTIES
  PREFIX "lib"
  OUTPUT_NAME "water_bath.${BATH_PLATFORM}.${BATH_ARCH}"
  LIBRARY_OUTPUT_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}/bin"
  RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}/bin")
