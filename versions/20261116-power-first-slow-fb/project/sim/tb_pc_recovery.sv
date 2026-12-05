`timescale 1ns/1ps
module tb_pc_recovery;
 reg clk=0;always #5 clk=~clk;reg rst=0,sample=0,badbyte=0,over=0;reg [31:0] malformed_=0;reg [15:0] seq=0;
 wire tx,rx,stream,fault,recover;integer starts=0,commands=0;reg [15:0] epoch_;
 ssvep_live_frontend #(.CLOCK_HZ(1000),.BAUD(100),.AUTO_MODE(1),.CONTINUOUS_MODE(1)) dut(
 .clk(clk),.rst_n(rst),.start_press(1'b0),.stop_press(1'b0),.receiver_rx(rx),.receiver_tx(tx),.diagnostic_tx(),
 .ui_page(2'd0),.ui_session_page(2'd0),.ui_state(),.page_restart(1'b0),.round_start(),.display_code(),
 .stream_on(stream),.signal_fresh(),.fault(fault),.command_valid(),.command_code());
 startup_reply_model #(.CLOCK_HZ(1000),.BAUD(100)) receiver(clk,rst,tx,1'b1,rx);
 always @(posedge clk)begin if(dut.core_start)starts=starts+1;if(receiver.valid)commands=commands+1;end
 task tick;begin @(negedge clk);end endtask
 task faultcheck;begin repeat(5)tick();if(fault||!stream||!dut.trial_running||dut.round_reset)$fatal(1,"soft error restarted stream");end endtask
 initial begin
  force dut.sample_valid=sample;force dut.sequence_number=seq;force dut.byte_error=badbyte;force dut.malformed=malformed_;force dut.overrun=over;
  repeat(5)tick();rst=1;wait(starts==1);repeat(5)tick();epoch_=dut.kernel.epoch;
  badbyte=1;tick();badbyte=0;faultcheck();if(dut.kernel.epoch==epoch_)$fatal(1,"bad UART did not rebase window");epoch_=dut.kernel.epoch;
  malformed_=1;faultcheck();if(dut.kernel.epoch==epoch_)$fatal(1,"bad packet did not rebase");
  seq=10;sample=1;tick();sample=0;faultcheck();seq=12;sample=1;tick();sample=0;faultcheck();
  over=1;tick();over=0;faultcheck();
  repeat(900)tick();if(fault||!stream||dut.signal_fresh||!dut.kernel.active)$fatal(1,"stale session restarted rather than waiting");
  seq=13;sample=1;tick();sample=0;faultcheck();if(!dut.signal_fresh)$fatal(1,"fresh data did not recover");
  repeat(3500)tick();if(commands!=3||starts!=1||fault||!stream)$fatal(1,"soft errors sent new v/d/b");
  force dut.numeric_fault=1'b1;repeat(3)tick();if(!fault)$fatal(1,"numeric protection removed");
  $display("PC RECOVERY PASS: UART/frame/gap/overflow rebase without receiver restart, stale wait/recovery, numeric protection");$finish;
 end
 initial begin #1000000;$fatal(1,"PC recovery timeout");end
endmodule
