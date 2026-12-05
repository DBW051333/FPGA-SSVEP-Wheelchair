`timescale 1ns/1ps
module tb_three_page_video;
 reg clk=0,rst=0,prev_n=1,next_n=1;always #10 clk=~clk;
 wire rx,tx;wire [5:0] keys;wire [3:0] led;
 fusion_top #(.CONTINUOUS_MODE(0)) dut(.clk(clk),.rst_n(rst),.key_n(2'b11),.receiver_rx(rx),.receiver_tx(tx),
 .panel_view_n(prev_n),.page_next_n(next_n),.sw_n(6'd0),.mute_led(1'b0),.sos_led(1'b0),
 .d5(1'b0),.d6(1'b0),.ser(1'b0),.rclk(1'b0),.srclk(1'b0),.key_in(keys),.led(led));
 GSR GSR(.GSRI(1'b1));
 defparam dut.prev_key.DEBOUNCE_CYCLES=4,dut.next_key.DEBOUNCE_CYCLES=4;
 defparam dut.frontend.CLOCK_HZ=1000,dut.frontend.BAUD=100,dut.frontend.COOLDOWN_CYCLES=1000;
 startup_reply_model #(.CLOCK_HZ(1000),.BAUD(100)) receiver(dut.refclk,dut.system_rst_n,tx,1'b1,rx);
 reg update=0,match_=0;reg [2:0] label=0;
 reg previous_good=0;reg [11:0] expected_x;reg [10:0] expected_y;integer rounds=0,cycles,prev_seen=0,next_seen=0;
 always @(posedge dut.refclk)begin
  if(dut.round_start)rounds=rounds+1;
  if(dut.prev_press)prev_seen=prev_seen+1;
  if(dut.next_press)next_seen=next_seen+1;
 end
 always @(posedge dut.pclk)begin
  if(dut.pixel_rst_n&&previous_good)begin
   if(dut.canvas_x!==expected_x||dut.canvas_y!==expected_y)$fatal(1,"180-degree coordinate mapping");
  end
  previous_good=dut.pixel_rst_n;
  expected_x=dut.x<1280?1279-dut.x:0;expected_y=dut.y<720?719-dut.y:0;
 end
 task tick;begin @(negedge dut.refclk);end endtask
 task auxiliary_keys(input integer expected);
  begin
   for(integer k=0;k<3;k=k+1)begin
    prev_n=k==1;next_n=k==0;repeat(12)tick();
    prev_n=1;next_n=1;repeat(12)tick();
    if(dut.page!==expected[1:0]||dut.page_cancel||!dut.frontend.trial_running)$fatal(1,"physical S2/S3 interfered with auto page/round");
   end
  end
 endtask
 task next_page(input integer lab,input integer target);
  integer before_round;
  begin
   wait(dut.frontend.trial_running);repeat(5)tick();before_round=rounds;
   auxiliary_keys(dut.page);label=lab;update=1;match_=1;tick();update=0;match_=0;repeat(4)tick();
   if(dut.page!==target[1:0]||keys!=0||led!=0)$fatal(1,"page transition or phantom action");
   wait(rounds>before_round);repeat(10)tick();
   if(dut.session_page!==target[1:0])$fatal(1,"fresh round page not frozen correctly");
   // Accelerate vertical blank only; leave both clocks and the atomic mailbox real.
   force dut.frame_tick=1'b1;
   cycles=0;
   while(dut.pixel_ui[9:8]!==target[1:0]&&cycles<100)begin tick();cycles=cycles+1;end
   release dut.frame_tick;
   if(dut.pixel_ui[9:8]!==target[1:0])$fatal(1,"HDMI page %b target %0d refpage %0d pixelreset %b srcreset %b dstreset %b mail %b pending %b req %b ack %b",dut.pixel_ui,target,dut.page,dut.pixel_rst_n,dut.status_ref_reset,dut.status_dst_reset,dut.result_cdc.mailbox,dut.result_cdc.pending,dut.result_cdc.request,dut.result_cdc.acknowledge);
   auxiliary_keys(target);repeat(20)tick();if(dut.page!==target[1:0])$fatal(1,"page advanced twice");
  end
 endtask
 initial begin
  force dut.frontend.live_update=update;force dut.frontend.live_match=match_;force dut.frontend.live_label=label;
  force dut.frontend.signal_fresh=1'b1;force dut.frontend.numeric_fault=1'b0;force dut.frontend.overrun=1'b0;
  #123;rst=1;wait(dut.pixel_rst_n);wait(dut.frontend.trial_running);
  repeat(4)begin next_page(4,1);next_page(3,2);next_page(3,0);end
  if(prev_seen==0||next_seen==0)$fatal(1,"physical button injection did not pass key filters");
  $display("THREE PAGE VIDEO PASS: 4 full 1-2-3-1 cycles, real CDC reaches page 3, no actions, 180-degree coordinates");$finish;
 end
 initial begin #50000000;$fatal(1,"three-page video timeout");end
endmodule
