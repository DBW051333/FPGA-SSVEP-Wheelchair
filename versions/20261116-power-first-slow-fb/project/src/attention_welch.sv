module attention_welch(
 input wire clk,rst_n,sample_valid,
 input wire signed [31:0] sample0,sample1,sample2,sample3,
 output wire ready,output reg [6:0] score,output reg valid,updated,
 output reg [2:0] good_channels,output reg fault
);
 // Every input sample passes through the shared nine-section PC filter,
 // then two parallel band responses computed serially by the same biquad.
 localparam IDLE=0, FSTART=1, FC=2, FM=3, FA=4, SQA=5, SQB=6,
  CONTRIBUTE=7, BLOCK_READ=8, BLOCK_WRITE=9, SUM_CH=10,
  AVG_5=11, AVG_17=12, AVG_257=13, SMOOTH_POWER=14,
  MAP=15, DIV=16, SMOOTH_SCORE=17;
 reg [4:0] state;
 reg [127:0] frame;
 assign ready=state==IDLE;
 reg signed [31:0] sos[0:90];
 initial $readmemh("assets/attention_sos.hex",sos);
 reg [1:0] ch;
 reg [3:0] section;
 reg [2:0] term;
 reg [3:0] initialized;
 reg signed [39:0] x,y,clean,band_a,band_b,new_z1,initial_z2,z1_next;
 reg signed [71:0] mul;
 reg signed [31:0] coeff;
 reg signed [39:0] operand;
 wire [6:0] filter_slot=ch*7'd13+section;
 wire [6:0] coefficient_addr=section*7'd7+term;
 wire signed [31:0] raw=frame[ch*32+:32];
 wire raw_bad=raw>=32'sd38400000||raw<=-32'sd38400000;
 wire signed [39:0] raw_q16={raw,8'b0};
 wire signed [39:0] scaled_mul=mul>>>26;
 wire signed [39:0] section_input=section==0?raw_q16:(section==9||section==11)?clean:x;
 wire [95:0] state_read;
 wire [95:0] state_write={16'd0,z1_next,40'($signed(new_z1)-$signed(scaled_mul))};
 attention_small_ram #(.WORDS(3)) delays(
  clk,filter_slot,state==FA&&term==4,state_write,state_read);
 wire signed [39:0] initial_z1=initialized[ch]?$signed(state_read[79:40]):new_z1;
 wire signed [39:0] stored_z2=initialized[ch]?$signed(state_read[39:0]):initial_z2;

 // Reduce sample rate for rolling statistics: each record represents 25 samples.
 // Twenty records cover the four-second window without buffering raw samples.
 reg [4:0] sample_in_block,block_pointer,blocks;
 reg [49:0] partial_a[0:3],partial_b[0:3];
 reg [3:0] partial_bad;
 reg [54:0] rolling_a[0:3],rolling_b[0:3];
 reg [4:0] rolling_bad[0:3];
 wire [127:0] block_read;
 attention_small_ram #(.WORDS(4)) statistics(
  clk,{ch,block_pointer},state==BLOCK_WRITE,
  {27'd0,partial_bad[ch],partial_a[ch],partial_b[ch]},block_read);
 wire signed [39:0] limit_q16=40'sd655360000;
 wire invalid=raw_bad||clean<=-limit_q16||clean>=limit_q16||
  band_a<=-limit_q16||band_a>=limit_q16||band_b<=-limit_q16||band_b>=limit_q16;
 wire signed [22:0] a_q8=band_a[30:8],b_q8=band_b[30:8];
 wire signed [22:0] power_sample=state==SQA?a_q8:b_q8;
 wire [45:0] squared=power_sample*power_sample;
 reg [45:0] power_a,power_b;

 reg [56:0] alpha,beta,smooth_a,smooth_b;
 reg [72:0] a_times_third,b_times_third;
 reg have_power;
 wire [56:0] norm_a=good_channels==4?(alpha>>2):good_channels==3?a_times_third[72:16]:(alpha>>1);
 wire [56:0] norm_b=good_channels==4?(beta>>2):good_channels==3?b_times_third[72:16]:(beta>>1);
 reg [73:0] numerator,trial;
 reg [14:0] target,score_q8;
 reg [3:0] shift;
 wire signed [16:0] score_error=$signed({2'b0,target})-$signed({2'b0,score_q8});
 wire signed [16:0] score_delta=(score_error+(score_error>>>5)+17'sd8)>>>4;
 wire [14:0] next_score=score_q8+score_delta;
 integer i;
 always @(posedge clk) begin
  if(!rst_n) begin
   state<=IDLE;initialized<=0;ch<=0;sample_in_block<=0;block_pointer<=0;blocks<=0;
   score<=0;valid<=0;updated<=0;good_channels<=0;have_power<=0;fault<=0;
   score_q8<=0;smooth_a<=0;smooth_b<=0;partial_bad<=0;
   for(i=0;i<4;i=i+1)begin
    partial_a[i]<=0;partial_b[i]<=0;rolling_a[i]<=0;rolling_b[i]<=0;rolling_bad[i]<=0;
   end
  end else begin
   updated<=0;
   if(sample_valid&&!ready)fault<=1;
   case(state)
    IDLE: if(sample_valid)begin
     frame<={sample3,sample2,sample1,sample0};ch<=0;section<=0;state<=FSTART;
    end
    FSTART: begin
     if(raw_bad)begin
      initialized[ch]<=0;clean<=0;band_a<=0;band_b<=0;state<=SQA;
     end else begin term<=initialized[ch]?0:5;state<=FC;end
    end
    FC:begin
     coeff<=sos[coefficient_addr];
     case(term)
      3,4:operand<=y;
      5,6:operand<=section<9?raw_q16:clean;
      default:operand<=section_input;
     endcase
     state<=FM;
    end
    FM:begin mul<=operand*coeff;state<=FA;end
    FA:begin
     case(term)
      5:begin new_z1<=scaled_mul;term<=6;state<=FC;end
      6:begin initial_z2<=scaled_mul;term<=0;state<=FC;end
      0:begin y<=scaled_mul+initial_z1;term<=1;state<=FC;end
      1:begin new_z1<=scaled_mul+stored_z2;term<=3;state<=FC;end
      3:begin z1_next<=new_z1-scaled_mul;term<=2;state<=FC;end
      2:begin new_z1<=scaled_mul;term<=4;state<=FC;end
      4:begin
       x<=y;
       if(section==8)clean<=y;
       if(section==10)band_a<=y;
       if(section==12)begin band_b<=y;initialized[ch]<=1;state<=SQA;end
       else begin section<=section+1'b1;state<=FSTART;end
      end
      default:state<=IDLE;
     endcase
    end
    SQA:begin power_a<=squared;state<=SQB;end
    SQB:begin power_b<=squared;state<=CONTRIBUTE;end
    CONTRIBUTE:begin
     if(invalid)partial_bad[ch]<=1;
     else begin
      partial_a[ch]<=partial_a[ch]+power_a;
      partial_b[ch]<=partial_b[ch]+power_b;
     end
     if(sample_in_block==24)state<=BLOCK_READ;
     else if(ch==3)begin sample_in_block<=sample_in_block+1'b1;state<=IDLE;end
     else begin ch<=ch+1'b1;section<=0;state<=FSTART;end
    end
    BLOCK_READ:state<=BLOCK_WRITE;
    BLOCK_WRITE:begin
     rolling_a[ch]<=rolling_a[ch]+partial_a[ch]-(blocks==20?{5'd0,block_read[99:50]}:55'd0);
     rolling_b[ch]<=rolling_b[ch]+partial_b[ch]-(blocks==20?{5'd0,block_read[49:0]}:55'd0);
     rolling_bad[ch]<=rolling_bad[ch]+partial_bad[ch]-(blocks==20?block_read[100]:1'b0);
     partial_a[ch]<=0;partial_b[ch]<=0;partial_bad[ch]<=0;
     if(ch==3)begin
      sample_in_block<=0;
      block_pointer<=block_pointer==19?5'd0:block_pointer+1'b1;
      if(blocks<20)blocks<=blocks+1'b1;
      if(blocks>=19)begin ch<=0;good_channels<=0;alpha<=0;beta<=0;state<=SUM_CH;end
      else state<=IDLE;
     end else begin ch<=ch+1'b1;section<=0;state<=FSTART;end
    end
    SUM_CH:begin
     if(rolling_bad[ch]==0&&(rolling_a[ch]+rolling_b[ch])>=55'd81920)begin
      alpha<=alpha+rolling_a[ch];beta<=beta+rolling_b[ch];good_channels<=good_channels+1'b1;
     end
     if(ch==3)state<=AVG_5;else ch<=ch+1'b1;
    end
    AVG_5:begin
     a_times_third<=({16'd0,alpha}<<2)+alpha;
     b_times_third<=({16'd0,beta}<<2)+beta;state<=AVG_17;
    end
    AVG_17:begin
     a_times_third<=(a_times_third<<4)+a_times_third;
     b_times_third<=(b_times_third<<4)+b_times_third;state<=AVG_257;
    end
    AVG_257:begin
     a_times_third<=(a_times_third<<8)+a_times_third;
     b_times_third<=(b_times_third<<8)+b_times_third;state<=SMOOTH_POWER;
    end
    SMOOTH_POWER:begin
     if(good_channels>=2&&alpha!=0&&beta!=0)begin
      smooth_a<=have_power?smooth_a-(smooth_a>>3)+(norm_a>>3):norm_a;
      smooth_b<=have_power?smooth_b-(smooth_b>>3)+(norm_b>>3):norm_b;
      have_power<=1;state<=MAP;
     end else state<=IDLE;
    end
    MAP:begin
     if(({1'b0,smooth_b}<<1)<={1'b0,smooth_a})begin target<=0;state<=SMOOTH_SCORE;end
     else if({1'b0,smooth_b}>=({1'b0,smooth_a}<<1))begin target<=15'd25600;state<=SMOOTH_SCORE;end
     else begin
      numerator<=((({17'd0,smooth_b}<<1)-{17'd0,smooth_a})*100)<<8;
      // 57-bit power makes 3*A << 14 fit in the 74-bit trial register.
      trial<=((({17'd0,smooth_a}<<1)+{17'd0,smooth_a})<<14);
      target<=0;shift<=14;state<=DIV;
     end
    end
    DIV:begin
     trial<=trial>>1;
     if(numerator>=trial)begin numerator<=numerator-trial;target[shift]<=1;end
     if(shift==0)state<=SMOOTH_SCORE;else shift<=shift-1'b1;
    end
    SMOOTH_SCORE:begin
     score_q8<=next_score;score<=(next_score+15'd128)>>8;
     valid<=1;updated<=1;state<=IDLE;
    end
    default:state<=IDLE;
   endcase
  end
 end
endmodule

module attention_small_ram #(parameter integer WORDS=4)(
 input wire clk,input wire [6:0] address,input wire write_enable,
 input wire [WORDS*32-1:0] data,output wire [WORDS*32-1:0] q
);
 genvar g;
 generate for(g=0;g<WORDS;g=g+1)begin:word
  SP #(.BIT_WIDTH(32),.READ_MODE(1'b0),.WRITE_MODE(2'b00)) bank(
   .DO(q[g*32+:32]),.DI(data[g*32+:32]),.BLKSEL(3'b000),
   .AD({2'b00,address,5'b11111}),.WRE(write_enable),
   .CLK(clk),.CE(1'b1),.OCE(1'b0),.RESET(1'b0));
 end endgenerate
endmodule
