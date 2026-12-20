# =============================================================================
# Lab 7a -- project identity, sourced by every script in this directory.
# =============================================================================
# The project name and the synthesis top appear in three scripts. Keeping
# them here means an exercise is renamed in one place instead of three, and
# a script copied from another exercise cannot silently open the wrong
# project.
# =============================================================================

set proj_name "ex3_ram_vhdl"
set top_name  "ex3_top"

set script_dir "[file normalize [file dirname [info script]]]"
set proj_dir   "${script_dir}/../build/${proj_name}"
set src_dir    "${script_dir}/../src"
set constr_dir "${script_dir}/../constr"
set data_dir   "${script_dir}/../data"
set part       "xc7z020clg400-1"
