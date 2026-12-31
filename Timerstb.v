//Timers testbench

`timescale 1ns / 1ps
`include "Timers.v"

module Timers_tb;

    reg clk;
    reg rst;

    reg read_enable;
    reg write_enable;

    reg [15:0] addr;

    reg [31:0] data_in;
    wire [31:0] data_out;

    wire [63:0] mtime;
    wire timer_irq;

    integer errors;

    Timers timers(
        .clk(clk),
        .rst(rst),
        .read_enable(read_enable),
        .write_enable(write_enable),
        .addr(addr),
        .data_in(data_in),
        .data_out(data_out),
        .mtime(mtime),
        .timer_irq(timer_irq)
    );

    always #5 clk = ~clk;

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

    task store(input [15:0] a, input [31:0] data);
        begin
            write_enable = 1;
            addr = a;
            data_in = data;
            @(negedge clk);
            write_enable = 0;
        end
    endtask

    task load(input [15:0] a, input [31:0] expected, input [8*32-1:0] name);
        begin
            read_enable = 1;
            addr = a;
            @(negedge clk);
            read_enable = 0;
            check(data_out, expected, name);
        end
    endtask

    task set_mtime(input [63:0] value); //sets the register directly, software cant do this
        begin
            timers.mtime = value;
            #1;
        end
    endtask

    initial begin
        clk = 0;
        rst = 1;
        errors = 0;
        read_enable = 0;
        write_enable = 0;
        addr = 0;
        data_in = 0;
        @(negedge clk);

        // reset
        check(mtime, 64'd0, "reset mtime");
        check(timer_irq, 1'b0, "reset no irq");
        load(16'h4000, 32'hFFFFFFFF, "reset mtimecmp");
        load(16'h4004, 32'hFFFFFFFF, "reset mtimecmph");
        rst = 0;

        // mtime goes up every clock
        @(negedge clk);
        check(mtime, 64'd1, "mtime 1");
        repeat(4) @(negedge clk);
        check(mtime, 64'd5, "mtime 5");

        // mtimecmp, both halves
        store(16'h4000, 32'h12345678);
        load(16'h4000, 32'h12345678, "SW mtimecmp");
        load(16'h4004, 32'hFFFFFFFF, "mtimecmph not changed");
        store(16'h4004, 32'hCAFEBABE);
        load(16'h4004, 32'hCAFEBABE, "SW mtimecmph");
        load(16'h4000, 32'h12345678, "mtimecmp not changed");

        // write_enable = 0, nothing should be written
        addr = 16'h4000;
        data_in = 32'h00000000;
        @(negedge clk);
        load(16'h4000, 32'h12345678, "no write, write_enable = 0");

        // load mtime
        set_mtime(64'h1122334455667788);
        load(16'hBFF8, 32'h55667788, "LW mtime");
        load(16'hBFFC, 32'h11223344, "LW mtimeh");

        // data_out only changes on a clock edge with read_enable = 1
        load(16'h4000, 32'h12345678, "LW before hold");
        addr = 16'h4004;
        @(negedge clk);
        check(data_out, 32'h12345678, "hold, read_enable = 0");
        read_enable = 1;
        #1;
        check(data_out, 32'h12345678, "hold until clock edge");
        @(negedge clk);
        check(data_out, 32'hCAFEBABE, "new data after clock edge");
        read_enable = 0;

        // mtime is read only
        set_mtime(64'h0000000100000010);
        store(16'hBFF8, 32'hFFFFFFFF);
        check(mtime, 64'h0000000100000011, "mtime write ignored");
        store(16'hBFFC, 32'hFFFFFFFF);
        check(mtime, 64'h0000000100000012, "mtimeh write ignored");

        // other addresses
        store(16'h0000, 32'h00000000);
        load(16'h4000, 32'h12345678, "other write ignored");
        load(16'h0000, 32'h00000000, "other address reads 0");

        // carry into the high half
        set_mtime(64'h00000000FFFFFFFF);
        @(negedge clk);
        check(mtime, 64'h0000000100000000, "mtime carry");

        // interrupt fires when mtime = mtimecmp
        store(16'h4000, 32'd100);
        store(16'h4004, 32'd0);
        set_mtime(64'd98);
        check(timer_irq, 1'b0, "no irq at 98");
        @(negedge clk);
        check(timer_irq, 1'b0, "no irq at 99");
        @(negedge clk);
        check(timer_irq, 1'b1, "irq at 100");
        repeat(5) @(negedge clk);
        check(timer_irq, 1'b1, "irq stays on");

        // later mtimecmp clears it
        store(16'h4000, 32'd200);
        check(timer_irq, 1'b0, "new mtimecmp clears irq");
        set_mtime(64'd199);
        @(negedge clk);
        check(timer_irq, 1'b1, "irq again at 200");

        // compare uses all 64 bits
        store(16'h4000, 32'h00000000);
        store(16'h4004, 32'h00000002);
        set_mtime(64'h00000001FFFFFFF0);
        check(timer_irq, 1'b0, "no irq, high half smaller");
        store(16'h4000, 32'hFFFFFFFF);
        set_mtime(64'h0000000300000000);
        check(timer_irq, 1'b1, "irq, high half bigger");

        // reset during an interrupt
        rst = 1;
        #1;
        check(mtime, 64'd0, "reset clears mtime");
        check(timer_irq, 1'b0, "reset clears irq");

        if(errors == 0) begin
            $display("ALL PASSED");
        end else begin
            $display("%0d FAILED", errors);
        end
        $finish;
    end

endmodule