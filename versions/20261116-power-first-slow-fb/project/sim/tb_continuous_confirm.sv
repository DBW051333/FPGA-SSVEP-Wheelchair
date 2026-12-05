`timescale 1ns/1ps
module tb_continuous_confirm;
 reg clk=0;always #5 clk=~clk;
 reg rst=0,start=0,clear=0,sample=0,inject=0,fifth=1;
 reg [15:0] sequence_=0;
 reg signed [63:0] s0=0,s1=0,s2=0,s3=0,s4=0;
 wire active,update,matched,result_valid;wire [1:0] confirmations;
 ssvep_live_kernel #(.CLOCK_HZ(1000000)) dut(
  .clk(clk),.rst_n(rst),.start(start),.cca_method(1'b0),.confirmation_clear(clear),
  .sample_valid(sample),.sample0(32'd1),.sample1(32'd2),.sample2(32'd3),.sample3(32'd4),
  .sample_bad(4'd0),.sample_sequence(sequence_),.fifth_enabled(fifth),.ingress_overrun(1'b0),
  .active(active),.result_valid(result_valid),.confirmations(confirmations),
  .live_update(update),.live_match(matched));
 integer updates=0,i,old_updates;reg saw_match=0;
 reg [15:0] saved_epoch;reg [7:0] saved_count;reg [6:0] saved_wp,saved_rp;
 reg [166:0] saved_head;reg saved_head_valid;
 always @(posedge clk)if(update)begin updates=updates+1;saw_match=matched;end
 task tick;begin @(negedge clk);end endtask
 task score(input integer target,input integer expected);
  begin
   tick();s0=0;s1=0;s2=0;s3=0;s4=0;
   case(target)0:s0=64'sd268435456;1:s1=64'sd268435456;2:s2=64'sd268435456;
    3:s3=64'sd268435456;4:s4=64'sd268435456;endcase
   saw_match=0;inject=1;tick();inject=0;repeat(16)tick();
   if(saw_match!==expected[0])$fatal(1,"post-clear confirmation mismatch target=%d expected=%d got=%b",target,expected,saw_match);
   if(!active)$fatal(1,"recognition stopped");
  end
 endtask
 task clear_streak;
  begin
   tick();saved_epoch=dut.epoch;saved_count=dut.count;saved_wp=dut.wp;saved_rp=dut.rp;
   saved_head=dut.head;saved_head_valid=dut.head_valid;clear=1;
   @(posedge clk);#1;
   if(confirmations!=0||dut.decision_state!=0||update||result_valid)$fatal(1,"clear did not cancel decision/streak");
   if(dut.epoch!=saved_epoch||dut.count!=saved_count||dut.wp!=saved_wp||dut.rp!=saved_rp||
      dut.head!==saved_head||dut.head_valid!==saved_head_valid||dut.reset_pending)
    $fatal(1,"clear reset EEG epoch/FIFO/head");
   tick();clear=0;
  end
 endtask
 initial begin
  force dut.raw_check_valid=inject;force dut.check_epoch=dut.epoch;force dut.check_sequence=dut.last_seq;
  force dut.score0=s0;force dut.score1=s1;force dut.score2=s2;force dut.score3=s3;force dut.score4=s4;
  force dut.channel_mask=4'b1111;force dut.engine_ready=1'b0;
  repeat(5)tick();rst=1;start=1;tick();start=0;repeat(5)tick();
  for(i=0;i<5;i=i+1)begin sequence_=i;sample=1;tick();sample=0;repeat(5)tick();end
  if(dut.count==0||!dut.head_valid||dut.reset_pending)$fatal(1,"FIFO fixture not populated");
  score(0,0);score(0,0);score(0,1);score(0,1);
  clear_streak();
  score(0,0);score(0,0);score(0,1);
  // A page change during decision processing must discard that old decision.
  tick();s0=0;s1=64'sd268435456;inject=1;tick();inject=0;
  wait(dut.decision_state==6);old_updates=updates;clear_streak();repeat(4)tick();
  if(updates!=old_updates)$fatal(1,"in-flight old-page decision escaped clear");
  score(1,0);score(1,0);score(1,1);
  fifth=0;clear_streak();score(4,0);score(4,0);score(4,0);
  score(3,0);score(3,0);score(3,1);
  // Samples still enqueue on the exact clock that clears confirmation.
  tick();saved_epoch=dut.epoch;saved_count=dut.count;saved_wp=dut.wp;
  sequence_=5;sample=1;clear=1;@(posedge clk);#1;
  if(dut.epoch!=saved_epoch||dut.count!=saved_count+1||dut.wp!=saved_wp+1||confirmations!=0||dut.reset_pending)
   $fatal(1,"sample acceptance interrupted by confirmation clear");
  if(dut.fifo[saved_wp][31:0]!==32'd4)$fatal(1,"simultaneous sample lost");
  tick();sample=0;clear=0;
  score(3,0);score(3,0);score(3,1);
  $display("CONTINUOUS CONFIRM PASS: page clear needs three fresh decisions, cancels in-flight decision, preserves epoch/FIFO and accepts simultaneous sample");$finish;
 end
 initial begin #200000;$fatal(1,"continuous confirmation timeout");end
endmodule
