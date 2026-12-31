//CPU testbench
//step 1: fetch, decoder, ALU and writeback

`timescale 1ns / 1ps
`include "BRAM.v"
`include "CPU.v"

module CPU_tb;

    reg clk;
    reg rst;

    wire fetch_enable;
    wire [31:0] fetch_addr;
    wire [31:0] instruction;

    integer errors;
    integer i;

    integer count;
    reg [4:0] test_rd [63:0];
    reg [31:0] test_expected [63:0];
    reg [8*32-1:0] test_name [63:0];

    CPU cpu(
        .clk(clk),
        .rst(rst),
        .fetch_enable(fetch_enable),
        .fetch_addr(fetch_addr),
        .instruction(instruction)
    );

    BRAM bram(
        .clk(clk),
        .fetch_enable(fetch_enable),
        .fetch_addr(fetch_addr[15:0]),
        .instruction_out(instruction),
        .read_enable(1'b0), //no load/store yet
        .write_enable(1'b0),
        .data_addr(16'b0),
        .mode(3'b000),
        .data_in(32'b0),
        .data_out(),
        .misaligned()
    );

    always #5 clk = ~clk;

    localparam NOP = 32'h00000013;

    task check(input [31:0] got, input [31:0] expected, input [8*32-1:0] name);
        begin
            if(got !== expected) begin
                $display("FAIL %0s: got %h, expected %h", name, got, expected);
                errors = errors + 1;
            end else begin
                $display("ok   %0s", name);
            end
        end
    endtask

    task add(input [31:0] instr, input [4:0] rd, input [31:0] expected, input [8*32-1:0] name); //puts the instruction at the next address
        begin
            bram.Mem[count] = instr;
            test_rd[count] = rd;
            test_expected[count] = expected;
            test_name[count] = name;
            count = count + 1;
        end
    endtask
    
    task check_program;
        begin
            for(i = 0; i < count; i = i + 1) begin
                check(cpu.registry.registers[test_rd[i]], test_expected[i], test_name[i]);
            end
        end
    endtask

    initial begin
        clk = 0;
        rst = 1;
        errors = 0;
        count = 0;

        for(i = 0; i < 16384; i = i + 1) begin
            bram.Mem[i] = NOP;
        end

        // x1 = 5 and x2 = -3 are used by everything else
        // every instruction writes its own register, so all of them can be checked at the end
        add(32'h00500093, 1, 32'h00000005, "addi x1, x0, 5");
        add(32'hFFD00113, 2, 32'hFFFFFFFD, "addi x2, x0, -3");
        add(NOP, 0, 32'h00000000, "nop"); //x2 isnt written yet, no forwarding

        // I-type
        add(32'h7FF08193, 3, 32'h00000804, "addi x3, x1, 2047");
        add(32'h00512213, 4, 32'h00000001, "slti x4, x2, 5");
        add(32'h00513293, 5, 32'h00000000, "sltiu x5, x2, 5");
        add(32'hFFF0C313, 6, 32'hFFFFFFFA, "xori x6, x1, -1");
        add(32'h7000E393, 7, 32'h00000705, "ori x7, x1, 0x700");
        add(32'h0FF17413, 8, 32'h000000FD, "andi x8, x2, 0xFF");
        add(32'h00409493, 9, 32'h00000050, "slli x9, x1, 4");
        add(32'h01C15513, 10, 32'h0000000F, "srli x10, x2, 28");
        add(32'h40115593, 11, 32'hFFFFFFFE, "srai x11, x2, 1");

        // R-type
        add(32'h00208633, 12, 32'h00000002, "add x12, x1, x2");
        add(32'h402086B3, 13, 32'h00000008, "sub x13, x1, x2");
        add(32'h00109733, 14, 32'h000000A0, "sll x14, x1, x1");
        add(32'h001127B3, 15, 32'h00000001, "slt x15, x2, x1");
        add(32'h00113833, 16, 32'h00000000, "sltu x16, x2, x1");
        add(32'h0020C8B3, 17, 32'hFFFFFFF8, "xor x17, x1, x2");
        add(32'h00115933, 18, 32'h07FFFFFF, "srl x18, x2, x1");
        add(32'h401159B3, 19, 32'hFFFFFFFF, "sra x19, x2, x1");
        add(32'h0020EA33, 20, 32'hFFFFFFFD, "or x20, x1, x2");
        add(32'h0020FAB3, 21, 32'h00000005, "and x21, x1, x2");

        // U-type, PC is count * 4
        add(32'h12345B37, 22, 32'h12345000, "lui x22, 0x12345");
        add(32'hFFFFFBB7, 23, 32'hFFFFF000, "lui x23, 0xFFFFF");
        add(32'h00001C17, 24, 32'h00001060, "auipc x24, 1"); //at 0x60
        add(32'h00000C97, 25, 32'h00000064, "auipc x25, 0"); //at 0x64

        // jumps to the next instruction, only checks PC + 4 -> rd
        add(32'h00400D6F, 26, 32'h0000006C, "jal x26, 4"); //at 0x68
        add(32'h07000DE7, 27, 32'h00000070, "jalr x27, 0x70(x0)"); //at 0x6C

        // x0 has to stay 0, also for the next instruction
        add(32'h00700013, 0, 32'h00000000, "addi x0, x0, 7");
        add(32'h00100E33, 28, 32'h00000005, "add x28, x0, x1");

        // same rd twice, last one wins
        add(32'h00100F13, 30, 32'h00000002, "addi x30 twice");
        add(32'h00200F13, 30, 32'h00000002, "addi x30, x0, 2");

        add(32'h0FF0000F, 0, 32'h00000000, "fence");
        add(32'hFFF00F93, 31, 32'hFFFFFFFF, "addi x31, x0, -1");
        add(32'h02108EB3, 29, 32'h00000000, "mul x29 is illegal, no write");

        // reset
        @(negedge clk);
        @(negedge clk);
        check(fetch_enable, 1'b1, "fetch always enabled");
        check(fetch_addr, 32'h00000000, "reset PC");
        check(cpu.registry.registers[1], 32'h00000000, "nothing runs during reset");
        rst = 0;

        // first instruction goes through the 3 stages
        @(negedge clk);
        check(fetch_addr, 32'h00000004, "PC after 1 clock");
        check(instruction, 32'h00500093, "first instruction in de");
        check(cpu.registry.registers[1], 32'h00000000, "x1 after 1 clock");
        @(negedge clk);
        check(fetch_addr, 32'h00000008, "PC after 2 clocks");
        check(cpu.registry.registers[1], 32'h00000000, "x1 after 2 clocks"); //written too early if de_valid is ignored
        @(negedge clk);
        check(fetch_addr, 32'h0000000C, "PC after 3 clocks");
        check(cpu.registry.registers[1], 32'h00000005, "x1 after 3 clocks");

        // the rest of the program
        repeat(60) @(negedge clk);
        check_program;

        // reset while running
        rst = 1;
        #1;
        check(fetch_addr, 32'h00000000, "PC after second reset");
        check(cpu.registry.registers[1], 32'h00000000, "x1 after second reset");
        @(negedge clk);
        rst = 0;
        repeat(60) @(negedge clk);
        check(cpu.registry.registers[13], 32'h00000008, "sub after second reset");
        check(cpu.registry.registers[24], 32'h00001060, "auipc after second reset");

        if(errors == 0) begin
            $display("ALL PASSED");
        end else begin
            $display("%0d FAILED", errors);
        end
        $finish;
    end

endmodule