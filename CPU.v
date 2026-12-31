//NovaCPU core
//3 stage pipeline: Fetch, Decode/Execute (de), Mem/Writeback (mw)
//BRAM and Timers are in TopLayer.v, not here
//TODO: forwarding, branches/jumps, load/store, CSR and traps
`include "ALU.v"
`include "Registry.v"
`include "Decoder.v"

module CPU(
    input wire clk,
    input wire rst,

    output wire fetch_enable,
    output wire [31:0] fetch_addr,
    input wire [31:0] instruction
);

    //Fetch
    reg [31:0] pc;

    //Decode/Execute
    reg [31:0] de_pc;
    reg de_valid; //0 - nothing to execute

    //Mem/Writeback
    reg mw_reg_write;
    reg [4:0] mw_rd;
    reg [31:0] mw_result;

    wire [4:0] rs1_addr;
    wire [4:0] rs2_addr;
    wire [4:0] rd_addr;
    wire [31:0] imm;

    wire [3:0] alu_control;
    wire [1:0] alu_a_sel;
    wire alu_b_sel;
    wire [1:0] result_sel;
    wire reg_write;

    wire [31:0] rs1_data;
    wire [31:0] rs2_data;

    reg [31:0] operand_a;
    reg [31:0] operand_b;
    wire [31:0] alu_result;
    reg [31:0] de_result;

    assign fetch_enable = 1'b1;
    assign fetch_addr = pc;


    Decoder decoder(
        .instruction(instruction),
        .rs1_addr(rs1_addr),
        .rs2_addr(rs2_addr),
        .rd_addr(rd_addr),
        .funct3(), //branches
        .imm(imm),
        .alu_control(alu_control),
        .alu_a_sel(alu_a_sel),
        .alu_b_sel(alu_b_sel),
        .result_sel(result_sel),
        .reg_write(reg_write),
        .load(), //load/store
        .store(),
        .branch(), //branches
        .jump(),
        .jalr(),
        .csr_enable(), //CSR and traps
        .csr_write(),
        .csr_use_imm(),
        .ecall(),
        .ebreak(),
        .mret(),
        .illegal()
    );

    Registry registry(
        .clk(clk),
        .rst(rst),
        .rs1_addr(rs1_addr),
        .rs2_addr(rs2_addr),
        .rd_addr(mw_rd),
        .rd_data(mw_result),
        .reg_write_enable(mw_reg_write),
        .rs1_data(rs1_data),
        .rs2_data(rs2_data)
    );

    ALU alu(
        .alu_control(alu_control),
        .operand_a(operand_a),
        .operand_b(operand_b),
        .alu_result(alu_result)
    );


    always @(*) begin //ALU inputs
        if(alu_a_sel == 2'b01) begin
            operand_a = de_pc;
        end else if(alu_a_sel == 2'b10) begin
            operand_a = 32'b0;
        end else begin
            operand_a = rs1_data;
        end

        if(alu_b_sel) begin
            operand_b = imm;
        end else begin
            operand_b = rs2_data;
        end
    end

    always @(*) begin //result
        if(result_sel == 2'b01) begin
            de_result = de_pc + 32'd4;
        end else if(result_sel == 2'b10) begin
            de_result = 32'b0; //csr_rdata later
        end else begin
            de_result = alu_result;
        end
    end


    always @(posedge clk or posedge rst) begin //Fetch
        if(rst) begin
            pc <= 32'b0;
        end else begin
            pc <= pc + 32'd4;
        end
    end

    always @(posedge clk or posedge rst) begin //Fetch -> Decode/Execute
        if(rst) begin
            de_pc <= 32'b0;
            de_valid <= 1'b0;
        end else begin
            de_pc <= pc;
            de_valid <= 1'b1;
        end
    end

    always @(posedge clk or posedge rst) begin //Decode/Execute -> Mem/Writeback
        if(rst) begin
            mw_reg_write <= 1'b0;
            mw_rd <= 5'b0;
            mw_result <= 32'b0;
        end else begin
            mw_reg_write <= reg_write & de_valid;
            mw_rd <= rd_addr;
            mw_result <= de_result;
        end
    end

endmodule