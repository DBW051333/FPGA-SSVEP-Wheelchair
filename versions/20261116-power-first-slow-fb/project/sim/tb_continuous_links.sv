`timescale 1ns/1ps
module tb_continuous_links;
 reg clk=0,src=0,run_src=1,rst=0,valid=0;
 always #10 clk=~clk;
 always #18.518518519 if(run_src)src=~src;
 reg [2:0] motion_command=0,key_command=0;
 wire [11:0] x,y;wire [3:0] direction;wire [5:0] keys;wire mf,kf;
 motion_link #(.PULSE_CYCLES(200),.TURN_CYCLES(66),.HEARTBEAT_CYCLES(3),.WATCHDOG_CYCLES(100),.CONTINUOUS_MODE(1)) motion(
  src,clk,rst,valid,motion_command,x,y,direction,mf);
 wire din,sclk,cs_n;
 dac_pair_driver #(.SCLK_HALF_CYCLES(1)) dac(clk,x,y,din,sclk,cs_n);
 reg [15:0] dac_word=0;
 reg [11:0] buffered_y;
 reg [23:0] dac_pair;
 always @(negedge sclk) if(!cs_n)dac_word={dac_word[14:0],din};
 always @(posedge cs_n)
  case(dac_word[15:12])
   4'h1:buffered_y=dac_word[11:0];
   4'h8:dac_pair={dac_word[11:0],buffered_y};
  endcase
 panel_key_link #(.PULSE_CYCLES(200),.HEARTBEAT_CYCLES(3),.WATCHDOG_CYCLES(100),.CONTINUOUS_MODE(1)) panel(
  src,clk,rst,valid,key_command,keys,kf);
 integer cycles=0,began;
 always @(posedge clk)cycles=cycles+1;
 task send(input [2:0] m,k);
  begin @(negedge src);motion_command=m;key_command=k;valid=1;
   @(negedge src);valid=0;end
 endtask
 task wait_idle_mailboxes;
  begin wait(!motion.request&&!motion.ack_sync&&!motion.pending_valid&&
             !panel.request&&!panel.ack_sync&&!panel.pending_valid);
   repeat(5)@(negedge src);end
 endtask
 initial begin
  #100;rst=1;repeat(12)@(negedge src);
  send(1,0);wait(direction==1);began=cycles;
  if({x,y}!==24'h666a00)$fatal(1,"forward DAC setpoint");
  wait(dac_pair==24'h666a00);
  if(direction!=1)$fatal(1,"forward setpoint missed pulse");
  wait(direction==0);if(cycles-began!=200)$fatal(1,"forward pulse duration");
  wait(dac_pair==24'h666666);
  send(2,0);wait(direction==2);began=cycles;
  if({x,y}!==24'h6662cd)$fatal(1,"reverse DAC setpoint");
  wait(dac_pair==24'h6662cd);
  if(direction!=2)$fatal(1,"reverse setpoint missed pulse");
  wait(direction==0);if(cycles-began!=200)$fatal(1,"reverse pulse duration");
  wait(dac_pair==24'h666666);
  send(1,0);wait(direction==1);began=cycles;
  repeat(60)@(negedge clk);send(3,0);wait(direction==4);began=cycles;
  if(x!=12'h000||y!=12'h666||keys!=0)$fatal(1,"new direction mapping");
  wait(direction==0);if(cycles-began!=66)$fatal(1,"new target did not restart timer");
  if(x!=12'h666||y!=12'h666)$fatal(1,"direction expiry neutral");

  send(2,0);wait(direction==2);repeat(60)@(negedge clk);
  send(0,2);wait(keys==6'b000010);began=cycles;
  if(direction!=0||x!=12'h666||y!=12'h666)$fatal(1,"cross-class cancel");
  wait(keys==0);if(cycles-began!=200)$fatal(1,"functional pulse duration");

  send(0,5);wait(keys==6'b010000);repeat(60)@(negedge clk);
  send(0,5);wait(panel.remaining==199);began=cycles;
  wait(keys==0);if(cycles-began!=200)$fatal(1,"same command event did not restart timer");

  wait_idle_mailboxes();
  // Events arriving while the four-phase mailbox is busy retain the latest.
  @(negedge src);valid=1;motion_command=1;key_command=0;
  @(negedge src);motion_command=2;
  @(negedge src);motion_command=3;
  @(negedge src);motion_command=4;
  @(negedge src);valid=0;
  wait(direction==8);began=cycles;
  if({x,y}!==24'hc00666)$fatal(1,"right turn DAC setpoint");
  wait(direction==0);if(cycles-began!=66)$fatal(1,"latest burst event lost or truncated");

  wait_idle_mailboxes();send(0,6);wait(keys==6'b100000);
  repeat(20)@(negedge clk);send(0,0);wait(keys==0);
  if(panel.remaining!=0)$fatal(1,"explicit cancel did not clear countdown");
  repeat(250)@(negedge clk);if(keys!=0||direction!=0)$fatal(1,"cancel replay");

  send(1,0);wait(direction==1);@(negedge src);run_src=0;
  wait(mf&&kf);#1;
  if(direction!=0||keys!=0||x!=12'h666||y!=12'h666)$fatal(1,"watchdog did not cancel");
  run_src=1;repeat(20)@(negedge src);send(3,4);repeat(40)@(negedge src);
  if(direction!=0||keys!=0||!mf||!kf)$fatal(1,"watchdog recovered old/new action without reset");
  rst=0;repeat(5)@(negedge src);rst=1;repeat(12)@(negedge src);
  send(0,3);wait(keys==6'b000100);began=cycles;
  wait(keys==0);if(cycles-began!=200||mf||kf)$fatal(1,"reset recovery");
  $display("CONTINUOUS LINKS PASS: DAC codes, target switch, retrigger, cross-class cancel, latest burst, expiry, watchdog and reset");$finish;
 end
 initial begin #200000;$fatal(1,"continuous links timeout");end
endmodule
