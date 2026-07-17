#!/bin/sh
# Build helper for the tvDMX-FP reimplementation (FPC/FreeVision, win64).
# Units set their own {$mode objfpc}; no -M needed.
#
# Layout:
#   src/               the tvDMX-FP library units
#   tests/             console regression tests
#   samples/           interactive demo programs
#   samples/timedb/    the multi-file timesheet demo (+ its tsmodel unit)
#
# Usage: sh build.sh [path/to/file.pas]   (default: tests/testtempl.pas)
# The .exe lands in bin/, unit .ppu/.o files in bin/units.
FPC="/c/lazarus/fpc/3.2.2/bin/x86_64-win64/fpc.exe"
TARGET="${1:-tests/testtempl.pas}"
# Unit search paths: the library, plus the timedb demo's own units.
"$FPC" -O2 -Fusrc -Fusamples/timedb -FEbin -FUbin/units "$TARGET"
