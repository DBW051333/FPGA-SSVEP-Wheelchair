`timescale 1ns/1ps
module tb_hardware;
 reg passed=0,clk=0,rst_n=0;always #10 clk=~clk;
 wire [3:0] led;wire oe,cp,cn;wire [2:0] dp,dn;
 fusion_top #(.CONTINUOUS_MODE(0)) dut(.clk(clk),.rst_n(rst_n),.key_n(2'b11),.receiver_rx(1'b1),
 .page_next_n(1'b1),.panel_view_n(1'b1),.sw_n(6'b0),.mute_led(1'b0),.sos_led(1'b0),
 .d5(1'b0),.d6(1'b0),.ser(1'b0),.rclk(1'b0),.srclk(1'b0),.key_in(),.dac_din(),.dac_sclk(),.dac_cs_n(),
 .receiver_tx(),.led(led),.hdmi_oe(oe),
 .tmds_clk_p(cp),.tmds_clk_n(cn),.tmds_data_p(dp),.tmds_data_n(dn));
 GSR GSR(.GSRI(1'b1));
 realtime a,b;integer trial,n;
 initial begin
  for(trial=0;trial<12;trial=trial+1) begin
   rst_n=0;#(100.137+trial*0.371);rst_n=1;
   @(negedge dut.serializer_reset);a=$realtime;
   @(posedge dut.fclk);b=$realtime;
   if(b-a<50) $fatal(1,"serializer reset released too near first HCLK: %f ns",b-a);
   wait(dut.pixel_rst_n);repeat(20) @(negedge dut.pclk);
   if(!dut.locked||!oe) $fatal(1,"PLL/HDMI enable");
   @(posedge dut.pclk);a=$realtime;repeat(20) @(posedge dut.pclk);b=$realtime;
   if((b-a)/20<13.46 || (b-a)/20>13.48) $fatal(1,"pixel period %f",(b-a)/20);
   @(posedge dut.fclk);a=$realtime;repeat(100) @(posedge dut.fclk);b=$realtime;
   if((b-a)/100<2.69 || (b-a)/100>2.70) $fatal(1,"serial period %f",(b-a)/100);
   for(n=0;n<1000;n=n+1) begin
    @(dut.fclk);#0.05;
    if(dp!==~dn || cp!==~cn || ^dp===1'bx || cp===1'bx) $fatal(1,"invalid differential outputs");
   end
  end
  // Loss of lock while the source clock is still toggling must stop the output
  // clock and restart through the same reset-before-clock sequence.
  force dut.locked=1'b0;#30;
  if(dut.fclk!==0||!dut.serializer_reset||dut.pixel_rst_n) $fatal(1,"lock-loss shutdown");
  release dut.locked;
  @(negedge dut.serializer_reset);a=$realtime;
  @(posedge dut.fclk);b=$realtime;
  if(b-a<50) $fatal(1,"lock-loss recovery reset guard");
  wait(dut.pixel_rst_n);repeat(20) @(negedge dut.pclk);
  if(dp!==~dn||cp!==~cn) $fatal(1,"lock-loss recovery output");
  $display("HARDWARE PRIMITIVE PASS: PLL/CLKDIV/OSER10, 12 asynchronous reset timings");passed=1;$finish;
 end
 initial begin #10000000;$fatal(1,"PLL/reset timeout");end
endmodule

module tb_serializer;
 reg passed=0,fclk=0,reset=1;always #1 fclk=~fclk;
 wire pclk;
 CLKDIV div(.HCLKIN(fclk),.RESETN(1'b1),.CALIB(1'b0),.CLKOUT(pclk));
 defparam div.DIV_MODE="5";
 GSR GSR(.GSRI(1'b1));
 reg [9:0] word=0;reg [23:0] rgb=0;reg de=0,hs=0,vs=0;
 wire p,n,cp,cn;wire [2:0] dp,dn;
 tmds_lane raw(pclk,fclk,reset,word,p,n);
 tmds_tx tx(pclk,fclk,!reset,rgb,hs,vs,de,cp,cn,dp,dn,reset);
 reg [9:0] raw_expected[0:2047],red_expected[0:2047],green_expected[0:2047],blue_expected[0:2047];
 integer wr=0,source=0,trial=0,j,k,bitno,rd,found;
 reg [9:0] got_raw,got_r,got_g,got_b,got_clock;
 always @(posedge pclk or posedge reset)
  if(reset) wr=0;
  else begin
   raw_expected[wr]=word;red_expected[wr]=tx.r;green_expected[wr]=tx.g;blue_expected[wr]=tx.b;wr=wr+1;
  end
 always @(negedge pclk or posedge reset)
  if(reset) begin source=0;word=0;rgb=0;de=0;hs=0;vs=0;end
  else begin
   // A permutation of all 1024 raw symbols avoids ambiguous initial alignment.
   word=(source*137+trial*17)&1023;rgb=$random;
   de=(source%13)!=0;hs=(source%5)==0;vs=(source%7)==0;source=source+1;
  end
 task receive_word;
  begin
   @(negedge cp);#0.05;
   got_raw[0]=p;got_r[0]=dp[2];got_g[0]=dp[1];got_b[0]=dp[0];got_clock[0]=cp;
   for(bitno=1;bitno<10;bitno=bitno+1) begin
    @(fclk);#0.05;
    got_raw[bitno]=p;got_r[bitno]=dp[2];got_g[bitno]=dp[1];got_b[bitno]=dp[0];got_clock[bitno]=cp;
    if(p!==~n || dp!==~dn || cp!==~cn) $fatal(1,"differential polarity");
   end
   if(got_clock!==10'b1111100000) $fatal(1,"forwarded clock word %h",got_clock);
  end
 endtask
 initial begin
  for(trial=0;trial<32;trial=trial+1) begin
   reset=1;repeat(6) @(negedge pclk);#(0.137+trial*0.071);reset=0;
   wait(wr>=20);receive_word;
   found=-1;
   for(j=wr-10;j<wr;j=j+1) if(raw_expected[j]===got_raw) found=j;
   if(found<0) $fatal(1,"unable to find initial word alignment");
   rd=found;
   for(k=0;k<512;k=k+1) begin
    if(got_raw!==raw_expected[rd] || got_r!==red_expected[rd] || got_g!==green_expected[rd] || got_b!==blue_expected[rd])
     $fatal(1,"lost/repeated/misaligned word: trial %d index %d raw %h expected %h RGB %h %h %h expected %h %h %h",trial,rd,got_raw,raw_expected[rd],got_r,got_g,got_b,red_expected[rd],green_expected[rd],blue_expected[rd]);
    rd=rd+1;receive_word;
   end
  end
  $display("SERIALIZER PASS: 16384 consecutive words, RGB/control bit order, 32 reset phases, no lost/repeated words");passed=1;$finish;
 end
 initial begin #1000000;$fatal(1,"serializer timeout");end
endmodule
