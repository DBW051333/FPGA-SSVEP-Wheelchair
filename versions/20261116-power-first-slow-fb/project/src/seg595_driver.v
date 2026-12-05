`timescale 1ns/1ps
module seg595_driver #(
    parameter integer HALF_CYCLES = 50,
    parameter integer HOLD_CYCLES = 50000
)(
    input wire clk, rst_n,
    input wire [31:0] digits,
    output reg seg_dio, seg_sclk, seg_rclk
);
    // ACG720 U24 receives serial data first: Q0..7=digit select.
    // U24 QH' -> U25: Q0..7=a,b,c,d,e,f,g,dp (active low).
    // Therefore transmit {segments, digit_select}, MSB first.
    localparam LOAD=0, RISE=1, FALL=2, LATCH_HIGH=3, LATCH_LOW=4, HOLD=5;
    localparam integer TW = (HALF_CYCLES < 2) ? 1 : $clog2(HALF_CYCLES);
    localparam integer HW = (HOLD_CYCLES < 2) ? 1 : $clog2(HOLD_CYCLES);
    reg [2:0] state, digit_index;
    reg [TW-1:0] tick_count;
    reg [HW-1:0] hold_count;
    reg [3:0] bit_index;
    reg [15:0] shift_word;
    reg [31:0] frame_digits;
    reg blank_phase;
    function [7:0] segments(input [3:0] digit);
        begin
            case(digit)
                0:segments=8'hc0; 1:segments=8'hf9;
                2:segments=8'ha4; 3:segments=8'hb0;
                4:segments=8'h99; 5:segments=8'h92;
                6:segments=8'h82; 7:segments=8'hf8;
                8:segments=8'h80; 9:segments=8'h90;
                4'ha:segments=8'hbf;
                default:segments=8'hff;
            endcase
        end
    endfunction
    wire [7:0] digit_segments = segments(frame_digits[digit_index*4 +: 4]);
    // Schematic leftmost digit is HEX_SEL7; rightmost is HEX_SEL0.
    wire [15:0] next_word = blank_phase ? 16'hff00 :
                           {digit_segments,(8'h80 >> digit_index)};
    always @(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            state<=LOAD; digit_index<=0; tick_count<=0; hold_count<=0;
            bit_index<=15; shift_word<=16'hff00; frame_digits<=32'hffffffff;
            blank_phase<=1; seg_dio<=1; seg_sclk<=0; seg_rclk<=0;
        end else if(state==HOLD) begin
            tick_count<=0;
            if(hold_count==HOLD_CYCLES-1) begin
                hold_count<=0; digit_index<=digit_index+1'b1;
                blank_phase<=1; state<=LOAD;
            end else hold_count<=hold_count+1'b1;
        end else if(tick_count==HALF_CYCLES-1) begin
            tick_count<=0;
            case(state)
                LOAD: begin
                    if(blank_phase && digit_index==0) frame_digits<=digits;
                    shift_word<=next_word; bit_index<=15;
                    seg_dio<=next_word[15]; state<=RISE;
                end
                RISE: begin seg_sclk<=1; state<=FALL; end
                FALL: begin
                    seg_sclk<=0;
                    if(bit_index==0) state<=LATCH_HIGH;
                    else begin
                        shift_word<={shift_word[14:0],1'b0};
                        seg_dio<=shift_word[14]; bit_index<=bit_index-1'b1;
                        state<=RISE;
                    end
                end
                LATCH_HIGH: begin seg_rclk<=1; state<=LATCH_LOW; end
                LATCH_LOW: begin
                    seg_rclk<=0;
                    if(blank_phase) begin blank_phase<=0; state<=LOAD; end
                    else begin hold_count<=0; state<=HOLD; end
                end
                default: state<=LOAD;
            endcase
        end else tick_count<=tick_count+1'b1;
    end
endmodule
