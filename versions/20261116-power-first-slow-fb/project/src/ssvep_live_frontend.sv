// Receiver is the user's exposed 3.3V TTL UART, not a USB-host interface.
module ssvep_live_frontend #(parameter integer CLOCK_HZ=50000000,BAUD=115200,AUTO_MODE=0,COOLDOWN_CYCLES=CLOCK_HZ,RETRY_CYCLES=CLOCK_HZ*3,CONTINUOUS_MODE=0,SAME_TARGET_RETRIGGER=0,ENABLE_DIAGNOSTIC=0,DEFAULTS_QUIET_CYCLES=CLOCK_HZ)(
 input logic clk,rst_n,start_press,stop_press,receiver_rx,
 input wire [1:0] ui_page,ui_session_page,output wire [2:0] ui_state,
 output wire receiver_tx,output wire diagnostic_tx,output logic [2:0] display_code,
 input wire page_restart,gaze_to_speed,output wire round_start,
 output wire stream_on,signal_fresh,fault,
 output logic command_valid,output wire [2:0] command_code,
 output wire eeg_byte_valid,eeg_byte_error,output wire [7:0] eeg_byte_data);
 localparam integer BOOT_CYCLES=CLOCK_HZ/2,COMMAND_GAP=CLOCK_HZ/5,REPLY_TIMEOUT=CLOCK_HZ*10;
 localparam integer FRESH_LIMIT=CLOCK_HZ*3/4;
 // 312 samples include filter history. A published check may be 93 samples old.
 localparam [8:0] PAGE_CLEAN_SAMPLES=9'd405;
 localparam [63:0] PAGE_RELEASE_SCORE=64'd85899346; // 0.32 in Q28
 logic flip_locked,release_seen,release_check,release_clear;
 logic [8:0] page_samples;
 localparam [55:0] FAILURE="Failure";
 logic [31:0] defaults_quiet;
 logic [2:0] defaults_prefix_count;
 logic defaults_prefix_match;
 logic startup_fault;logic [1:0] reply_dollars;
 logic [3:0] state;logic [31:0] wait_count,fresh_count;logic running,core_start;
 // AUTO_MODE arms at power-up and reinitializes only after receiver faults.
 // Each completed/18-second timed-out round restarts after the action interval.
 logic trial_armed,trial_running,trial_done;
 logic target_latched;logic [2:0] latched_target;
 logic round_reset;logic [31:0] cooldown,retry_count;
 assign round_start=core_start;
 wire kernel_rst_n;
 localparam integer TRIAL_TICK_WIDTH=$clog2(CLOCK_HZ);
 logic [TRIAL_TICK_WIDTH-1:0] trial_tick;
 logic [4:0] trial_seconds;
 wire core_rst_n=rst_n&&running;
 assign kernel_rst_n=core_rst_n&&!round_reset;
 wire command_ready;wire receiver_command_valid=state==7||(!stop_press&&(state==1||state==3||state==5));
 wire [7:0] command_data=state==1 ? 8'h76:state==3 ? 8'h64:state==5 ? 8'h62:8'h73; // v, d, b; S4 sends s
 uart_tx #(.CLOCK_HZ(CLOCK_HZ),.BAUD(BAUD)) commands(clk,rst_n,receiver_command_valid,command_data,command_ready,receiver_tx);
 wire byte_valid,byte_error;wire [7:0] byte_data;
 uart_rx #(.CLOCK_HZ(CLOCK_HZ),.BAUD(BAUD)) serial_rx(clk,rst_n,receiver_rx,byte_valid,byte_error,byte_data);
 assign eeg_byte_valid=byte_valid;assign eeg_byte_error=byte_error;assign eeg_byte_data=byte_data;
 wire sample_valid,sample_ready,overrun;wire signed [31:0] s0,s1,s2,s3;
 wire [15:0] sequence_number,rx_gap_over_5ms,rx_gap_over_50ms;wire [31:0] malformed,gaps;
 wire [7:0] rx_timeout_errors,rx_footer_errors;
 cyton_daisy_rx #(.CLOCK_HZ(CLOCK_HZ)) parser(clk,core_rst_n,byte_valid,byte_error,byte_data,
  sample_valid,sample_ready,s0,s1,s2,s3,sequence_number,overrun,malformed,rx_gap_over_5ms,
  rx_gap_over_50ms,rx_timeout_errors,rx_footer_errors);
 logic [31:0] previous_malformed;
 logic [15:0] last_sequence;logic have_sequence;
 logic recovery_hold;
 wire sequence_break=sample_valid&&have_sequence&&sequence_number!=last_sequence+16'd1;
 // The parser counts UART framing errors, invalid footers and partial timeouts.
 wire rx_break=running&&(overrun||sequence_break||malformed!=previous_malformed);
 wire stream_timeout=running&&fresh_count>=FRESH_LIMIT&&!sample_valid;
 wire observer_eligible;
 wire active,result_valid,check_valid,numeric_fault,live_update,live_match;
 wire [1:0] result_kind,confirmations;wire [2:0] result_label,live_label;
 wire [3:0] mask;wire [15:0] check_seq,hardware_phase;
 wire signed [63:0] score0,score1,score2,score3,score4;
 ssvep_live_kernel #(.CLOCK_HZ(CLOCK_HZ)) kernel(
  .clk(clk),.rst_n(kernel_rst_n),.start(core_start),.cca_method(1'b0), // FBCCA; FBTCCA local branch disabled
  .confirmation_clear(CONTINUOUS_MODE&&(page_restart||release_clear)),
  .sample_valid(sample_valid),.sample_ready(sample_ready),.sample0(s0),.sample1(s1),.sample2(s2),.sample3(s3),
  .sample_bad(4'd0),.sample_sequence(sequence_number),.ingress_overrun(rx_break),.fifth_enabled(ui_page==0),
  .active(active),.result_valid(result_valid),.result_kind(result_kind),.result_label(result_label),
  .check_valid(check_valid),.score0(score0),.score1(score1),.score2(score2),.score3(score3),.score4(score4),
  .channel_mask(mask),.check_sequence_number(check_seq),.numeric_fault(numeric_fault),.gap_count(gaps),
  .confirmations(confirmations),.debug_pc(hardware_phase),.live_update(live_update),.live_match(live_match),.live_label(live_label),
  .debug_raw_check(),.debug_rebase(),.debug_engine_ready(),.debug_fifo_count(),.debug_epoch(),.debug_eligible(observer_eligible));
 assign ui_state=fault?3'd6:trial_running?3'd2:
  ((state>=1&&state<=5)||state==9)?3'd1:
  trial_done?(display_code!=0?3'd3:state==8?3'd5:3'd4):3'd0;
 assign stream_on=running;
 assign signal_fresh=running&&have_sequence&&fresh_count<FRESH_LIMIT&&!recovery_hold;
 assign fault=startup_fault||(running&&numeric_fault);
 assign command_code=display_code;
 wire block_flip=flip_locked&&ui_page==2&&live_label==3;
 wire release_window=check_valid&&page_samples==PAGE_CLEAN_SAMPLES&&
                     (mask&(mask-4'd1))!=0&&$unsigned(score3)<PAGE_RELEASE_SCORE;
 always_ff @(posedge clk)begin
  if(!rst_n)begin
   flip_locked<=0;page_samples<=0;release_seen<=0;release_check<=0;release_clear<=0;
  end else begin
   release_clear<=0;
   if(CONTINUOUS_MODE&&gaze_to_speed)begin
    flip_locked<=1;page_samples<=0;release_seen<=0;release_check<=0;
   end else if(ui_page!=2)begin
    flip_locked<=0;page_samples<=0;release_seen<=0;release_check<=0;
   end else if(flip_locked)begin
    if(!signal_fresh||rx_break||fault||start_press||stop_press)begin
     page_samples<=0;release_seen<=0;release_check<=0;
    end else begin
     if(sample_valid&&sample_ready&&page_samples!=PAGE_CLEAN_SAMPLES)
      page_samples<=page_samples+1'b1;
     if(check_valid)release_check<=release_window;
     if(live_update)begin
      release_check<=0;
      if(release_check&&!(observer_eligible&&live_label==3))begin
       if(release_seen)begin
        flip_locked<=0;release_seen<=0;release_clear<=1;
       end else release_seen<=1;
      end else release_seen<=0;
     end
    end
   end
  end
 end

 always_ff @(posedge clk)begin
  if(!rst_n)begin startup_fault<=0;reply_dollars<=0;state<=0;wait_count<=0;running<=0;core_start<=0;display_code<=0;
   fresh_count<=CLOCK_HZ;last_sequence<=0;have_sequence<=0;
   trial_armed<=AUTO_MODE;trial_running<=0;trial_done<=0;trial_tick<=0;trial_seconds<=0;round_reset<=0;cooldown<=0;retry_count<=0;
   command_valid<=0;recovery_hold<=0;previous_malformed<=0;target_latched<=0;latched_target<=0;
   defaults_quiet<=0;defaults_prefix_count<=0;defaults_prefix_match<=0;end
  else begin
   core_start<=0;command_valid<=0;previous_malformed<=malformed;recovery_hold<=rx_break;
   if(!running)begin fresh_count<=CLOCK_HZ;have_sequence<=0;end
   else if(fresh_count<CLOCK_HZ)fresh_count<=fresh_count+1'b1;
   if(sample_valid)begin fresh_count<=0;last_sequence<=sequence_number;have_sequence<=1;end
   if(CONTINUOUS_MODE)begin
    // Directions renew on every validated confirmation. Function keys are short
    // presses: one event per confirmed target until invalidated or changed.
    if(trial_running&&live_update&&signal_fresh&&!fault&&!rx_break)begin
     if(live_match&&!block_flip)begin
      display_code<=live_label+3'd1;
      if((SAME_TARGET_RETRIGGER&&ui_page==0)||!target_latched||live_label!=latched_target)command_valid<=1;
      target_latched<=1;latched_target<=live_label;
     end else begin display_code<=0;if(ui_page!=0)target_latched<=0;end
    end
    if(!running||!signal_fresh||fault)begin target_latched<=0;display_code<=0;end
   end else if(trial_running&&!trial_done)begin
     if(trial_tick==CLOCK_HZ-1)begin trial_tick<=0;trial_seconds<=trial_seconds+1'b1;end
     else trial_tick<=trial_tick+1'b1;
     if(trial_seconds==17&&trial_tick==CLOCK_HZ-1)begin trial_done<=1;trial_running<=0;display_code<=0;end
     else if(live_update&&live_match&&signal_fresh&&!fault&&!rx_break)begin
       display_code<=live_label+3'd1;trial_done<=1;trial_running<=0;command_valid<=1;
     end
     else if(numeric_fault)begin trial_done<=1;trial_running<=0;display_code<=0;end
   end
   // BrainFlow-style startup: v requires $$$; d drains to silence and rejects Failure.
   // UART RX remains active here; EEG parser/kernel stay reset until b.
   case(state)
    0:if(wait_count>=BOOT_CYCLES-1)begin wait_count<=0;reply_dollars<=0;state<=1;end else wait_count<=wait_count+1'b1;
    1:if(command_ready)begin state<=2;wait_count<=0;reply_dollars<=0;end
    2:begin
      if(wait_count>=REPLY_TIMEOUT-1)begin
       state<=11;startup_fault<=1;running<=0;trial_armed<=0;trial_running<=0;trial_done<=1;display_code<=0;command_valid<=0;
      end else begin
       wait_count<=wait_count+1'b1;
       if(byte_error)reply_dollars<=0;
       else if(byte_valid)begin
        if(byte_data==8'h24)begin
         if(reply_dollars==2)begin state<=9;wait_count<=0;reply_dollars<=0;end
         else reply_dollars<=reply_dollars+1'b1;
        end else reply_dollars<=0;
       end
      end
    end
    9:if(wait_count>=COMMAND_GAP-1)begin wait_count<=0;state<=3;end else wait_count<=wait_count+1'b1;
    3:if(command_ready)begin
      state<=4;wait_count<=0;defaults_quiet<=0;
      defaults_prefix_count<=0;defaults_prefix_match<=1;
    end
    4:begin
      wait_count<=wait_count+1'b1;
      if(wait_count>=REPLY_TIMEOUT-1||
        (byte_valid&&defaults_prefix_match&&defaults_prefix_count==6&&byte_data==8'h65))begin
       state<=11;startup_fault<=1;running<=0;trial_armed<=0;trial_running<=0;trial_done<=1;
      end else if(byte_valid||byte_error||!command_ready)begin
       defaults_quiet<=0;
       if(byte_valid&&defaults_prefix_match)begin
        if(byte_data==FAILURE[55-defaults_prefix_count*8 -: 8])defaults_prefix_count<=defaults_prefix_count+1'b1;
        else defaults_prefix_match<=0;
       end
      end else if(defaults_quiet>=DEFAULTS_QUIET_CYCLES-1)begin
       state<=5;wait_count<=0;
      end else defaults_quiet<=defaults_quiet+1'b1;
    end
    5:if(command_ready)begin
      state<=6;running<=1;round_reset<=0;fresh_count<=0;
      if(trial_armed)begin core_start<=1;trial_running<=1;trial_armed<=0;trial_tick<=0;trial_seconds<=0;end
    end
    6:if(!CONTINUOUS_MODE&&AUTO_MODE&&trial_done&&!fault)begin
       if(cooldown<COOLDOWN_CYCLES)cooldown<=cooldown+1'b1;
       else if(!round_reset)round_reset<=1;
       else begin round_reset<=0;core_start<=1;trial_running<=1;trial_done<=0;trial_tick<=0;trial_seconds<=0;cooldown<=0;display_code<=0;end
    end
    7:if(command_ready)state<=8;
    8,11:;
    default:state<=0;
   endcase
   // Revoke stale commands without resetting the serial receiver or other metrics.
   if(rx_break||stream_timeout)begin
    command_valid<=0;display_code<=0;target_latched<=0;
   end
   if(AUTO_MODE&&page_restart&&running&&!fault)begin
    if(!CONTINUOUS_MODE)begin trial_running<=0;trial_done<=1;end
    command_valid<=0;display_code<=0;cooldown<=0;target_latched<=0;
   end
   if(!trial_done)cooldown<=0;
   if(AUTO_MODE&&(state==11||(state==6&&stream_timeout)))begin
    if(retry_count>=RETRY_CYCLES-1)begin
     retry_count<=0;startup_fault<=0;running<=0;state<=1;wait_count<=0;reply_dollars<=0;
     trial_armed<=1;trial_running<=0;trial_done<=0;display_code<=0;
    end else retry_count<=retry_count+1'b1;
   end else retry_count<=0;
   // S1 restarts the whole receiver/session state. S4 stops stream and display.
   if(start_press)begin target_latched<=0;startup_fault<=0;reply_dollars<=0;command_valid<=0;previous_malformed<=0;running<=0;display_code<=0;state<=1;wait_count<=0;
     trial_armed<=1;trial_running<=0;trial_done<=0;trial_tick<=0;trial_seconds<=0;end
   if(stop_press)begin target_latched<=0;startup_fault<=0;reply_dollars<=0;command_valid<=0;running<=0;display_code<=0;state<=7;wait_count<=0;
     trial_armed<=0;trial_running<=0;trial_done<=0;trial_tick<=0;trial_seconds<=0;end
  end
 end
 // Passive observer: uses system reset, never backpressures the EEG path.
 generate if(ENABLE_DIAGNOSTIC)begin:optional_diagnostic
 diagnostic_stream #(.CLOCK_HZ(CLOCK_HZ)) observer(
  .clk(clk),.rst_n(rst_n),.start_press(start_press),.stop_press(stop_press),.core_start(core_start),
  .page(ui_page),.session_page(ui_session_page),.ui_state(ui_state),
  .running(running),.trial_running(trial_running),.trial_done(trial_done),
  .signal_fresh(signal_fresh),.fault(fault),.numeric_fault(numeric_fault),.overrun(overrun),
  .sample_valid(sample_valid),.sample_ready(sample_ready),.sample_sequence(sequence_number),
  .s0(s0),.s1(s1),.s2(s2),.s3(s3),.decision_valid(live_update),
  .decision_sequence(check_seq),.mask(mask),.confirmations(confirmations),
  .label_code(live_label),.match_valid(live_match),.eligible(observer_eligible),
  .display_code(display_code),.malformed(malformed),.gaps(gaps),
  .score0(score0),.score1(score1),.score2(score2),.score3(score3),.score4(score4),.tx(diagnostic_tx));
 end else begin:no_diagnostic
  assign diagnostic_tx=1'b1;
 end endgenerate
endmodule
