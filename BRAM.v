//Simple BRAM
//Modified Harvard architecture
//Unified 64KB memory
//seperate write/read/fetch ports


module BRAM(
    input wire clk,

    input wire fetch_enable,
    input wire [15:0] fetch_addr,
    output reg [31:0] instruction_out,


    input wire read_enable,
    input wire write_enable,

    input wire [15:0] data_addr,
    input wire [2:0] mode, // funct3: 000 - B, 001 - H, 010 - W, 100 - BU, 101 - LHU

    input wire [31:0] data_in,
    output reg [31:0] data_out,

    output reg misaligned //error if address doesnt fit the load/store size
);

    reg [31:0] Mem [2**14-1:0];

    reg [3:0] byte_enable;
    reg [31:0] write_data;

    reg [31:0] read_word;
    reg [2:0] read_mode;
    reg [1:0] read_offset;

    always @(*) begin
        if(mode[1:0] == 2'b01) begin //half
            misaligned = data_addr[0];
        end else if(mode[1:0] == 2'b10) begin //word
          misaligned = data_addr[1] | data_addr[0]; 
        end else begin
          misaligned = 1'b0;
        end
    end

    always @(*) begin
      byte_enable = 4'b0000;
      write_data = data_in;

      if(write_enable && !misaligned) begin
        if(mode == 3'b000) begin
          byte_enable = 4'b0001 << data_addr[1:0];
          write_data = {4{data_in[7:0]}};
        end else if(mode == 3'b001) begin
          byte_enable = 4'b0011 << data_addr[1:0];
          write_data = {2{data_in[15:0]}};
        end else if(mode == 3'b010) begin
          byte_enable = 4'b1111;
        end
      end
    end

    always @(posedge clk) begin
      if(byte_enable[0]) begin
        Mem[data_addr[15:2]][7:0] <= write_data[7:0];
      end
      if(byte_enable[1]) begin
        Mem[data_addr[15:2]][15:8] <= write_data[15:8];
      end
      if(byte_enable[2]) begin
        Mem[data_addr[15:2]][23:16] <= write_data[23:16];
      end
      if(byte_enable[3]) begin
        Mem[data_addr[15:2]][31:24] <= write_data[31:24];
      end
    end

    always @(posedge clk) begin
      if(read_enable) begin
        read_word <= Mem[data_addr[15:2]];
        read_mode <= mode;
        read_offset <= data_addr[1:0];
      end

      if(fetch_enable) begin
        instruction_out <= Mem[fetch_addr[15:2]];
      end
    end

    wire [31:0] shifted = read_word >> (8 * read_offset);

    always @(*) begin
      if(read_mode == 3'b000) begin //LB - SignExtend(Mem8)
        data_out = {{24{shifted[7]}}, shifted[7:0]};
      end else if(read_mode == 3'b001) begin //LH - SignExtend(Mem16)
        data_out = {{16{shifted[15]}}, shifted[15:0]};
      end else if(read_mode == 3'b010) begin //LW - SignExtend(Mem32)
        data_out = read_word;
      end else if(read_mode == 3'b100) begin //LBU - ZeroExtend(Mem8)
        data_out = {24'b0, shifted[7:0]};
      end else if(read_mode == 3'b101) begin //LHU - ZeroExtend(Mem16)
        data_out = {16'b0, shifted[15:0]};
      end else begin
        data_out = 32'b0;
      end
    end

endmodule