# =============================================================================
# Lab 10a -- Synthesize + Implement + Write Bitstream (I2C slave driven by the Pico W)
# =============================================================================

set proj_name "lab10a_i2c"
set top_name  "lab10a_top"
set proj_dir  "[file normalize [file dirname [info script]]]/../build/${proj_name}"

open_project "${proj_dir}/${proj_name}.xpr"

# ---------------------------------------------------------------------------
# Parallelism: use every logical CPU (JOBS env var overrides).
# ---------------------------------------------------------------------------
proc detect_cpu_count {} {
  if {[catch {exec nproc} count] == 0}                { return [string trim $count] }
  if {[catch {exec sysctl -n hw.logicalcpu} count] == 0} { return [string trim $count] }
  if {[info exists ::env(NUMBER_OF_PROCESSORS)] && $::env(NUMBER_OF_PROCESSORS) ne ""} {
    return $::env(NUMBER_OF_PROCESSORS)
  }
  return 4
}

if {[info exists ::env(JOBS)] && $::env(JOBS) ne ""} {
  set jobs $::env(JOBS)
} else {
  set jobs [detect_cpu_count]
}
set_param general.maxThreads $jobs
puts "=== Using ${jobs} parallel jobs ==="

# Fresh runs by default; pass RESET_RUNS=0 to reuse when Vivado allows.
set reset_runs 1
if {[info exists ::env(RESET_RUNS)] && $::env(RESET_RUNS) ne ""} {
  set reset_runs $::env(RESET_RUNS)
}
if {$reset_runs ne "0"} {
  catch {reset_run synth_1}
  catch {reset_run impl_1}
}

proc launch_run_resilient {run_name expected_status launch_options jobs} {
  set cmd [concat [list launch_runs $run_name] $launch_options [list -jobs $jobs]]
  if {[catch {eval $cmd} err]} {
    if {[get_property STATUS [get_runs $run_name]] eq $expected_status} {
      puts "=== ${run_name}: already complete; reusing ==="
      return
    }
    error $err
  }
  wait_on_run $run_name
  if {[get_property STATUS [get_runs $run_name]] ne $expected_status} {
    error "=== ${run_name} failed: got '[get_property STATUS [get_runs $run_name]]' ==="
  }
}

launch_run_resilient synth_1 "synth_design Complete!" {} $jobs
launch_run_resilient impl_1  "write_bitstream Complete!" {-to_step write_bitstream} $jobs

puts "=== Bitstream: ${proj_dir}/${proj_name}.runs/impl_1/${top_name}.bit ==="
