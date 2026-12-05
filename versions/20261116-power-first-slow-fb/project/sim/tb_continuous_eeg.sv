`timescale 1ns/1ps
// Decoded-sample integration: real kernel/engine, accelerated input delivery.
// This is not a physical UART or real-time 125Hz acquisition measurement.
module tb_continuous_eeg;
 GSR GSR(.GSRI(1'b1));
 reg clk=0;always #5 clk=~clk;
 reg rst=0,sample=0;
 reg signed [31:0] s0=0,s1=0,s2=0,s3=0;
 reg [15:0] sequence_=0;
 wire rx,tx,stream,fresh,fault,command;wire [2:0] code;
 ssvep_live_frontend #(.CLOCK_HZ(2700000),.BAUD(270000),.AUTO_MODE(1),
  .CONTINUOUS_MODE(1),.SAME_TARGET_RETRIGGER(0),.DEFAULTS_QUIET_CYCLES(27000)) dut(
  .clk(clk),.rst_n(rst),.start_press(1'b0),.stop_press(1'b0),.receiver_rx(rx),
  .receiver_tx(tx),.diagnostic_tx(),.ui_page(2'd0),.ui_session_page(2'd0),.ui_state(),
  .page_restart(1'b0),.round_start(),.display_code(),.stream_on(stream),.signal_fresh(fresh),
  .fault(fault),.command_valid(command),.command_code(code));
 defparam dut.kernel.CLOCK_HZ=27000000;
 startup_reply_model #(.CLOCK_HZ(2700000),.BAUD(270000)) receiver(clk,rst,tx,1'b1,rx);
 integer input_fd,expected_fd,i,rc,checks=0,updates=0,commands=0,starts=0;
 integer expected_sequence,expected_mask,expected_epoch;
 reg started=0,epoch_saved=0;reg [15:0] initial_epoch;
 longint e0,e1,e2,e3,e4;
 always @(posedge clk)if(rst)begin
  if(dut.round_start)begin starts=starts+1;started=1;end
  if(started&&!dut.round_start)begin
   if(!dut.trial_running||dut.round_reset||!dut.kernel.active)$fatal(1,"normal confirmation interrupted recognition");
   if(fault||dut.numeric_fault)$fatal(1,"continuous recognition fault");
  end
  if(epoch_saved&&dut.kernel.epoch!=initial_epoch)$fatal(1,"EEG epoch rebuilt after confirmation");
  if(command)begin commands=commands+1;if(code!=1)$fatal(1,"wrong command label");end
  if(dut.check_valid)begin
   if(checks>=6)$fatal(1,"extra score window");
   rc=$fscanf(expected_fd,"%d %d %d %d %d %d %d %d\n",expected_sequence,expected_mask,expected_epoch,e0,e1,e2,e3,e4);
   if(rc!=8||dut.check_seq!=expected_sequence||dut.mask!=expected_mask||dut.kernel.check_epoch!=expected_epoch||
      dut.score0!==e0||dut.score1!==e1||dut.score2!==e2||dut.score3!==e3||dut.score4!==e4)
    $fatal(1,"continuous score mismatch at check %d seq=%d",checks,dut.check_seq);
   checks=checks+1;$display("CONTINUOUS EEG exact window %0d seq=%0d",checks,dut.check_seq);
  end
  if(dut.live_update)begin
   if(dut.live_match!==(updates>=2))$fatal(1,"continuous three-window confirmation mismatch %d",updates);
   updates=updates+1;
  end
 end
 initial begin

  force dut.sample_valid=sample;force dut.s0=s0;force dut.s1=s1;force dut.s2=s2;force dut.s3=s3;
  force dut.sequence_number=sequence_;
  input_fd=$fopen("sim/fixtures/continuous_625.input.txt","r");
  expected_fd=$fopen("sim/fixtures/continuous_625.expected.txt","r");
  if(!input_fd||!expected_fd)$fatal(1,"missing continuous fixture");
  repeat(5)@(negedge clk);rst=1;wait(started);repeat(5)@(negedge clk);
  initial_epoch=dut.kernel.epoch;epoch_saved=1;
  for(i=0;i<625;i=i+1)begin
   while(!dut.sample_ready||dut.kernel.debug_fifo_count>=32)@(negedge clk);
   rc=$fscanf(input_fd,"%d %d %d %d\n",s0,s1,s2,s3);
   if(rc!=4)$fatal(1,"continuous input exhausted");
   sequence_=i;sample=1;@(negedge clk);sample=0;
  end
  wait(checks==6&&updates==6);repeat(20)@(negedge clk);
  if(starts!=1||commands!=1||!dut.trial_running||!dut.kernel.active||dut.kernel.epoch!=initial_epoch)
   $fatal(1,"continuous final state starts=%d commands=%d checks=%d updates=%d",starts,commands,checks,updates);
  $fclose(input_fd);$fclose(expected_fd);
  $display("CONTINUOUS EEG PASS: six bit-exact windows past first confirmation, no epoch reset/restart, stable target emits once");$finish;
 end
 initial begin #1000000000;$fatal(1,"continuous EEG timeout checks=%d updates=%d",checks,updates);end
endmodule


