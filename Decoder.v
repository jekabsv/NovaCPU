//Instruction decoder

module Decoder(
    input wire [31:0] instruction,

    output wire [4:0] rs1_addr,
    output wire [4:0] rs2_addr,
    output wire [4:0] rd_addr,
    output wire [2:0] funct3, // BRAM mode, branch condition, csr_op = funct3[1:0]

    output reg [31:0] imm,

    output reg [3:0] alu_control, // {Instruction[30], funct3}
    output reg [1:0] alu_a_sel, // 00 - rs1, 01 - de_pc, 10 - 0
    output reg alu_b_sel, // 0 - rs2, 1 - imm

    output reg [1:0] result_sel, // 00 - ALU, 01 - de_pc + 4, 10 - csr_rdata
    output reg reg_write,

    output reg load,
    output reg store,

    output reg branch,
    output reg jump, // JAL and JALR
    output reg jalr, // target is rs1 + imm

    output reg csr_enable,
    output reg csr_write,
    output reg csr_use_imm, // 0 - rs1, 1 - zero extended uimm (rs1_addr)

    output reg ecall,
    output reg ebreak,
    output reg mret,

    output reg illegal
);

    localparam OP_LUI = 7'b0110111;
    localparam OP_AUIPC = 7'b0010111;
    localparam OP_JAL = 7'b1101111;
    localparam OP_JALR = 7'b1100111;
    localparam OP_BRANCH = 7'b1100011;
    localparam OP_LOAD = 7'b0000011;
    localparam OP_STORE = 7'b0100011;
    localparam OP_IMM = 7'b0010011; //I-type arithmetic
    localparam OP_REG = 7'b0110011; //R-type
    localparam OP_FENCE = 7'b0001111;
    localparam OP_SYSTEM = 7'b1110011;

    localparam ECALL = 32'h00000073;
    localparam EBREAK = 32'h00100073;
    localparam MRET = 32'h30200073;
    localparam WFI = 32'h10500073;

    wire [6:0] opcode = instruction[6:0];
    wire [6:0] funct7 = instruction[31:25];

    assign rs1_addr = instruction[19:15];
    assign rs2_addr = instruction[24:20];
    assign rd_addr = instruction[11:7];
    assign funct3 = instruction[14:12];


    always @(*) begin //immediate
        case(opcode)
            OP_STORE: imm = {{20{instruction[31]}}, instruction[31:25], instruction[11:7]}; //S-type

            OP_BRANCH: imm = {{20{instruction[31]}}, instruction[7], instruction[30:25], instruction[11:8], 1'b0}; //B-type

            OP_LUI, OP_AUIPC: imm = {instruction[31:12], 12'b0}; //U-type

            OP_JAL: imm = {{12{instruction[31]}}, instruction[19:12], instruction[20], instruction[30:21], 1'b0}; //J-type

            default: imm = {{20{instruction[31]}}, instruction[31:20]}; //I-type
        endcase
    end


    always @(*) begin
        illegal = 1'b1;

        case(opcode)
            OP_LUI, OP_AUIPC, OP_JAL: illegal = 1'b0;

            OP_JALR, OP_FENCE:
            if(funct3 == 3'b000)
                illegal = 1'b0;

            OP_BRANCH:
            if(funct3 != 3'b010 && funct3 != 3'b011)
                illegal = 1'b0;

            OP_LOAD:
            if(funct3 != 3'b011 && funct3 != 3'b110 && funct3 != 3'b111)
                illegal = 1'b0;

            OP_STORE:
            if(funct3 == 3'b000 || funct3 == 3'b001 || funct3 == 3'b010)
                illegal = 1'b0;

            OP_IMM:
            if(funct3 == 3'b001) begin //SLLI
                if(funct7 == 7'b0000000)
                    illegal = 1'b0;
            end else if(funct3 == 3'b101) begin //SRLI, SRAI
                if(funct7 == 7'b0000000 || funct7 == 7'b0100000)
                    illegal = 1'b0;
            end else begin
                illegal = 1'b0;
            end

            OP_REG:
            if(funct7 == 7'b0000000) begin
                illegal = 1'b0;
            end else if(funct7 == 7'b0100000) begin //SUB, SRA
                if(funct3 == 3'b000 || funct3 == 3'b101)
                    illegal = 1'b0;
            end

            OP_SYSTEM:
            if(funct3 == 3'b000) begin
                if(instruction == ECALL || instruction == EBREAK || instruction == MRET || instruction == WFI)
                    illegal = 1'b0;
            end else if(funct3 != 3'b100) begin //CSR
                illegal = 1'b0;
            end

            default: illegal = 1'b1;
        endcase
    end


    always @(*) begin //control signals
        alu_control = 4'b0_000; //add
        alu_a_sel = 2'b00;
        alu_b_sel = 1'b0;
        result_sel = 2'b00;
        reg_write = 1'b0;
        load = 1'b0;
        store = 1'b0;
        branch = 1'b0;
        jump = 1'b0;
        jalr = 1'b0;
        csr_enable = 1'b0;
        csr_write = 1'b0;
        csr_use_imm = 1'b0;
        ecall = 1'b0;
        ebreak = 1'b0;
        mret = 1'b0;

        if(!illegal) begin
            case(opcode)
                OP_LUI: begin // 0 + imm
                    alu_a_sel = 2'b10;
                    alu_b_sel = 1'b1;
                    reg_write = 1'b1;
                end

                OP_AUIPC: begin // PC + imm
                    alu_a_sel = 2'b01;
                    alu_b_sel = 1'b1;
                    reg_write = 1'b1;
                end

                OP_JAL: begin
                    result_sel = 2'b01;
                    reg_write = 1'b1;
                    jump = 1'b1;
                end

                OP_JALR: begin
                    result_sel = 2'b01;
                    reg_write = 1'b1;
                    jump = 1'b1;
                    jalr = 1'b1;
                end

                OP_BRANCH: branch = 1'b1;

                OP_LOAD: begin
                    alu_b_sel = 1'b1;
                    reg_write = 1'b1;
                    load = 1'b1;
                end

                OP_STORE: begin
                    alu_b_sel = 1'b1;
                    store = 1'b1;
                end

                OP_IMM: begin
                    alu_b_sel = 1'b1;
                    reg_write = 1'b1;
                    if(funct3 == 3'b101) //SRLI, SRAI
                        alu_control = {instruction[30], funct3};
                    else //bit 30 is part of imm here
                        alu_control = {1'b0, funct3};
                end

                OP_REG: begin
                    alu_control = {instruction[30], funct3};
                    reg_write = 1'b1;
                end

                OP_SYSTEM:
                if(funct3 == 3'b000) begin
                    if(instruction == ECALL)
                        ecall = 1'b1;
                    else if(instruction == EBREAK)
                        ebreak = 1'b1;
                    else if(instruction == MRET)
                        mret = 1'b1;
                    //WFI - does nothing
                end else begin //CSR
                    result_sel = 2'b10;
                    reg_write = 1'b1;
                    csr_enable = 1'b1;
                    csr_use_imm = funct3[2];
                    if(funct3[1:0] == 2'b01) //RW always writes
                        csr_write = 1'b1;
                    else if(rs1_addr != 5'b00000) //RS, RC
                        csr_write = 1'b1;
                end

                default: ; //FENCE, PAUSE - does nothing
            endcase
        end
    end

endmodule