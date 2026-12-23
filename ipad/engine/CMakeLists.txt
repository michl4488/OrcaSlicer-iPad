cmake_minimum_required(VERSION 3.22)
project(iPadOrcaEngine LANGUAGES CXX)

# Compile selected upstream translation units without running desktop CMake.
get_filename_component(repo "${CMAKE_CURRENT_LIST_DIR}/../.." ABSOLUTE)
set(slicer "${repo}/src/libslic3r")
set(clipper "${repo}/deps_src/clipper2/Clipper2Lib")
set(mobile "${repo}/ipad/iPadOrca.swiftpm/Core/Sources/OrcaCore")
if(NOT EXISTS "${slicer}/MaterialType.cpp" OR NOT EXISTS "${clipper}/src/clipper.engine.cpp")
    message(FATAL_ERROR "Use a repository checkout including src/libslic3r and deps_src/clipper2.")
endif()

add_library(iPadOrcaEngine STATIC
    "${slicer}/MaterialType.cpp"
    "${slicer}/GCode/PchipInterpolatorHelper.cpp"
    "${clipper}/src/clipper.engine.cpp"
    "${clipper}/src/clipper.offset.cpp"
    "${clipper}/src/clipper.rectclip.cpp"
    "${mobile}/Slice.cpp"
)
target_include_directories(iPadOrcaEngine PUBLIC "${mobile}/include" PRIVATE "${clipper}/include")
target_compile_features(iPadOrcaEngine PUBLIC cxx_std_17)
target_compile_options(iPadOrcaEngine PRIVATE
    $<$<COMPILE_LANG_AND_ID:CXX,AppleClang,Clang,GNU>:-ffp-contract=off>)
set_target_properties(iPadOrcaEngine PROPERTIES CXX_EXTENSIONS OFF)

if(CMAKE_SYSTEM_NAME STREQUAL "iOS")
    set_target_properties(iPadOrcaEngine PROPERTIES
        ARCHIVE_OUTPUT_DIRECTORY_RELEASE "${CMAKE_BINARY_DIR}/archive")
elseif(NOT CMAKE_CROSSCOMPILING)
    enable_testing()
    add_executable(engine_modules modules.cpp)
    target_include_directories(engine_modules PRIVATE "${slicer}")
    target_link_libraries(engine_modules PRIVATE iPadOrcaEngine)
    add_test(NAME upstream_modules COMMAND engine_modules)

    add_executable(engine_bridge ../validation/bridge.cpp)
    target_link_libraries(engine_bridge PRIVATE iPadOrcaEngine)
    add_test(NAME pyramid_bridge COMMAND engine_bridge)
endif()
