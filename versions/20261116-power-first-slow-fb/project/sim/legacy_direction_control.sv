`timescale 1ns/1ps
module direction_control #(
    parameter integer DEBOUNCE_CYCLES=500000
)(
    input wire clk, rst_n,
    input wire [3:0] direction_n,
    output wire [3:0] direction_led,
    output reg [11:0] target_x, target_y
);
    localparam integer CW=(DEBOUNCE_CYCLES<2)?1:$clog2(DEBOUNCE_CYCLES);
    (* syn_preserve=1, ASYNC_REG="TRUE" *) reg [3:0] sync_meta, sync_data;
    reg [3:0] candidate, stable_pressed;
    reg [CW-1:0] count;
    wire [3:0] pressed=~sync_data;
    // LEDs show each synchronized button, including conflicting directions.
    assign direction_led=rst_n ? pressed : 4'b0000;
    always @(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            sync_meta<=4'hf; sync_data<=4'hf;
            candidate<=0; stable_pressed<=0; count<=0;
        end else begin
            sync_meta<=direction_n; sync_data<=sync_meta;
            if(pressed!=candidate) begin candidate<=pressed; count<=0; end
            else if(count==DEBOUNCE_CYCLES-1) stable_pressed<=candidate;
            else count<=count+1'b1;
        end
    end
    always @* begin
        target_x=12'h666; target_y=12'h666;
        // Stop requests bypass the stability window; movement waits for it.
        if(rst_n && pressed==stable_pressed && pressed==candidate && count==DEBOUNCE_CYCLES-1) begin
            case(stable_pressed)
                4'b0001: target_y=12'hc00; // S0 forward
                4'b0010: target_y=12'h000; // S1 back
                4'b0100: target_x=12'h000; // S2 left
                4'b1000: target_x=12'hc00; // S3 right
                default: begin target_x=12'h666; target_y=12'h666; end
            endcase
        end
    end
endmodule
