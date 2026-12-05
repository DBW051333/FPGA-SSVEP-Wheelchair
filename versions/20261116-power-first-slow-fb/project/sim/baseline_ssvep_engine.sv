// Domain-specific microsequencer. All arithmetic runs on FPGA; no host runtime.
// Synchronous instruction/data memories infer ROM/BSRAM. Data: signed Q35.28.
module baseline_ssvep_engine #(
    parameter integer DATA_DEPTH=6144, CODE_DEPTH=3072,
    parameter CODE_FILE="assets/program.hex", DATA_FILE="assets/data.hex",
    parameter DATA_LOW_FILE="assets/data_low.hex",DATA_HIGH_FILE="assets/data_high.hex",
    parameter REFERENCE_FILE="assets/reference.hex",
    parameter integer ERROR_PC=0
)(
    input logic clk,rst_n,
    input logic sample_valid,
    output wire sample_ready,
    input logic signed [31:0] sample0,sample1,sample2,sample3, // microvolts Q23.8
    input logic [3:0] sample_bad,
    input logic sample_reset, sample_active, sample_method,
    input logic [15:0] sample_epoch,
    input logic [15:0] sample_sequence,
    output logic check_valid,
    output logic signed [63:0] score0,score1,score2,score3,score4,
    output logic [3:0] channel_mask,
    output logic [15:0] check_epoch,
    output logic [15:0] check_sequence,
    output logic numeric_fault,
    output logic [15:0] debug_pc,
    output logic [31:0] cycle_counter
);
    logic signed [63:0] r[0:15];
    typedef enum logic [5:0] {FETCH,DECODE,EXEC,WRITEBACK,LOAD,MWAIT,WAIT_INPUT,
        DDIV,DDONE,DSTREAM,DRAIN,
        SVALIDATE,SREAD,SGET,SINIT,SINIT_WAIT,SXPROD,SXWAIT,SYPROD,SYWAIT,SSTORE1,SSTORE2,
        BVALIDATE,BLOAD,BLOAD_GET,BSEED,BSEED_WAIT,BREAD,BGET,BCACHE,BWRITE,BNEXT,
        XVALIDATE,XLOAD,XGET,XSTART,XISSUE,XWAIT,XCOMB,XNEXT,XWRITE,SHIFT_FINISH,XMSTREAM,XMDRAIN,XMFINISH,MADDRESS,DVALIDATE,TVALIDATE,TREAD,TGET,TCALC,TDIV,TWRITE,XROTWRITE,XREAD,XROTWRITE1,XROTWRITE2,XROTWRITE3} state_t;
    state_t state;
    wire [63:0] rom_instruction;
    logic [63:0] instruction;
    logic signed [63:0] operand_a,operand_b,operand_c,operand_d;
    logic [15:0] pc,stack[0:7];
    logic [3:0] sp;
    wire [7:0] op=instruction[63:56];
    wire [3:0] d=instruction[55:52],a=instruction[51:48],b=instruction[47:44],c=instruction[43:40];
    wire signed [63:0] immediate={{24{instruction[39]}},instruction[39:0]};
    logic [3:0] destination;
    logic signed [63:0] write_value;
    wire signed [63:0] read_data,read_data_b;
    logic [13:0] ram_read_address_b;
    // One-hot client ownership is latched before its first RAM access.
    // Keep the large global state decoder out of the bank address mux.
    logic [5:0] ram_owner;
    // Statistics and centering share a linear RAM walker. The ordered sum
    // remains signed 64-bit, exactly as in the original scalar microcode.
    logic [13:0] stats_pointer;
    logic [15:0] stats_remaining,stats_length;
    logic stats_center,stats_first;
    logic signed [63:0] stats_sum,stats_min,stats_max,stats_mean,stats_value,stats_read;
    wire signed [64:0] stats_add={stats_sum[63],stats_sum}+{stats_read[63],stats_read};
    wire signed [64:0] stats_sub={stats_read[63],stats_read}-{stats_mean[63],stats_mean};
    wire [16:0] stats_end={3'd0,stats_pointer}+{1'b0,stats_length};
    logic signed [63:0] memory_effective;
    wire immediate_valid=immediate[63:14]==0 && immediate[13:0]<14'(DATA_DEPTH);
    wire memory_effective_valid=memory_effective[63:14]==0 && memory_effective[13:0]<14'(DATA_DEPTH);
    logic bulk_coefficient_load,bulk_initial_load;
    logic [13:0] ram_cpu_address,ram_stream_address,ram_stream_address_b,ram_sos_address,ram_bulk_address,ram_matrix_address;
    logic ram_write_mux_enable;
    logic signed [63:0] ram_write_mux_data;
    logic pipe_valid,pipe_done,pipe_overflow;
    logic signed [63:0] pipe_a,pipe_b,pipe_rounded;
    wire signed [127:0] pipe_product;
    logic [15:0] received;
    logic stream_phase,read_pending,read_phase,read_issued,issued_phase;
    logic signed [63:0] vector_read_a,vector_read_b,vector_reference_a,vector_reference_b;
    logic [11:0] reference_address_a,reference_address_b;
    wire signed [63:0] reference_data_a,reference_data_b;
    logic signed [63:0] sc[0:4],sz1,sz2,sx,sy,sseed,sm1,sm2;
    logic [13:0] scoef,sstate,szi,sread_pointer;
    logic [15:0] sections;
    logic sinitialized;
    logic bulk_mode;
    (* syn_ramstyle="block_ram" *) logic signed [63:0] bulk_coeff[0:19];
    (* syn_ramstyle="block_ram" *) logic signed [63:0] bulk_states[0:7];
    logic signed [63:0] bulk_seed;
    logic [13:0] bulk_source,bulk_destination,bulk_coef_base,bulk_zi_base,bulk_load_pointer;
    logic [15:0] bulk_length,bulk_discard,bulk_index;
    logic [4:0] bulk_load_index;
    logic [1:0] bulk_section;
    wire [4:0] bulk_coefficient_index={1'b0,bulk_section,2'b00}+{3'd0,bulk_section};
    wire [2:0] bulk_state_index={bulk_section,1'b0};
    wire [18:0] bulk_source_end={5'd0,bulk_source}+{3'd0,bulk_length};
    wire [18:0] bulk_destination_end={5'd0,bulk_destination}+{3'd0,bulk_length}-{3'd0,bulk_discard};
    // Validate register widths first, then validate local address ranges. A
    // 64-bit multiply-by-five in EXEC otherwise infers DSPs on the trap path.
    wire [18:0] coefficient_end={5'd0,scoef}+({3'd0,sections}<<2)+{3'd0,sections};
    wire [18:0] state_end={5'd0,sstate}+({3'd0,sections}<<1);
    wire [18:0] initial_end={5'd0,szi}+({3'd0,sections}<<1);
    logic [3:0] si,issued,collected;
    logic signed [63:0] znext1,znext2;
    wire signed [64:0] sy_wide={pipe_rounded[63],pipe_rounded}+{sz1[63],sz1};
    wire signed [64:0] szsub_wide={sm1[63],sm1}-{pipe_rounded[63],pipe_rounded};
    wire signed [64:0] szadd_wide={szsub_wide[63],szsub_wide[63:0]}+{sz2[63],sz2};
    wire signed [64:0] sz2_wide={sm2[63],sm2}-{pipe_rounded[63],pipe_rounded};
    // Matrix operands stay local throughout one 4x4 operation.
    logic matrix_multiply,matrix_transpose,matrix_symmetric;
    logic signed [63:0] matrix_rotated_x,matrix_rotated_y;logic matrix_rotation_bad;
    logic [13:0] matrix_a,matrix_b,matrix_out,matrix_coef,matrix_load_pointer,matrix_write_pointer;
    logic [5:0] matrix_issue,matrix_received;
    logic matrix_pending;
    
    logic signed [127:0] matrix_final_sum;
    wire signed [127:0] matrix_final_shifted=matrix_final_sum>>>28;
    wire matrix_stream_write=matrix_pending && (state==XMSTREAM || state==XMDRAIN || state==XMFINISH);
    logic [5:0] matrix_load;
    logic [3:0] matrix_write;
    logic [1:0] matrix_p,matrix_q,matrix_row;
    (* syn_ramstyle="block_ram" *) logic signed [63:0] matrix_left[0:15];
    // Physical two-port cache: one shared read/write A port, one read B port.
    // All 16 words are loaded before use; reset never clears the memory.
    logic [3:0] matrix_cache_a,matrix_cache_b;
    logic matrix_cache_we;
    logic signed [63:0] matrix_cache_wdata,matrix_cache_qa,matrix_cache_qb;
    wire [5:0] matrix_next_issue=matrix_issue+6'd1;
    always_comb begin
        matrix_cache_we=0;matrix_cache_wdata=read_data;
        matrix_cache_a={matrix_row,matrix_p};matrix_cache_b={matrix_row,matrix_q};
        case(state)
        XGET:begin
            matrix_cache_a=matrix_load[3:0];
            matrix_cache_we=matrix_load<16;
        end
        XSTART:if(matrix_multiply)matrix_cache_a=0;
        XMSTREAM:matrix_cache_a={matrix_next_issue[5:4],matrix_next_issue[1:0]};
        XNEXT:matrix_cache_a=0; // Prefetch first output before XWRITE.
        XWRITE:matrix_cache_a=matrix_write+4'd1;
        XROTWRITE:begin matrix_cache_we=1;matrix_cache_a={matrix_row,matrix_p};matrix_cache_wdata=matrix_rotated_x;end
        XROTWRITE1:begin matrix_cache_we=1;matrix_cache_a={matrix_row,matrix_q};matrix_cache_wdata=matrix_rotated_y;end
        XROTWRITE2:begin matrix_cache_we=1;matrix_cache_a={matrix_p,matrix_row};matrix_cache_wdata=matrix_rotated_x;end
        XROTWRITE3:begin matrix_cache_we=1;matrix_cache_a={matrix_q,matrix_row};matrix_cache_wdata=matrix_rotated_y;end
        default:;
        endcase
        matrix_cache_we=matrix_cache_we && rst_n;
    end
    always_ff @(posedge clk)begin
        if(matrix_cache_we)begin
            matrix_left[matrix_cache_a]<=matrix_cache_wdata;
            matrix_cache_qa<=matrix_cache_wdata;
        end else matrix_cache_qa<=matrix_left[matrix_cache_a];
    end
    always_ff @(posedge clk)matrix_cache_qb<=matrix_left[matrix_cache_b];
    (* syn_ramstyle="block_ram" *) logic signed [63:0] matrix_right[0:15];
    // Both inputs are cached before multiply; completed outputs can stream
    // to main RAM even when destination aliases either input matrix.
    logic signed [63:0] shift_partial;
    logic [2:0] shift_upper;
    logic shift_right;
    logic signed [63:0] matrix_cos,matrix_sin,matrix_x,matrix_y,matrix_products[0:3];
    wire signed [64:0] matrix_xnew={matrix_products[0][63],matrix_products[0]}-{matrix_products[1][63],matrix_products[1]};
    wire signed [64:0] matrix_ynew={matrix_products[2][63],matrix_products[2]}+{matrix_products[3][63],matrix_products[3]};
    logic [13:0] ram_read_address;
    wire ram_write_enable=op==3 && ((state==EXEC && a==0 && immediate_valid) || (state==MADDRESS && memory_effective_valid));
    logic math_start,math_done,math_error,math_busy;
    logic [2:0] math_op;
    logic signed [63:0] math_a,math_b,math_result;
    logic signed [127:0] math_wide,math_product;
    logic [15:0] vden,vlag,vlength,vi,vector_remaining;
    logic [13:0] va,vb,va_lag,vb_lag;
    logic vperiodic,vhas_lag;
    wire [17:0] vector_a_end={4'd0,va}+{2'd0,vlength}+{2'd0,vlag};
    wire [17:0] vector_b_end={4'd0,vb}+{2'd0,vlength}+{2'd0,vlag};
    logic [6:0] reference_index;
    wire [7:0] reference_lag_sum={1'b0,reference_index}+{1'b0,vlag[6:0]};
    wire [6:0] reference_lag_index=reference_lag_sum>=125 ? 7'(reference_lag_sum-125) : reference_lag_sum[6:0];
    wire [6:0] next_reference_index=reference_index==124 ? 7'd0 : reference_index+7'd1;
    logic signed [63:0] vx,vy;
    logic signed [127:0] accumulator;
    wire signed [64:0] add_wide={operand_a[63],operand_a}+{operand_b[63],operand_b};
    wire signed [64:0] sub_wide={operand_a[63],operand_a}-{operand_b[63],operand_b};
    wire signed [127:0] matrix_acc_base=matrix_received[1:0]==0 ? 128'sd0:accumulator;
    wire signed [128:0] matrix_acc_wide={matrix_acc_base[127],matrix_acc_base}+{pipe_product[127],pipe_product};
    wire signed [128:0] acc_wide={accumulator[127],accumulator}+{pipe_product[127],pipe_product};
    always_comb begin
        ram_read_address=0;ram_read_address_b=0;reference_address_a=0;reference_address_b=0;
        ram_write_mux_enable=ram_write_enable;
        ram_write_mux_data=operand_d;
        ram_cpu_address=state==MADDRESS ? memory_effective[13:0]:immediate[13:0];
        ram_stream_address=stream_phase && !vperiodic ? va_lag:va;
        ram_stream_address_b=vperiodic ? va_lag:(stream_phase ? vb_lag:vb);
        ram_sos_address=state==SSTORE1 ? sstate : state==SSTORE2 ? sstate+14'd1:sread_pointer;
        ram_bulk_address=state==BWRITE ? bulk_destination :
            (state==BREAD || state==BGET) ? bulk_source:bulk_load_pointer;
        ram_matrix_address=(state==XWRITE || matrix_stream_write) ? matrix_write_pointer:matrix_load_pointer;
        ram_read_address=(ram_cpu_address&{14{ram_owner[0]}})|
            (ram_stream_address&{14{ram_owner[1]}})|(ram_sos_address&{14{ram_owner[2]}})|
            (ram_bulk_address&{14{ram_owner[3]}})|(ram_matrix_address&{14{ram_owner[4]}})|
            (stats_pointer&{14{ram_owner[5]}});
        ram_read_address_b=ram_stream_address_b&{14{ram_owner[1]}};
        if(ram_owner[1])begin
            reference_address_a=vb[11:0]+{5'd0,reference_index};
            reference_address_b=vb[11:0]+{5'd0,reference_lag_index};
        end
        if((state==SSTORE1 || state==SSTORE2) && !bulk_mode)begin
            ram_write_mux_enable=1;ram_write_mux_data=state==SSTORE1 ? znext1:znext2;
        end
        if(state==TWRITE)begin ram_write_mux_enable=1;ram_write_mux_data=stats_value;end
        if(state==BWRITE)begin ram_write_mux_enable=1;ram_write_mux_data=sy;end
        if(state==XWRITE && !matrix_multiply)begin
            ram_write_mux_enable=1;ram_write_mux_data=matrix_cache_qa;
        end
        if(matrix_stream_write)begin
            ram_write_mux_enable=1;ram_write_mux_data=matrix_final_shifted[63:0];
        end
    end
    always_comb begin
        pipe_valid=0;pipe_a=0;pipe_b=0;
        if(read_pending)begin
            if(vperiodic)begin
                pipe_valid=1;
                pipe_a=!vhas_lag ? vector_read_a : vector_read_a-vector_read_b;
                pipe_b=!vhas_lag ? vector_reference_a : vector_reference_a-vector_reference_b;
            end else if(!vhas_lag)begin pipe_valid=1;pipe_a=vector_read_a;pipe_b=vector_read_b;end
            else if(read_phase)begin pipe_valid=1;pipe_a=vx-vector_read_a;pipe_b=vy-vector_read_b;end
        end
        case(state)
        XMSTREAM:begin
            pipe_valid=1;
            pipe_a=matrix_cache_qa;
            pipe_b=matrix_right[{matrix_issue[3:2],matrix_issue[1:0]}];
        end
        XISSUE:begin
            pipe_valid=1;
            pipe_a=(issued==0 || issued==3) ? matrix_cos:matrix_sin;
            pipe_b=(issued==0 || issued==2) ? matrix_x:matrix_y;
        end
        BSEED:begin pipe_valid=1;pipe_a=bulk_states[issued[2:0]];pipe_b=bulk_seed;end
        SINIT:begin pipe_valid=1;pipe_a=issued==0 ? sz1:sz2;pipe_b=sseed;end
        SXPROD:begin pipe_valid=1;pipe_a=sc[issued[2:0]];pipe_b=sx;end
        SYPROD:begin pipe_valid=1;pipe_a=sc[issued+3];pipe_b=sy;end
        default:;
        endcase
    end
    ssvep_reference_rom #(.INIT_FILE(REFERENCE_FILE)) references(clk,reference_address_a,reference_address_b,reference_data_a,reference_data_b);
    ssvep_product_pipe stream_multiplier(clk,rst_n,pipe_valid,pipe_a,pipe_b,
        pipe_done,pipe_product,pipe_rounded,pipe_overflow);
    // A read and a write never occur together on port A: wire the same address
    // to both inputs so the wide write-valid guard cannot select the RAM address.
    ssvep_data_ram #(.DEPTH(DATA_DEPTH),.INIT_FILE(DATA_FILE),.LOW_FILE(DATA_LOW_FILE),.HIGH_FILE(DATA_HIGH_FILE)) data_ram(
        clk,ram_write_mux_enable,ram_read_address,ram_read_address,ram_read_address_b,ram_write_mux_data,read_data,read_data_b);
    ssvep_program_rom #(.DEPTH(CODE_DEPTH),.INIT_FILE(CODE_FILE)) program_rom(
        clk,state==FETCH,pc[$clog2(CODE_DEPTH)-1:0],rom_instruction);
    qmath arithmetic(clk,rst_n,math_start,math_op,math_a,math_b,math_wide,
                     math_busy,math_done,math_error,math_result,math_product);
    assign sample_ready=(state==WAIT_INPUT);
    always_comb debug_pc=pc;
    task automatic trap;
        begin numeric_fault<=1;pc<=16'(ERROR_PC);sp<=0;state<=FETCH;end
    endtask
    always_ff @(posedge clk) begin
        if(!rst_n)begin
            stats_pointer<=0;stats_remaining<=0;stats_length<=0;stats_center<=0;stats_first<=0;
            stats_sum<=0;stats_min<=0;stats_max<=0;stats_mean<=0;stats_value<=0;stats_read<=0;
            vector_remaining<=0;matrix_rotated_x<=0;matrix_rotated_y<=0;matrix_rotation_bad<=0;
            memory_effective<=0;bulk_coefficient_load<=0;bulk_initial_load<=0;
            ram_owner<=6'b000001;state<=FETCH;pc<=0;sp<=0;check_valid<=0;numeric_fault<=0;cycle_counter<=0;
            math_start<=0;math_op<=0;math_a<=0;math_b<=0;math_wide<=0;
            destination<=0;write_value<=0;instruction<=0;operand_a<=0;operand_b<=0;operand_c<=0;operand_d<=0;
            vperiodic<=0;vhas_lag<=0;reference_index<=0;vden<=1;vlag<=0;vlength<=0;vi<=0;va<=0;vb<=0;vx<=0;vy<=0;accumulator<=0;
            va_lag<=0;vb_lag<=0;sread_pointer<=0;bulk_load_pointer<=0;
            matrix_load_pointer<=0;matrix_write_pointer<=0;
            matrix_issue<=0;matrix_received<=0;matrix_pending<=0;matrix_final_sum<=0;
            read_issued<=0;issued_phase<=0;vector_read_a<=0;vector_read_b<=0;vector_reference_a<=0;vector_reference_b<=0;
            stream_phase<=0;read_pending<=0;read_phase<=0;received<=0;si<=0;issued<=0;collected<=0;scoef<=0;sstate<=0;szi<=0;sections<=0;sinitialized<=0;
            sz1<=0;sz2<=0;sx<=0;sy<=0;sseed<=0;sm1<=0;sm2<=0;znext1<=0;znext2<=0;
            shift_partial<=0;shift_upper<=0;shift_right<=0;
            matrix_multiply<=0;matrix_transpose<=0;matrix_symmetric<=0;
            matrix_a<=0;matrix_b<=0;matrix_out<=0;matrix_coef<=0;matrix_load<=0;
            matrix_write<=0;matrix_p<=0;matrix_q<=0;matrix_row<=0;
            matrix_cos<=0;matrix_sin<=0;matrix_x<=0;matrix_y<=0;
            bulk_mode<=0;bulk_seed<=0;bulk_source<=0;bulk_destination<=0;bulk_coef_base<=0;bulk_zi_base<=0;
            bulk_length<=0;bulk_discard<=0;bulk_index<=0;bulk_load_index<=0;bulk_section<=0;
            for(integer k=0;k<20;k=k+1)bulk_coeff[k]<=0;
            for(integer k=0;k<8;k=k+1)bulk_states[k]<=0;
            for(integer k=0;k<5;k=k+1)sc[k]<=0;
            score0<=0;score1<=0;score2<=0;score3<=0;score4<=0;channel_mask<=0;check_epoch<=0;check_sequence<=0;
            for(integer k=0;k<16;k=k+1)r[k]<=0;
        end else begin
            r[0]<=0;math_start<=0;check_valid<=0;matrix_pending<=0;
            bulk_coefficient_load<=state==BLOAD && bulk_load_index<20;
            bulk_initial_load<=state==BLOAD && bulk_load_index>=20;
            read_issued<=state==DSTREAM;issued_phase<=stream_phase;
            read_pending<=read_issued;read_phase<=issued_phase;
            if(read_issued)begin
                vector_read_a<=read_data;vector_read_b<=read_data_b;
                vector_reference_a<=reference_data_a;vector_reference_b<=reference_data_b;
            end
            if(read_pending && !vperiodic && vhas_lag && !read_phase)begin vx<=vector_read_a;vy<=vector_read_b;end
            if(state!=WAIT_INPUT)cycle_counter<=cycle_counter+1'b1;
            case(state)
            FETCH: begin
                // Firmware convergence checks also enter this recovery address.
                if(pc==16'(ERROR_PC))begin numeric_fault<=1;sp<=0;end
                pc<=pc+1'b1;state<=DECODE;
            end
            DECODE:begin
                instruction<=rom_instruction;
                if(rom_instruction[63:56]==2 || rom_instruction[63:56]==3)ram_owner<=6'b000001;
                operand_a<=r[rom_instruction[51:48]];operand_b<=r[rom_instruction[47:44]];
                operand_c<=r[rom_instruction[43:40]];operand_d<=r[rom_instruction[55:52]];
                state<=EXEC;
            end
            EXEC: begin
                state<=FETCH;
                case(op)
                0:; // nop
                1:begin destination<=d;write_value<=immediate;state<=WRITEBACK;end
                2,3:begin
                    if(op==2)destination<=d;
                    if(a==0)begin
                        if(!immediate_valid)trap();else if(op==2)state<=LOAD;
                    end else begin memory_effective<=operand_a+immediate;state<=MADDRESS;end
                end
                4:begin destination<=d;write_value<=add_wide[63:0];state<=WRITEBACK;if(add_wide[64]!=add_wide[63])trap();end
                5:begin destination<=d;write_value<=sub_wide[63:0];state<=WRITEBACK;if(sub_wide[64]!=sub_wide[63])trap();end
                6,7,8:begin
                    math_op<=op==6 ? 0 : op==7 ? 1 : 2;
                    math_a<=operand_a;math_b<=operand_b;math_start<=1;destination<=d;state<=MWAIT;
                end
                9:begin destination<=d;write_value<=operand_a<operand_b ? operand_a:operand_b;state<=WRITEBACK;end
                10:begin destination<=d;write_value<=operand_a>operand_b ? operand_a:operand_b;state<=WRITEBACK;end
                11:begin destination<=d;write_value<=operand_a&operand_b;state<=WRITEBACK;end
                12:begin destination<=d;write_value<=operand_a|operand_b;state<=WRITEBACK;end
                13,14:begin
                    destination<=d;shift_upper<=instruction[5:3];shift_right<=op==13;
                    shift_partial<=op==13 ? operand_a>>>instruction[2:0] : operand_a<<<instruction[2:0];
                    state<=SHIFT_FINISH;
                end
                15:begin destination<=d;write_value<=operand_a;state<=WRITEBACK;end
                16:pc<=instruction[15:0];
                17:if(operand_a==operand_b)pc<=instruction[15:0];
                18:if(operand_a!=operand_b)pc<=instruction[15:0];
                19:if(operand_a<operand_b)pc<=instruction[15:0];
                20:if(operand_a>=operand_b)pc<=instruction[15:0];
                21:begin
                    if(sp>=8)trap();
                    else begin stack[sp[2:0]]<=pc;sp<=sp+1'b1;pc<=instruction[15:0];end
                end
                22:begin if(sp==0)trap();else begin sp<=sp-1'b1;pc<=stack[3'(sp-1'b1)];end end
                23:state<=WAIT_INPUT;
                24:begin
                    score0<=r[1];score1<=r[2];score2<=r[3];score3<=r[4];score4<=r[8];
                    channel_mask<=r[5][3:0];check_epoch<=r[6][15:0];check_sequence<=r[7][15:0];check_valid<=1;
                end
                // c selects a periodic 125-entry B operand. All other vectors stay linear.
                25:begin vden<=operand_a[15:0];vlag<=operand_b[15:0];vhas_lag<=operand_b[15:0]!=0;vperiodic<=operand_c!=0;end
                26:begin
                    ram_owner<=6'b000010;
                    va<=operand_a[13:0];vb<=operand_b[13:0];
                    va_lag<=operand_a[13:0]+14'(vlag);vb_lag<=operand_b[13:0]+14'(vlag);vlength<=operand_c[15:0];vi<=0;
                    accumulator<=0;received<=0;reference_index<=0;stream_phase<=0;destination<=d;
                    if(operand_c==0 || operand_c[63:16]!=0 || vden==0 ||
                       operand_a[63:14]!=0 || operand_b[63:14]!=0)trap();
                    else state<=DVALIDATE;
                end
                27:begin
                    ram_owner<=6'b000100;
                    // Atomic SOS cascade: coefficients/state stay in local registers
                    // while the three x-products and two y-products stream through DSPs.
                    bulk_mode<=0;scoef<=r[10][13:0];sstate<=r[11][13:0];sections<=r[12][15:0];szi<=r[13][13:0];
                    sx<=r[1];sseed<=r[9];sinitialized<=r[14]!=0;si<=0;
                    if(r[12]<=0 || r[12]>65535 || r[10]<0 || r[10]>=64'(DATA_DEPTH) ||
                       r[11]<0 || r[11]>=64'(DATA_DEPTH) || r[13]<0 || r[13]>=64'(DATA_DEPTH))trap();
                    else state<=SVALIDATE;
                end
                28:begin
                    ram_owner<=6'b001000;
                    bulk_mode<=1;bulk_source<=r[1][13:0];bulk_destination<=r[2][13:0];
                    bulk_coef_base<=r[3][13:0];bulk_zi_base<=r[4][13:0];bulk_seed<=r[5];
                    bulk_length<=r[6][15:0];bulk_discard<=r[7][15:0];
                    bulk_index<=0;bulk_load_index<=0;bulk_section<=0;
                    if(r[1]<0 || r[1]>=64'(DATA_DEPTH) || r[2]<0 || r[2]>=64'(DATA_DEPTH) ||
                       r[3]<0 || r[3]>=64'(DATA_DEPTH) || r[4]<0 || r[4]>=64'(DATA_DEPTH) ||
                       r[6][63:16]!=0 || r[6][15:0]==0 || r[7][63:16]!=0)trap();
                    else state<=BVALIDATE;
                end
                29:begin
                    ram_owner<=6'b010000;
                    matrix_multiply<=0;matrix_symmetric<=d!=0;
                    matrix_a<=operand_a[13:0];matrix_out<=operand_a[13:0];matrix_coef<=immediate[13:0];
                    matrix_p<=operand_b[1:0];matrix_q<=operand_c[1:0];
                    matrix_load<=0;matrix_row<=0;matrix_write<=0;
                    if(operand_a[63:14]!=0 || immediate[63:14]!=0 ||
                       operand_b[63:2]!=0 || operand_c[63:2]!=0 || d[3:1]!=0)trap();
                    else state<=XVALIDATE;
                end
                30:begin
                    ram_owner<=6'b010000;
                    matrix_multiply<=1;matrix_transpose<=d!=0;
                    matrix_a<=operand_a[13:0];matrix_b<=operand_b[13:0];matrix_out<=operand_c[13:0];
                    matrix_load<=0;matrix_write<=0;
                    vden<=1;vlag<=0;vhas_lag<=0;vperiodic<=0;
                    if(operand_a[63:14]!=0 || operand_b[63:14]!=0 || operand_c[63:14]!=0 || d[3:1]!=0)trap();
                    else state<=XVALIDATE;
                end
                31,32:begin
                    ram_owner<=6'b100000;stats_center<=op==32;stats_first<=1;stats_sum<=0;
                    stats_pointer<=op==32 ? r[10][13:0]:r[1][13:0];
                    stats_length<=op==32 ? r[11][15:0]:r[2][15:0];
                    stats_remaining<=op==32 ? r[11][15:0]:r[2][15:0];stats_mean<=r[2];
                    if(op==32 ? (r[10][63:14]!=0 || r[11]<=0 || r[11]>65535):
                                (r[1][63:14]!=0 || r[2]<=0 || r[2]>65535))trap();
                    else state<=TVALIDATE;
                end
                default:trap();
                endcase
            end
            WRITEBACK:begin if(destination!=0)r[destination]<=write_value;state<=FETCH;end
            MADDRESS:begin
                if(!memory_effective_valid)trap();else state<=op==2 ? LOAD:FETCH;
            end
            LOAD:begin write_value<=read_data;state<=WRITEBACK;end
            MWAIT:if(math_done)begin if(math_error)trap();else begin write_value<=math_result;state<=WRITEBACK;end end
            WAIT_INPUT:if(sample_valid)begin
                r[1]<=$signed({{32{sample0[31]}},sample0})<<<20;
                r[2]<=$signed({{32{sample1[31]}},sample1})<<<20;
                r[3]<=$signed({{32{sample2[31]}},sample2})<<<20;
                r[4]<=$signed({{32{sample3[31]}},sample3})<<<20;
                r[5]<={60'd0,sample_bad};r[6]<={63'd0,sample_reset};
                r[7]<={63'd0,sample_active};r[8]<={48'd0,sample_epoch};r[9]<={63'd0,sample_method};
                r[10]<={48'd0,sample_sequence};state<=FETCH;
            end
            TVALIDATE:begin
                if(stats_end>17'(DATA_DEPTH))trap();else state<=TREAD;
            end
            TREAD:state<=TGET;
            TGET:begin stats_read<=read_data;state<=TCALC;end
            TCALC:begin
                if(stats_center)begin
                    stats_value<=stats_sub[63:0];state<=TWRITE;
                    if(stats_sub[64]!=stats_sub[63])trap();
                end else begin
                    stats_sum<=stats_add[63:0];stats_first<=0;
                    if(stats_first || stats_read<stats_min)stats_min<=stats_read;
                    if(stats_first || stats_read>stats_max)stats_max<=stats_read;
                    stats_pointer<=stats_pointer+1'b1;stats_remaining<=stats_remaining-1'b1;
                    if(stats_remaining==1)begin
                        // The shared divider computes (sum << 28)/(length << 28).
                        math_a<=stats_add[63:0];math_b<=$signed({20'd0,stats_length,28'd0});
                        math_op<=1;math_start<=1;state<=TDIV;
                    end else state<=TREAD;
                    if(stats_add[64]!=stats_add[63])trap();
                end
            end
            TDIV:if(math_done)begin
                if(math_error)trap();else begin
                    r[1]<=math_result;r[2]<=stats_min;r[3]<=stats_max;
                    r[4]<=$signed({20'd0,stats_length,28'd0});r[8]<=-64'sd1;
                    r[10]<={50'd0,stats_pointer};r[11]<=0;state<=FETCH;
                end
            end
            TWRITE:begin
                stats_pointer<=stats_pointer+1'b1;stats_remaining<=stats_remaining-1'b1;
                if(stats_remaining==1)begin
                    r[1]<=stats_value;r[8]<=-64'sd1;
                    r[10]<={50'd0,stats_pointer}+64'd1;r[11]<=0;state<=FETCH;
                end else state<=TREAD;
            end
            DVALIDATE:begin
                if(vector_a_end>18'(DATA_DEPTH) ||
                   (vperiodic ? (vlag>=125 || vb>14'd2375) : vector_b_end>18'(DATA_DEPTH)))trap();
                else begin vector_remaining<=vlength;state<=DSTREAM;end
            end
            DSTREAM:begin
                if(vperiodic || !vhas_lag || stream_phase)begin
                    vi<=vi+1'b1;va<=va+1'b1;va_lag<=va_lag+1'b1;
                    if(vperiodic)reference_index<=next_reference_index;
                    else begin vb<=vb+1'b1;vb_lag<=vb_lag+1'b1;end
                    vector_remaining<=vector_remaining-1'b1;
                    if(vector_remaining==16'd1)state<=DRAIN;
                end
                if(!vperiodic && vhas_lag)stream_phase<=!stream_phase;
            end
            DRAIN:;
            SVALIDATE:begin
                if(coefficient_end>19'(DATA_DEPTH) || state_end>19'(DATA_DEPTH) || initial_end>19'(DATA_DEPTH))trap();
                else begin sread_pointer<=scoef;state<=SREAD;end
            end
            SREAD:state<=SGET;
            SGET:begin
                if(si<5)sc[si[2:0]]<=read_data;
                else if(si==5)sz1<=read_data;else sz2<=read_data;
                si<=si+1'b1;
                sread_pointer<=si==4 ? (sinitialized ? sstate:szi):sread_pointer+1'b1;
                if(si==6)begin issued<=0;collected<=0;state<=sinitialized ? SXPROD:SINIT;end
                else state<=SREAD;
            end
            SINIT:begin issued<=issued+1'b1;if(issued==1)state<=SINIT_WAIT;end
            SINIT_WAIT:;
            SXPROD:begin issued<=issued+1'b1;if(issued==2)state<=SXWAIT;end
            SXWAIT:;
            SYPROD:begin issued<=issued+1'b1;if(issued==1)state<=SYWAIT;end
            SYWAIT:;
            SSTORE1:begin
                if(bulk_mode)bulk_states[bulk_state_index]<=znext1;
                state<=SSTORE2;
            end
            SSTORE2:begin
                if(bulk_mode)begin
                    bulk_states[bulk_state_index+3'd1]<=znext2;sx<=sy;
                    if(bulk_section==3)state<=bulk_index>=bulk_discard ? BWRITE:BNEXT;
                    else begin bulk_section<=bulk_section+1'b1;state<=BCACHE;end
                end else begin
                    scoef<=scoef+5;sstate<=sstate+2;szi<=szi+2;sections<=sections-1'b1;sx<=sy;si<=0;
                    if(sections==1)begin
                        r[1]<=sy;r[10]<={50'd0,scoef}+64'd5;r[11]<={50'd0,sstate}+64'd2;
                        r[12]<=0;r[13]<={50'd0,szi}+64'd2;state<=FETCH;
                    end else begin sread_pointer<=scoef+14'd5;state<=SREAD;end
                end
            end
            BVALIDATE:begin
                if(bulk_discard>=bulk_length || bulk_source_end>19'(DATA_DEPTH) || bulk_destination_end>19'(DATA_DEPTH) ||
                   bulk_coef_base>14'(DATA_DEPTH-20) || bulk_zi_base>14'(DATA_DEPTH-8))trap();
                else begin bulk_load_pointer<=bulk_coef_base;state<=BLOAD;end
            end
            BLOAD:state<=BLOAD_GET;
            BLOAD_GET:begin
                bulk_load_pointer<=bulk_load_index==19 ? bulk_zi_base:bulk_load_pointer+1'b1;
                if(bulk_load_index==27)begin issued<=0;collected<=0;state<=BSEED;end
                else begin bulk_load_index<=bulk_load_index+1'b1;state<=BLOAD;end
            end
            BSEED:begin issued<=issued+1'b1;if(issued==7)state<=BSEED_WAIT;end
            BSEED_WAIT:;
            BREAD:state<=BGET;
            BGET:begin sx<=read_data;bulk_section<=0;state<=BCACHE;end
            BCACHE:begin
                for(integer k=0;k<5;k=k+1)begin
                    case(bulk_section)
                    0:sc[k]<=bulk_coeff[k];
                    1:sc[k]<=bulk_coeff[5+k];
                    2:sc[k]<=bulk_coeff[10+k];
                    3:sc[k]<=bulk_coeff[15+k];
                    endcase
                end
                sz1<=bulk_states[bulk_state_index];sz2<=bulk_states[bulk_state_index+3'd1];
                issued<=0;collected<=0;state<=SXPROD;
            end
            BWRITE:begin bulk_destination<=bulk_destination+1'b1;state<=BNEXT;end
            BNEXT:begin
                if(bulk_index+1'b1==bulk_length)begin bulk_mode<=0;r[1]<=sy;state<=FETCH;end
                else begin bulk_index<=bulk_index+1'b1;bulk_source<=bulk_source+1'b1;state<=BREAD;end
            end
            SHIFT_FINISH:begin
                write_value<=shift_right ? shift_partial>>>{shift_upper,3'b0} : shift_partial<<<{shift_upper,3'b0};
                state<=WRITEBACK;
            end
            XVALIDATE:begin
                if(matrix_a>14'(DATA_DEPTH-16) || matrix_out>14'(DATA_DEPTH-16) ||
                   (matrix_multiply ? matrix_b>14'(DATA_DEPTH-16) :
                    (matrix_coef>14'(DATA_DEPTH-2) || matrix_p>=matrix_q)))trap();
                else begin matrix_load_pointer<=matrix_a;matrix_write_pointer<=matrix_out;state<=XLOAD;end
            end
            XLOAD:state<=XGET;
            XGET:begin
                matrix_load_pointer<=matrix_load==15 ? (matrix_multiply ? matrix_b:matrix_coef):matrix_load_pointer+1'b1;
                if(matrix_load>=16 && matrix_multiply)matrix_right[matrix_transpose ? matrix_load[3:0] :
                    {matrix_load[1:0],matrix_load[3:2]}]<=read_data;
                else if(matrix_load==16)matrix_cos<=read_data;else if(matrix_load==17)matrix_sin<=read_data;
                matrix_load<=matrix_load+1'b1;
                if(matrix_load==(matrix_multiply ? 31:17))state<=XSTART;else state<=XLOAD;
            end
            XSTART:begin
                issued<=0;collected<=0;accumulator<=0;
                if(!matrix_multiply && matrix_symmetric && (matrix_row==matrix_p || matrix_row==matrix_q))state<=XNEXT;
                else if(matrix_multiply)begin matrix_issue<=0;matrix_received<=0;state<=XMSTREAM;end
                else state<=XREAD;
            end
            XREAD:begin matrix_x<=matrix_cache_qa;matrix_y<=matrix_cache_qb;state<=XISSUE;end
            XMSTREAM:begin matrix_issue<=matrix_issue+1'b1;if(matrix_issue==63)state<=XMDRAIN;end
            XMDRAIN:;
            XMFINISH:state<=XWRITE;
            XISSUE:begin issued<=issued+1'b1;if(issued==3)state<=XWAIT;end
            XWAIT:;
            XCOMB:begin
                matrix_rotated_x<=matrix_xnew[63:0];matrix_rotated_y<=matrix_ynew[63:0];
                matrix_rotation_bad<=matrix_xnew[64]!=matrix_xnew[63] || matrix_ynew[64]!=matrix_ynew[63];
                state<=XROTWRITE;
            end
            XROTWRITE:begin
                state<=XROTWRITE1;
            end
            // Preserve original nonblocking-assignment priority even if
            // addresses alias. Fault recovery occurs after all writes commit.
            XROTWRITE1:begin
                if(matrix_symmetric)state<=XROTWRITE2;
                else begin state<=XNEXT;if(matrix_rotation_bad)trap();end
            end
            XROTWRITE2:state<=XROTWRITE3;
            XROTWRITE3:begin state<=XNEXT;if(matrix_rotation_bad)trap();end
            XNEXT:begin
                matrix_row<=matrix_row+1'b1;
                state<=matrix_row==3 ? XWRITE:XSTART;
            end
            XWRITE:begin matrix_write<=matrix_write+1'b1;if(!matrix_multiply)matrix_write_pointer<=matrix_write_pointer+1'b1;if(matrix_write==15)state<=FETCH;end
            DDIV:begin
                math_wide<=accumulator>>>28;math_b<=$signed({48'd0,vden});math_op<=4;math_start<=1;state<=DDONE;
            end
            DDONE:if(math_done)begin if(math_error)trap();else begin write_value<=math_result;state<=WRITEBACK;end end
            default:trap();
            endcase
            if(bulk_coefficient_load)bulk_coeff[bulk_load_index]<=read_data;
            if(bulk_initial_load)bulk_states[3'(bulk_load_index-20)]<=read_data;
            // The output stage is independent of the next dot-product group.
            if(matrix_stream_write)begin
                matrix_write_pointer<=matrix_write_pointer+1'b1;
                if(matrix_final_shifted!=$signed({{64{matrix_final_shifted[63]}},matrix_final_shifted[63:0]}))trap();
            end
            if(pipe_done)begin
                if(state==XMSTREAM || state==XMDRAIN)begin
                    matrix_received<=matrix_received+1'b1;accumulator<=matrix_acc_wide[127:0];
                    // Capture first, then trap with final priority. The capture
                    // enable must not depend on the 128-bit carry chain.
                    if(matrix_received[1:0]==3)begin
                        matrix_final_sum<=matrix_acc_wide[127:0];matrix_pending<=1;
                    end
                    if(matrix_received==63)state<=XMFINISH;
                    if(matrix_acc_wide[128]!=matrix_acc_wide[127])trap();
                end else if(state==XISSUE || state==XWAIT)begin
                    collected<=collected+1'b1;
                    matrix_products[collected[1:0]]<=pipe_rounded;
                    if(pipe_overflow)trap();else if(collected==3)state<=XCOMB;
                end else if(state==DSTREAM || state==DRAIN)begin
                    accumulator<=acc_wide[127:0];received<=received+1'b1;
                    if(acc_wide[128]!=acc_wide[127])trap();
                    else if(received+1'b1==vlength)state<=DDIV;
                end else begin
                    collected<=collected+1'b1;
                    if(pipe_overflow)trap();
                    else if(state==BSEED || state==BSEED_WAIT)begin
                        bulk_states[collected[2:0]]<=pipe_rounded;
                        if(collected==7)begin collected<=0;issued<=0;state<=BREAD;end
                    end else if(state==SINIT_WAIT || state==SINIT)begin
                        if(collected==0)sz1<=pipe_rounded;else sz2<=pipe_rounded;
                        if(collected==1)begin issued<=0;collected<=0;state<=SXPROD;end
                    end else if(state==SXWAIT || state==SXPROD)begin
                        case(collected)
                        0:begin sy<=sy_wide[63:0];if(sy_wide[64]!=sy_wide[63])trap();end
                        1:sm1<=pipe_rounded;
                        2:begin sm2<=pipe_rounded;issued<=0;collected<=0;state<=SYPROD;end
                                        default:trap();
                        endcase
                    end else if(state==SYWAIT || state==SYPROD)begin
                        if(collected==0)begin
                            znext1<=szadd_wide[63:0];
                            if(szsub_wide[64]!=szsub_wide[63] || szadd_wide[64]!=szadd_wide[63])trap();
                        end else begin
                            znext2<=sz2_wide[63:0];state<=SSTORE1;
                            if(sz2_wide[64]!=sz2_wide[63])trap();
                        end
                    end else trap();
                end
            end
        end
    end
endmodule
