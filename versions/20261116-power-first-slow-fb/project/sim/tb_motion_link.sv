`timescale 1ns/1ps
module tb_motion_link;
 reg src_clk=0,clk=0,run_src=1,rst_n=0;
 always #7 if(run_src) src_clk=~src_clk;
 always #5 clk=~clk;
 reg valid=0; reg [2:0] command=0;
 wire [11:0] x,y; wire [3:0] leds; wire watchdog;
 motion_link #(.PULSE_CYCLES(50),.HEARTBEAT_CYCLES(3),.WATCHDOG_CYCLES(30)) dut(
  .src_clk(src_clk),.clk(clk),.reset_n(rst_n),.src_valid(valid),.src_command(command),
  .target_x(x),.target_y(y),.direction_led(leds),.watchdog_fault(watchdog));
 task send(input [2:0] cmd);
 begin @(negedge src_clk);command=cmd;valid=1;@(negedge src_clk);valid=0;end endtask
 task reset;
 begin rst_n=0;repeat(5)@(negedge clk);rst_n=1;repeat(12)@(negedge clk);end endtask
 task neutral;
 begin if(x!==12'h666||y!==12'h666||leds!==0)$fatal(1,"not neutral");end endtask
 integer n,k; reg [11:0] ex,ey;
 initial begin
 reset();neutral();
 for(k=1;k<=4;k=k+1)begin
  reset();send(k);wait(leds!=0);#1;
  ex=k==3?0:k==4?12'hc00:12'h666;
  ey=k==1?12'hc00:k==2?0:12'h666;
  if(x!==ex||y!==ey)$fatal(1,"mapping");
  n=0;while(leds!=0)begin @(posedge clk);#1;n=n+1;end
  if(n!=50)$fatal(1,"duration %0d",n);
  repeat(60)@(negedge clk);neutral();
 end
 reset();send(7);repeat(20)@(negedge clk);neutral();
 reset();send(1);wait(leds!=0);rst_n=0;#1;neutral();
 rst_n=1;repeat(70)@(negedge clk);neutral();
 reset();send(2);wait(leds!=0);run_src=0;
 repeat(35)@(negedge clk);neutral();if(!watchdog)$fatal(1,"watchdog absent");
 run_src=1;repeat(30)@(negedge clk);neutral();
 reset();send(4);wait(leds!=0);send(1);
 repeat(55)@(negedge clk);neutral();
 $display("MOTION LINK PASS");$finish;
 end
 initial begin #200000;$fatal(1,"timeout");end
endmodule
