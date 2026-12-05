`timescale 1ns/1ps
module tb_trial_uart_e2e;
 reg clk=0;always #18.518518519 clk=~clk;
 reg rst_n=0,rx=1,start_press=0;wire tx,diagnostic_tx,reply_rx;wire [2:0] code;wire running,fresh,fault,move_valid;wire [2:0] move_code;
 ssvep_live_frontend #(.CLOCK_HZ(27000000)) dut(.clk(clk),.rst_n(rst_n),.start_press(start_press),.stop_press(1'b0),
 .ui_page(2'd0),.ui_session_page(2'd0),.ui_state(),.page_restart(1'b0),.round_start(),.receiver_rx(rx & reply_rx),.receiver_tx(tx),.diagnostic_tx(diagnostic_tx),.display_code(code),.stream_on(running),.signal_fresh(fresh),.fault(fault),.command_valid(move_valid),.command_code(move_code));
 wire ds,sclk,rclk;ssvep_segments #(.SCAN_CYCLES(27000),.HALF_BIT_CYCLES(27)) display(clk,rst_n,code,ds,sclk,rclk);

 startup_reply_model #(.CLOCK_HZ(27000000)) receiver(clk,rst_n,tx,1'b1,reply_rx);
 wire diagnostic_valid,diagnostic_error;wire [7:0] diagnostic_data;
 integer diagnostic_fd;
 uart_rx #(.CLOCK_HZ(27000000),.BAUD(230400)) diagnostic_monitor(clk,rst_n,diagnostic_tx,diagnostic_valid,diagnostic_error,diagnostic_data);
 initial diagnostic_fd=$fopen("output/trial_diagnostic_wire.bin","wb");
 always @(posedge clk)if(rst_n)begin
  if(diagnostic_error)$fatal(1,"diagnostic UART framing");
  if(diagnostic_valid)$fwrite(diagnostic_fd,"%c",diagnostic_data);
 end
 reg control_clk=0;always #10 control_clk=~control_clk;
 wire [11:0] target_x,target_y;wire [3:0] directions;
 wire din,dsclk,dcs;wire watchdog;
 motion_link #(.PULSE_CYCLES(50000)) link(.src_clk(clk),.clk(control_clk),
  .reset_n(rst_n&&running&&fresh&&!fault&&!start_press),.src_valid(move_valid),.src_command(move_code),
  .target_x(target_x),.target_y(target_y),.direction_led(directions),.watchdog_fault(watchdog));
 dac_pair_driver dac(control_clk,target_x,target_y,din,dsclk,dcs);
 reg [15:0] dac_word=0;reg [11:0] dac_y=12'h666,dac_x=12'h666,dac_buffer=12'h666;
 integer dac_bits=0,event_count=0,forward_pairs=0;
 always @(posedge clk)if(move_valid)event_count=event_count+1;
 always @(negedge dcs)begin dac_bits=0;dac_word=0;end
 always @(negedge dsclk)if(!dcs)begin dac_word={dac_word[14:0],din};dac_bits=dac_bits+1;end
 always @(posedge dcs)if(dac_bits>0)begin
  if(dac_bits!=16)$fatal(1,"integrated DAC truncated frame");
  if(dac_word[15:12]==1)dac_buffer=dac_word[11:0];
  else if(dac_word[15:12]==8)begin
   dac_x=dac_word[11:0];dac_y=dac_buffer;
   if(dac_x==12'h666&&dac_y==12'hc00)forward_pairs=forward_pairs+1;
  end else $fatal(1,"integrated DAC opcode");
 end
 reg [7:0] bytes[0:28908-1];reg [63:0] expected[0:14];
 wire command_valid,command_error;wire [7:0] command;
 uart_rx #(.CLOCK_HZ(27000000)) monitor(clk,rst_n,tx,command_valid,command_error,command);
 integer commands=0,checks=0,samples=0,i,j,k;
 reg [15:0] shifted=0;integer bits=0;reg [7:0] seen[0:7];
 always @(posedge sclk)begin shifted={shifted[14:0],ds};bits=bits+1;end
 always @(posedge rclk)begin
  if(bits!=16)$fatal(1,"595 transfer framing");bits=0;
  for(integer z=0;z<8;z=z+1)if(shifted[7:0]==(1<<z))seen[z]=shifted[15:8];
 end
 always @(posedge clk)if(rst_n)begin
  if(fault)$fatal(1,"numeric fault in full UART replay");
  if(command_error)$fatal(1,"receiver command framing error");
  if(command_valid)begin
   case(commands%3)0:if(command!=8'h76)$fatal(1,"expected reset v");
    1:if(command!=8'h64)$fatal(1,"expected defaults d");2:if(command!=8'h62)$fatal(1,"expected start");
    default:$fatal(1,"unexpected repeated receiver command");endcase commands=commands+1;
  end
  if(dut.sample_valid)samples=samples+1;
  if(dut.check_valid)begin
   if(checks>=3)$fatal(1,"unexpected extra check");
   if(dut.score0!==expected[5*checks]||dut.score1!==expected[5*checks+1]||
      dut.score2!==expected[5*checks+2]||dut.score3!==expected[5*checks+3]||dut.score4!==expected[5*checks+4])
    $fatal(1,"UART replay score mismatch at check %0d",checks);
   if(dut.mask!=15)$fatal(1,"channel mask mismatch");
   if(checks<2&&code!=0)$fatal(1,"premature displayed confirmation");
   checks=checks+1;$display("UART E2E exact score window %0d seq=%0d",checks,dut.check_seq);
  end
 end
 task send_byte(input [7:0] value);
  begin rx=0;#8680;for(integer b=0;b<8;b=b+1)begin rx=value[b];#8680;end rx=1;#8680;end
 endtask
 initial begin
  $readmemh("sim/fixtures/replay_bytes.hex",bytes);$readmemh("sim/fixtures/replay_scores5.hex",expected);
  repeat(5)@(negedge clk);rst_n=1;wait(commands==3);#1000;
  @(negedge clk);start_press=1;@(negedge clk);start_press=0;wait(commands==6);#1000;
  if(!running)$fatal(1,"stream did not start");
  for(i=0;i<28908;i=i+66)begin
   for(j=0;j<66;j=j+1)send_byte(bytes[i+j]);
   // 66 ten-bit frames at 115200 (434 clk/bit), exactly one pair per 8ms.
   #2271200;
  end
  wait(checks==3);wait(code==1);#20000000;
  if(samples!=437||commands!=6||!fresh)$fatal(1,"sample count/commands/freshness mismatch %0d",samples);
  if(seen[0]!==8'hF8||seen[1]!==8'hFF)$fatal(1,"physical 595 did not display 7");
  #760000000;
  if(fresh||code!=1)$fatal(1,"confirmed result not held after stream stops");
  #20000000;
  if(seen[0]!==8'hF8||seen[1]!==8'hFF)$fatal(1,"595 failed to retain confirmed 7");
  if(event_count!=1||forward_pairs==0||directions!=0||dac_x!=12'h666||dac_y!=12'h666)
   $fatal(1,"UART to motion/DAC event or return-to-neutral failure");
  $fclose(diagnostic_fd);
  $display("TRIAL UART E2E PASS: S1, real UART frames, three exact score windows, 7Hz display held after stream stops");$finish;
 end
 initial begin #(64'd10000000000);$fatal(1,"UART end-to-end timeout");end
endmodule
