#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
exec tclsh sim/run_nvc.tcl "$@"
