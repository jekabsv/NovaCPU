//NovaCPU core
//3 stage pipeline: Fetch, Decode/Execute (de), Mem/Writeback (mw)
//TODO: CSR and traps


`include "ALU.v"
`include "Registry.v"
`include "Decoder.v"

module CPU(
    input wire clk,
    input wire rst,

    output wire fetch_enable,
    output wire [31:0] fetch_addr,
    input wire [31:0] instruction,

    output wire load_request,
    output wire store_request,
    output wire [31:0] addr,
    output wire [2:0] mode, // funct3
    output wire [31:0] store_data,
    input wire [31:0] load_data //arrives 1 cycle later, when the load is in mw
);

    //Fetch
    reg [31:0] pc;

    //Decode/Execute
    reg [31:0] de_pc;
    reg de_valid; //0 - nothing to execute

    //Mem/Writeback
    reg mw_reg_write;
    reg mw_load;
    reg [4:0] mw_rd;
    reg [31:0] mw_result;
    reg [31:0] mw_data; //goes to rd, load_data or mw_result

    wire [4:0] rs1_addr;
    wire [4:0] rs2_addr;
    wire [4:0] rd_addr;
    wire [2:0] funct3;
    wire [31:0] imm;

    wire [3:0] alu_control;
    wire [1:0] alu_a_sel;
    wire alu_b_sel;
    wire [1:0] result_sel;
    wire reg_write;

    wire load;
    wire store;

    wire branch;
    wire jump;
    wire jalr;

    wire [31:0] rs1_data;
    wire [31:0] rs2_data;

    reg [31:0] rs1_value; //after forwarding, use these instead of rs1_data/rs2_data
    reg [31:0] rs2_value;
    wire signed [31:0] signed_rs1 = rs1_value;
    wire signed [31:0] signed_rs2 = rs2_value;

    reg [31:0] operand_a;
    reg [31:0] operand_b;
    wire [31:0] alu_result;
    reg [31:0] de_result;

    reg branch_condition;
    reg [31:0] target; //branch/jump address
    wire taken = de_valid & (jump | (branch & branch_condition));

    assign fetch_enable = 1'b1;
    assign fetch_addr = pc;

    assign load_request = load & de_valid;
    assign store_request = store & de_valid;
    assign addr = alu_result;
    assign mode = funct3;
    assign store_data = rs2_value;


    Decoder decoder(
        .instruction(instruction),
        .rs1_addr(rs1_addr),
        .rs2_addr(rs2_addr),
        .rd_addr(rd_addr),
        .funct3(funct3),
        .imm(imm),
        .alu_control(alu_control),
        .alu_a_sel(alu_a_sel),
        .alu_b_sel(alu_b_sel),
        .result_sel(result_sel),
        .reg_write(reg_write),
        .load(load),
        .store(store),
        .branch(branch),
        .jump(jump),
        .jalr(jalr),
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
        .rd_data(mw_data),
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


    always @(*) begin //load or normal result
        if(mw_load) begin
            mw_data = load_data;
        end else begin
            mw_data = mw_result;
        end
    end

    always @(*) begin //forwarding, rd of the previous instruction isnt in the registry yet
        if(mw_reg_write && mw_rd != 5'b00000 && mw_rd == rs1_addr) begin
            rs1_value = mw_data;
        end else begin
            rs1_value = rs1_data;
        end

        if(mw_reg_write && mw_rd != 5'b00000 && mw_rd == rs2_addr) begin
            rs2_value = mw_data;
        end else begin
            rs2_value = rs2_data;
        end
    end

    always @(*) begin //ALU inputs
        if(alu_a_sel == 2'b01) begin
            operand_a = de_pc;
        end else if(alu_a_sel == 2'b10) begin
            operand_a = 32'b0;
        end else begin
            operand_a = rs1_value;
        end

        if(alu_b_sel) begin
            operand_b = imm;
        end else begin
            operand_b = rs2_value;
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

    always @(*) begin //branches
        case(funct3)
            3'b000: branch_condition = (rs1_value == rs2_value); //BEQ
            3'b001: branch_condition = (rs1_value != rs2_value); //BNE
            3'b100: branch_condition = (signed_rs1 < signed_rs2); //BLT
            3'b101: branch_condition = (signed_rs1 >= signed_rs2); //BGE
            3'b110: branch_condition = (rs1_value < rs2_value); //BLTU
            3'b111: branch_condition = (rs1_value >= rs2_value); //BGEU
            default: branch_condition = 1'b0;
        endcase
    end

    always @(*) begin //branch/jump target
        if(jalr) begin
            target = (rs1_value + imm) & ~32'd1;
        end else begin
            target = de_pc + imm;
        end
    end


    always @(posedge clk or posedge rst) begin //Fetch
        if(rst) begin
            pc <= 32'b0;
        end else if(taken) begin
            pc <= target;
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
            de_valid <= ~taken; //instruction after a taken branch/jump is wrong
        end
    end

    always @(posedge clk or posedge rst) begin //Decode/Execute -> Mem/Writeback
        if(rst) begin
            mw_reg_write <= 1'b0;
            mw_load <= 1'b0;
            mw_rd <= 5'b0;
            mw_result <= 32'b0;
        end else begin
            mw_reg_write <= reg_write & de_valid;
            mw_load <= load;
            mw_rd <= rd_addr;
            mw_result <= de_result;
        end
    end

endmodule