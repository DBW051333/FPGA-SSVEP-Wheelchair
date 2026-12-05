`timescale 1ns/1ps
module tb_panel_reader;
    reg clk=0, rst_n=0;
    always #10 clk=~clk;
    reg mute_led=0, sos_led=0, d5=0, d6=0;
    reg ser=0, srclk=0, rclk=0;
    wire [11:0] led_on;
    wire direct_valid, serial_valid;
    panel_reader dut(.*);
    integer k, phase;
    reg [7:0] boundary_byte=8'ha5;
    task check(input bit ok, input string msg);
        if (!ok) $fatal(1,"%s at %0t",msg,$time);
    endtask
    task shift_bit(input bit v);
        ser=v; #137; srclk=1; #263; srclk=0; #241;
    endtask
    task shift_byte(input [7:0] v);
        for(integer j=7;j>=0;j=j-1) shift_bit(v[j]);
    endtask
    task latch;
        rclk=1; #257; rclk=0; #223;
    endtask
    initial begin
        // Initial high mute line must read ON, without a press/release event.
        mute_led=1;
        #51; rst_n=1; #200;
        check(direct_valid && led_on[10] && !led_on[11],"retained mute at startup");
        #2000;
        check(led_on[10],"held LED line must not toggle");
        sos_led=1; d5=1; #200;
        check(led_on[11:10]===2'b11 && led_on[6:5]===2'b01,"direct active-high inputs");
        mute_led=0; sos_led=0; d5=0; d6=1; #200;
        check(led_on[11:10]===0 && led_on[6:5]===2'b10,"direct release");
        latch;
        check(!serial_valid,"latch without observed bits is unknown");
        for(k=0;k<7;k=k+1) shift_bit(0);
        latch;
        check(!serial_valid,"seven bits do not reconstruct eight outputs");
        shift_bit(0); latch;
        check(serial_valid && {led_on[9:7],led_on[4:0]}===8'h00,"eight bits become valid");
        for(k=0;k<256;k=k+1) begin
            shift_byte(k[7:0]); latch;
            check({led_on[9:7],led_on[4:0]}===k[7:0],"all 256 output mappings");
        end
        shift_byte(8'h00);
        check({led_on[9:7],led_on[4:0]}===8'hff,"shift must not change storage register");
        latch;
        check({led_on[9:7],led_on[4:0]}===8'h00,"latch commits shift history");
        // Coincident sampled edges latch the OLD shift value, as a 595 does.
        ser=1; #200; srclk=1; rclk=1; #260; srclk=0; rclk=0; #260;
        check({led_on[9:7],led_on[4:0]}===8'h00,"coincident edge uses old shift value");
        latch;
        check({led_on[9:7],led_on[4:0]}===8'h01,"next latch sees shifted value");
        // Reset in the middle of traffic; high clocks must not create startup edges.
        rst_n=0; srclk=1; rclk=1; #55; rst_n=1; #200;
        srclk=0; rclk=0; #220;
        for(k=0;k<7;k=k+1) shift_bit(1);
        latch; check(!serial_valid,"startup-high clock is not a captured bit");
        shift_bit(1); latch;
        check(serial_valid && {led_on[9:7],led_on[4:0]}===8'hff,"recovery after reset");
        // Interface limits at every 1 ns offset relative to the 20 ns sample clock.
        for(phase=0;phase<20;phase=phase+1) begin
            rst_n=0; srclk=0; rclk=0; #40; rst_n=1; #200;
            #(phase);
            for(k=7;k>=1;k=k-1) begin
                ser=boundary_byte[k]; #100; srclk=1;
                #100; ser=~boundary_byte[k]; #100; srclk=0; #200;
            end
            ser=boundary_byte[0]; #100; srclk=1;
            #100; ser=~boundary_byte[0]; rclk=1;
            #100; srclk=0; #100; rclk=0; #200;
            check(serial_valid && {led_on[9:7],led_on[4:0]}===8'ha5,
                  "boundary pulse/setup/edge spacing across sample phases");
        end
        $display("PASS panel_reader: direct states, 256 patterns, latch, reset, edge history");
        $display("PASS sampling boundaries: 20 phases, 100 ns setup/hold/edge spacing, 200 ns pulses");
        $finish;
    end
    initial begin #3000000; $fatal(1,"timeout"); end
endmodule
