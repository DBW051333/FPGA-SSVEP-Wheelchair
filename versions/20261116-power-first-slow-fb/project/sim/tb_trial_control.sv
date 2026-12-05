`timescale 1ns/1ps
module tb_trial_control;
 reg clk=0;always #5 clk=~clk;
 reg rst_n=0,start=0,stop=0;wire rx;
 wire tx;wire [2:0] display;wire running,fresh,fault;
 ssvep_live_frontend #(.CLOCK_HZ(1000),.BAUD(100)) dut(
  .clk(clk),.rst_n(rst_n),.start_press(start),.stop_press(stop),.ui_page(2'd0),.ui_session_page(2'd0),.ui_state(),.page_restart(1'b0),.round_start(),.receiver_rx(rx),
  .receiver_tx(tx),.display_code(display),.stream_on(running),.signal_fresh(fresh),.fault(fault));
 startup_reply_model #(.CLOCK_HZ(1000),.BAUD(100)) receiver(clk,rst_n,tx,1'b1,rx);
 reg inject_update=0,inject_match=0;reg [1:0] inject_label=0;reg inject_fresh=1;
 initial begin
  force dut.live_update=inject_update;force dut.live_match=inject_match;
  force dut.live_label=inject_label;force dut.signal_fresh=inject_fresh;
  force dut.numeric_fault=1'b0;force dut.overrun=1'b0;
  repeat(4)@(negedge clk);rst_n=1;
  wait(running);repeat(5)@(negedge clk);
  if(dut.trial_running||dut.active||display!=0)$fatal(1,"power-up must wait for S1");
  @(negedge clk);start=1;@(negedge clk);start=0;
  wait(dut.trial_running);repeat(5)@(negedge clk);
  if(display!=0)$fatal(1,"trial begins blank");
  @(negedge clk);inject_update=1;inject_match=1;inject_label=2;
  @(negedge clk);inject_update=0;inject_match=0;
  if(display!=3||!dut.trial_done)$fatal(1,"first 11Hz confirmation not latched");
  @(negedge clk);inject_update=1;inject_match=1;inject_label=3;inject_fresh=0;
  repeat(10)@(negedge clk);inject_update=0;inject_match=0;
  if(display!=3)$fatal(1,"result changed after confirmation or stale input");
  @(negedge clk);start=1;inject_fresh=1;@(negedge clk);start=0;
  wait(dut.trial_running);repeat(5)@(negedge clk);
  if(display!=0||dut.trial_done)$fatal(1,"S1 must clear and restart trial");
  repeat(18010)@(negedge clk);
  if(!dut.trial_done||dut.trial_running||display!=0)$fatal(1,"timeout must stop and stay blank");
  @(negedge clk);start=1;@(negedge clk);start=0;wait(dut.trial_running);
  @(negedge clk);stop=1;@(negedge clk);stop=0;repeat(5)@(negedge clk);
  if(dut.trial_running||display!=0||running)$fatal(1,"S4 must stop");
  $display("TRIAL CONTROL PASS: idle, S1, first result hold, restart, timeout, S4");$finish;
 end
 initial begin #1000000;$fatal(1,"test timeout");end
endmodule
