cmake_minimum_required(VERSION 3.10)
project(ImmijSpike CXX)

# Retro68's add_application links, adds the resources, and writes the app, a MacBinary copy
# and a disk image holding it.
add_application(ImmijSpike main.cpp Spike.r CREATOR "IMMJ")
