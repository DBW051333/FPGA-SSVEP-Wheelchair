`timescale 1ns/1ps
module tb_auto_page_sources;
 reg clk=0,rst=0,start=0,stop=0,next_=0,prev=0,valid=0;always #5 clk=~clk;
 reg [2:0] code=0;wire [1:0] page,session;wire cancel,dv,pv;wire [2:0] dc,pc;
 page_command_router #(.AUTO_MODE(1)) dut(clk,rst,start,stop,next_,prev,valid,code,page,session,cancel,dv,dc,pv,pc);
 integer c,cycle_,expected=0;reg [1:0] before_page;
 task tick;begin @(negedge clk);end endtask
 task buttons(input integer pattern);
  begin
   before_page=page;next_=pattern&1;prev=(pattern>>1)&1;
   repeat(4)begin #1;if(cancel||dv||pv)$fatal(1,"manual key changed automatic routing");tick();end
   if(page!==before_page)$fatal(1,"S2/S3 changed auto page from %0d to %0d",before_page,page);
   next_=0;prev=0;tick();
  end
 endtask
 initial begin
  repeat(4)tick();rst=1;tick();
  for(cycle_=0;cycle_<100;cycle_=cycle_+1)begin
   for(c=0;c<4;c=c+1)buttons(c);
   start=1;tick();start=0;tick();
   for(c=0;c<4;c=c+1)buttons(c);
   // Both auxiliary key strobes coincide with a legitimate gaze result.
   code=page==0?5:4;valid=1;next_=1;prev=1;#1;
   if(!cancel||dv||pv)$fatal(1,"valid gaze must be sole auto page command");
   expected=expected==2?0:expected+1;tick();
   if(page!==expected[1:0])$fatal(1,"expected deterministic next page");
   repeat(8)tick();start=1;tick();start=0;repeat(8)tick();
   if(page!==expected[1:0])$fatal(1,"held result replayed");
   valid=0;next_=0;prev=0;tick();
  end
  $display("AUTO PAGE SOURCES PASS: 100 gaze advances, all S2/S3 combinations before/during/after rounds, no backward transitions");$finish;
 end
endmodule
