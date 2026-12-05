`timescale 1ns/1ps
module tb_uart_recovery;
 GSR GSR(.GSRI(1'b1));
 localparam HZ=2700000,BAUD=270000;
 reg clk=0;always #5 clk=~clk;
 reg rst=0,sample=0,stop=0;
 reg signed [31:0] s0=0,s1=0,s2=0,s3=0;
 reg [15:0] seq=0;
 reg [31:0] malformed=0;
 wire rx,tx,stream,fresh,fault,command;
 wire [2:0] code;
 ssvep_live_frontend #(.CLOCK_HZ(HZ),.BAUD(BAUD),.AUTO_MODE(1),
  .CONTINUOUS_MODE(1),.SAME_TARGET_RETRIGGER(0),.DEFAULTS_QUIET_CYCLES(27000),
  .RETRY_CYCLES(100000)) dut(
  .clk(clk),.rst_n(rst),.start_press(1'b0),.stop_press(stop),.receiver_rx(rx),
  .receiver_tx(tx),.diagnostic_tx(),.ui_page(2'd0),.ui_session_page(2'd0),.ui_state(),
  .page_restart(1'b0),.round_start(),.display_code(),.stream_on(stream),.signal_fresh(fresh),
  .fault(fault),.command_valid(command),.command_code(code));
 defparam dut.kernel.CLOCK_HZ=27000000;
 startup_reply_model #(.CLOCK_HZ(HZ),.BAUD(BAUD)) receiver(clk,rst,tx,1'b1,rx);
 wire [11:0] x,y;
 wire [3:0] led;
 motion_link #(.PULSE_CYCLES(8000000),.CONTINUOUS_MODE(1)) motion(
  .src_clk(clk),.clk(clk),.reset_n(rst&&stream&&fresh&&!fault),
  .src_valid(command&&fresh&&!fault),.src_command(code),.target_x(x),.target_y(y),
  .direction_led(led),.watchdog_fault());
 wire tx_valid;
 wire [7:0] tx_byte;
 uart_rx #(.CLOCK_HZ(HZ),.BAUD(BAUD)) monitor(clk,rst,tx,tx_valid,,tx_byte);
 integer starts=0,confirmations=0,checks_after_gap=0,commands=0;
 reg after_gap=0;
 always @(posedge clk)if(rst)begin
  if(tx_valid&&tx_byte=="v")starts=starts+1;
  if(after_gap&&dut.check_valid)checks_after_gap=checks_after_gap+1;
  if(after_gap&&dut.live_update&&dut.observer_eligible)confirmations=confirmations+1;
  if(command)begin
   if(code!=1||(after_gap&&confirmations<3))$fatal(1,"unconfirmed/stale command");
   commands=commands+1;
  end
 end
 task load_window(input integer first);
  integer f,i,rc;
  begin
   f=$fopen("sim/fixtures/continuous_625.input.txt","r");
   if(!f)$fatal(1,"fixture missing");
   for(i=0;i<625;i=i+1)begin
    while(!dut.sample_ready||dut.kernel.debug_fifo_count>=32)@(negedge clk);
    rc=$fscanf(f,"%d %d %d %d\n",s0,s1,s2,s3);
    if(rc!=4)$fatal(1,"fixture exhausted");
    seq=first+i;sample=1;@(negedge clk);sample=0;
   end
   $fclose(f);
  end
 endtask
 initial begin
  force dut.sample_valid=sample;force dut.s0=s0;force dut.s1=s1;
  force dut.s2=s2;force dut.s3=s3;force dut.sequence_number=seq;
  force dut.malformed=malformed;
  repeat(5)@(negedge clk);rst=1;
  wait(stream);repeat(5)@(negedge clk);
  load_window(0);wait(commands==1&&led==1);
  @(negedge clk);malformed=1;after_gap=1;
  repeat(3)@(negedge clk);
  if(!stream||fault||led!=0||x!=12'h666||y!=12'h666||starts!=1)
    $fatal(1,"bad frame did not cancel motion within the same session");
  repeat(12)@(negedge clk);
  if(commands!=1||led!=0)$fatal(1,"old action replayed");
  load_window(627);wait(commands==2&&led==1);
  if(starts!=1||checks_after_gap<3||!stream||fault)$fatal(1,"fresh window did not resume in the same session");
  wait(!fresh);repeat(4)@(negedge clk);
  if(led!=0)$fatal(1,"stale stream failed to cancel motion");
  wait(starts==2);
  @(negedge clk);stop=1;@(negedge clk);stop=0;
  wait(tx_valid&&tx_byte=="s");repeat(200)@(negedge clk);
  if(stream||starts!=2||led!=0)$fatal(1,"S4 failed to stop retry");
  $display("UART RECOVERY PASS: revoke old motion, three new confirmations without restart, sustained outage retries, S4 cancels");
  $finish;
 end
 initial begin #1000000000;$fatal(1,"UART recovery timeout starts=%d commands=%d new_checks=%d",starts,commands,checks_after_gap);end
endmodule
