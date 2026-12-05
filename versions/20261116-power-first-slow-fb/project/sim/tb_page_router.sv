`timescale 1ns/1ps
module tb_page_router;
 reg clk=0;always #5 clk=~clk;reg rst=0,start=0,stop=0,next_=0,prev=0,valid=0;
 reg [2:0] code=0;wire [1:0] page,session;wire cancel,dv,pv;wire [2:0] dc,pc;
 page_command_router dut(clk,rst,start,stop,next_,prev,valid,code,page,session,cancel,dv,dc,pv,pc);
 task tick;begin @(negedge clk);end endtask
 task arm;begin start=1;tick();start=0;tick();end endtask
 task result_(input [2:0] value,input integer type_,input [2:0] expected);
  begin code=value;valid=1;#1;
   if(dv!==(type_==1)||pv!==(type_==2))$fatal(1,"wrong page command route");
   if(type_==1&&dc!=expected)$fatal(1,"direction code");
   if(type_==2&&pc!=expected)$fatal(1,"panel code");
   tick();valid=0;tick();
  end
 endtask
 initial begin
  repeat(4)tick();rst=1;tick();
  if(page!==2'd1||session!==2'd1)$fatal(1,"power-on page");
  prev=1;tick();prev=0;tick();
  if(page!==2'd0||session!==2'd0)$fatal(1,"reverse from power page wraps to directions");
  for(integer c=1;c<=4;c=c+1)begin arm();result_(c,1,c);result_(c,0,0);end
  arm();result_(5,0,0);if(page!=1)$fatal(1,"17Hz page");
  arm();result_(1,2,1);arm();result_(2,2,2);arm();result_(3,2,5);
  arm();result_(4,0,0);if(page!=2)$fatal(1,"15Hz page");
  arm();result_(1,2,3);arm();result_(2,2,4);arm();result_(3,2,6);
  arm();result_(5,0,0);if(page!=2)$fatal(1,"17Hz disabled page");
  arm();result_(4,0,0);if(page!=0)$fatal(1,"page wrap");
  arm();code=5;valid=1;tick();repeat(12)tick();
  if(page!=1)$fatal(1,"stretched result advanced more than once");
  start=1;tick();start=0;repeat(5)tick();if(page!=1)$fatal(1,"held result replayed in new round");
  valid=0;tick();arm();code=4;valid=1;tick();repeat(8)tick();
  if(page!=2)$fatal(1,"second-to-third transition");
  start=1;tick();start=0;repeat(8)tick();
  if(page!=2)$fatal(1,"same 15Hz result skipped third page");
  valid=0;tick();arm();result_(5,0,0);if(page!=2)$fatal(1,"second page skipped third page");
  arm();result_(4,0,0);if(page!=0)$fatal(1,"third page must return to first");
  arm();stop=1;valid=1;#1;if(dv||pv)$fatal(1,"stop race");tick();stop=0;valid=0;tick();
  $display("PAGE ROUTER PASS: 4 directions, 6 keys, unused targets, one-shot, page/stop cancellation");$finish;
 end
endmodule
