`timescale 1ns/1ps
module tb_backup_uart;
 reg clk=0;always #5 clk=~clk;reg rst=0,badbyte=0,over=0,sample=0;reg [15:0] seq=0;reg [31:0] malformed_=0;
 wire tx,rx,stream,fault;integer starts=0,commands=0;
 ssvep_live_frontend #(.CLOCK_HZ(1000),.BAUD(100),.AUTO_MODE(1),.CONTINUOUS_MODE(1)) dut(
 .clk(clk),.rst_n(rst),.start_press(1'b0),.stop_press(1'b0),.receiver_rx(rx),.receiver_tx(tx),.diagnostic_tx(),
 .ui_page(2'd0),.ui_session_page(2'd0),.ui_state(),.page_restart(1'b0),.round_start(),.display_code(),
 .stream_on(stream),.signal_fresh(),.fault(fault),.command_valid(),.command_code());
 startup_reply_model #(.CLOCK_HZ(1000),.BAUD(100)) receiver(clk,rst,tx,1'b1,rx);
 always @(posedge clk)begin if(dut.core_start)starts=starts+1;if(receiver.valid)commands=commands+1;end
 task tick;begin @(negedge clk);end endtask
 task restarted(input integer n);begin
  repeat(3)tick();if(!fault||dut.trial_running)$fatal(1,"original ingress fault policy missing");
  wait(starts==n);wait(commands==3*n);repeat(5)tick();if(fault||!stream||!dut.trial_running||commands!=3*n)$fatal(1,"v/d/b retry mismatch");
 end endtask
 initial begin
  force dut.sample_valid=sample;force dut.sequence_number=seq;force dut.byte_error=badbyte;force dut.malformed=malformed_;force dut.overrun=over;
  repeat(5)tick();rst=1;wait(starts==1);repeat(5)tick();
  badbyte=1;tick();badbyte=0;restarted(2);
  over=1;tick();over=0;restarted(3);
  malformed_=1;restarted(4);
  seq=10;sample=1;tick();sample=0;repeat(3)tick();seq=12;sample=1;tick();sample=0;restarted(5);
  // More than the old 18s trial limit: no normal trial restart in continuous mode.
  repeat(19000)tick();if(starts!=5||commands!=15||!dut.trial_running)$fatal(1,"normal 18s restart");
  $display("BACKUP UART PASS: original strict error and v/d/b restart behavior retained; no normal 18s round restart");$finish;
 end
 initial begin #3000000;$fatal(1,"backup UART timeout starts=%d",starts);end
endmodule
