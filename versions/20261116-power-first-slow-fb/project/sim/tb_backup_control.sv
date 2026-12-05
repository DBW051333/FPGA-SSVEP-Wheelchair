`timescale 1ns/1ps
module tb_backup_control;
 reg clk=0,rst=0;always #10 clk=~clk;reg [1:0] key=3;reg s2=1,s3=1;
 wire rx,tx;wire [5:0] keys;wire [3:0] led;
 fusion_top #(.ACTION_CYCLES(15000),.KEY_CYCLES(2500)) dut(
 .clk(clk),.rst_n(rst),.key_n(key),.receiver_rx(rx),.receiver_tx(tx),.diagnostic_tx(),
 .panel_view_n(s2),.page_next_n(s3),.sw_n(6'd0),
 .mute_led(1'b0),.sos_led(1'b0),.d5(1'b0),.d6(1'b0),.ser(1'b0),.rclk(1'b0),.srclk(1'b0),
 .key_in(keys),.dac_din(),.dac_sclk(),.dac_cs_n(),.led(led),.hdmi_oe(),
 .tmds_clk_p(),.tmds_clk_n(),.tmds_data_p(),.tmds_data_n());
 GSR GSR(.GSRI(1'b1));
 defparam dut.next_key.DEBOUNCE_CYCLES=10;
 defparam dut.s2_key.DEBOUNCE_CYCLES=10;
 defparam dut.frontend.CLOCK_HZ=2700,dut.frontend.BAUD=270;
 startup_reply_model #(.CLOCK_HZ(2700),.BAUD(270)) receiver(dut.refclk,dut.system_rst_n,tx,1'b1,rx);
 reg update=0,match_=1;reg [2:0] label=0;integer rounds=0,cycles=0,began;
 always @(posedge clk)cycles=cycles+1;
 always @(posedge dut.refclk)if(dut.round_start)rounds=rounds+1;
 task tick;begin @(negedge dut.refclk);end endtask
 task emit(input integer lab);begin tick();label=lab;update=1;tick();update=0;repeat(20)tick();end endtask
 task keycheck(input integer lab,input integer bit_);
  begin emit(lab);if(keys!==(6'b1<<bit_)||led!=0)$fatal(1,"wrong key mapping %d %b",lab,keys);
   // Stable same target confirmations cannot extend the fixed function press.
   repeat(5)emit(lab);
   wait(keys==0);repeat(20)tick();emit(lab);if(keys!=0)$fatal(1,"held function retriggered");
  end
 endtask
 task page_(input integer lab,input integer pg);
  begin emit(lab);if(dut.page!=pg||keys!=0||led!=0||rounds!=1||!dut.frontend.trial_running)
   $fatal(1,"page/session cancel pg=%d",dut.page);end
 endtask
 task manual_page(input integer pg);
  begin
   s3=0;repeat(40)tick();
   if(dut.page!=pg||dut.session_page!=pg||led!=0||dut.gaze_keys!=0)
    $fatal(1,"S3 page/output cancellation pg=%d",dut.page);
   repeat(60)tick();if(dut.page!=pg)$fatal(1,"held S3 repeated");
   s3=1;repeat(40)tick();
  end
 endtask
 initial begin
  force dut.frontend.live_update=update;force dut.frontend.live_match=match_;force dut.frontend.live_label=label;
  force dut.frontend.signal_fresh=1'b1;force dut.frontend.numeric_fault=1'b0;
  #123;rst=1;wait(dut.panel_rst_n);repeat(10)@(negedge clk);
  // S2 works before EEG initialization, independently of classifier/feedback.
  s2=0;wait(keys==1);if(dut.page!=0)$fatal(1,"S2 changed page");
  repeat(50)@(negedge clk);s2=1;repeat(5)@(negedge clk);if(keys!=0)$fatal(1,"S2 release");
  wait(rounds==1);wait(dut.clock_ready);repeat(20)tick();
  emit(0);if(led!=1)$fatal(1,"forward led=%b reset=%b fault=%b ingress=%b state=%d armed=%b cmd=%b/%d cancel=%b",led,dut.link_reset_n,dut.core_fault,dut.frontend.ingress_fault,dut.frontend.state,dut.router.armed,dut.command_valid,dut.command_code,dut.session_cancelled);
  repeat(10000)@(negedge clk);emit(0);
  repeat(6000)@(negedge clk);if(led!=1)$fatal(1,"renewal did not cross original expiry");
  emit(1);if(led!=2)$fatal(1,"new direction switch");
  wait(led==0);
  emit(2);if(led!=4)$fatal(1,"left");emit(3);if(led!=8)$fatal(1,"right");
  // S2 is independent and must not interrupt direction recognition/output.
  s2=0;wait(keys==1);emit(0);if(led!=1||keys!=1||dut.page!=0)$fatal(1,"S2 interfered");
  s2=1;repeat(5)@(negedge clk);if(keys!=0)$fatal(1,"S2 release during motion");
  page_(4,1);
  keycheck(0,0);keycheck(1,1);keycheck(2,4);
  // A failed classifier check rearms a function only after later confirmation.
  match_=0;emit(2);match_=1;emit(2);if(keys!=16)$fatal(1,"function rearm");
  page_(3,2);keycheck(0,2);keycheck(1,3);keycheck(2,5);
  page_(3,0);if(rounds!=1||!dut.frontend.trial_running)$fatal(1,"recognition stopped");
  // A short glitch must not page. A real press cancels active motion.
  s3=0;repeat(3)tick();s3=1;repeat(20)tick();
  if(dut.page!=0)$fatal(1,"S3 bounce paged");
  emit(0);if(led!=1)$fatal(1,"motion before S3");manual_page(1);
  if(rounds!=1||!dut.frontend.trial_running||dut.session_cancelled)
   $fatal(1,"S3 restarted/stopped recognition");
  emit(1);if(keys!=2)$fatal(1,"key before S3");manual_page(2);
  manual_page(0);
  emit(0);s2=0;wait(keys==1);key[1]=0;#100;if(keys!=0||led!=0)$fatal(1,"S4 priority");
  key[1]=1;repeat(100)@(negedge clk);if(keys!=0)$fatal(1,"held S2 resumed after stop");
  s2=1;repeat(10)@(negedge clk);s2=0;wait(keys==1);s2=1;repeat(10)@(negedge clk);
  wait(!dut.stream_on);manual_page(1);
  if(dut.stream_on||dut.frontend.trial_running||keys!=0||led!=0)
   $fatal(1,"S3 resumed stopped collection");
  $display("BACKUP CONTROL PASS: S3 debounce/hold/cycle/cancel/stopped paging; direction renewal/switch, six short keys, no held-key renewal, page loop, independent S2 hold/release and S4");$finish;
 end
 // Independently count actual destination timer widths, not task scheduling.
 integer mt=0,kt=0;reg [3:0] old_led=0;reg [5:0] old_gaze=0;
 always @(negedge clk)begin
  if(dut.motion.remaining==14999)mt=0;else if(led!=0)mt=mt+1;
  if(old_led!=0&&led==0&&dut.link_reset_n&&mt!=14999)$fatal(1,"direction width %d",mt);
  if(dut.key_link.remaining==2499)kt=0;else if(dut.gaze_keys!=0)kt=kt+1;
  if(old_gaze!=0&&dut.gaze_keys==0&&dut.link_reset_n&&kt!=2499)$fatal(1,"key width %d",kt);
  old_led=led;old_gaze=dut.gaze_keys;
 end
 initial begin #10000000;$fatal(1,"backup control timeout page=%d keys=%b rounds=%d",dut.page,keys,rounds);end
endmodule
