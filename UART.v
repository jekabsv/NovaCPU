//UART
//memory mapped at 0x1000_xxxx
//8 data bits, no parity, 1 stop bit
//only LW/SW


`include "FIFO.v"

module UART #(
    parameter CLKS_PER_BIT = 434 //clock / baud rate, 50MHz / 115200
)(
    input wire clk,
    input wire rst,

    input wire read_enable,
    input wire write_enable,

    input wire [15:0] addr,

    input wire [31:0] data_in,
    output reg [31:0] data_out,

    input wire rx,
    output wire tx,

    output wire uart_irq
);

    localparam TXDATA = 16'h0000;
    localparam RXDATA = 16'h0004;
    localparam STATUS = 16'h0008;
    localparam CTRL = 16'h000C;

    reg rx_overflow;
    reg rx_irq_enable;

    //TX
    wire [7:0] tx_data;
    wire tx_empty;
    wire tx_full;

    reg tx_busy;
    reg [9:0] tx_shift;
    reg [3:0] tx_bit;
    reg [15:0] tx_clks;

    //RX
    wire [7:0] rx_data;
    wire rx_empty;
    wire rx_full;

    reg rx_sync1;
    reg rx_sync2;

    reg rx_busy;
    reg [7:0] rx_shift;
    reg [3:0] rx_bit; //0 - start, 1-8 - data, 9 - stop
    reg [15:0] rx_clks;
    reg rx_push;


    wire tx_push = write_enable & (addr == TXDATA);
    wire tx_pop = ~tx_busy & ~tx_empty;
    wire rx_pop = read_enable & (addr == RXDATA);

    assign tx = tx_shift[0];
    assign uart_irq = rx_irq_enable & ~rx_empty;


    FIFO tx_fifo(
        .clk(clk),
        .rst(rst),
        .push(tx_push),
        .data_in(data_in[7:0]),
        .pop(tx_pop),
        .data_out(tx_data),
        .empty(tx_empty),
        .full(tx_full)
    );

    FIFO rx_fifo(
        .clk(clk),
        .rst(rst),
        .push(rx_push),
        .data_in(rx_shift),
        .pop(rx_pop),
        .data_out(rx_data),
        .empty(rx_empty),
        .full(rx_full)
    );


    always @(posedge clk or posedge rst) begin //send
        if(rst) begin
            tx_busy <= 1'b0;
            tx_shift <= 10'b1111111111;
            tx_bit <= 4'd0;
            tx_clks <= 16'd0;
        end else if(tx_pop) begin
            tx_busy <= 1'b1;
            tx_shift <= {1'b1, tx_data, 1'b0};
            tx_bit <= 4'd0;
            tx_clks <= 16'd0;
        end else if(tx_busy) begin
            if(tx_clks == CLKS_PER_BIT - 1) begin
                tx_clks <= 16'd0;
                tx_shift <= {1'b1, tx_shift[9:1]};
                tx_bit <= tx_bit + 4'd1;
                if(tx_bit == 4'd9) begin
                    tx_busy <= 1'b0;
                end
            end else begin
                tx_clks <= tx_clks + 16'd1;
            end
        end
    end

    always @(posedge clk or posedge rst) begin
        if(rst) begin
            rx_sync1 <= 1'b1;
            rx_sync2 <= 1'b1;
        end else begin
            rx_sync1 <= rx;
            rx_sync2 <= rx_sync1;
        end
    end

    always @(posedge clk or posedge rst) begin //receive
        if(rst) begin
            rx_busy <= 1'b0;
            rx_shift <= 8'b0;
            rx_bit <= 4'd0;
            rx_clks <= 16'd0;
            rx_push <= 1'b0;
        end else begin
            rx_push <= 1'b0;

            if(!rx_busy) begin
                if(!rx_sync2) begin
                    rx_busy <= 1'b1;
                    rx_bit <= 4'd0;
                    rx_clks <= CLKS_PER_BIT / 2;
                end
            end else if(rx_clks != 16'd0) begin
                rx_clks <= rx_clks - 16'd1;
            end else begin
                rx_clks <= CLKS_PER_BIT - 1;
                rx_bit <= rx_bit + 4'd1;

                if(rx_bit == 4'd0) begin
                    if(rx_sync2) begin
                        rx_busy <= 1'b0;
                    end
                end else if(rx_bit == 4'd9) begin
                    rx_busy <= 1'b0;
                    rx_push <= rx_sync2;
                end else begin
                    rx_shift <= {rx_sync2, rx_shift[7:1]};
                end
            end
        end
    end

    always @(posedge clk or posedge rst) begin //register writes
        if(rst) begin
            rx_overflow <= 1'b0;
            rx_irq_enable <= 1'b0;
        end else begin
            if(write_enable && addr == CTRL) begin
                rx_irq_enable <= data_in[0];
            end

            if(rx_push && rx_full) begin
                rx_overflow <= 1'b1;
            end else if(write_enable && addr == STATUS && data_in[2]) begin
                rx_overflow <= 1'b0;
            end
        end
    end

    always @(posedge clk) begin //register reads
        if(read_enable) begin
            data_out <= 32'b0;

            case(addr)
                RXDATA: begin
                    if(!rx_empty) begin
                        data_out <= {24'b0, rx_data};
                    end
                end
                STATUS: data_out <= {29'b0, rx_overflow, tx_full, ~rx_empty};
                CTRL: data_out <= {31'b0, rx_irq_enable};
                default: ;
            endcase
        end
    end

endmodule