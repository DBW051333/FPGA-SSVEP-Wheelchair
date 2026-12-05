`timescale 1ns/1ps
module tb_diagnostic_stream;
 reg clk=0;always #5 clk=~clk;
 reg rst_n=0,start=0,stop=0,core=0,running=0,trial_running=0,done=0;
 reg sample=0,decision=0,fault=0;
 reg [15:0] seq=0;
 reg signed [31:0] s0=-12345678,s1=256,s2=-1,s3=32'h7fffffff;
 reg [2:0] code=0;
 wire tx,valid,error;wire [7:0] data;
 diagnostic_stream #(.CLOCK_HZ(1000000),.BAUD(100000),.DEPTH(4)) dut(
 .clk(clk),.rst_n(rst_n),.start_press(start),.stop_press(stop),.core_start(core),
 .running(running),.trial_running(trial_running),.trial_done(done),.signal_fresh(1'b1),
 .fault(fault),.numeric_fault(1'b0),.overrun(1'b0),.sample_valid(sample),.sample_ready(1'b1),
 .page(2'd0),.session_page(2'd0),.ui_state(3'd0),.sample_sequence(seq),.decision_sequence(16'd561),.s0(s0),.s1(s1),.s2(s2),.s3(s3),
 .decision_valid(decision),.mask(4'b1011),.confirmations(2'd2),.label_code(3'd3),
 .match_valid(1'b1),.eligible(1'b1),.display_code(code),.malformed(32'd7),.gaps(32'd9),
 .score0(64'sd268435456),.score1(-64'sd1234567890123),.score2(64'sd42),.score3(64'sd0),.score4(64'sd123),.tx(tx));
 uart_rx #(.CLOCK_HZ(1000000),.BAUD(100000)) rx(clk,rst_n,tx,valid,error,data);
 reg [7:0] frame[0:103];integer pos=0,frames=0,fd,i;reg [15:0] crc;reg saw_end=0;
 function automatic [15:0] step(input [15:0] c,input [7:0] b);
  reg [15:0] v;begin v=c^{b,8'd0};for(integer k=0;k<8;k=k+1)v=v[15]?(v<<1)^16'h1021:v<<1;step=v;end
 endfunction
 always @(posedge clk)if(rst_n)begin
  if(error)$fatal(1,"UART framing error");
  if(valid)begin
   if($isunknown(data))$fatal(1,"unknown diagnostic byte");frame[pos]=data;$fwrite(fd,"%c",data);
   if(pos==103)begin
    if({frame[3],frame[2],frame[1],frame[0]}!==32'h31474545)$fatal(1,"magic");
    crc=16'hffff;for(integer k=0;k<102;k=k+1)crc=step(crc,frame[k]);
    if({frame[103],frame[102]}!==crc)$fatal(1,"CRC mismatch");
    if(frames==0)begin
     if(frame[5]!==8'h23||frame[12]!==1||frame[13]!==0)$fatal(1,"simultaneous S1/core/sample lost");
     if({frame[31],frame[30],frame[29],frame[28]}!==-32'sd12345678)$fatal(1,"signed sample");
    end
    if(frame[5][4])begin
     saw_end=1;if(frame[50]!=1||frame[7]!=4)$fatal(1,"end reason/code");
    end
    frames=frames+1;pos=0;
   end else pos=pos+1;
  end
 end
 initial begin
  fd=$fopen("output/diagnostic_wire.bin","wb");
  repeat(5)@(negedge clk);rst_n=1;
  @(negedge clk);start=1;core=1;sample=1;
  @(negedge clk);start=0;core=0;sample=0;running=1;trial_running=1;
  wait(frames==2);
  @(negedge clk);decision=1;
  @(negedge clk);decision=0;code=4;done=1;trial_running=0;
  wait(frames==4);
  if(!saw_end)$fatal(1,"missing trial end");
  // Deliberate overload must be visible and cannot affect producer pins.
  for(i=0;i<20;i=i+1)begin @(negedge clk);sample=1;seq=seq+1'b1;end
  @(negedge clk);sample=0;
  wait(dut.count==0&&dut.state==0&&dut.serial.ready);
  if(dut.dropped==0)$fatal(1,"overflow not counted");
  @(negedge clk);sample=1;seq=1234;
  @(negedge clk);sample=0;
  wait(dut.count==0&&dut.state==0&&dut.serial.ready);repeat(20)@(negedge clk);
  $fclose(fd);
  $display("DIAGNOSTIC STREAM PASS: signed samples, simultaneous events, CRC, end reason, overflow reported");$finish;
 end
 initial begin #20000000;$fatal(1,"diagnostic timeout");end
endmodule
