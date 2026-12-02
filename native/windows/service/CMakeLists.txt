cmake_minimum_required(VERSION 3.20)
project(ydcway_win_probe CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

add_executable(ydcway_win_probe src/main.cpp)

target_link_libraries(ydcway_win_probe PRIVATE iphlpapi ws2_32)

if (MSVC)
    target_compile_options(ydcway_win_probe PRIVATE /W4 /permissive- /utf-8)
endif()
