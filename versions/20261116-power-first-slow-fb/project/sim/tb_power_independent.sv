`timescale 1ns/1ps
module tb_power_independent;
 reg clk=0,rst=0;always #10 clk=~clk;reg [1:0] key=3;
 wire rx,tx;wire [5:0] keys;wire [3:0] led;
 fusion_top #(.CONTINUOUS_MODE(1),.SAME_TARGET_RETRIGGER(1),.ACTION_CYCLES(15000)) dut(.clk(clk),.rst_n(rst),.key_n(key),.receiver_rx(rx),.receiver_tx(tx),.diagnostic_tx(),
 .panel_view_n(1'b1),.page_next_n(1'b1),.sw_n(6'd0),
 .mute_led(1'b0),.sos_led(1'b0),.d5(1'b0),.d6(1'b0),.ser(1'b0),.rclk(1'b0),.srclk(1'b0),
 .key_in(keys),.dac_din(),.dac_sclk(),.dac_cs_n(),.led(led),.hdmi_oe(),
 .tmds_clk_p(),.tmds_clk_n(),.tmds_data_p(),.tmds_data_n());
 GSR GSR(.GSRI(1'b1));
 defparam dut.frontend.CLOCK_HZ=2700,dut.frontend.BAUD=270;

 startup_reply_model #(.CLOCK_HZ(2700),.BAUD(270)) receiver(dut.refclk,dut.system_rst_n,tx,1'b1,rx);
 reg [11:0] feedback_=0;reg feedback_valid=0;reg update=0,match_=0,fresh_=1,over_=0;reg [2:0] label=0;integer rounds=0,cycles=0,began,last_event;
 always @(posedge clk)cycles=cycles+1;
 always @(posedge dut.refclk)begin
  if(dut.round_start)rounds=rounds+1;
  if(dut.system_rst_n&&dut.frontend.running&&dut.frontend.round_reset)$fatal(1,"window reset");
 end
 task tick;begin @(negedge dut.refclk);end endtask
 task emit(input integer lab);begin feedback_=lab==0?12'd0:12'hfff;feedback_valid=lab!=0;$display("EMIT lab=%d page=%d cycles=%d",lab,dut.page,cycles);tick();label=lab;match_=1;update=1;tick();update=0;end endtask
 task keycheck(input integer lab,input integer bit_);
  begin emit(lab);wait(keys==(6'b1<<bit_));#1;
   if(led!=0)$fatal(1,"function caused motion");
   if(keys!==(6'b1<<bit_))$fatal(1,"wrong physical key bit");
  end
 endtask
 task page_(input integer lab,input integer pg);
  begin emit(lab);wait(dut.page==pg);repeat(20)tick();
   if(keys!=0||led!=0||rounds!=1||!dut.frontend.trial_running)$fatal(1,"page/session cancel");
  end
 endtask
 initial begin
  force dut.panel_leds=feedback_;force dut.panel_direct_valid=feedback_valid;force dut.panel_serial_valid=feedback_valid;
  force dut.frontend.live_update=update;force dut.frontend.live_match=match_;force dut.frontend.live_label=label;
  force dut.frontend.signal_fresh=fresh_;force dut.frontend.numeric_fault=1'b0;force dut.frontend.overrun=over_;
  #123;rst=1;wait(dut.clock_ready);wait(rounds>=1);$display("STARTED");repeat(20)tick();
  emit(0);wait(led==1);
  repeat(1000)@(negedge clk);fresh_=0;over_=1;tick();over_=0;
  repeat(1000)@(negedge clk);if(led!=1)$fatal(1,"ordinary receive issue interrupted direct action");
  fresh_=1;repeat(8000)@(negedge clk);
  emit(0);wait(dut.motion.remaining>14980);began=cycles;
  repeat(6000)@(negedge clk);if(led!=1)$fatal(1,"same target not continued across original expiry");
  emit(1);wait(led==2);began=cycles;
  wait(led==0);if(cycles-began!=15000)$fatal(1,"different target not timed for 3s");
  emit(2);wait(led==4);emit(3);wait(led==8);
  page_(4,1);
  // Independent reference: page2 mute must bit4/P7-14, never bit3/P7-13.
  keycheck(0,0);keycheck(1,1);keycheck(2,4);
  repeat(10000)@(negedge clk);emit(2);wait(dut.key_link.remaining>14980);began=cycles;
  repeat(6000)@(negedge clk);if(keys!=6'b010000)$fatal(1,"mute renewal lost/wrong speed-down pin");
  page_(3,2);
  keycheck(0,2);keycheck(1,3);keycheck(2,5);began=cycles;
  wait(keys==0);if(cycles-began!=15000)$fatal(1,"SOS duration");
  keycheck(0,2);emit(1);wait(keys==6'b001000);key[1]=0;#100;
  if(keys!=0||led!=0)$fatal(1,"S4 failed");
  key[1]=1;repeat(10000)tick();if(keys!=0||led!=0||dut.frontend.trial_running)$fatal(1,"stop replayed");
  $display("POWER INDEPENDENT PASS: all feedback dark/invalid or lit do not gate outputs, receive interruptions ignored by action timer, ten actions, same-target renewal, new-target switch, exact duration, page mapping and S4");$finish;
 end
 initial begin #10000000;$fatal(1,"3s integrated timeout page=%d keys=%b led=%b",dut.page,keys,led);$display("rounds=%d state=%d running=%b canceled=%b",rounds,dut.frontend.state,dut.frontend.running,dut.session_cancelled);end
endmodule
