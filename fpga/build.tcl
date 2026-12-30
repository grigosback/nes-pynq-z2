# vivado -mode batch -source fpga/build.tcl     -> build/nes.bit, build/ps7_init.tcl, reports
set root [file normalize [file dirname [info script]]/..]
set out  $root/build
file mkdir $out
set_param general.maxThreads 8
create_project -in_memory -part xc7z020clg400-1
set_property target_language Verilog [current_project]

source $root/fpga/ps7_cfg.tcl
file delete -force $out/ip
file mkdir $out/ip
create_ip -name processing_system7 -vendor xilinx.com -library ip -module_name zynq_ps -dir $out/ip
set_property -dict $ps7_cfg [get_ips zynq_ps]
generate_target all [get_ips zynq_ps]
file copy -force $out/ip/zynq_ps/ps7_init.tcl $out/ps7_init.tcl
synth_ip [get_ips zynq_ps]

set t $root/third_party/nes_mister
read_verilog -sv [concat $t/regs_savestates.sv $t/mos6502/mos6502_pkg.sv [lsort [glob $t/mos6502/mos6502_*.sv]] \
  $t/mos6502/mos6502.sv $t/dejitter.sv $t/core_pause.sv $t/vs_board.sv $t/apu.sv $t/rp2a03_dma.sv $t/rp2a03.sv $t/ppu.sv \
  $t/nes.v [glob $root/third_party/hdmi/*.sv] [glob $root/rtl/*.sv]]
read_xdc $root/fpga/pynq_z2.xdc
set_property XPM_LIBRARIES {XPM_CDC XPM_FIFO XPM_MEMORY} [current_project]

synth_design -top top -part xc7z020clg400-1 -flatten_hierarchy rebuilt
write_checkpoint -force $out/synth.dcp
report_utilization -hierarchical -hierarchical_depth 3 -file $out/util_synth.rpt
opt_design
place_design
phys_opt_design
route_design
write_checkpoint -force $out/routed.dcp
report_timing_summary -max_paths 5 -file $out/timing.rpt
report_utilization -file $out/util.rpt
report_cdc -file $out/cdc.rpt
report_drc -file $out/drc.rpt
write_bitstream -force $out/nes.bit
puts "WNS [get_property SLACK [get_timing_paths -setup]] WHS [get_property SLACK [get_timing_paths -hold]]"
