// Passive, bounded FIFO. No output from this module reaches the EEG datapath.
// 104-byte v2 records, CRC16-CCITT over bytes 0..101, UART 230400 8N1.
module diagnostic_stream #(parameter integer CLOCK_HZ=27000000, BAUD=230400, DEPTH=4)(
 input wire clk,rst_n,start_press,stop_press,core_start,running,trial_running,trial_done,
 input wire signal_fresh,fault,numeric_fault,overrun,sample_valid,sample_ready,
 input wire [1:0] page,session_page,input wire [2:0] ui_state,
 input wire [15:0] sample_sequence,decision_sequence,
 input wire signed [31:0] s0,s1,s2,s3,
 input wire decision_valid,input wire [3:0] mask,input wire [1:0] confirmations,input wire [2:0] label_code,
 input wire match_valid,eligible,input wire [2:0] display_code,
 input wire [31:0] malformed,gaps,
 input wire signed [63:0] score0,score1,score2,score3,score4,output wire tx
) /* synthesis syn_ramstyle="registers" */;
 localparam AW=$clog2(DEPTH);
 wire [815:0] fifo[0:DEPTH-1];
 reg [AW-1:0] wp,rp;
 reg [AW:0] count;
 reg [31:0] record_index,dropped;
 reg [15:0] trial_id;
 reg [63:0] cycles;
 reg previous_trial,previous_fault,previous_running,previous_stop;reg [6:0] previous_ui;
 wire ended=previous_trial&&!trial_running;
 wire changed=(previous_fault!=fault)||(previous_running!=running)||(previous_ui!={page,session_page,ui_state});
 wire [7:0] events={1'b0,changed,core_start,ended,decision_valid,stop_press,start_press,sample_valid};
 wire capture=|events;
 wire [7:0] flags={overrun,numeric_fault,fault,signal_fresh,trial_done,trial_running,running,sample_ready};
 wire [7:0] reason=(stop_press||previous_stop) ? 8'd5 : numeric_fault ? 8'd3 : fault ? 8'd4 :
                            ended ? (display_code!=0 ? 8'd1:8'd2):8'd0;
 wire [15:0] record_trial=trial_id+{15'd0,core_start};
 // Concatenation is byte-addressed by serializer, lowest byte first.
 wire [815:0] record_data={{3'd0,ui_state,session_page},{6'd0,page},gaps,malformed,score4,score3,score2,score1,score0,
   8'd0,reason,{6'd0,match_valid,eligible},{5'd0,label_code},{6'd0,confirmations},
   {4'd0,mask},decision_sequence,s3,s2,s1,s0,cycles,dropped,sample_sequence,
   record_trial,record_index,{5'd0,display_code},flags,events,8'd2,32'h31474545};
 reg [815:0] current;
 reg [1:0] state;
 reg [6:0] byte_index;
 reg [15:0] crc;
 wire uart_ready;
 wire [7:0] data=byte_index<102 ? current[byte_index*8+:8] :
                        byte_index==102 ? crc[7:0]:crc[15:8];
 wire send_valid=state==2;
 wire pop=state==0&&count!=0;
 wire push=capture&&count<DEPTH;
 // Explicit independent slots prevent wide, shallow BSRAM inference.
 genvar slot;
 generate for(slot=0;slot<DEPTH;slot=slot+1)begin:queue_slots
  reg [815:0] held;
  always @(posedge clk)
   if(!rst_n)held<=0;
   else if(push&&wp==slot)held<=record_data;
  assign fifo[slot]=held;
 end endgenerate
 uart_tx #(.CLOCK_HZ(CLOCK_HZ),.BAUD(BAUD)) serial(clk,rst_n,send_valid,data,uart_ready,tx);
 function automatic [15:0] crc_byte(input [15:0] old,input [7:0] b);
  reg [15:0] v;
  begin
   v=old^{b,8'd0};
   for(integer j=0;j<8;j=j+1)v=v[15] ? (v<<1)^16'h1021 : (v<<1);
   crc_byte=v;
  end
 endfunction
 always @(posedge clk)begin
  if(!rst_n)begin
   wp<=0;rp<=0;count<=0;record_index<=0;dropped<=0;trial_id<=0;cycles<=0;
   previous_ui<=0;previous_trial<=0;previous_fault<=0;previous_running<=0;previous_stop<=0;state<=0;
   current<=0;byte_index<=0;crc<=16'hffff;
  end else begin
   previous_ui<={page,session_page,ui_state};cycles<=cycles+1'b1;previous_trial<=trial_running;previous_fault<=fault;previous_running<=running;previous_stop<=stop_press;
   if(core_start)trial_id<=trial_id+1'b1;
   if(capture)begin
    record_index<=record_index+1'b1;
    if(push)begin wp<=wp+1'b1;end
    else dropped<=dropped+1'b1;
   end
   case({push,pop})
    2'b10:count<=count+1'b1;
    2'b01:count<=count-1'b1;
    default:;
   endcase
   case(state)
    0:if(pop)begin current<=fifo[rp];rp<=rp+1'b1;state<=1;end
    1:begin byte_index<=0;crc<=16'hffff;state<=2;end
    2:if(uart_ready)begin
     if(byte_index<102)crc<=crc_byte(crc,data);
     if(byte_index==103)state<=0;else byte_index<=byte_index+1'b1;
    end
    default:state<=0;
   endcase
  end
 end
endmodule
