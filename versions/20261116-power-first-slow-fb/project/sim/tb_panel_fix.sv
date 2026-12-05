`timescale 1ns/1ps
module tb_panel_fix;
 reg clk=0;always #10 clk=~clk;
 reg rst=0,s2=1,s3=1,raw_mute=0,raw_sos=0;
 reg [5:0] sw=0;
 wire [5:0] keys;
 fusion_top #(.KEY_CYCLES(200)) dut(
  .clk(clk),.rst_n(rst),.key_n(2'b11),.receiver_rx(1'b1),.receiver_tx(),.diagnostic_tx(),
  .panel_view_n(s2),.page_next_n(s3),.sw_n(sw),
  .mute_led(raw_mute),.sos_led(raw_sos),.d5(1'b0),.d6(1'b0),
  .ser(1'b0),.rclk(1'b0),.srclk(1'b0),
  .key_in(keys),.dac_din(),.dac_sclk(),.dac_cs_n(),.led(),.hdmi_oe(),
  .tmds_clk_p(),.tmds_clk_n(),.tmds_data_p(),.tmds_data_n());
 GSR GSR(.GSRI(1'b1));
 defparam dut.next_key.DEBOUNCE_CYCLES=5;
 defparam dut.s2_key.DEBOUNCE_CYCLES=5;
 reg start=0,inject=0,feed=0,gap=0;
 reg [3:0] quality=15;
 reg [63:0] scores[0:4];
 reg [15:0] seq=0;
 integer i,flip_releases=0;
 always @(posedge dut.refclk)if(dut.frontend.release_clear)flip_releases=flip_releases+1;
 task tick; @(negedge dut.refclk); endtask
 task window_score(input integer winning,input [63:0] power15,input [3:0] q);
  begin
   tick();
   for(integer k=0;k<5;k=k+1)scores[k]=k==winning?64'd805306368:64'd10000000;
   scores[3]=power15;quality=q;inject=1;
   tick();inject=0;repeat(14)tick();
  end
 endtask
 task samples(input integer count);
  begin
   tick();
   repeat(count)begin
    while(!dut.frontend.sample_ready)tick();
    feed=1;seq=seq+1'b1;tick();feed=0;repeat(3)tick();
   end
   feed=0;tick();
  end
 endtask
 task turn;
  begin repeat(3)window_score(3,64'd850000000,15);end
 endtask
 task manual_page(input [1:0] want);
  begin s3=0;repeat(35)tick();s3=1;repeat(20)tick();
   if(dut.page!=want)$fatal(1,"S3 page %d expected %d",dut.page,want);
  end
 endtask
 task check_hdmi_page(input [1:0] layout,input [5:0] title,input [5:0] number);
  begin
   force dut.frame_tick=1'b1;
   repeat(45)tick();
   release dut.frame_tick;
   if(dut.pixel_ui[9:6]!=={layout,layout})$fatal(1,"HDMI page/session mismatch");
   force dut.canvas_x=12'd384;
   force dut.canvas_y=11'd224;
   repeat(4)tick();
   if(dut.dashboard.text_id!==title)$fatal(1,"HDMI title for layout %d",layout);
   force dut.canvas_x=12'd832;
   force dut.canvas_y=11'd260;
   repeat(4)tick();
   if(dut.dashboard.text_id!==number)$fatal(1,"HDMI page number for layout %d",layout);
   release dut.canvas_x;
   release dut.canvas_y;
  end
 endtask
 task key_window(input integer winner,input [5:0] physical);
  begin
   repeat(3)window_score(winner,64'd10000000,15);
   if(keys!==physical)$fatal(1,"gaze key %d got %b expected %b",winner,keys,physical);
   wait(keys==0);
   // An ineligible window clears the ordinary target latch.
   window_score(-1,64'd10000000,15);
  end
 endtask
 initial begin
  force dut.frontend.running=1'b1;force dut.frontend.trial_running=1'b1;
  force dut.frontend.core_start=start;force dut.frontend.signal_fresh=1'b1;
  force dut.frontend.rx_break=gap;
  force dut.frontend.sample_valid=feed;force dut.frontend.sequence_number=seq;
  force dut.frontend.kernel.engine_ready=1'b1;
  force dut.frontend.kernel.raw_check_valid=inject;
  force dut.frontend.kernel.check_epoch=dut.frontend.kernel.epoch;
  force dut.frontend.kernel.check_sequence=dut.frontend.kernel.last_seq;
  force dut.frontend.kernel.score0=scores[0];force dut.frontend.kernel.score1=scores[1];
  force dut.frontend.kernel.score2=scores[2];force dut.frontend.kernel.score3=scores[3];
  force dut.frontend.kernel.score4=scores[4];force dut.frontend.kernel.channel_mask=quality;
  #100;rst=1;wait(dut.panel_rst_n&&dut.clock_ready);repeat(12)tick();
  if(dut.page!==2'd1||dut.session_page!==2'd1||dut.pixel_ui[9:6]!==4'b0101)
   $fatal(1,"power-on page must show the power key");
  check_hdmi_page(1,2,36);
  for(i=0;i<6;i=i+1)begin
   sw=6'b1<<i;repeat(8)tick();
   case(i)
    0:if(keys!==6'b000001)$fatal(1,"SW0 power");
    1:if(keys!==6'b000010)$fatal(1,"SW1 horn");
    2:if(keys!==6'b001000)$fatal(1,"SW2 faster");
    3:if(keys!==6'b010000)$fatal(1,"SW3 slower");
    4:if(keys!==6'b100000)$fatal(1,"SW4 mute");
    5:if(keys!==6'b000100)$fatal(1,"SW5 SOS");
   endcase
   sw=0;repeat(8)tick();
  end
  s2=0;repeat(18)tick();if(keys!==1)$fatal(1,"S2 power");
  s2=1;repeat(8)tick();if(keys!==0)$fatal(1,"S2 release");
  raw_mute=1;repeat(8)tick();if(dut.panel_leds[11:10]!==2'b10)$fatal(1,"P7-17 SOS feedback");
  raw_mute=0;raw_sos=1;repeat(8)tick();if(dut.panel_leds[11:10]!==2'b01)$fatal(1,"P7-16 mute feedback");
  raw_sos=0;
  tick();start=1;tick();start=0;repeat(8)tick();samples(5);
  if(dut.page!==2'd1)$fatal(1,"S2 must leave the power page selected");
  key_window(0,6'b000001);key_window(1,6'b000010);key_window(2,6'b100000);
  turn();if(dut.page!=2||!dut.frontend.flip_locked)$fatal(1,"1->2 did not lock");
  check_hdmi_page(2,3,37);
  turn();if(dut.page!=2)$fatal(1,"held 15 Hz flipped again");
  samples(404);
  repeat(2)window_score(-1,64'd10000000,15);
  if(!dut.frontend.flip_locked)$fatal(1,"pre-flip samples qualified release");
  samples(1);
  repeat(2)window_score(3,64'd50000000,15);
  if(!dut.frontend.flip_locked)$fatal(1,"eligible weak 15 Hz incorrectly released");
  window_score(-1,64'd10000000,15);
  window_score(-1,64'd10000000,1);
  window_score(-1,64'd10000000,15);
  if(!dut.frontend.flip_locked)$fatal(1,"invalid window counted");
  tick();gap=1;tick();gap=0;
  repeat(2)window_score(-1,64'd10000000,15);
  if(!dut.frontend.flip_locked)$fatal(1,"gap unlocked flip");
  samples(405);
  repeat(2)window_score(-1,64'd10000000,15);
  if(dut.frontend.flip_locked||flip_releases!=1)$fatal(1,"two clean windows did not release samples=%d release_seen=%b count=%d",dut.frontend.page_samples,dut.frontend.release_seen,flip_releases);
  key_window(0,6'b001000);key_window(1,6'b010000);key_window(2,6'b000100);
  repeat(2)window_score(3,64'd850000000,15);
  if(dut.page!=2)$fatal(1,"release did not require a new confirmation streak");
  window_score(3,64'd850000000,15);
  if(dut.page!=0)$fatal(1,"refocus did not flip to directions");
  check_hdmi_page(0,1,38);
  repeat(3)window_score(4,64'd10000000,15);
  if(dut.page!==2'd1)$fatal(1,"17 Hz did not wrap directions to power page");
  turn();
  if(dut.page!=2||!dut.frontend.flip_locked)$fatal(1,"second lock failed");
  manual_page(0);
  if(dut.frontend.flip_locked)$fatal(1,"S3 left a stale lock");
  manual_page(1);manual_page(2);manual_page(0);manual_page(1);
  $display("PANEL FIX PASS: power-first page order, HDMI labels, gaze/S3, wiring, feedback, 15 Hz lock");
  $finish;
 end
 initial begin #5000000;$fatal(1,"panel fix timeout page=%d locked=%b keys=%b",dut.page,dut.frontend.flip_locked,keys);end
endmodule
