cmake_minimum_required(VERSION 3.25)
project(windows-pointer-touchpad-kcm LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_INCLUDE_CURRENT_DIR ON)
set(BUILD_SHARED_LIBS ON)
set(CMAKE_LIBRARY_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/plugins")

find_package(ECM REQUIRED NO_MODULE)
list(APPEND CMAKE_MODULE_PATH "${ECM_MODULE_PATH}")
include(KDEInstallDirs)
include(ECMInstallIcons)
include(ECMQtDeclareLoggingCategory)
find_package(Qt6 REQUIRED COMPONENTS Core DBus Gui Quick Widgets)
find_package(KF6 REQUIRED COMPONENTS CoreAddons I18n KCMUtils WindowSystem)

set(PLASMA_DESKTOP_SOURCE_DIR "" CACHE PATH "Patched Plasma Desktop 6.8.3 source tree")
find_file(KWIN_INPUTDEVICE_INTERFACE org.kde.kwin.InputDevice.xml
  PATH_SUFFIXES share/dbus-1/interfaces REQUIRED)
set(BUILD_TESTING OFF)
add_subdirectory("${PLASMA_DESKTOP_SOURCE_DIR}/kcms/libkwindevices" libkwindevices)
target_include_directories(kwindevices PUBLIC
  "${PLASMA_DESKTOP_SOURCE_DIR}/kcms/libkwindevices"
  "${CMAKE_CURRENT_BINARY_DIR}/libkwindevices")
add_subdirectory("${PLASMA_DESKTOP_SOURCE_DIR}/kcms/touchpad" touchpad)
set_target_properties(kcm_touchpad PROPERTIES PREFIX "")
