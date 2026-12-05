`timescale 1ns/1ps
module tb_fusion_control;
 reg clk=0,rst_n=0;always #10 clk=~clk;
 reg [1:0] key_n=3;reg [5:0] sw=6'b000001;
 wire receiver_rx,receiver_tx;
 wire [3:0] led;wire [5:0] keys;wire din,sclk,cs;
 fusion_top #(.CONTINUOUS_MODE(0)) dut(.clk(clk),.rst_n(rst_n),.key_n(key_n),.receiver_rx(receiver_rx),
 .receiver_tx(receiver_tx),.led(led),.hdmi_oe(),
 .tmds_clk_p(),.tmds_clk_n(),.tmds_data_p(),.tmds_data_n(),
 .page_next_n(1'b1),.panel_view_n(1'b1),.sw_n(sw),.mute_led(1'b0),.sos_led(1'b0),.d5(1'b0),.d6(1'b0),
 .ser(1'b0),.rclk(1'b0),.srclk(1'b0),.key_in(keys),.dac_din(din),.dac_sclk(sclk),.dac_cs_n(cs));
 startup_reply_model #(.CLOCK_HZ(1000),.BAUD(100)) receiver(dut.refclk,dut.system_rst_n,receiver_tx,1'b1,receiver_rx);
 GSR GSR(.GSRI(1'b1));
 defparam dut.frontend.CLOCK_HZ=1000,dut.frontend.BAUD=100;
 defparam dut.motion.PULSE_CYCLES=5000;
 defparam dut.key_link.PULSE_CYCLES=5000;
 reg page_next=0,page_prev=0;
 reg start=0,stop=0,update=0,match=0,fresh=1,numeric=0;reg [1:0] label=0;
 integer events=0,frames=0,bits=0;reg [15:0] word=0;reg [11:0] buffer_y=12'h666,actual_x=12'h666,actual_y=12'h666;
 always @(posedge dut.refclk)if(dut.command_valid)events=events+1;
 always @(negedge cs)begin word=0;bits=0;end
 always @(negedge sclk)if(!cs)begin word={word[14:0],din};bits=bits+1;end
 always @(posedge cs)if(bits>0)begin
  if(bits!=16)$fatal(1,"DAC frame truncated");
  if(word[15:12]==1)buffer_y=word[11:0];
  else if(word[15:12]==8)begin actual_x=word[11:0];actual_y=buffer_y;frames=frames+1;end
  else $fatal(1,"DAC opcode");
 end
 task begin_trial;
 begin
  @(negedge dut.refclk);start=1;@(negedge dut.refclk);start=0;
  wait(dut.frontend.trial_running);repeat(12)@(negedge dut.refclk);
 end endtask
 task confirm(input [1:0] lab);
 begin @(negedge dut.refclk);label=lab;update=1;match=1;
 @(negedge dut.refclk);update=0;match=0;end endtask
 task neutral;
 begin #80000;if(actual_x!==12'h666||actual_y!==12'h666||led!==0)$fatal(1,"DAC not neutral within 80us events=%0d label=%0d numeric=%b fresh=%b fault=%b X=%h Y=%h led=%b state=%0d",events,label,numeric,fresh,dut.core_fault,actual_x,actual_y,led,dut.frontend.state);end endtask
 initial begin
  force dut.next_press=page_next;force dut.prev_press=page_prev;
  force dut.start_press=start;force dut.stop_press=stop;
  force dut.frontend.live_update=update;force dut.frontend.live_match=match;
  force dut.frontend.live_label=label;force dut.frontend.signal_fresh=fresh;
  force dut.frontend.numeric_fault=numeric;force dut.frontend.overrun=1'b0;
  #123;rst_n=1;wait(dut.system_rst_n&&dut.clock_ready);#1000;$display("fusion clocks ready");
  if(keys!=0)$fatal(1,"held switch must not arm on boot");
  sw=0;#1000;sw=1;#1000;if(keys!=1)$fatal(1,"released switch should arm");
  begin_trial();$display("fusion first trial running");confirm(0);wait(led==1);#80000;
  if(actual_x!=12'h666||actual_y!=12'hc00)$fatal(1,"forward not delivered");
  // Measure the 80us DAC settling bound from actual pulse completion.
  wait(led==0);neutral();confirm(3);#10000;if(led!=0||events!=1)$fatal(1,"result replay");
  begin_trial();confirm(2);wait(led==4);#2000;key_n[1]=0;#100;
  if(keys!=0||led!=0)$fatal(1,"raw stop priority");neutral();
  key_n[1]=1;#2000;if(keys!=0)$fatal(1,"held switch resumed after stop");
  sw=0;#2000;sw=1;#1000;if(keys!=1)$fatal(1,"switch rearm");
  begin_trial();key_n[1]=0;#200;key_n[1]=1;#1000;confirm(0);
  #3000;if(led!=0||dut.frontend.trial_running)$fatal(1,"short raw S4 failed to cancel pending trial");
  begin_trial();confirm(1);wait(led==2);numeric=1;neutral();numeric=0;
  #2000;if(led!=0)$fatal(1,"fault resumed action");
  begin_trial();confirm(3);wait(led==8);fresh=0;neutral();fresh=1;#2000;if(led!=0)$fatal(1,"stale resumed action");
  begin_trial();stop=1;confirm(0);stop=0;#2000;if(led!=0)$fatal(1,"simultaneous stop/confirm");
  begin_trial();confirm(0);wait(led==1);force dut.locked=0;neutral();release dut.locked;
  #3000;if(led!=0)$fatal(1,"PLL recovery replay");
  // Actual top-level digital outputs: four positional keys, mute and SOS.
  sw=0;#2000;
  @(negedge dut.refclk);page_next=1;@(negedge dut.refclk);page_next=0;repeat(12)@(negedge dut.refclk);
  if(dut.page!=1)$fatal(1,"page 1 navigation");
  for(integer c=0;c<4;c=c+1)begin
   begin_trial();confirm(c);wait(dut.gaze_keys!=0);#1000;
   if(keys!==(6'b1<<c)||led!=0)$fatal(1,"panel key page produced wrong key or movement");
   wait(dut.gaze_keys==0);neutral();
  end
  @(negedge dut.refclk);page_next=1;@(negedge dut.refclk);page_next=0;repeat(12)@(negedge dut.refclk);
  for(integer c=0;c<2;c=c+1)begin
   begin_trial();confirm(c);wait(dut.gaze_keys!=0);#1000;
   if(keys!==(6'b1<<(c+4))||led!=0)$fatal(1,"mute/SOS output");
   wait(dut.gaze_keys==0);neutral();
  end
  begin_trial();confirm(2);#10000;if(keys!=0||led!=0)$fatal(1,"unused target acted");
  @(negedge dut.refclk);page_next=1;@(negedge dut.refclk);page_next=0;repeat(12)@(negedge dut.refclk);
  begin_trial();@(negedge dut.refclk);page_next=1;@(negedge dut.refclk);page_next=0;
  repeat(12)@(negedge dut.refclk);confirm(0);#10000;
  if(keys!=0||led!=0||dut.frontend.trial_running)$fatal(1,"page switch failed to cancel trial");
  if(frames<5)$fatal(1,"insufficient DAC frames");
  $display("FUSION CONTROL PASS: frontend/mailbox/DAC, stop, stale, fault, PLL, switch rearm");$finish;
 end
 initial begin #8000000;$display("debug locks=%b%b reset=%b running=%b trial=%b events=%0d command=%b linkreset=%b request=%b used=%b led=%b fault=%b watchdog=%b",dut.locked,dut.ref_locked,dut.system_rst_n,dut.stream_on,dut.frontend.trial_running,events,dut.command_code,dut.link_reset_n,dut.motion.request,dut.motion.used,led,dut.core_fault,dut.watchdog_fault);$fatal(1,"fusion timeout");end
endmodule
