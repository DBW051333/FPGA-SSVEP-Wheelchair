`timescale 1ns/1ps
module tb_startup_handshake;
 GSR GSR(.GSRI(1'b1));
 reg clk=0;always #5 clk=~clk;
 reg rst_n=0,start=0,stop=0,rx=1;
 wire tx,running,fault;wire [2:0] code;
 ssvep_live_frontend #(.CLOCK_HZ(1000),.BAUD(100)) dut(
  .clk(clk),.rst_n(rst_n),.start_press(start),.stop_press(stop),.ui_page(2'd0),.ui_session_page(2'd0),.ui_state(),.page_restart(1'b0),.round_start(),.receiver_rx(rx),
  .receiver_tx(tx),.diagnostic_tx(),.display_code(code),.stream_on(running),.fault(fault),
  .signal_fresh(),.command_valid(),.command_code());
 wire cv,ce;wire [7:0] command;integer count=0;reg [7:0] commands[0:31];
 uart_rx #(.CLOCK_HZ(1000),.BAUD(100)) monitor(clk,rst_n,tx,cv,ce,command);
 always @(posedge clk)if(rst_n&&cv)begin commands[count]=command;count=count+1;end
 task byte_(input [7:0] value);
  begin
   @(negedge clk);rx=0;repeat(10)@(negedge clk);
   for(integer b=0;b<8;b=b+1)begin rx=value[b];repeat(10)@(negedge clk);end
   rx=1;repeat(10)@(negedge clk);
  end
 endtask
 task pulse_start;
  begin @(negedge clk);start=1;@(negedge clk);start=0;end
 endtask
 initial begin
  repeat(5)@(negedge clk);rst_n=1;
  wait(count==1);if(commands[0]!=8'h76)$fatal(1,"first command must v");
  // One/two dollars and a broken run must never advance the handshake.
  byte_(8'h24);byte_(8'h24);byte_(8'h58);byte_(8'h24);byte_(8'h24);
  repeat(300)@(negedge clk);
  if(count!=1||running||dut.trial_running)$fatal(1,"advanced without $$$");
  byte_(8'h24);wait(count==2);if(commands[1]!=8'h64)$fatal(1,"second command must d");
  repeat(200)@(negedge clk);if(running)$fatal(1,"started before defaults reply");
  byte_("O");byte_("K");
  repeat(400)@(negedge clk);if(running)$fatal(1,"defaults quiet time ignored");
  wait(count==3);if(commands[2]!=8'h62||!running||dut.trial_running)$fatal(1,"boot idle/start semantics");
  // Fresh S1, acknowledgement timeout: no b, no trial, sticky fault.
  pulse_start();wait(count==4);
  repeat(10100)@(negedge clk);
  if(!fault||running||dut.trial_running||count!=4||code!=0)$fatal(1,"reply timeout did not fail closed");
  // S1 recovers, and S4 during pending reply must cancel initialization.
  pulse_start();wait(count==5);
  if(fault)$fatal(1,"S1 failed to clear initialization fault");
  @(negedge clk);stop=1;@(negedge clk);stop=0;
  wait(count==6);if(commands[5]!=8'h73)$fatal(1,"S4 must send s");
  byte_(8'h24);byte_(8'h24);byte_(8'h24);repeat(500)@(negedge clk);
  if(running||dut.trial_running||count!=6)$fatal(1,"late reply restarted stopped session");
  // Reject an explicit Failure prefix before allowing b.
  pulse_start();wait(count==7);byte_("$");byte_("$");byte_("$");wait(count==8);
  byte_("F");byte_("a");byte_("i");byte_("l");byte_("u");byte_("r");byte_("e");
  repeat(1200)@(negedge clk);
  if(!fault||running||count!=8)$fatal(1,"defaults Failure accepted");
  // Continuous reply bytes never reach the quiet interval, and the
  // total reply timeout must still take effect.
  pulse_start();wait(count==9);byte_("$");byte_("$");byte_("$");wait(count==10);
  repeat(110)byte_("X");
  if(!fault||running||count!=10)$fatal(1,"defaults total timeout failed");
  $display("STARTUP HANDSHAKE PASS: v/d/b without defaults terminator, fragmented $$$, Failure, both timeouts, retry and stop");$finish;
 end
 initial begin #1000000;$fatal(1,"startup test timeout");end
endmodule
