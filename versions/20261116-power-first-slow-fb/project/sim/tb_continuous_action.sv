`timescale 1ns/1ps
module tb_continuous_action;
 reg clk=0,rst=0;always #10 clk=~clk;reg [1:0] key=3;
 wire rx,tx;wire [5:0] keys;wire [3:0] led;
 fusion_top #(.CONTINUOUS_MODE(1),.SAME_TARGET_RETRIGGER(0),.ACTION_CYCLES(10000)) dut(.clk(clk),.rst_n(rst),.key_n(key),.receiver_rx(rx),.receiver_tx(tx),.diagnostic_tx(),
 .panel_view_n(1'b1),.page_next_n(1'b1),.sw_n(6'd0),
 .mute_led(1'b0),.sos_led(1'b0),.d5(1'b0),.d6(1'b0),.ser(1'b0),.rclk(1'b0),.srclk(1'b0),
 .key_in(keys),.dac_din(),.dac_sclk(),.dac_cs_n(),.led(led),.hdmi_oe(),
 .tmds_clk_p(),.tmds_clk_n(),.tmds_data_p(),.tmds_data_n());
 GSR GSR(.GSRI(1'b1));
 defparam dut.frontend.CLOCK_HZ=2700,dut.frontend.BAUD=270;

 startup_reply_model #(.CLOCK_HZ(2700),.BAUD(270)) receiver(dut.refclk,dut.system_rst_n,tx,1'b1,rx);
 reg update=0,match_=0,fresh_=1;reg [2:0] label=0;
 integer rounds=0,events=0,dst_cycles=0,began,previous_events;reg [15:0] epoch_before;
 always @(posedge dut.refclk)begin
  if(dut.round_start)rounds=rounds+1;
  if(dut.command_valid)events=events+1;
  if(dut.system_rst_n&&dut.frontend.running&&dut.frontend.round_reset)$fatal(1,"continuous recognizer reset its window");
 end
 always @(posedge clk)dst_cycles=dst_cycles+1;
 task tick;begin @(negedge dut.refclk);end endtask
 task emit(input integer lab,input integer matched);
  begin label=lab;match_=matched;update=1;tick();update=0;end
 endtask
 task direction(input integer lab,input integer expected);
  begin tick();emit(lab,1);wait(led==expected);#1;if(keys!=0)$fatal(1,"direction drove function key");end
 endtask
 task function_key(input integer lab,input integer expected);
  begin tick();emit(lab,1);wait(keys==(6'b1<<expected));#1;if(led!=0)$fatal(1,"function drove direction");end
 endtask
 task page_forward(input integer lab,input integer expected);
  begin tick();emit(lab,1);wait(dut.page==expected);repeat(20)tick();
   if(led!=0||keys!=0||rounds!=1||!dut.frontend.trial_running)$fatal(1,"page interrupted continuous session");
   if(dut.frontend.kernel.epoch!=epoch_before)$fatal(1,"page reset EEG epoch");
  end
 endtask
 initial begin
  force dut.frontend.live_update=update;force dut.frontend.live_match=match_;force dut.frontend.live_label=label;
  force dut.frontend.signal_fresh=fresh_;force dut.frontend.numeric_fault=1'b0;force dut.frontend.overrun=1'b0;
  #123;rst=1;wait(dut.clock_ready);wait(rounds==1);repeat(20)tick();epoch_before=dut.frontend.kernel.epoch;
  direction(0,1);began=dst_cycles;previous_events=events;
  repeat(25)tick();emit(0,1);repeat(25)tick();
  if(events!=previous_events)$fatal(1,"same target emitted repeated action");
  wait(led==0);if(dst_cycles-began!=10000)$fatal(1,"fixed pulse was extended/truncated");
  emit(0,1);repeat(30)tick();if(led!=0||events!=previous_events)$fatal(1,"same target replayed after expiry");
  direction(1,2);repeat(1000)@(negedge clk);
  direction(2,4);began=dst_cycles;
  wait(led==0);if(dst_cycles-began!=10000)$fatal(1,"new target did not reset duration");
  direction(3,8);repeat(100)@(negedge clk);
  page_forward(4,1);
  function_key(0,0);repeat(100)@(negedge clk);
  function_key(1,1);repeat(100)@(negedge clk);
  function_key(2,4);began=dst_cycles;
  wait(keys==0);if(dst_cycles-began!=10000)$fatal(1,"functional switch duration");
  page_forward(3,2);
  function_key(0,2);repeat(100)@(negedge clk);
  function_key(1,3);repeat(100)@(negedge clk);
  function_key(2,5);began=dst_cycles;
  wait(keys==0);if(dst_cycles-began!=10000)$fatal(1,"SOS duration");
  // Invalid windows unlock a new confirmation episode without stopping EEG.
  tick();emit(2,0);tick();emit(2,1);wait(keys==6'b100000);
  fresh_=0;repeat(20)tick();if(keys!=0||led!=0)$fatal(1,"stale data did not cancel action");
  fresh_=1;repeat(20)tick();if(keys!=0||led!=0)$fatal(1,"stale recovery replayed old action");
  page_forward(3,0);
  // Cross the old 18s terminal threshold while recognition remains active.
  repeat(54000)tick();
  if(rounds!=1||!dut.frontend.trial_running||!dut.frontend.kernel.active||dut.frontend.kernel.epoch!=epoch_before)
   $fatal(1,"continuous recognition timed out/restarted");
  direction(0,1);key[1]=0;#100;if(keys!=0||led!=0)$fatal(1,"raw S4 failed");
  key[1]=1;repeat(12000)tick();if(dut.frontend.trial_running||keys!=0||led!=0)$fatal(1,"stop resumed automatically");
  $display("CONTINUOUS ACTION PASS: all actions, live switching/re-timing, same-target one-shot, no pause/18s restart, pages, stale and S4");$finish;
 end
 initial begin #15000000;$fatal(1,"continuous action timeout page=%d led=%b keys=%b rounds=%d",dut.page,led,keys,rounds);end
endmodule
