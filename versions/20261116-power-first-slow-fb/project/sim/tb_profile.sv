`timescale 1ns/1ps
`include "ssvep_profile.vh"
module tb_profile;
 GSR GSR(.GSRI(1'b1));
 reg clk=0;always #5 clk=~clk;
 reg rst_n=0,valid=0;wire ready,check_valid,fault;
 reg signed [31:0] a=0,b=0,c=0,d=0;reg [3:0] bad=0;reg reset_sample=0,active=1,method=0;
 reg [15:0] seq=0;wire signed [63:0] s0,s1,s2,s3,s4;wire [3:0] mask;wire [15:0] out_seq,epoch,pc;
 ssvep_hardware_core dut(.clk(clk),.rst_n(rst_n),.sample_valid(valid),.sample_ready(ready),
 .sample0(a),.sample1(b),.sample2(c),.sample3(d),.sample_bad(bad),.sample_reset(reset_sample),
 .sample_active(active),.sample_method(method),.sample_epoch(16'd1),.sample_sequence(seq),
 .check_valid(check_valid),.score0(s0),.score1(s1),.score2(s2),.score3(s3),.score4(s4),.channel_mask(mask),
 .check_epoch(epoch),.check_sequence(out_seq),.numeric_fault(fault),.debug_phase(pc),.cycle_counter());
 reg [15:0] previous_phase;
 always @(negedge clk)if(rst_n)begin
  if(pc==dut.HARDWARE_STATES-1)$display("HW_FAIL from=%0d owner=%0d band=%0d target=%0d row=%0d col=%0d filter=%b vector=%b matrix=%b eigen=%b eigen_state=%0d eigp=%0d eigq=%0d apq=%0d norm=%0d scale=%0d",previous_phase,dut.owner,dut.band,dut.target,dut.row,dut.col,dut.filter_fault,dut.vector_fault,dut.matrix_fault,dut.eigen_fault,dut.tensor_solver.state,dut.tensor_solver.p,dut.tensor_solver.q,dut.tensor_solver.apq,dut.tensor_solver.norm,dut.tensor_solver.scale);
  previous_phase=pc;
 end
 integer measure_cycle=0,last_sample_cycle=0;integer accepted_at[0:65535];
 always @(posedge clk)begin
  if(!rst_n)begin measure_cycle=0;last_sample_cycle=0;end
  else begin
   measure_cycle=measure_cycle+1;
   if(valid&&ready)begin last_sample_cycle=measure_cycle;accepted_at[seq]=measure_cycle;end
   if(check_valid)$display("WINDOW_CYCLES case=%0d seq=%0d cycles=%0d",j,out_seq,measure_cycle-accepted_at[out_seq]);
  end
 end

 integer owner_cycles[0:4];integer phase_cycles[0:1023];integer k;
 always @(posedge clk)begin
  if(!rst_n)begin
   for(k=0;k<5;k=k+1)owner_cycles[k]=0;
   for(k=0;k<1024;k=k+1)phase_cycles[k]=0;
  end else begin
   if(pc>=20)begin owner_cycles[dut.owner]=owner_cycles[dut.owner]+1;phase_cycles[pc]=phase_cycles[pc]+1;end
   if(check_valid)begin
    for(k=0;k<5;k=k+1)begin $display("OWNER_CYCLES owner=%0d cycles=%0d",k,owner_cycles[k]);owner_cycles[k]=0;end
    for(k=20;k<dut.HARDWARE_STATES;k=k+1)begin if(phase_cycles[k]>100)$display("PHASE_CYCLES phase=%0d cycles=%0d",k,phase_cycles[k]);phase_cycles[k]=0;end
   end
  end
 end
 integer fi,fe,n,m,count=0,i,j,rc,checks=0;string input_name,expected_name;
 integer exseq,exmask,exepoch;longint ex0,ex1,ex2,ex3,ex4;
 always @(posedge clk)if(rst_n)begin
  if(fault)$fatal(1,"unexpected numeric fault phase=%0d",pc);
  if(check_valid)begin
   rc=$fscanf(fe,"%d %d %d %d %d %d %d %d\n",exseq,exmask,exepoch,ex0,ex1,ex2,ex3,ex4);
   if(rc!=8)$fatal(1,"expected row missing");
   if(out_seq!=exseq||mask!=exmask||epoch!=exepoch||s0!==ex0||s1!==ex1||s2!==ex2||s3!==ex3||s4!==ex4)
    $fatal(1,"score mismatch seq=%0d scores=%0d,%0d,%0d,%0d expected=%0d,%0d,%0d,%0d",out_seq,s0,s1,s2,s3,ex0,ex1,ex2,ex3);
   checks=checks+1;
  end
 end
 initial begin
  for(j=0;j<1;j=j+1)begin
   input_name=$sformatf("sim/fixtures/five_%0d.input.txt",j);
   expected_name=$sformatf("sim/fixtures/five_%0d.expected.txt",j);
   fi=$fopen(input_name,"r");fe=$fopen(expected_name,"r");if(fi==0||fe==0)$fatal(1,"missing fixture");
   rst_n=0;valid=0;repeat(5)@(negedge clk);rst_n=1;checks=0;
   rc=$fscanf(fi,"%d %d\n",n,m);method=m;
   for(i=0;i<n;i=i+1)begin
    while(!ready)@(negedge clk);
    rc=$fscanf(fi,"%d %d %d %d %d %d %d\n",a,b,c,d,bad,reset_sample,active);
    if(rc!=7)$fatal(1,"input row missing");seq=i;valid=1;@(negedge clk);valid=0;
   end
   while(!ready)@(negedge clk);repeat(3)@(negedge clk);
   if(checks!=3)$fatal(1,"missing checks %0d",checks);
   $fclose(fi);$fclose(fe);$display("COMPUTE CASE PASS %0d",j);
  end
  $display("COMPUTE PASS: profile only, first fixture, three exact score windows");$finish;
 end
 initial begin #1500000000;$fatal(1,"compute timeout");end
endmodule


