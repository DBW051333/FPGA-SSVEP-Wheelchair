// Two 74HC595s: MSB-first {dp,g,f,e,d,c,b,a,sel[7:0]}.
// Same active-low segments / active-high digit selection as the vendor example.
module ssvep_segments #(parameter integer SCAN_CYCLES=50000,HALF_BIT_CYCLES=50)(
 input clk,rst_n,input [2:0] code,output reg ds,sclk,rclk);
 reg [15:0] scan_count;reg [7:0] bit_count;reg [2:0] digit;
 reg [15:0] word;reg [4:0] bit_index;reg [1:0] state;
 reg [2:0] snapshot;reg [3:0] symbol;reg [6:0] segments;
 // Freeze all digits at the beginning of a scan to avoid mixed 11/15 digits.
 always @*begin
  symbol=4'hF;
  if(snapshot==0&&digit<4)symbol=4'hE;
  else if(digit==0)case(snapshot)1:symbol=7;2:symbol=9;3:symbol=1;4:symbol=5;default:symbol=4'hE;endcase
  else if(digit==1&&snapshot>=3)symbol=1;
  case(symbol)
   1:segments=7'b1111001;5:segments=7'b0010010;
   7:segments=7'b1111000;9:segments=7'b0010000;
   4'hE:segments=7'b0111111;default:segments=7'b1111111;
  endcase
 end
 always @(posedge clk or negedge rst_n)
  if(!rst_n)begin scan_count<=0;bit_count<=0;digit<=0;word<=16'hFFFF;bit_index<=0;state<=0;
   ds<=0;sclk<=0;rclk<=0;snapshot<=0;end
  else begin
   if(scan_count==SCAN_CYCLES-1)scan_count<=0;else scan_count<=scan_count+1'b1;
   case(state)
    0:begin rclk<=0;sclk<=0;
     if(scan_count==0)begin
      word<={1'b1,segments,(8'b1<<digit)};bit_index<=15;bit_count<=0;state<=1;
      // Snapshot is committed after digit seven, before next digit zero.
     end
    end
    1:begin ds<=word[bit_index];
     if(bit_count==HALF_BIT_CYCLES-1)begin bit_count<=0;sclk<=1;state<=2;end
     else bit_count<=bit_count+1'b1;
    end
    2:if(bit_count==HALF_BIT_CYCLES-1)begin
     bit_count<=0;sclk<=0;
     if(bit_index==0)begin rclk<=1;state<=3;end else begin bit_index<=bit_index-1'b1;state<=1;end
    end else bit_count<=bit_count+1'b1;
    3:if(bit_count==HALF_BIT_CYCLES-1)begin
     bit_count<=0;rclk<=0;state<=0;digit<=digit+1'b1;if(digit==7)snapshot<=code;
    end else bit_count<=bit_count+1'b1;
   endcase
  end
endmodule
