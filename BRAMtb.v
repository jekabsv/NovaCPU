//BRAM testbench

`timescale 1ns / 1ps
`include "BRAM.v"

module BRAM_tb;

    reg clk;

    reg fetch_enable;
    reg [15:0] fetch_addr;
    wire [31:0] instruction_out;

    reg read_enable;
    reg write_enable;

    reg [15:0] data_addr;
    reg [2:0] mode; //000 - B, 001 - H, 010 - W, 100 - BU, 101 - HU

    reg [31:0] data_in;
    wire [31:0] data_out;

    wire misaligned;

    integer errors;

    BRAM bram(
        .clk(clk),
        .fetch_enable(fetch_enable),
        .fetch_addr(fetch_addr),
        .instruction_out(instruction_out),
        .read_enable(read_enable),
        .write_enable(write_enable),
        .data_addr(data_addr),
        .mode(mode),
        .data_in(data_in),
        .data_out(data_out),
        .misaligned(misaligned)
    );

    always #5 clk = ~clk;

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

    task store(input [2:0] m, input [15:0] addr, input [31:0] data);
        begin
            write_enable = 1;
            mode = m;
            data_addr = addr;
            data_in = data;
            @(negedge clk);
            write_enable = 0;
        end
    endtask

    task load(input [2:0] m, input [15:0] addr, input [31:0] expected, input [8*32-1:0] name);
        begin
            read_enable = 1;
            mode = m;
            data_addr = addr;
            @(negedge clk);
            read_enable = 0;
            check(data_out, expected, name);
        end
    endtask

    task fetch(input [15:0] addr, input [31:0] expected, input [8*32-1:0] name);
        begin
            fetch_enable = 1;
            fetch_addr = addr;
            @(negedge clk);
            fetch_enable = 0;
            check(instruction_out, expected, name);
        end
    endtask

    task align(input [2:0] m, input [15:0] addr, input expected, input [8*32-1:0] name);
        begin
            mode = m;
            data_addr = addr;
            #1;
            check(misaligned, expected, name);
        end
    endtask

    initial begin
        clk = 0;
        errors = 0;
        fetch_enable = 0;
        fetch_addr = 0;
        read_enable = 0;
        write_enable = 0;
        data_addr = 0;
        mode = 0;
        data_in = 0;
        @(negedge clk);

        // SW
        store(3'b010, 16'h0100, 32'h11111111);
        store(3'b010, 16'h0104, 32'h22222222);
        store(3'b010, 16'hFFFC, 32'h33333333);
        load(3'b010, 16'h0100, 32'h11111111, "SW 0x0100");
        load(3'b010, 16'h0104, 32'h22222222, "SW 0x0104");
        load(3'b010, 16'hFFFC, 32'h33333333, "SW last word");

        // write_enable = 0
        mode = 3'b010;
        data_addr = 16'h0100;
        data_in = 32'hDEADBEEF;
        @(negedge clk);
        @(negedge clk);
        load(3'b010, 16'h0100, 32'h11111111, "no write when disabled");

        // SB, every byte of the word
        store(3'b010, 16'h0200, 32'h00000000);
        store(3'b000, 16'h0200, 32'hFFFFFF81);
        load(3'b010, 16'h0200, 32'h00000081, "SB byte 0");
        store(3'b000, 16'h0201, 32'hFFFFFF22);
        load(3'b010, 16'h0200, 32'h00002281, "SB byte 1");
        store(3'b000, 16'h0202, 32'hFFFFFF93);
        load(3'b010, 16'h0200, 32'h00932281, "SB byte 2");
        store(3'b000, 16'h0203, 32'hFFFFFF44);
        load(3'b010, 16'h0200, 32'h44932281, "SB byte 3");

        // SH, both halves of the word
        store(3'b010, 16'h0300, 32'h00000000);
        store(3'b001, 16'h0300, 32'hFFFF8010);
        load(3'b010, 16'h0300, 32'h00008010, "SH low half");
        store(3'b001, 16'h0302, 32'hFFFF9234);
        load(3'b010, 16'h0300, 32'h92348010, "SH high half");

        // LB - SignExtend(Mem8), LBU - ZeroExtend(Mem8)
        load(3'b000, 16'h0200, 32'hFFFFFF81, "LB byte 0");
        load(3'b000, 16'h0201, 32'h00000022, "LB byte 1");
        load(3'b000, 16'h0202, 32'hFFFFFF93, "LB byte 2");
        load(3'b000, 16'h0203, 32'h00000044, "LB byte 3");
        load(3'b100, 16'h0200, 32'h00000081, "LBU byte 0");
        load(3'b100, 16'h0202, 32'h00000093, "LBU byte 2");

        // LH - SignExtend(Mem16), LHU - ZeroExtend(Mem16)
        load(3'b001, 16'h0300, 32'hFFFF8010, "LH low half");
        load(3'b001, 16'h0302, 32'hFFFF9234, "LH high half");
        load(3'b001, 16'h0202, 32'h00004493, "LH positive");
        load(3'b101, 16'h0300, 32'h00008010, "LHU low half");
        load(3'b101, 16'h0302, 32'h00009234, "LHU high half");

        // unused mode
        load(3'b011, 16'h0300, 32'h00000000, "unused mode gives 0");

        // read_enable = 0, data_out should not change
        load(3'b100, 16'h0202, 32'h00000093, "LBU before hold");
        mode = 3'b010;
        data_addr = 16'h0100;
        @(negedge clk);
        check(data_out, 32'h00000093, "data_out holds");

        // fetch and stall
        fetch(16'h0100, 32'h11111111, "fetch 0x0100");
        fetch(16'h0104, 32'h22222222, "fetch 0x0104");
        fetch_addr = 16'h0100;
        @(negedge clk);
        check(instruction_out, 32'h22222222, "instruction_out holds");

        // fetch and load in the same cycle
        fetch_enable = 1;
        fetch_addr = 16'h0100;
        load(3'b010, 16'h0104, 32'h22222222, "load during fetch");
        fetch_enable = 0;
        check(instruction_out, 32'h11111111, "fetch during load");

        // misaligned flag
        align(3'b000, 16'h0103, 1'b0, "B any address");
        align(3'b001, 16'h0102, 1'b0, "H aligned");
        align(3'b001, 16'h0101, 1'b1, "H misaligned");
        align(3'b101, 16'h0103, 1'b1, "HU misaligned");
        align(3'b010, 16'h0104, 1'b0, "W aligned");
        align(3'b010, 16'h0101, 1'b1, "W misaligned +1");
        align(3'b010, 16'h0102, 1'b1, "W misaligned +2");
        @(negedge clk);

        // misaligned stores should not write
        store(3'b010, 16'h0102, 32'hDEADBEEF);
        store(3'b001, 16'h0101, 32'hDEADBEEF);
        load(3'b010, 16'h0100, 32'h11111111, "misaligned store blocked");
        load(3'b010, 16'h0104, 32'h22222222, "next word untouched");

        if(errors == 0) begin
            $display("ALL PASSED");
        end else begin
            $display("%0d FAILED", errors);
        end
        $finish;
    end

endmodule