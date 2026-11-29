#!/bin/sh

section() {
    printf '\n[%s]\n' "$1"
}

run_if_available() {
    command_name=$1
    shift
    if command -v "$command_name" >/dev/null 2>&1; then
        "$command_name" "$@"
    else
        echo "$command_name: not available"
    fi
}

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
source_root=$(CDPATH= cd -- "$script_dir/.." && pwd)

section date
date

section kernel
uname -s -r
if [ -r /etc/os-release ]; then
    sed -n '/^ID=/p; /^VERSION_ID=/p' /etc/os-release
fi

section architecture
uname -m

section cpu
if command -v lscpu >/dev/null 2>&1; then
    LC_ALL=C lscpu | sed -n '/^Architecture:/p; /^CPU(s):/p; /^Model name:/p; /^Socket(s):/p; /^Core(s) per socket:/p; /^Thread(s) per core:/p'
elif [ -r /proc/cpuinfo ]; then
    sed -n 's/^model name[[:space:]]*: /model: /p' /proc/cpuinfo | head -n 1
fi
if online_cpus=$(getconf _NPROCESSORS_ONLN 2>/dev/null); then
    printf 'online_logical_cpus=%s\n' "$online_cpus"
fi
if available_cpus=$(nproc 2>/dev/null); then
    printf 'available_logical_cpus=%s\n' "$available_cpus"
fi

section memory
if [ -r /proc/meminfo ]; then
    sed -n '/^MemTotal:/p;/^MemAvailable:/p' /proc/meminfo
else
    run_if_available free -h
fi

section nvidia-smi
if gpu_info=$(nvidia-smi --query-gpu=name,memory.total,memory.free,driver_version \
        --format=csv 2>/dev/null) && [ -n "$gpu_info" ]; then
    printf '%s\n' "$gpu_info"
else
    echo "NVIDIA GPU properties unavailable"
fi

section nvcc
run_if_available nvcc --version

section cmake
run_if_available cmake --version

section compiler
if command -v cc >/dev/null 2>&1; then
    cc --version | sed -n '1p'
else
    echo "cc: not available"
fi

section tcl
if tcl_version=$(printf '%s\n' 'puts [info patchlevel]' | tclsh 2>/dev/null) &&
        [ -n "$tcl_version" ]; then
    printf 'tcl_patchlevel=%s\n' "$tcl_version"
else
    echo "tclsh: not available"
fi

section tclwhisper
if git_prefix=$(git -C "$source_root" rev-parse --show-prefix 2>/dev/null) &&
        [ -z "$git_prefix" ] &&
        revision=$(git -C "$source_root" rev-parse --verify HEAD 2>/dev/null); then
    printf 'tclwhisper_commit=%s\n' "$revision"
else
    echo "git commit: not available"
fi

if runtime_versions=$(printf '%s\n' \
        'if {[catch {package require tclwhisper} version]} {exit 1}' \
        'if {[catch {whisper::version} upstream]} {exit 1}' \
        'puts "tclwhisper_package_version=$version"' \
        'puts "whisper_cpp_runtime_version=$upstream"' | tclsh 2>/dev/null) &&
        [ -n "$runtime_versions" ]; then
    printf '%s\n' "$runtime_versions"
else
    echo "tclwhisper runtime versions: not available"
fi

section whisper.cpp-pkg-config
if pc_version=$(pkg-config --modversion whisper 2>/dev/null) && [ -n "$pc_version" ]; then
    printf 'whisper_cpp_pkg_config_version=%s\n' "$pc_version"
else
    echo "whisper pkg-config version: not available"
fi

section whisper.cpp-characterized
echo "whisper_cpp_reference_version=v1.9.4"
echo "whisper_cpp_reference_commit=927cfce34f31707e17f2bff35c349632fb9e2c3a"
echo "Effective inference backend: record separately from reviewed runtime diagnostics."
