`timescale 1ns/1ps
module tb_live_kernel;
 reg clk=0;always #5 clk=~clk;
 reg rst_n=0,start=0;wire active,update,match_;wire [2:0] label;
 reg inject=0;reg signed [63:0] injected_score0=0,injected_score1=0,injected_score2=0,injected_score3=0,injected_score4=0;
 reg fifth=1;reg [3:0] mask=15;wire [1:0] confirms;wire result_valid;wire [1:0] kind;wire [2:0] result_label;
 ssvep_live_kernel #(.CLOCK_HZ(1000)) dut(.clk(clk),.rst_n(rst_n),.start(start),.cca_method(1'b0),.confirmation_clear(1'b0),
 .sample_valid(1'b0),.sample0(32'sd0),.sample1(32'sd0),.sample2(32'sd0),.sample3(32'sd0),
 .sample_bad(4'd0),.sample_sequence(16'd0),.fifth_enabled(fifth),.ingress_overrun(1'b0),.active(active),
 .result_valid(result_valid),.result_kind(kind),.result_label(result_label),.confirmations(confirms),
 .live_update(update),.live_match(match_),.live_label(label),.debug_pc(),.gap_count(),.numeric_fault(),
 .check_sequence_number(),.channel_mask(),.score0(),.score1(),.score2(),.score3(),.check_valid(),.sample_ready());
 integer updates=0,confirmed=0;reg matched;reg [2:0] got_label;
 always @(posedge clk)if(update)begin updates=updates+1;matched=match_;got_label=label;end
 always @(posedge clk)if(result_valid&&kind==0)confirmed=confirmed+1;
 task score(input integer target,input integer expected);
  begin
   @(negedge clk);injected_score0=0;injected_score1=0;injected_score2=0;injected_score3=0;injected_score4=0;
   case(target)0:injected_score0=64'sd268435456;1:injected_score1=64'sd268435456;
    2:injected_score2=64'sd268435456;3:injected_score3=64'sd268435456;4:injected_score4=64'sd268435456;endcase
   matched=0;inject=1;@(negedge clk);inject=0;repeat(15)@(negedge clk);
   if(matched!==expected[0])$fatal(1,"confirmation mismatch: target %0d got %0d expected %0d",target,matched,expected);
   if(expected&&got_label!=target)$fatal(1,"wrong confirmed label");
   if(!active)$fatal(1,"continuous kernel stopped after confirmation");
  end
 endtask
 initial begin
  force dut.raw_check_valid=inject;force dut.check_epoch=dut.epoch;force dut.check_sequence=16'd0;
  force dut.score4=injected_score4;force dut.score0=injected_score0;force dut.score1=injected_score1;
  force dut.score2=injected_score2;force dut.score3=injected_score3;force dut.channel_mask=mask;
  repeat(4)@(negedge clk);rst_n=1;start=1;@(negedge clk);start=0;repeat(5)@(negedge clk);
  score(0,0);score(0,0);score(0,1);score(0,1);score(0,1);
  score(1,0);score(1,0);score(1,1);
  score(-1,0);score(1,0);score(1,0);score(1,1);
  mask=1;score(1,0);mask=15;
  score(2,0);score(2,0);score(2,1);score(3,0);score(3,0);score(3,1);
  score(4,0);score(4,0);score(4,1);fifth=0;score(4,0);score(4,0);score(4,0);
  repeat(19000)@(negedge clk);
  if(!active)$fatal(1,"continuous session retained 18 second timeout");
  if(updates!=25)$fatal(1,"wrong update count %0d",updates);
  $display("LIVE KERNEL PASS: all labels, streak saturation, change/reject, channel mask, continuous operation");$finish;
 end
 initial begin #1000000;$fatal(1,"kernel test timeout");end
endmodule
