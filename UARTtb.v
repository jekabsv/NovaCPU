//UART testbench
//FIFO, send, receive, registers, interrupt

`timescale 1ns / 1ps
`include "UART.v"

module UART_tb;

    localparam CLKS = 16;
    localparam BIT = 160;

    localparam TXDATA = 16'h0000;
    localparam RXDATA = 16'h0004;
    localparam STATUS = 16'h0008;
    localparam CTRL = 16'h000C;

    reg clk;
    reg rst;

    reg read_enable;
    reg write_enable;

    reg [15:0] addr;

    reg [31:0] data_in;
    wire [31:0] data_out;

    reg rx_pin;
    reg loopback;
    reg rx;
    wire tx;

    wire uart_irq;

    reg fifo_push;
    reg fifo_pop;
    reg [7:0] fifo_in;
    wire [7:0] fifo_out;
    wire fifo_empty;
    wire fifo_full;

    integer errors;
    integer i;
    integer j;

    UART #(
        .CLKS_PER_BIT(CLKS)
    ) uart(
        .clk(clk),
        .rst(rst),
        .read_enable(read_enable),
        .write_enable(write_enable),
        .addr(addr),
        .data_in(data_in),
        .data_out(data_out),
        .rx(rx),
        .tx(tx),
        .uart_irq(uart_irq)
    );

    FIFO fifo(
        .clk(clk),
        .rst(rst),
        .push(fifo_push),
        .data_in(fifo_in),
        .pop(fifo_pop),
        .data_out(fifo_out),
        .empty(fifo_empty),
        .full(fifo_full)
    );

    always #5 clk = ~clk;

    always @(*) begin
        if(loopback) begin
            rx = tx;
        end else begin
            rx = rx_pin;
        end
    end

    reg [7:0] sent [0:63];
    integer sent_count;
    integer tx_errors;
    reg [9:0] frame;
    integer tx_i;
    integer tx_j;

    always @(negedge tx) begin
        if(!rst) begin
            for(tx_i = 0; tx_i < 10; tx_i = tx_i + 1) begin
                for(tx_j = 0; tx_j < CLKS; tx_j = tx_j + 1) begin
                    @(negedge clk);
                    if(tx_j == 0) begin
                        frame[tx_i] = tx;
                    end else if(tx !== frame[tx_i]) begin
                        tx_errors = tx_errors + 1;
                    end
                end
            end

            if(frame[0] !== 1'b0 || frame[9] !== 1'b1) begin
                tx_errors = tx_errors + 1;
            end
            sent[sent_count] = frame[8:1];
            sent_count = sent_count + 1;
        end
    end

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

    task send(input [7:0] data, input stop, input integer bit_time); //another device sends a byte to rx
        begin
            rx_pin = 0;
            #(bit_time);
            for(j = 0; j < 8; j = j + 1) begin
                rx_pin = data[j];
                #(bit_time);
            end
            rx_pin = stop;
            #(bit_time);
            rx_pin = 1;
            @(negedge clk);
        end
    endtask

    task wait_bits(input integer count);
        begin
            repeat(count * CLKS) @(negedge clk);
        end
    endtask

    task fifo_step(input push, input pop, input [7:0] data);
        begin
            fifo_push = push;
            fifo_pop = pop;
            fifo_in = data;
            @(negedge clk);
            fifo_push = 0;
            fifo_pop = 0;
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
        rx_pin = 1;
        loopback = 0;
        fifo_push = 0;
        fifo_pop = 0;
        fifo_in = 0;
        sent_count = 0;
        tx_errors = 0;
        @(negedge clk);
        @(negedge clk);
        rst = 0;

        // FIFO
        check({fifo_full, fifo_empty}, 2'b01, "FIFO empty after reset");
        fifo_step(0, 1, 8'h00);
        check({fifo_full, fifo_empty}, 2'b01, "pop when empty ignored");
        fifo_step(1, 1, 8'h50);
        check({fifo_empty, fifo_out}, 9'h050, "push + pop when empty");
        for(i = 1; i < 15; i = i + 1) begin
            fifo_step(1, 0, 8'h50 + i);
        end
        check(fifo_full, 1'b0, "15 bytes, not full");
        fifo_step(1, 0, 8'h5F);
        check(fifo_full, 1'b1, "16 bytes, full");
        fifo_step(1, 0, 8'hEE);
        check({fifo_full, fifo_out}, 9'h150, "push when full ignored");
        for(i = 0; i < 6; i = i + 1) begin
            check(fifo_out, 8'h50 + i, "FIFO order");
            fifo_step(0, 1, 8'h00);
        end
        for(i = 0; i < 20; i = i + 1) begin
            fifo_step(1, 1, 8'h60 + i);
        end
        check({fifo_full, fifo_empty}, 2'b00, "push + pop together");
        for(i = 0; i < 10; i = i + 1) begin
            check({fifo_empty, fifo_out}, 8'h6A + i, "FIFO order after push + pop");
            fifo_step(0, 1, 8'h00);
        end
        check({fifo_full, fifo_empty}, 2'b01, "FIFO empty again");

        // reset
        check(tx, 1'b1, "tx is 1 when idle");
        check(uart_irq, 1'b0, "reset no irq");
        load(STATUS, 32'h00000000, "reset STATUS");
        load(CTRL, 32'h00000000, "reset CTRL");
        load(RXDATA, 32'h00000000, "RXDATA when empty");

        // send
        store(TXDATA, 32'hFFFFFF35);
        wait_bits(12);
        check(sent_count, 32'd1, "one byte sent");
        check(sent[0], 8'h35, "sent byte");
        check(tx, 1'b1, "tx back to 1");

        sent_count = 0;
        for(i = 0; i < 16; i = i + 1) begin
            store(TXDATA, 8'hA0 + 7 * i);
        end
        load(STATUS, 32'h00000000, "TX not full");
        store(TXDATA, 8'hA0 + 7 * 16);
        load(STATUS, 32'h00000002, "TX full");
        store(TXDATA, 32'h000000EE);
        wait_bits(180);
        check(sent_count, 32'd17, "17 bytes sent");
        for(i = 0; i < 17; i = i + 1) begin
            check(sent[i], (8'hA0 + 7 * i) & 8'hFF, "sent in order");
        end
        load(STATUS, 32'h00000000, "TX not full again");
        check(tx_errors, 32'd0, "tx bit lengths, start and stop");

        // receive
        send(8'h35, 1, BIT);
        load(STATUS, 32'h00000001, "RX has data");
        check(uart_irq, 1'b0, "no irq, not enabled");
        load(RXDATA, 32'h00000035, "received byte");
        load(STATUS, 32'h00000000, "read removes the byte");
        load(RXDATA, 32'h00000000, "RXDATA empty again");

        // sender is a bit slower / faster
        send(8'h00, 1, 165);
        send(8'hFF, 1, 165);
        send(8'h81, 1, 165);
        load(RXDATA, 32'h00000000, "slow sender 00");
        load(RXDATA, 32'h000000FF, "slow sender FF");
        load(RXDATA, 32'h00000081, "slow sender 81");
        send(8'h00, 1, 155);
        send(8'hFF, 1, 155);
        send(8'h81, 1, 155);
        wait_bits(1);
        load(RXDATA, 32'h00000000, "fast sender 00");
        load(RXDATA, 32'h000000FF, "fast sender FF");
        load(RXDATA, 32'h00000081, "fast sender 81");
        load(STATUS, 32'h00000000, "nothing left");

        // wrong stop bit
        rx_pin = 0;
        #40;
        rx_pin = 1;
        wait_bits(12);
        load(STATUS, 32'h00000000, "short 0 on rx ignored");
        send(8'h12, 0, BIT);
        wait_bits(12);
        load(STATUS, 32'h00000000, "wrong stop bit, byte dropped");
        send(8'h34, 1, BIT);
        load(RXDATA, 32'h00000034, "next byte is fine");

        send(8'h77, 1, BIT);
        addr = RXDATA;
        @(negedge clk);
        load(CTRL, 32'h00000000, "other read");
        store(RXDATA, 32'h00000000);
        load(STATUS, 32'h00000001, "byte is still there");
        load(16'h0010, 32'h00000000, "other address reads 0");
        load(16'h4004, 32'h00000000, "0x4004 is not RXDATA");
        load(RXDATA, 32'h00000077, "byte not lost");
        addr = STATUS;
        @(negedge clk);
        check(data_out, 32'h00000077, "hold, read_enable = 0");

        // overflow
        for(i = 0; i < 16; i = i + 1) begin
            send(8'h10 + i, 1, BIT);
        end
        load(STATUS, 32'h00000001, "16 bytes, no overflow");
        send(8'hEE, 1, BIT);
        load(STATUS, 32'h00000005, "17 bytes, overflow");
        load(STATUS, 32'h00000005, "overflow stays");
        store(STATUS, 32'h00000000);
        load(STATUS, 32'h00000005, "writing 0 doesnt clear it");
        store(STATUS, 32'h00000004);
        load(STATUS, 32'h00000001, "writing bit 2 clears it");
        for(i = 0; i < 16; i = i + 1) begin
            load(RXDATA, 8'h10 + i, "old bytes kept");
        end
        load(STATUS, 32'h00000000, "RX empty");

        // interrupt
        store(CTRL, 32'hFFFFFFFF);
        load(CTRL, 32'h00000001, "CTRL only bit 0");
        check(uart_irq, 1'b0, "no irq when empty");
        send(8'h41, 1, BIT);
        send(8'h42, 1, BIT);
        check(uart_irq, 1'b1, "irq");
        load(RXDATA, 32'h00000041, "first byte");
        check(uart_irq, 1'b1, "irq stays, one byte left");
        store(CTRL, 32'h00000000);
        check(uart_irq, 1'b0, "irq disabled");
        store(CTRL, 32'h00000001);
        check(uart_irq, 1'b1, "irq enabled again");
        load(RXDATA, 32'h00000042, "second byte");
        check(uart_irq, 1'b0, "irq off when empty");

        // send and receive at the same time
        loopback = 1;
        for(i = 0; i < 10; i = i + 1) begin
            store(TXDATA, 8'h05 + 23 * i);
        end
        wait_bits(110);
        for(i = 0; i < 10; i = i + 1) begin
            load(RXDATA, 8'h05 + 23 * i, "tx to rx");
        end
        loopback = 0;

        // reset while sending
        send(8'h99, 1, BIT);
        store(TXDATA, 32'h00000000);
        store(TXDATA, 32'h00000000);
        wait_bits(3);
        check(tx, 1'b0, "sending");
        rst = 1;
        #1;
        check(tx, 1'b1, "reset stops sending");
        check(uart_irq, 1'b0, "reset clears irq");
        @(negedge clk);
        rst = 0;
        load(STATUS, 32'h00000000, "reset clears RX");
        load(CTRL, 32'h00000000, "reset clears CTRL");
        for(i = 0; i < 320; i = i + 1) begin
            @(negedge clk);
            if(tx !== 1'b1) begin
                errors = errors + 1;
                $display("FAIL reset clears TX");
                i = 320;
            end
        end

        if(errors == 0) begin
            $display("ALL PASSED");
        end else begin
            $display("%0d FAILED", errors);
        end
        $finish;
    end

endmodule