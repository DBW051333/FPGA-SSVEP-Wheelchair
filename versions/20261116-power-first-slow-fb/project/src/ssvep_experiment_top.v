module ssvep_experiment_top(input clk,input rst_n,input [1:0] key_n,
 input receiver_rx,output receiver_tx,output seg_ds,seg_sclk,seg_rclk,
 output [2:0] led,output hdmi_oe,
 output tmds_clk_p,tmds_clk_n,output [2:0] tmds_data_p,tmds_data_n);
 wire pclk,fclk,pll_serial,locked,refclk,ref_locked;
 Reference_PLL refpll(.clkin(clk),.clkout0(refclk),.clkout1(),.lock(ref_locked),.reset(!rst_n),.mdclk(clk));
 Gowin_PLL pll(.clkin(refclk),.reset(!rst_n||!ref_locked),.clkout0(),.clkout1(pll_serial),.lock(locked),.mdclk(clk));
 // Release all four serializers while their shared HCLK is stopped. Wait 60 ns
 // before requesting clock enable; DHCE opens only after its falling-edge pipeline.
 wire clock_ready=rst_n&&ref_locked&&locked;
 (* syn_preserve=1 *) reg [2:0] clock_ready_sync;
 (* syn_preserve=1 *) reg [3:0] startup_shift;
 always @(posedge clk or negedge clock_ready)
  if(!clock_ready) begin clock_ready_sync<=0;startup_shift<=0;end
  else begin
   clock_ready_sync<={clock_ready_sync[1:0],1'b1};
   if(!clock_ready_sync[2]) startup_shift<=0;
   else startup_shift<={startup_shift[2:0],1'b1};
  end
 wire serializer_reset=!startup_shift[0];
 wire serial_enable=startup_shift[3];
 DHCE serial_gate(.CLKIN(pll_serial),.CEN(!serial_enable),.CLKOUT(fclk));
 // One hardware divide-by-five defines the pixel boundary for all four OSER10s.
 CLKDIV pixel_div(.HCLKIN(fclk),.RESETN(!serializer_reset),.CALIB(1'b0),.CLKOUT(pclk));
 defparam pixel_div.DIV_MODE="5";
 // Assert asynchronously on loss of lock; release synchronously in each domain.
 wire reset_request=clock_ready&&serial_enable;
 (* syn_preserve=1 *) reg [3:0] reset_sync;
 always @(posedge pclk or negedge reset_request)
  if(!reset_request) reset_sync<=0;else reset_sync<={reset_sync[2:0],1'b1};
 wire pixel_rst_n=reset_sync[3];

 assign hdmi_oe=1'b1;
 (* syn_preserve=1 *) reg [3:0] system_reset_sync;
 wire compute_clock_ready=rst_n&&ref_locked;
 always @(posedge refclk or negedge compute_clock_ready)
  if(!compute_clock_ready)system_reset_sync<=0;else system_reset_sync<={system_reset_sync[2:0],1'b1};
 wire system_rst_n=system_reset_sync[3];
 wire start_press,stop_press;
 key_filter #(.DEBOUNCE_CYCLES(540000)) start_key(refclk,system_rst_n,key_n[0],start_press);
 key_filter #(.DEBOUNCE_CYCLES(540000)) stop_key(refclk,system_rst_n,key_n[1],stop_press);
 wire [2:0] display_code;wire stream_on,signal_fresh,core_fault;
 ssvep_live_frontend #(.CLOCK_HZ(27000000)) frontend(.clk(refclk),.rst_n(system_rst_n),.start_press(start_press),.stop_press(stop_press),
  .receiver_rx(receiver_rx),.receiver_tx(receiver_tx),.display_code(display_code),
  .stream_on(stream_on),.signal_fresh(signal_fresh),.fault(core_fault));
 ssvep_segments #(.SCAN_CYCLES(27000),.HALF_BIT_CYCLES(27)) display(refclk,system_rst_n,display_code,seg_ds,seg_sclk,seg_rclk);
 assign led={core_fault,signal_fresh,locked};
 wire [11:0] x;wire [10:0] y;wire hs,vs,de,frame_tick;
 video_timing timing(pclk,pixel_rst_n,x,y,de,hs,vs,frame_tick);
 wire [3:0] bright;
 ssvep_stimulus stim(.clk(pclk),.rst_n(pixel_rst_n),.frame_tick(frame_tick),.bright(bright),.luminance());
 reg [11:0] canvas_x;reg [10:0] canvas_y;
 always @(posedge pclk or negedge pixel_rst_n)
  if(!pixel_rst_n)begin canvas_x<=0;canvas_y<=0;end
  else begin canvas_x<=x;canvas_y<=y;end
 wire [23:0] rgb;
 ssvep_renderer renderer(pclk,pixel_rst_n,canvas_x,canvas_y,bright,rgb);
 reg [3:0] hs_pipe,vs_pipe,de_pipe;
 always @(posedge pclk or negedge pixel_rst_n)
  if(!pixel_rst_n)begin hs_pipe<=0;vs_pipe<=0;de_pipe<=0;end
  else begin hs_pipe<={hs_pipe[2:0],hs};vs_pipe<={vs_pipe[2:0],vs};de_pipe<={de_pipe[2:0],de};end
 tmds_tx tx(pclk,fclk,pixel_rst_n,rgb,hs_pipe[3],vs_pipe[3],de_pipe[3],
  tmds_clk_p,tmds_clk_n,tmds_data_p,tmds_data_n,serializer_reset);
endmodule
