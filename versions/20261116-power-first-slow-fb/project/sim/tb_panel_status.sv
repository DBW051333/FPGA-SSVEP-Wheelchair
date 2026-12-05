`timescale 1ns/1ps
module tb_panel_status;
reg [11:0] leds=0;reg dv=0,sv=0;wire [23:0] status;
panel_status dut(leds,dv,sv,status);
integer mask,i,expected;
initial begin
 #1;if(status[19:16]!==0)$fatal(1,"invalid feedback");
 dv=1;sv=1;
 for(mask=0;mask<32;mask=mask+1)begin
 leds={2'b10,mask[4:0],mask[4:0]};expected=0;
 for(i=0;i<5;i=i+1)if(mask&(1<<i))expected=i+1;
 #1;if(status[10:8]!==expected || status[13:11]!==expected)$fatal(1,"level decode");
 if(status[17:16]!==((mask==0)?2'b00:2'b11))$fatal(1,"zero unknown");
 if(status[19:18]!==3 || status[15:14]!==2)$fatal(1,"direct flags");
 end
 sv=0;#1;if(status[17:16]!==0)$fatal(1,"serial invalid");
 dv=0;#1;if(status[19:16]!==0)$fatal(1,"all invalid");
 if(status[4:2]!==5)$fatal(1,"emotion disabled");
 $display("PANEL STATUS PASS");$finish;
end
endmodule
