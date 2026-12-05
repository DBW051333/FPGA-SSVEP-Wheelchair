`timescale 1ns/1ps
// Exercise the shared scalar/stream DSP through real instructions and trap paths.
module tb_shared_scalar;
 GSR GSR(.GSRI(1'b1));
 reg clk=0;always #5 clk=~clk;reg rst_n=0;
 wire bd,fd,bfault,ffault;wire signed [63:0] bs,fs;
 baseline_ssvep_engine #(.DATA_DEPTH(64),.CODE_DEPTH(32),.ERROR_PC(31),
  .CODE_FILE("sim/fixtures/scalar_program.hex"),.DATA_FILE("sim/fixtures/scalar_data.hex")) baseline(
  .clk(clk),.rst_n(rst_n),.sample_valid(1'b0),.sample0(32'sd0),.sample1(32'sd0),.sample2(32'sd0),.sample3(32'sd0),
  .sample_bad(4'd0),.sample_reset(1'b0),.sample_active(1'b0),.sample_method(1'b0),.sample_epoch(16'd0),.sample_sequence(16'd0),
  .check_valid(bd),.score0(bs),.numeric_fault(bfault));
 ssvep_engine #(.DATA_DEPTH(64),.CODE_DEPTH(32),.ERROR_PC(31),
  .CODE_FILE("sim/fixtures/scalar_program.hex"),.DATA_FILE("sim/fixtures/scalar_data.hex")) fast(
  .clk(clk),.rst_n(rst_n),.sample_valid(1'b0),.sample0(32'sd0),.sample1(32'sd0),.sample2(32'sd0),.sample3(32'sd0),
  .sample_bad(4'd0),.sample_reset(1'b0),.sample_active(1'b0),.sample_method(1'b0),.sample_epoch(16'd0),.sample_sequence(16'd0),
  .check_valid(fd),.score0(fs),.numeric_fault(ffault));
 reg bdone=0,fdone=0;reg signed [63:0] captured_b,captured_f;
 always @(negedge clk)begin
  if(!rst_n)begin bdone=0;fdone=0;end
  else begin
   if(bd||bfault)begin bdone=1;captured_b=bs;end
   if(fd||ffault)begin fdone=1;captured_f=fs;end
  end
 end
 integer cases=0,cycles;reg [31:0] rng=32'h13579abc;
 reg signed [63:0] av,bv;
 task check(input signed [63:0] a,b,input bit expected_fault);
 begin
  @(posedge clk);#1;rst_n=0;repeat(4)@(posedge clk);
  @(negedge clk);
  baseline.data_ram.linear.memory_bank.memory[0]=a;
  baseline.data_ram.linear.memory_bank.memory[1]=b;
  fast.data_ram.linear.memory_bank.memory[0]=a;
  fast.data_ram.linear.memory_bank.memory[1]=b;
  @(posedge clk);#1;rst_n=1;cycles=0;
  while(!bdone||!fdone)begin @(posedge clk);#1;cycles=cycles+1;if(cycles>500)$fatal(1,"scalar timeout");end
  if(bfault!==expected_fault||ffault!==expected_fault)$fatal(1,"scalar trap mismatch case=%0d",cases);
  if(!expected_fault&&captured_b!==captured_f)$fatal(1,"scalar product mismatch case=%0d a=%0d b=%0d base=%0d fast=%0d",cases,a,b,captured_b,captured_f);
  cases=cases+1;
 end endtask
 integer i;
 initial begin
  check(64'sh8000000000000000,64'sd268435456,0);
  check(64'sh7fffffffffffffff,64'sd268435456,0);
  check(64'sh8000000000000000,-64'sd268435456,1);
  check(64'sh7fffffffffffffff,64'sd536870912,1);
  check(1,134217728,0);check(-1,134217728,0);
  check(3,134217728,0);check(-3,134217728,0);
  check(0,64'sh8000000000000000,0);
  for(i=0;i<64;i=i+1)begin
   rng={rng[30:0],rng[31]^rng[21]^rng[1]^rng[0]};av=$signed(rng);
   rng={rng[30:0],rng[31]^rng[21]^rng[1]^rng[0]};bv=$signed(rng);
   check(av,bv,0);
  end
  $display("SHARED SCALAR PASS: %0d exact instruction-level products, ties, signs and overflow traps",cases);
  $finish;
 end
 initial begin #2000000;$fatal(1,"shared scalar timeout");end
endmodule
