#!/usr/bin/env tclsh
# Optional model-dependent Slice 5 probe; not part of `make test`.
if {$argc != 3 && !($argc == 4 && [lindex $argv 3] in {--short-error --auto --compat})} {
    error "usage: initial_prompt.tcl MODEL PCM PROMPT ?--short-error|--auto|--compat?"
}
lassign $argv model audio prompt mode
if {$prompt eq ""} {error "PROMPT must be nonempty"}
package require tclwhisper

proc readPcm {path} {
    set channel [open $path rb]
    try {return [read $channel]} finally {close $channel}
}

proc runCall {handle pcm mode prompt} {
    set options {-language spanish -n_threads 4}
    if {$mode eq "prompt"} {
        lappend options -initial_prompt $prompt
    } elseif {$mode eq "empty"} {
        lappend options -initial_prompt ""
    }
    set start [clock microseconds]
    set text [whisper::transcribe $handle $pcm {*}$options]
    set seconds [expr {([clock microseconds] - $start) / 1000000.0}]
    return [list $text $seconds]
}

if {$argc == 4} {
    if {$mode eq "--compat"} {
        set pcm [readPcm $audio]
        if {[string length $pcm] == 0} {error "PCM must be nonempty"}
        set handle [whisper::init $model]
        try {
            foreach {mode options} {
                default {}
                language {-language spanish}
                threads {-n_threads 4}
                combined {-language spanish -n_threads 4}
            } {
                set start [clock microseconds]
                set text [whisper::transcribe $handle $pcm {*}$options]
                set seconds [expr {([clock microseconds] - $start) / 1000000.0}]
                puts [list $audio $mode $seconds $text]
                flush stdout
            }
        } finally {
            whisper::free $handle
        }
        exit 0
    }
    if {$mode eq "--auto"} {
        set pcm [readPcm $audio]
        if {[string length $pcm] == 0} {error "PCM must be nonempty"}
        set handle [whisper::init $model]
        try {
            foreach mode {baseline prompt} {
                set options {-language auto -n_threads 4}
                if {$mode eq "prompt"} {lappend options -initial_prompt $prompt}
                set start [clock microseconds]
                set text [whisper::transcribe $handle $pcm {*}$options]
                set seconds [expr {([clock microseconds] - $start) / 1000000.0}]
                puts [list $audio auto $mode $seconds $text]
                flush stdout
            }
        } finally {
            whisper::free $handle
        }
        exit 0
    }
    set channel [open $audio rb]
    try {set pcm [read $channel 80]} finally {close $channel}
    if {[string length $pcm] != 80} {error "PCM must contain at least 20 samples"}
    set handle [whisper::init $model]
    try {
        set code [catch {
            whisper::transcribe $handle $pcm -language auto -n_threads 4 \
                -initial_prompt $prompt
        } result]
        if {$code != 1 || $::errorCode ne {TCLWHISPER TRANSCRIBE FAILED}} {
            error "expected a whisper_full failure for 20 samples"
        }
        puts [list short_error $code $result $::errorCode]
    } finally {
        whisper::free $handle
    }
    exit 0
}

set pcm [readPcm $audio]
if {[string length $pcm] == 0} {error "PCM must be nonempty"}
set handle [whisper::init $model]
try {
    foreach mode {baseline prompt baseline_after_prompt empty} {
        lassign [runCall $handle $pcm $mode $prompt] text seconds
        set observed($mode) $text
        puts [list $audio $mode $seconds $text]
        flush stdout
    }
    if {$observed(baseline_after_prompt) ne $observed(baseline) ||
            $observed(empty) ne $observed(baseline)} {
        error "unprompted results differ on this input"
    }
    puts "PASS same-handle unprompted results and empty-prompt equivalence"
} finally {
    whisper::free $handle
}
