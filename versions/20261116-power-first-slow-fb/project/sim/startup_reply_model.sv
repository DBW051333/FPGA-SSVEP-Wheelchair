// UART peripheral model: acknowledges v/d with OK$$$, never generates EEG.
module startup_reply_model #(parameter integer CLOCK_HZ=27000000,BAUD=115200)(
 input wire clk,rst_n,host_tx,enable,output wire receiver_tx);
 wire valid,error,ready;wire [7:0] command;
 reg sending;reg [2:0] index_;
 wire [7:0] reply=index_==0 ? 8'h4f:index_==1 ? 8'h4b:8'h24;
 uart_rx #(.CLOCK_HZ(CLOCK_HZ),.BAUD(BAUD)) monitor(clk,rst_n,host_tx,valid,error,command);
 uart_tx #(.CLOCK_HZ(CLOCK_HZ),.BAUD(BAUD)) output_uart(clk,rst_n,sending,reply,ready,receiver_tx);
 always @(posedge clk)begin
  if(!rst_n)begin sending<=0;index_<=0;end
  else begin
   if(valid&&enable&&(command==8'h76||command==8'h64))begin sending<=1;index_<=0;end
   else if(sending&&ready)begin
    if(index_==4)sending<=0;else index_<=index_+1'b1;
   end
  end
 end
endmodule
