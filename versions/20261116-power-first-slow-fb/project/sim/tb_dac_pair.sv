`timescale 1ns/1ps
module tb_dac_pair;
    reg clk = 0;
    always #10 clk = ~clk;
    reg [3:0] sw = 4'b0000;
    reg rst_n=0;
    wire [3:0] direction_led;
    wire [11:0] target_x,target_y;
    wire din, sclk, cs;
    direction_control #(.DEBOUNCE_CYCLES(16)) direction
        (.clk(clk),.rst_n(rst_n),.direction_n(~sw),.direction_led(direction_led),
         .target_x(target_x),.target_y(target_y));
    dac_pair_driver #(.SCLK_HALF_CYCLES(2)) dut
        (.clk(clk),.target_x(target_x),.target_y(target_y),
         .dac_din(din),.dac_sclk(sclk),.dac_cs_n(cs));

    reg [15:0] word_rx = 0;
    reg [11:0] buffer_b = 0, out_a = 0, out_b = 0;
    integer bits_rx = 0, updates = 0, frames = 0;
    reg expect_buffer = 1;
    time last_data = 0, last_fall = 0, last_rise = 0, cs_start = 0, cs_end = 0;
    always @(din) begin
        if (!cs && last_fall != 0 && $time-last_fall < 10)
            $fatal(1, "DIN hold time violated");
        last_data = $time;
    end
    always @(negedge cs) begin
        if (frames > 0 && $time-cs_end < 50) $fatal(1, "CS high too short");
        if (sclk !== 1) $fatal(1, "SCLK must idle high");
        bits_rx = 0; word_rx = 0; cs_start = $time;
    end
    always @(negedge sclk) if (!cs) begin
        if ($time-last_data < 10 || $time-cs_start < 10)
            $fatal(1, "DAC setup time violated");
        if (last_rise != 0 && $time-last_rise < 25) $fatal(1, "Clock high too short");
        word_rx = {word_rx[14:0], din}; bits_rx = bits_rx+1;
        last_fall = $time;
        if (bits_rx > 16) $fatal(1, "More than 16 bits");
    end
    always @(posedge sclk) if (!cs) begin
        if (last_fall != 0 && $time-last_fall < 25) $fatal(1, "Clock low too short");
        last_rise = $time;
        if (bits_rx == 16) begin
            if (expect_buffer) begin
                if (word_rx[15:12] !== 4'h1) $fatal(1, "Expected BUFFER command");
                buffer_b = word_rx[11:0];
            end else begin
                if (word_rx[15:12] !== 4'h8) $fatal(1, "Expected simultaneous A/B command");
                out_a = word_rx[11:0]; out_b = buffer_b;
                if(updates==0 && {out_a,out_b}!==24'h666666) $fatal(1,"First pair must be neutral");
                updates = updates+1;
            end
            expect_buffer = !expect_buffer;
        end
    end
    always @(posedge cs) if ($time > 0) begin
        if (bits_rx != 16) $fatal(1, "Incomplete frame: %0d", bits_rx);
        if ($time-last_fall < 10) $fatal(1, "CS hold violated");
        frames = frames+1; cs_end = $time;
    end

    reg [23:0] expected [0:15];
    integer n, before_updates;
    task check_output;
        input [23:0] want;
        begin
            if ({out_a,out_b} !== want)
                $fatal(1, "Output mismatch sw=%b got=%h,%h want=%h", sw,out_a,out_b,want);
        end
    endtask
    initial begin
        // Index is {right,left,back,forward}; literal expected voltages.
        for(n=0;n<16;n=n+1) expected[n]=24'h666666;
        expected[1]=24'h666c00; expected[2]=24'h666000;
        expected[4]=24'h000666; expected[8]=24'hc00666;
        repeat(3) @(negedge clk); rst_n=1;
        repeat(500) @(negedge clk);
        check_output(24'h666666);
        for(n=0;n<16;n=n+1) begin
            sw = n[3:0]; before_updates=updates;
            repeat(500) @(negedge clk);
            if(updates <= before_updates) $fatal(1,"No DAC update");
            check_output(expected[n]);
        end
        sw=4'b0000; repeat(500) @(negedge clk);
        // Each pulse is shorter than the debounce window; output must stay neutral.
        repeat(40) begin
            sw=4'b0001; repeat(5) @(negedge clk); check_output(24'h666666);
            sw=4'b0000; repeat(5) @(negedge clk); check_output(24'h666666);
        end
        // Change during a B/A transaction. No mixed pair may reach outputs.
        sw=4'b0001; repeat(500) @(negedge clk); check_output(24'h666c00);
        wait(!cs && expect_buffer); @(posedge cs);
        sw=4'b1000;
        repeat(500) begin
            @(negedge clk);
            if ({out_a,out_b} !== 24'h666c00 && {out_a,out_b} !== 24'hc00666 && {out_a,out_b} !== 24'h666666)
                $fatal(1,"Torn A/B pair");
        end
        check_output(24'hc00666);
        $display("PASS: 16 combinations, startup, debounce, atomic pairs and DAC serial timing (%0d frames)",frames);
        $finish;
    end
    initial begin #1000000; $fatal(1,"Simulation timeout"); end
endmodule


