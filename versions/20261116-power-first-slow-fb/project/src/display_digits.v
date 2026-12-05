`timescale 1ns/1ps
module display_digits(
    input wire [11:0] led_on,
    input wire direct_valid, serial_valid,
    output reg [31:0] digits
);
    integer i;
    // Low nibble is leftmost physical digit. A=dash, F=blank.
    always @* begin
        digits = 32'hFAFAFAFA;
        if(direct_valid) begin
            digits[3:0] = {3'b000,led_on[10]};
            digits[11:8] = {3'b000,led_on[11]};
        end
        if(serial_valid) begin
            for(i=0;i<5;i=i+1)
                if(led_on[i]) digits[19:16] = i[3:0];
        end
        // Unknown upper power LEDs might be ON, so do not report D5/D6 alone.
        if(direct_valid && serial_valid) begin
            for(i=5;i<10;i=i+1)
                if(led_on[i]) digits[27:24] = i[3:0];
        end
    end
endmodule
