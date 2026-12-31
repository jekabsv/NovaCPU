//Decoder testbench

`timescale 1ns / 1ps
`include "Decoder.v"

module Decoder_tb;

    reg [31:0] instruction;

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

    wire csr_enable;
    wire csr_write;
    wire csr_use_imm;

    wire ecall;
    wire ebreak;
    wire mret;
    wire illegal;

    integer errors;
    integer sweep_errors;
    integer i;
    integer j;
    reg expected_illegal;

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
        .csr_enable(csr_enable),
        .csr_write(csr_write),
        .csr_use_imm(csr_use_imm),
        .ecall(ecall),
        .ebreak(ebreak),
        .mret(mret),
        .illegal(illegal)
    );

    // all 1 bit signals together, so every test also checks that the others are 0
    wire [11:0] flags = {illegal, reg_write, load, store, branch, jump, jalr, csr_enable, csr_write, ecall, ebreak, mret};

    localparam ILLEGAL = 12'b1000_0000_0000;
    localparam WRITE   = 12'b0100_0000_0000; //reg_write
    localparam LOAD    = 12'b0010_0000_0000;
    localparam STORE   = 12'b0001_0000_0000;
    localparam BRANCH  = 12'b0000_1000_0000;
    localparam JUMP    = 12'b0000_0100_0000;
    localparam JALR    = 12'b0000_0010_0000;
    localparam CSR     = 12'b0000_0001_0000; //csr_enable
    localparam CSRW    = 12'b0000_0000_1000; //csr_write
    localparam ECALL   = 12'b0000_0000_0100;
    localparam EBREAK  = 12'b0000_0000_0010;
    localparam MRET    = 12'b0000_0000_0001;
    localparam NOTHING = 12'b0000_0000_0000;

    task check(input [63:0] got, input [63:0] expected, input [8*32-1:0] name);
        begin
            if(got !== expected) begin
                $display("FAIL %0s: got %h, expected %h", name, got, expected);
                errors = errors + 1;
            end else begin
                $display("ok   %0s", name);
            end
        end
    endtask

    task test_flags(input [31:0] instr, input [11:0] expected, input [8*32-1:0] name);
        begin
            instruction = instr;
            #1;
            check(flags, expected, name);
        end
    endtask

    task test_r(input [31:0] instr, input [3:0] alu, input [8*32-1:0] name);
        begin
            test_flags(instr, WRITE, name);
            check({alu_control, alu_a_sel, alu_b_sel, result_sel}, {alu, 2'b00, 1'b0, 2'b00}, "  alu, rs1, rs2");
        end
    endtask

    task test_i(input [31:0] instr, input [3:0] alu, input [31:0] expected_imm, input [8*32-1:0] name);
        begin
            test_flags(instr, WRITE, name);
            check({alu_control, alu_a_sel, alu_b_sel, result_sel}, {alu, 2'b00, 1'b1, 2'b00}, "  alu, rs1, imm");
            check(imm, expected_imm, "  imm");
        end
    endtask

    task test_shift(input [31:0] instr, input [3:0] alu, input [4:0] shamt, input [8*32-1:0] name); //ALU only uses imm[4:0]
        begin
            test_flags(instr, WRITE, name);
            check({alu_control, alu_a_sel, alu_b_sel, result_sel}, {alu, 2'b00, 1'b1, 2'b00}, "  alu, rs1, imm");
            check(imm[4:0], shamt, "  shamt");
        end
    endtask

    task test_u(input [31:0] instr, input [1:0] a_sel, input [31:0] expected_imm, input [8*32-1:0] name);
        begin
            test_flags(instr, WRITE, name);
            check({alu_control, alu_a_sel, alu_b_sel, result_sel}, {4'b0_000, a_sel, 1'b1, 2'b00}, "  add, a_sel, imm");
            check(imm, expected_imm, "  imm");
        end
    endtask

    task test_mem(input [31:0] instr, input [11:0] expected, input [2:0] mode, input [31:0] expected_imm, input [8*32-1:0] name);
        begin
            test_flags(instr, expected, name);
            check({alu_control, alu_a_sel, alu_b_sel}, {4'b0_000, 2'b00, 1'b1}, "  add, rs1, imm");
            check(funct3, mode, "  mode");
            check(imm, expected_imm, "  imm");
        end
    endtask

    task test_branch(input [31:0] instr, input [2:0] condition, input [31:0] expected_imm, input [8*32-1:0] name);
        begin
            test_flags(instr, BRANCH, name);
            check(funct3, condition, "  condition");
            check(imm, expected_imm, "  imm");
        end
    endtask

    task test_jump(input [31:0] instr, input [11:0] expected, input [31:0] expected_imm, input [8*32-1:0] name);
        begin
            test_flags(instr, expected, name);
            check(result_sel, 2'b01, "  result is de_pc + 4");
            check(imm, expected_imm, "  imm");
        end
    endtask

    task test_csr(input [31:0] instr, input [11:0] expected, input [1:0] op, input use_imm, input [8*32-1:0] name);
        begin
            test_flags(instr, expected, name);
            check(result_sel, 2'b10, "  result is csr_rdata");
            check(funct3[1:0], op, "  csr_op");
            check(csr_use_imm, use_imm, "  csr_use_imm");
        end
    endtask

    initial begin
        errors = 0;
        instruction = 0;
        #1;

        // register addresses
        instruction = 32'h01350AB3;
        #1;
        check(rs1_addr, 5'd10, "rs1_addr");
        check(rs2_addr, 5'd19, "rs2_addr");
        check(rd_addr, 5'd21, "rd_addr");

        // R-type
        test_r(32'h003100B3, 4'b0_000, "ADD");
        test_r(32'h403100B3, 4'b1_000, "SUB");
        test_r(32'h003110B3, 4'b0_001, "SLL");
        test_r(32'h003120B3, 4'b0_010, "SLT");
        test_r(32'h003130B3, 4'b0_011, "SLTU");
        test_r(32'h003140B3, 4'b0_100, "XOR");
        test_r(32'h003150B3, 4'b0_101, "SRL");
        test_r(32'h403150B3, 4'b1_101, "SRA");
        test_r(32'h003160B3, 4'b0_110, "OR");
        test_r(32'h003170B3, 4'b0_111, "AND");

        // I-type arithmetic, negative imm has bit 30 set and must not become SUB
        test_i(32'h7FF10093, 4'b0_000, 32'd2047, "ADDI max");
        test_i(32'h80010093, 4'b0_000, -32'd2048, "ADDI min");
        test_i(32'hFFF10093, 4'b0_000, -32'd1, "ADDI -1");
        test_i(32'hFFF12093, 4'b0_010, -32'd1, "SLTI");
        test_i(32'hFFF13093, 4'b0_011, -32'd1, "SLTIU");
        test_i(32'hFFF14093, 4'b0_100, -32'd1, "XORI");
        test_i(32'hFFF16093, 4'b0_110, -32'd1, "ORI");
        test_i(32'hFFF17093, 4'b0_111, -32'd1, "ANDI");
        test_shift(32'h01F11093, 4'b0_001, 5'd31, "SLLI");
        test_shift(32'h01515093, 4'b0_101, 5'd21, "SRLI");
        test_shift(32'h41515093, 4'b1_101, 5'd21, "SRAI");

        // U-type
        test_u(32'h800010B7, 2'b10, 32'h80001000, "LUI");
        test_u(32'h12345097, 2'b01, 32'h12345000, "AUIPC");

        // loads
        test_mem(32'hFFF10083, WRITE | LOAD, 3'b000, -32'd1, "LB");
        test_mem(32'h80011083, WRITE | LOAD, 3'b001, -32'd2048, "LH");
        test_mem(32'h7FC12083, WRITE | LOAD, 3'b010, 32'd2044, "LW");
        test_mem(32'h00514083, WRITE | LOAD, 3'b100, 32'd5, "LBU");
        test_mem(32'h00615083, WRITE | LOAD, 3'b101, 32'd6, "LHU");

        // stores
        test_mem(32'hFE310FA3, STORE, 3'b000, -32'd1, "SB");
        test_mem(32'h80311023, STORE, 3'b001, -32'd2048, "SH");
        test_mem(32'h54312A23, STORE, 3'b010, 32'd1364, "SW");

        // branches
        test_branch(32'h7E310FE3, 3'b000, 32'd4094, "BEQ");
        test_branch(32'h80311063, 3'b001, -32'd4096, "BNE");
        test_branch(32'hFE314FE3, 3'b100, -32'd2, "BLT");
        test_branch(32'h003150E3, 3'b101, 32'd2048, "BGE"); //only bit 11, sits at instruction[7]
        test_branch(32'h54316A63, 3'b110, 32'd1364, "BLTU");
        test_branch(32'h00317463, 3'b111, 32'd8, "BGEU");

        // jumps
        test_jump(32'h7FFFF0EF, WRITE | JUMP, 32'd1048574, "JAL max");
        test_jump(32'h800000EF, WRITE | JUMP, -32'd1048576, "JAL min");
        test_jump(32'h001000EF, WRITE | JUMP, 32'd2048, "JAL bit 11"); //sits at instruction[20]
        test_jump(32'h000540EF, WRITE | JUMP, 32'd344064, "JAL 344064");
        test_jump(32'hFFC100E7, WRITE | JUMP | JALR, -32'd4, "JALR");

        // CSR, RS and RC only write if rs1/uimm isnt 0
        test_csr(32'h300110F3, WRITE | CSR | CSRW, 2'b01, 1'b0, "CSRRW");
        test_csr(32'h300120F3, WRITE | CSR | CSRW, 2'b10, 1'b0, "CSRRS");
        test_csr(32'h300130F3, WRITE | CSR | CSRW, 2'b11, 1'b0, "CSRRC");
        test_csr(32'h300450F3, WRITE | CSR | CSRW, 2'b01, 1'b1, "CSRRWI");
        test_csr(32'h300460F3, WRITE | CSR | CSRW, 2'b10, 1'b1, "CSRRSI");
        test_csr(32'h300470F3, WRITE | CSR | CSRW, 2'b11, 1'b1, "CSRRCI");
        test_csr(32'h300010F3, WRITE | CSR | CSRW, 2'b01, 1'b0, "CSRRW x0");
        test_csr(32'h300020F3, WRITE | CSR, 2'b10, 1'b0, "CSRRS x0");
        test_csr(32'h300030F3, WRITE | CSR, 2'b11, 1'b0, "CSRRC x0");
        test_csr(32'h300050F3, WRITE | CSR | CSRW, 2'b01, 1'b1, "CSRRWI 0");
        test_csr(32'h300060F3, WRITE | CSR, 2'b10, 1'b1, "CSRRSI 0");
        test_csr(32'h300070F3, WRITE | CSR, 2'b11, 1'b1, "CSRRCI 0");

        // system
        test_flags(32'h00000073, ECALL, "ECALL");
        test_flags(32'h00100073, EBREAK, "EBREAK");
        test_flags(32'h30200073, MRET, "MRET");
        test_flags(32'h10500073, NOTHING, "WFI");
        test_flags(32'h0FF0000F, NOTHING, "FENCE");
        test_flags(32'h8330000F, NOTHING, "FENCE.TSO");
        test_flags(32'h0100000F, NOTHING, "PAUSE");

        // illegal, everything else has to be 0
        test_flags(32'h00000000, ILLEGAL, "empty memory");
        test_flags(32'hFFFFFFFF, ILLEGAL, "all ones");
        test_flags(32'h00001067, ILLEGAL, "JALR funct3 001");
        test_flags(32'h00002063, ILLEGAL, "branch funct3 010");
        test_flags(32'h00003063, ILLEGAL, "branch funct3 011");
        test_flags(32'h00003003, ILLEGAL, "load funct3 011");
        test_flags(32'h00006003, ILLEGAL, "load funct3 110");
        test_flags(32'h00007003, ILLEGAL, "load funct3 111");
        test_flags(32'h00003023, ILLEGAL, "store funct3 011");
        test_flags(32'h00004023, ILLEGAL, "store funct3 100");
        test_flags(32'h40001013, ILLEGAL, "SLLI with bit 30");
        test_flags(32'h02001013, ILLEGAL, "SLLI shamt 32");
        test_flags(32'h02005013, ILLEGAL, "SRLI shamt 32");
        test_flags(32'h0000100F, ILLEGAL, "FENCE.I");
        test_flags(32'h00004073, ILLEGAL, "system funct3 100");
        test_flags(32'h00200073, ILLEGAL, "URET");
        test_flags(32'h10200073, ILLEGAL, "SRET");
        test_flags(32'h000000F3, ILLEGAL, "ECALL with rd");

        // R-type, every funct7 and funct3 (funct7 0000001 is MUL/DIV)
        sweep_errors = 0;
        for(i = 0; i < 128; i = i + 1) begin
            for(j = 0; j < 8; j = j + 1) begin
                instruction = {i[6:0], 5'd3, 5'd2, j[2:0], 5'd1, 7'b0110011};
                expected_illegal = 1'b1;
                if(i == 0)
                    expected_illegal = 1'b0;
                if(i == 32 && (j == 0 || j == 5)) //SUB, SRA
                    expected_illegal = 1'b0;
                #1;
                if(expected_illegal && flags !== ILLEGAL)
                    sweep_errors = sweep_errors + 1;
                if(!expected_illegal && flags !== WRITE)
                    sweep_errors = sweep_errors + 1;
            end
        end
        check(sweep_errors, 0, "R-type, all funct7");

        // every opcode, the rest of the instruction is 0
        sweep_errors = 0;
        for(i = 0; i < 128; i = i + 1) begin
            instruction = i;
            case(i[6:0])
                7'b0110111, 7'b0010111, 7'b1101111, 7'b1100111, 7'b1100011, 7'b0000011,
                7'b0100011, 7'b0010011, 7'b0110011, 7'b0001111, 7'b1110011: expected_illegal = 1'b0;
                default: expected_illegal = 1'b1;
            endcase
            #1;
            if(illegal !== expected_illegal)
                sweep_errors = sweep_errors + 1;
            if(expected_illegal && flags !== ILLEGAL)
                sweep_errors = sweep_errors + 1;
        end
        check(sweep_errors, 0, "all opcodes");

        if(errors == 0) begin
            $display("ALL PASSED");
        end else begin
            $display("%0d FAILED", errors);
        end
        $finish;
    end

endmodule