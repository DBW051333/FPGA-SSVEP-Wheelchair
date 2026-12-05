`timescale 1ns/1ps
module tb_direction_dac_e2e;
 reg clk=0,rst=0;always #10 clk=~clk;reg [1:0] key=3;
 wire din,dsclk,dcs;wire rx,tx;wire [5:0] keys;wire [3:0] led;
 fusion_top #(.CONTINUOUS_MODE(1),.SAME_TARGET_RETRIGGER(1),.ACTION_CYCLES(15000)) dut(.clk(clk),.rst_n(rst),.key_n(key),.receiver_rx(rx),.receiver_tx(tx),.diagnostic_tx(),
 .panel_view_n(1'b1),.page_next_n(1'b1),.sw_n(6'd0),
 .mute_led(1'b0),.sos_led(1'b0),.d5(1'b0),.d6(1'b0),.ser(1'b0),.rclk(1'b0),.srclk(1'b0),
 .key_in(keys),.dac_din(din),.dac_sclk(dsclk),.dac_cs_n(dcs),.led(led),.hdmi_oe(),
 .tmds_clk_p(),.tmds_clk_n(),.tmds_data_p(),.tmds_data_n());
 GSR GSR(.GSRI(1'b1));
 defparam dut.frontend.CLOCK_HZ=2700,dut.frontend.BAUD=270;

 startup_reply_model #(.CLOCK_HZ(2700),.BAUD(270)) receiver(dut.refclk,dut.system_rst_n,tx,1'b1,rx);
 reg [15:0] word_=0;integer bits_=0,frames_=0;reg [11:0] by_=0,ax_=0;reg [3:0] led_prev=0;
 realtime last_change=0;integer seen_=0;
 always @(led)begin last_change=$realtime;led_prev=led;end
 always @(negedge dcs)begin bits_=0;word_=0;end
 always @(negedge dsclk)if(!dcs)begin word_={word_[14:0],din};bits_=bits_+1;end
 always @(posedge dcs)if(bits_>0)begin
  if(bits_!=16)$fatal(1,"DAC truncated");
  case(word_[15:12])
   1:by_=word_[11:0];
   8:begin
    ax_=word_[11:0];frames_=frames_+1;
    if($realtime-last_change>80000)begin
     case(led)
      0:if({ax_,by_}!==24'h666666)$fatal(1,"neutral wire code");
      1:begin if({ax_,by_}!==24'h666c00)$fatal(1,"forward wire code %h %h",ax_,by_);seen_=seen_|1;end
      2:begin if({ax_,by_}!==24'h666000)$fatal(1,"back wire code");seen_=seen_|2;end
      4:begin if({ax_,by_}!==24'h000666)$fatal(1,"left wire code");seen_=seen_|4;end
      8:begin if({ax_,by_}!==24'hc00666)$fatal(1,"right wire code");seen_=seen_|8;end
      default:$fatal(1,"unknown direction");
     endcase
    end
   end
   default:$fatal(1,"DAC opcode");
  endcase
 end
 reg update=0,match_=0;reg [2:0] label=0;integer rounds=0,cycles=0,began,last_event;
 always @(posedge clk)cycles=cycles+1;
 always @(posedge dut.refclk)begin
  if(dut.round_start)rounds=rounds+1;
  if(dut.system_rst_n&&dut.frontend.running&&dut.frontend.round_reset)$fatal(1,"window reset");
 end
 task tick;begin @(negedge dut.refclk);end endtask
 task emit(input integer lab);begin $display("EMIT lab=%d page=%d cycles=%d",lab,dut.page,cycles);tick();label=lab;match_=1;update=1;tick();update=0;end endtask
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
  force dut.frontend.live_update=update;force dut.frontend.live_match=match_;force dut.frontend.live_label=label;
  force dut.frontend.signal_fresh=1'b1;force dut.frontend.numeric_fault=1'b0;force dut.frontend.overrun=1'b0;
  #123;rst=1;wait(dut.clock_ready);wait(rounds>=1);$display("STARTED");repeat(20)tick();
  emit(0);wait(led==1);repeat(10000)@(negedge clk);
  emit(0);wait(dut.motion.remaining>14980);began=cycles;
  repeat(6000)@(negedge clk);if(led!=1)$fatal(1,"same target not continued across original expiry");
  emit(1);wait(led==2);began=cycles;
  wait(led==0);if(cycles-began!=15000)$fatal(1,"different target not timed for 3s");
  emit(2);wait(led==4);repeat(6000)@(negedge clk);emit(3);wait(led==8);repeat(6000)@(negedge clk);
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
  if(seen_!=15||frames_<20)$fatal(1,"missing DAC direction coverage %d",seen_);
  $display("DIRECTION DAC E2E PASS: ten actions, same-target renewal, new-target switch, exact duration, page mapping and S4");$finish;
 end
 initial begin #10000000;$fatal(1,"3s integrated timeout page=%d keys=%b led=%b",dut.page,keys,led);$display("rounds=%d state=%d running=%b canceled=%b",rounds,dut.frontend.state,dut.frontend.running,dut.session_cancelled);end
endmodule
