cmake_minimum_required(VERSION 3.10)
project(Bench CXX)
set(CMAKE_CXX_STANDARD 17)

# BENCH_NAME says which build this is, in the results.
add_application(Bench CONSOLE
    Bench.cpp
    ../Core/Document.cpp ../Core/IMJ.cpp ../Core/Drawing.cpp ../Core/Editor.cpp ../Core/MacRoman.cpp ../Core/Palette.cpp
    ../Core/View.cpp ../Core/Export.cpp
    Bench.r)
target_compile_definitions(Bench PRIVATE BENCH_NAME="${BENCH_NAME}")
