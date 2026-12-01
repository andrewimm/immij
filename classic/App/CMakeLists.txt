cmake_minimum_required(VERSION 3.10)
project(Immij CXX)
set(CMAKE_CXX_STANDARD 17)

# Retro68's add_application links, adds the resources, and writes the app, a MacBinary copy
# and a disk image holding it.
add_application(Immij
    Main.cpp DocWindow.cpp Files.cpp Library.cpp Clipboard.cpp Preferences.cpp ExportDialog.cpp Preview.cpp
    ../Core/Document.cpp ../Core/IMJ.cpp ../Core/Drawing.cpp ../Core/Editor.cpp ../Core/MacRoman.cpp ../Core/Palette.cpp ../Core/View.cpp ../Core/Export.cpp
    Immij.r FinderIcons.r ${CMAKE_CURRENT_SOURCE_DIR}/../build/Version.r
    CREATOR "IMMJ")
