`timescale 1ns/1ps
module tb_fusion_auto;
 reg clk=0,rst=0;always #10 clk=~clk;reg [1:0] key=3;
 wire rx,tx;wire [5:0] keys;wire [3:0] led;
 fusion_top #(.CONTINUOUS_MODE(0)) dut(.clk(clk),.rst_n(rst),.key_n(key),.receiver_rx(rx),.receiver_tx(tx),.diagnostic_tx(),
 .panel_view_n(1'b1),.page_next_n(1'b1),.sw_n(6'd0),
 .mute_led(1'b0),.sos_led(1'b0),.d5(1'b0),.d6(1'b0),.ser(1'b0),.rclk(1'b0),.srclk(1'b0),
 .key_in(keys),.dac_din(),.dac_sclk(),.dac_cs_n(),.led(led),.hdmi_oe(),
 .tmds_clk_p(),.tmds_clk_n(),.tmds_data_p(),.tmds_data_n());
 GSR GSR(.GSRI(1'b1));
 defparam dut.frontend.CLOCK_HZ=1000,dut.frontend.BAUD=100,dut.frontend.COOLDOWN_CYCLES=1000;
 defparam dut.motion.PULSE_CYCLES=500,dut.key_link.PULSE_CYCLES=500;
 startup_reply_model #(.CLOCK_HZ(1000),.BAUD(100)) receiver(dut.refclk,dut.system_rst_n,tx,1'b1,rx);
 reg update=0,match_=0;reg [2:0] label=0;integer rounds=0;
 always @(posedge dut.refclk)if(dut.round_start)rounds=rounds+1;
 task tick;begin @(negedge dut.refclk);end endtask
 task confirm(input integer lab,input integer expected_key,input integer expected_direction);
  integer oldround;
  begin
   wait(dut.frontend.trial_running);repeat(5)tick();oldround=rounds;
   label=lab;update=1;match_=1;tick();update=0;match_=0;
   repeat(20)tick();
   if(keys!==(6'b1<<expected_key)&&expected_key>=0)$fatal(1,"functional key map label=%0d got=%b",lab,keys);
   if(expected_key<0&&keys!=0)$fatal(1,"unexpected panel key");
   if(led!==expected_direction[3:0])$fatal(1,"direction/page result produced wrong motion lab=%0d expected=%0d got=%b page=%0d session=%0d armed=%b link=%b cancel=%b req=%b used=%b",lab,expected_direction,led,dut.page,dut.session_page,dut.router.armed,dut.link_reset_n,dut.session_cancelled,dut.motion.request,dut.motion.used);
   wait(rounds>oldround);
  end
 endtask
 initial begin
  force dut.frontend.live_update=update;force dut.frontend.live_match=match_;force dut.frontend.live_label=label;
  force dut.frontend.signal_fresh=1'b1;force dut.frontend.numeric_fault=1'b0;force dut.frontend.overrun=1'b0;
  #123;rst=1;wait(dut.clock_ready);wait(rounds>=1);
  confirm(0,-1,1);confirm(1,-1,2);confirm(2,-1,4);confirm(3,-1,8);
  confirm(4,-1,0);if(dut.page!=1)$fatal(1,"17Hz page transition");
  confirm(0,0,0);confirm(1,1,0);confirm(2,4,0);
  confirm(3,-1,0);if(dut.page!=2)$fatal(1,"functional page transition");
  confirm(0,2,0);confirm(1,3,0);confirm(2,5,0);
  confirm(3,-1,0);if(dut.page!=0)$fatal(1,"speed page wrap");
  wait(dut.frontend.trial_running);repeat(5)tick();label=0;update=1;match_=1;tick();update=0;match_=0;
  wait(led==1);key[1]=0;#100;if(led!=0||keys!=0)$fatal(1,"raw stop failed");
  key[1]=1;repeat(3000)tick();if(dut.frontend.trial_running||led!=0||keys!=0)$fatal(1,"stop resumed automatically");
  $display("FUSION AUTO PASS: no S1, all directions and six named keys, three gaze pages, mailbox rearm, raw stop");$finish;
 end
 initial begin #5000000;$fatal(1,"fusion auto timeout rounds=%0d page=%0d state=%0d",rounds,dut.page,dut.frontend.state);end
endmodule
