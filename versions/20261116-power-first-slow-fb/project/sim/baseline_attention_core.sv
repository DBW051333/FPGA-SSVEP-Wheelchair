// 125 Hz, four channels, 500-sample rectangular DFT; Q8 input, Q14 twiddles.
// Alpha 8..12 Hz, beta 13..30 Hz excluding 24.5..25.5 Hz.
// No CPU, synthetic score, or trained attention model is used.
module baseline_attention_core(input wire clk,rst_n,sample_valid,
 input wire signed [31:0] sample0,sample1,sample2,sample3,
 output wire ready,output reg [6:0] score,output reg valid,updated,
 output reg [2:0] good_channels,output reg fault);
 (* syn_romstyle="block_rom" *) reg signed [15:0] sine[0:499];
 initial $readmemh("assets/sine.hex",sine);
 (* syn_ramstyle="block_ram" *) reg signed [55:0] re[0:355],im[0:355];
 wire [8:0] phase_read;
 reg signed [31:0] samples[0:3],lo[0:3],hi[0:3];
 reg signed [39:0] sample_sum[0:3];reg [63:0] sample_square_sum[0:3];
 reg signed [31:0] channel_mean[0:3];reg [1:0] mean_channel;
 reg mean_start;reg signed [39:0] mean_num;wire mean_done;wire signed [39:0] mean_q;
 emotion_divider #(.WIDTH(40)) mean_divide(clk,rst_n,mean_start,mean_num,16'd500,mean_done,mean_q);
 (* syn_ramstyle="block_ram" *) reg signed [23:0] cosine_sum[0:88],sine_sum[0:88];
 reg signed [23:0] old_cosine_sum,old_sine_sum;
 wire signed [24:0] full_cosine_sum=$signed(old_cosine_sum)+$signed(cos_q);
 wire signed [24:0] full_sine_sum=$signed(old_sine_sum)+$signed(sin_q);
 reg signed [55:0] correction_r,correction_i;
 reg [79:0] n_squares,sum_squared,variance_n2;
 // One signed 40x40 squarer serves input statistics, DFT power and variance.
 // All consumers run in mutually exclusive states; full 80-bit output retained.
 reg [1:0] square_channel;
 reg signed [39:0] square_operand;
 // The square and correction/product paths are mutually exclusive. One 40x40
 // multiplier replaces the former separate squarer and 32x25 multiplier.
 reg signed [39:0] multiplier_a,multiplier_b;
 wire signed [79:0] shared_multiplier=multiplier_a*multiplier_b;
 wire signed [79:0] shared_square=shared_multiplier;
 reg [3:0] clipped;
 reg [63:0] alpha[0:3],beta[0:3];
 reg [63:0] total_a,total_b,smooth_a,smooth_b;
 reg have_power;reg [8:0] n,addr,clear_addr;reg [6:0] bin;reg [1:0] channel;
 reg [4:0] state;
 reg signed [55:0] old_r,old_i,new_r,new_i;
 reg signed [47:0] prod_r,prod_i;
 reg signed [15:0] sin_q,cos_q;
 reg signed [31:0] scaled_r,scaled_i;
 reg signed [31:0] multiply_a;
 reg signed [24:0] multiply_b;
 wire signed [56:0] shared_product=shared_multiplier[56:0];
 always @*begin
  multiply_a=0;multiply_b=0;square_operand=0;
  case(state)
   3:begin multiply_a=samples[channel];multiply_b={{9{cos_q[15]}},cos_q};end
   21:begin multiply_a=samples[channel];multiply_b={{9{sin_q[15]}},sin_q};end
   4:begin multiply_a=channel_mean[channel];multiply_b=full_cosine_sum;end
   22:begin multiply_a=channel_mean[channel];multiply_b=full_sine_sum;end
   6:square_operand={{8{scaled_r[31]}},scaled_r};
   20:square_operand={{8{scaled_i[31]}},scaled_i};
   8:square_operand=sample_sum[channel];
   18:square_operand={{8{samples[square_channel][31]}},samples[square_channel]};
  endcase
  if(state==3||state==21||state==4||state==22)begin
   multiplier_a={{8{multiply_a[31]}},multiply_a};
   multiplier_b={{15{multiply_b[24]}},multiply_b};
  end else begin
   multiplier_a=square_operand;multiplier_b=square_operand;
  end
 end
 reg [63:0] square_r,square_i;
 reg [71:0] numerator,denominator,quotient,remainder;
 reg [6:0] div_bit,target;
 reg [8:0] cos_addr;
 wire [7:0] freq_bin={1'b0,bin}+8'd32;
 wire alpha_bin=freq_bin<=48;
 wire beta_bin=freq_bin>=52&&!(freq_bin>=98&&freq_bin<=102);
 wire [9:0] phase_next={1'b0,phase_read}+freq_bin;
 // One synchronous read and one selected write infer a compact block RAM.
 // State 19 primes the read after bin changes; phase_read is stable in state 2.
 wire phase_clear=state==0&&clear_addr<89;
 wire phase_write=rst_n&&(phase_clear||(state==5&&channel==3));
 wire [8:0] phase_address=phase_write&&phase_clear?clear_addr:{2'b0,bin};
 wire [8:0] phase_value=phase_clear?9'd0:phase_next>=500?phase_next-500:phase_next;
 baseline_attention_phase_ram phase_memory(clk,phase_write,phase_address,phase_value,phase_read);
 // Original channel checks: std >=0.05 and <5000 uV, p-p <20000 uV.
 // N*sum(x^2)-sum(x)^2 uses Q16 and N=500, without losing sub-uV data.
 wire signed [32:0] peak_to_peak=$signed({hi[channel][31],hi[channel]})-$signed({lo[channel][31],lo[channel]});
 wire channel_ok=!clipped[channel]&&variance_n2>=80'd40960000&&
                 variance_n2<80'd409600000000000000&&peak_to_peak<33'sd5120000;
 wire [72:0] trial_rem={remainder,numerator[71]};
 assign ready=state==1;
 integer k;
 always @(posedge clk)begin
  if(!rst_n)begin
   state<=0;square_channel<=0;clear_addr<=0;bin<=0;channel<=0;n<=0;score<=0;valid<=0;updated<=0;
   good_channels<=0;fault<=0;clipped<=0;have_power<=0;smooth_a<=0;smooth_b<=0;
   total_a<=0;total_b<=0;
   n_squares<=0;sum_squared<=0;variance_n2<=0;mean_start<=0;mean_num<=0;mean_channel<=0;
   correction_r<=0;correction_i<=0;old_cosine_sum<=0;old_sine_sum<=0;
   for(k=0;k<4;k=k+1)begin lo[k]<=32'sh7fffffff;hi[k]<=-32'sh7fffffff;alpha[k]<=0;beta[k]<=0;samples[k]<=0;
    sample_sum[k]<=0;sample_square_sum[k]<=0;channel_mean[k]<=0;end
  end else begin
   updated<=0;mean_start<=0;
   if(sample_valid&&!ready)fault<=1;
   case(state)
    0:begin re[clear_addr]<=0;im[clear_addr]<=0;
     if(clear_addr<89)begin cosine_sum[clear_addr]<=0;sine_sum[clear_addr]<=0;end
     if(clear_addr==355)state<=1;else clear_addr<=clear_addr+1'b1;
    end
    1:if(sample_valid)begin
     samples[0]<=sample0;samples[1]<=sample1;samples[2]<=sample2;samples[3]<=sample3;
     sample_sum[0]<=sample_sum[0]+sample0;sample_sum[1]<=sample_sum[1]+sample1;
     sample_sum[2]<=sample_sum[2]+sample2;sample_sum[3]<=sample_sum[3]+sample3;
     if(sample0>=38400000||sample0<= -38400000)clipped[0]<=1;
     if(sample1>=38400000||sample1<= -38400000)clipped[1]<=1;
     if(sample2>=38400000||sample2<= -38400000)clipped[2]<=1;
     if(sample3>=38400000||sample3<= -38400000)clipped[3]<=1;
     bin<=0;channel<=0;addr<=0;
     square_channel<=0;state<=18;
    end
    18:begin
     sample_square_sum[square_channel]<=sample_square_sum[square_channel]+shared_square[63:0];
     if(square_channel==3)begin
      if(n==499)begin mean_channel<=0;state<=16;end else state<=19;
     end else square_channel<=square_channel+1'b1;
    end
    16:begin mean_num<=sample_sum[mean_channel];mean_start<=1;state<=17;end
    17:if(mean_done)begin
     channel_mean[mean_channel]<=mean_q;
     if(mean_channel==3)state<=19;else begin mean_channel<=mean_channel+1'b1;state<=16;end
    end
    19:state<=2;
    2:begin
     old_r<=re[addr];old_i<=im[addr];sin_q<=sine[phase_read];
     old_cosine_sum<=cosine_sum[bin];old_sine_sum<=sine_sum[bin];
     cos_addr=phase_read>=375?phase_read-375:phase_read+125;
     cos_q<=sine[cos_addr];state<=3;
     if(samples[channel]<lo[channel])lo[channel]<=samples[channel];
     if(samples[channel]>hi[channel])hi[channel]<=samples[channel];
    end
    3:begin prod_r<=shared_product[47:0];state<=21;end
    21:begin prod_i<=shared_product[47:0];state<=4;end
    4:begin new_r<=old_r+prod_r;new_i<=old_i+prod_i;
     correction_r<=n==499?shared_product[55:0]:56'sd0;
     state<=22;end
    22:begin correction_i<=n==499?shared_product[55:0]:56'sd0;state<=5;end
    5:begin
     re[addr]<=n==499?56'sd0:new_r;im[addr]<=n==499?56'sd0:new_i;
     scaled_r<=($signed(new_r)-$signed(correction_r))>>>20;scaled_i<=($signed(new_i)-$signed(correction_i))>>>20;
     if(channel==3)begin
      cosine_sum[bin]<=n==499?24'sd0:full_cosine_sum;sine_sum[bin]<=n==499?24'sd0:full_sine_sum;
     end
     state<=6;
    end
    6:begin square_r<=shared_square[63:0];state<=20;end
    20:begin square_i<=shared_square[63:0];state<=7;end
    7:begin
     if(n==499)begin
      if(alpha_bin)alpha[channel]<=alpha[channel]+square_r+square_i;
      if(beta_bin)beta[channel]<=beta[channel]+square_r+square_i;
     end
     if(bin==88)begin
      bin<=0;
      if(channel==3)begin
       if(n==499)begin channel<=0;total_a<=0;total_b<=0;good_channels<=0;state<=8;end
       else begin n<=n+1'b1;state<=1;end
      end else begin channel<=channel+1'b1;addr<=addr+1'b1;state<=19;end
     end else begin bin<=bin+1'b1;addr<=addr+1'b1;state<=19;end
    end
    8:begin
     // x*500=(x<<9)-(x<<4)+(x<<2), retaining 80-bit modulo semantics.
     n_squares<=({16'd0,sample_square_sum[channel]}<<9)-
                ({16'd0,sample_square_sum[channel]}<<4)+
                ({16'd0,sample_square_sum[channel]}<<2);
     sum_squared<=shared_square;state<=14;end
    14:begin variance_n2<=n_squares-sum_squared;state<=15;end
    15:begin
     if(channel_ok)begin total_a<=total_a+alpha[channel];total_b<=total_b+beta[channel];good_channels<=good_channels+1'b1;end
     alpha[channel]<=0;beta[channel]<=0;lo[channel]<=32'sh7fffffff;hi[channel]<=-32'sh7fffffff;
     sample_sum[channel]<=0;sample_square_sum[channel]<=0;
     if(channel==3)begin state<=9;clipped<=0;n<=0;end else begin channel<=channel+1'b1;state<=8;end
    end
    9:begin
     if(good_channels>=2&&total_a>4)begin
      smooth_a<=have_power?total_a-(total_a>>4)+(smooth_a>>4):total_a;
      smooth_b<=have_power?total_b-(total_b>>4)+(smooth_b>>4):total_b;
      have_power<=1;state<=10;
     end else begin valid<=0;state<=1;end
    end
    10:begin
     if({1'b0,smooth_b,1'b0}<={2'b0,smooth_a})begin target<=0;state<=13;end
     else if({1'b0,smooth_b}>={smooth_a,1'b0})begin target<=100;state<=13;end
     else begin
      numerator<=((({8'd0,smooth_b}<<1)-{8'd0,smooth_a})<<6)+
                 ((({8'd0,smooth_b}<<1)-{8'd0,smooth_a})<<5)+
                 ((({8'd0,smooth_b}<<1)-{8'd0,smooth_a})<<2);
      denominator<=({8'd0,smooth_a}<<1)+{8'd0,smooth_a};
      quotient<=0;remainder<=0;div_bit<=71;state<=11;
     end
    end
    11:begin
     numerator<=numerator<<1;
     if(trial_rem>={1'b0,denominator})begin remainder<=trial_rem-denominator;quotient<={quotient[70:0],1'b1};end
     else begin remainder<=trial_rem;quotient<={quotient[70:0],1'b0};end
     if(div_bit==0)state<=12;else div_bit<=div_bit-1'b1;
    end
    12:begin target<=quotient>100?100:quotient[6:0];state<=13;end
    13:begin
     score<=valid?((score+{2'd0,target,1'b0}+{3'd0,target}+2)>>2):target;
     valid<=1;updated<=1;state<=1;end
    default:state<=0;
   endcase
  end
 end
endmodule

// Write-through single-port synchronous RAM, matching the supported Gowin template.
// The first 89 entries are initialized by the core's existing clear sequence.
module baseline_attention_phase_ram(input wire clk,we,input wire [8:0] address,
 input wire [8:0] data,output wire [8:0] q);
 wire [15:0] read_word;
 DPB #(.READ_MODE0(1'b0),.READ_MODE1(1'b0),.WRITE_MODE0(2'b01),
  .WRITE_MODE1(2'b00),.BIT_WIDTH_0(16),.BIT_WIDTH_1(16)) storage(
  .CLKA(clk),.CEA(1'b1),.OCEA(1'b1),.RESETA(1'b0),.WREA(we),
  .ADA({1'b0,address,2'b0,2'b11}),.DIA({7'd0,data}),.DOA(read_word),.BLKSELA(3'd0),
  .CLKB(clk),.CEB(1'b0),.OCEB(1'b0),.RESETB(1'b0),.WREB(1'b0),
  .ADB(14'd0),.DIB(16'd0),.DOB(),.BLKSELB(3'd0));
 assign q=read_word[8:0];
endmodule
