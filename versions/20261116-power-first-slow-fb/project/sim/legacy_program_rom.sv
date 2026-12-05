module ssvep_program_rom #(
    parameter integer DEPTH=3072,
    parameter INIT_FILE="assets/program.hex"
)(
    input wire clk,enable,
    input wire [$clog2(DEPTH)-1:0] address,
    output logic [63:0] instruction
);
    generate if(DEPTH==3072)begin:split
      reg [63:0] image[0:3071];(* syn_romstyle="block_rom" *) reg [63:0] lo[0:2047],hi[0:1023];integer i;
      initial begin $readmemh(INIT_FILE,image);for(i=0;i<1024;i=i+1)begin lo[i]=image[i];lo[i+1024]=image[i+1024];hi[i]=image[i+2048];end end
      reg [63:0] l,h;reg sel;
      always @(posedge clk)if(enable)begin l<=lo[address[10:0]];h<=hi[address[9:0]];sel<=address[11];end
      always @* instruction=sel?h:l;
    end else begin:other
      (* syn_romstyle="block_rom" *) reg [63:0] memory[0:DEPTH-1];
      initial $readmemh(INIT_FILE,memory);
      always @(posedge clk)if(enable)instruction<=memory[address];
    end endgenerate
endmodule