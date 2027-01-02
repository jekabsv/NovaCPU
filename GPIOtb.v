//GPIO testbench

`timescale 1ns / 1ps
`include "GPIO.v"

module GPIO_tb;

    reg clk;
    reg rst;

    reg read_enable;
    reg write_enable;

    reg [15:0] addr;

    reg [31:0] data_in;
    wire [31:0] data_out;

    reg [31:0] gpio_in;
    wire [31:0] gpio_out;

    integer errors;

    GPIO gpio(
        .clk(clk),
        .rst(rst),
        .read_enable(read_enable),
        .write_enable(write_enable),
        .addr(addr),
        .data_in(data_in),
        .data_out(data_out),
        .gpio_in(gpio_in),
        .gpio_out(gpio_out)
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

    initial begin
        clk = 0;
        rst = 1;
        errors = 0;
        read_enable = 0;
        write_enable = 0;
        addr = 0;
        data_in = 0;
        gpio_in = 0;
        @(negedge clk);

        // reset
        check(gpio_out, 32'h00000000, "reset outputs off");
        rst = 0;

        // OUT
        store(16'h0004, 32'hA5A50F0F);
        check(gpio_out, 32'hA5A50F0F, "SW OUT");
        load(16'h0004, 32'hA5A50F0F, "LW OUT");

        // SET, CLEAR, TOGGLE only change bits that are 1
        store(16'h0008, 32'h000000FF);
        check(gpio_out, 32'hA5A50FFF, "SET");
        store(16'h000C, 32'hA0000001);
        check(gpio_out, 32'h05A50FFE, "CLEAR");
        store(16'h0010, 32'hFF00000F);
        check(gpio_out, 32'hFAA50FF1, "TOGGLE");
        load(16'h0008, 32'h00000000, "SET reads 0");
        load(16'h000C, 32'h00000000, "CLEAR reads 0");
        load(16'h0010, 32'h00000000, "TOGGLE reads 0");

        // nothing should be written
        store(16'h0000, 32'h12345678);
        check(gpio_out, 32'hFAA50FF1, "IN write ignored");
        store(16'h0014, 32'h12345678);
        check(gpio_out, 32'hFAA50FF1, "other write ignored");
        addr = 16'h0004;
        data_in = 32'h00000000;
        @(negedge clk);
        check(gpio_out, 32'hFAA50FF1, "no write, write_enable = 0");

        // IN, pins arrive 2 clocks later
        gpio_in = 32'hDEADBEEF;
        load(16'h0000, 32'h00000000, "IN old after 1 clock");
        load(16'h0000, 32'h00000000, "IN old after 2 clocks");
        load(16'h0000, 32'hDEADBEEF, "IN new value");

        // data_out only changes with read_enable = 1
        addr = 16'h0004;
        @(negedge clk);
        check(data_out, 32'hDEADBEEF, "hold, read_enable = 0");
        load(16'h0014, 32'h00000000, "other address reads 0");

        // reset while outputs are on
        rst = 1;
        #1;
        check(gpio_out, 32'h00000000, "reset clears outputs");

        if(errors == 0) begin
            $display("ALL PASSED");
        end else begin
            $display("%0d FAILED", errors);
        end
        $finish;
    end

endmodule