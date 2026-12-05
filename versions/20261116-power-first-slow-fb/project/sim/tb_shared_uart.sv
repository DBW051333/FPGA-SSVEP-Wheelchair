`timescale 1ns/1ps
module tb_shared_uart;
 GSR GSR(.GSRI(1'b1));
 localparam STRESS_GAPS=0;
 // Floating SOS and rolling band energy model of the mixed UART fixture.
 localparam integer FIRST_BANDPOWER_SCORE=3;
 reg clk=0;always #5 clk=~clk;reg rst_n=0,rx=1,start=0,stop=0;
 wire [1:0] emotion_label;wire [2:0] emotion_state;
 wire tx,valid,stream,fresh,fault;wire [6:0] score;
 wire bv,be,ssvep_fault,metrics_fault,ssvep_fresh;wire [7:0] bd;
 integer ssvep_checks=0,rebases=0;reg check_stream=1;
 ssvep_live_frontend #(.CLOCK_HZ(1152000),.AUTO_MODE(1),.CONTINUOUS_MODE(1),.SAME_TARGET_RETRIGGER(1)) ssvep(
  .clk(clk),.rst_n(rst_n),.start_press(start),.stop_press(stop),.receiver_rx(rx),.receiver_tx(tx),
  .diagnostic_tx(),.ui_page(2'd0),.ui_session_page(2'd0),.ui_state(),.display_code(),
  .page_restart(1'b0),.round_start(),.stream_on(stream),.signal_fresh(ssvep_fresh),.fault(ssvep_fault),
  .command_valid(),.command_code(),.eeg_byte_valid(bv),.eeg_byte_error(be),.eeg_byte_data(bd));
 defparam ssvep.kernel.CLOCK_HZ=27000000;
 eeg_metrics #(.CLOCK_HZ(1152000)) dut(.clk(clk),.rst_n(rst_n),.running(stream),
  .byte_valid(bv),.byte_error(be),.byte_data(bd),.score(score),.valid(valid),.stream_on(),
  .signal_fresh(fresh),.fault(metrics_fault),.emotion_label(emotion_label),.emotion_state(emotion_state));
 assign fault=ssvep_fault||metrics_fault;
 always @(posedge clk)if(rst_n&&ssvep.rx_break)rebases=rebases+1;
 always @(posedge clk)if(rst_n&&ssvep.check_valid)ssvep_checks=ssvep_checks+1;
 always @(posedge clk)if(rst_n&&stream&&fault&&check_stream)$fatal(1,"merged front-end fault ssvep=%b metrics=%b",ssvep_fault,metrics_fault);

 reg [31:0] data[0:1999];integer j,c,pos,raw;reg [23:0] word;
 reg [15:0] emotion_expected[0:15];integer emotion_checks=0;
 always @(posedge clk)if(rst_n&&dut.emotion_result&&!STRESS_GAPS)begin
  if(emotion_checks>=4)$fatal(1,"unexpected extra emotion output");
  if(emotion_label!==emotion_expected[emotion_checks*4][1:0]||
     dut.emotion_score0!==emotion_expected[emotion_checks*4+1]||
     dut.emotion_score1!==emotion_expected[emotion_checks*4+2]||
     dut.emotion_score2!==emotion_expected[emotion_checks*4+3])$fatal(1,"emotion UART reference mismatch %d",emotion_checks);
  emotion_checks=emotion_checks+1;
 end
 integer command_count=0;reg [7:0] got;
 // Decode transmitted configuration commands independently from DUT state.
 initial forever begin
  @(negedge tx);repeat(15)@(negedge clk);
  for(integer bitno=0;bitno<8;bitno=bitno+1)begin got[bitno]=tx;repeat(10)@(negedge clk);end
  if(!tx)$fatal(1,"TX stop bit");
  if(command_count==0&&got!="v")$fatal(1,"expected v");
  if(command_count==1&&got!="d")$fatal(1,"expected d");
  if(command_count==2&&got!="b")$fatal(1,"expected b");
  command_count=command_count+1;
  if(got=="v"||got=="d")begin
   // A real UART response. The parser stays reset until b is transmitted.
   repeat(50)@(negedge clk);
   send_byte("O");send_byte("K");
   if(got=="v")begin send_byte("$");send_byte("$");send_byte("$");end
  end
 end
 task send_byte(input [7:0] value);
 begin
  rx=0;repeat(10)@(negedge clk);
  for(integer b=0;b<8;b=b+1)begin rx=value[b];repeat(10)@(negedge clk);end
  rx=1;repeat(10)@(negedge clk);
 end endtask
 task packet(input integer id,input integer row,input integer is_cyton,input [7:0] footer=8'hc0);
 begin
  send_byte(8'ha0);send_byte(id);
  for(c=0;c<8;c=c+1)begin
   // Deliberately different Daisy data proves the selected physical bank.
   raw=(is_cyton&&c<4)?$rtoi($itor($signed(data[row*4+c]))/256.0*8388607.0/187500.0):0;
   word=raw;send_byte(word[23:16]);send_byte(word[15:8]);send_byte(word[7:0]);
  end
  for(pos=0;pos<6;pos=pos+1)send_byte(0);
  send_byte(footer);
 end endtask
 initial begin
  $readmemh("sim/mixed.hex",data);$readmemh("sim/emotion_uart_expected.hex",emotion_expected);
  repeat(5)@(negedge clk);rst_n=1;wait(stream);repeat(120)@(negedge clk);
  packet(0,0,0);packet(1,0,1);
  for(j=0;j<510;j=j+1)begin packet(2+j*2+(STRESS_GAPS?(j/50)*2:0),j%500,0);packet(3+j*2+(STRESS_GAPS?(j/50)*2:0),j%500,1);repeat(210000)@(negedge clk);end
  repeat(4000)@(negedge clk);
  if(ssvep_checks<4)$fatal(1,"missing concurrent SSVEP windows %d",ssvep_checks);
  if(!valid||score!=FIRST_BANDPOWER_SCORE||fault||command_count!=3||(!STRESS_GAPS&&(emotion_checks!=4||emotion_state!=3)))$fatal(1,"UART result %d valid %d fault %d commands %d",score,valid,fault,command_count);
  // Match the original attention buffer: a small sequence gap retains its score.
  packet(238,0,0,8'h00);
  repeat(4)@(negedge clk);
  if(!stream||fault||rebases!=1||!ssvep.trial_running)$fatal(1,"bad footer restarted session");
  packet(240,0,0);packet(241,0,1);repeat(4000)@(negedge clk);
  if(!stream||fault||!ssvep_fresh||rebases!=2||command_count!=3)
    $fatal(1,"gap restarted stream or failed rebase");
  if(!valid||score!=FIRST_BANDPOWER_SCORE||(!STRESS_GAPS&&emotion_state==3))$fatal(1,"small packet gap discarded attention score");
  repeat(870000)@(negedge clk);
  if(fresh||valid||emotion_state!=4)$fatal(1,"stale data still valid");
  stop=1;@(negedge clk);stop=0;repeat(2000)@(negedge clk);
  if(stream||valid||emotion_state!=0||got!="s")$fatal(1,"stop failed");
  $display("SHARED UART PASS: concurrent SSVEP scoring, v/$$$/d/quiet/b, Cyton ch1..4, actual spectral result and four exact emotion logits, gap reset, timeout, stop");$finish;
 end
 initial begin #2000000000;$fatal(1,"UART timeout");end
endmodule
