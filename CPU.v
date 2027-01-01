//NovaCPU core
//3 stage pipeline: Fetch, Decode/Execute (de), Mem/Writeback (mw)
//All traps are detected in de, the instruction in mw always finishes


`include "ALU.v"
`include "Registry.v"
`include "Decoder.v"
`include "CSR.v"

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
    input wire [31:0] load_data, //arrives 1 cycle later, when the load is in mw
    input wire misaligned,
    input wire access_fault, //nothing at this address

    input wire [63:0] mtime,
    input wire timer_irq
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

    wire csr_enable;
    wire csr_write;
    wire csr_use_imm;
    reg [31:0] csr_wdata;
    wire [31:0] csr_rdata;
    wire csr_illegal;

    wire ecall;
    wire ebreak;
    wire mret;
    wire illegal;

    wire [31:0] mtvec;
    wire [31:0] mepc;
    wire irq_pending;

    reg trap;
    reg [31:0] trap_cause;
    reg [31:0] trap_value;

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
    wire fetch_fault = (de_pc[31:16] != 16'b0); //PC outside of BRAM

    wire run = de_valid & ~irq_pending & ~fetch_fault;
    wire trap_enter = de_valid & trap;

    wire csr_enable_run = csr_enable & run;
    wire mret_run = mret & run;
    wire taken = run & (jump | (branch & branch_condition));

    assign fetch_enable = 1'b1;
    assign fetch_addr = pc;

    assign load_request = load & run;
    assign store_request = store & run;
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
        .csr_enable(csr_enable),
        .csr_write(csr_write),
        .csr_use_imm(csr_use_imm),
        .ecall(ecall),
        .ebreak(ebreak),
        .mret(mret),
        .illegal(illegal)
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

    CSR csr(
        .clk(clk),
        .rst(rst),
        .csr_enable(csr_enable_run),
        .csr_write(csr_write),
        .csr_op(funct3[1:0]),
        .csr_addr(instruction[31:20]),
        .csr_wdata(csr_wdata),
        .csr_rdata(csr_rdata),
        .csr_illegal(csr_illegal),
        .trap_enter(trap_enter),
        .trap_cause(trap_cause),
        .trap_pc(de_pc),
        .trap_value(trap_value),
        .mret(mret_run),
        .mtvec_out(mtvec),
        .mepc_out(mepc),
        .irq_pending(irq_pending),
        .timer_irq(timer_irq),
        .mtime(mtime),
        .instr_retired(de_valid & ~trap_enter)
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

    always @(*) begin 
        if(csr_use_imm) begin
            csr_wdata = {27'b0, rs1_addr}; //ZeroExtend(uimm)
        end else begin
            csr_wdata = rs1_value;
        end
    end

    always @(*) begin //result
        if(result_sel == 2'b01) begin
            de_result = de_pc + 32'd4;
        end else if(result_sel == 2'b10) begin
            de_result = csr_rdata;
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

    always @(*) begin
        trap = 1'b1;
        trap_cause = 32'd0;
        trap_value = 32'b0;

        if(irq_pending) begin //timer interrupt
            trap_cause = 32'h80000007;
        end else if(fetch_fault) begin
            trap_cause = 32'd1;
            trap_value = de_pc;
        end else if(illegal || csr_illegal) begin
            trap_cause = 32'd2;
            trap_value = instruction;
        end else if(taken && target[1]) begin //misaligned jump
            trap_cause = 32'd0;
            trap_value = target;
        end else if(ebreak) begin
            trap_cause = 32'd3;
            trap_value = de_pc;
        end else if(ecall) begin
            trap_cause = 32'd11;
        end else if(load && misaligned) begin
            trap_cause = 32'd4;
            trap_value = addr;
        end else if(store && misaligned) begin
            trap_cause = 32'd6;
            trap_value = addr;
        end else if(load && access_fault) begin
            trap_cause = 32'd5;
            trap_value = addr;
        end else if(store && access_fault) begin
            trap_cause = 32'd7;
            trap_value = addr;
        end else begin
            trap = 1'b0;
        end
    end


    always @(posedge clk or posedge rst) begin //Fetch
        if(rst) begin
            pc <= 32'b0;
        end else if(trap_enter) begin
            pc <= mtvec;
        end else if(mret_run) begin
            pc <= mepc;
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
            de_valid <= ~(trap_enter | mret_run | taken); //PC jumped, the fetched instruction is wrong
        end
    end

    always @(posedge clk or posedge rst) begin //Decode/Execute -> Mem/Writeback
        if(rst) begin
            mw_reg_write <= 1'b0;
            mw_load <= 1'b0;
            mw_rd <= 5'b0;
            mw_result <= 32'b0;
        end else begin
            mw_reg_write <= reg_write & de_valid & ~trap_enter;
            mw_load <= load;
            mw_rd <= rd_addr;
            mw_result <= de_result;
        end
    end

endmodule