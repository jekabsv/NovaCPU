//Top layer
//connects CPU, BRAM and Timers
//address decoder, addr[31:16] selects the module


`include "CPU.v"
`include "BRAM.v"
`include "Timers.v"

module TopLayer(
    input wire clk,
    input wire rst
);

    localparam BRAM_ADDR = 16'h0000;
    localparam TIMER_ADDR = 16'h0200;
    localparam UART_ADDR = 16'h1000;
    localparam GPIO_ADDR = 16'h1001;

    wire fetch_enable;
    wire [31:0] fetch_addr;
    wire [31:0] instruction;

    wire load_request;
    wire store_request;
    wire [31:0] addr;
    wire [2:0] mode; // funct3
    wire [31:0] store_data;
    reg [31:0] load_data;
    wire misaligned;
    reg access_fault;

    wire [63:0] mtime;
    wire timer_irq;

    reg bram_select;
    reg timer_select;

    wire [31:0] bram_data;
    wire [31:0] timer_data;

    reg [15:0] load_addr; //addr[31:16] of the previous instruction


    CPU cpu(
        .clk(clk),
        .rst(rst),
        .fetch_enable(fetch_enable),
        .fetch_addr(fetch_addr),
        .instruction(instruction),
        .load_request(load_request),
        .store_request(store_request),
        .addr(addr),
        .mode(mode),
        .store_data(store_data),
        .load_data(load_data),
        .misaligned(misaligned),
        .access_fault(access_fault),
        .mtime(mtime),
        .timer_irq(timer_irq)
    );

    BRAM bram(
        .clk(clk),
        .fetch_enable(fetch_enable),
        .fetch_addr(fetch_addr[15:0]),
        .instruction_out(instruction),
        .read_enable(load_request & bram_select),
        .write_enable(store_request & bram_select),
        .data_addr(addr[15:0]),
        .mode(mode),
        .data_in(store_data),
        .data_out(bram_data),
        .misaligned(misaligned)
    );

    Timers timers(
        .clk(clk),
        .rst(rst),
        .read_enable(load_request & timer_select),
        .write_enable(store_request & timer_select),
        .addr(addr[15:0]),
        .data_in(store_data),
        .data_out(timer_data),
        .mtime(mtime),
        .timer_irq(timer_irq)
    );


    always @(*) begin //address decoder
        bram_select = 1'b0;
        timer_select = 1'b0;
        access_fault = 1'b1; //if there is nothing at this address then access_fault

        if(addr[31:16] == BRAM_ADDR) begin
            bram_select = 1'b1;
            access_fault = 1'b0;
        end else if(addr[31:16] == TIMER_ADDR) begin
            if(mode == 3'b010) begin //only LW/SW
                timer_select = 1'b1;
                access_fault = 1'b0;
            end
        end else if(addr[31:16] == UART_ADDR) begin
            //TODO UART
        end else if(addr[31:16] == GPIO_ADDR) begin
            //TODO GPIO
        end
    end

    always @(posedge clk or posedge rst) begin
        if(rst) begin
            load_addr <= 16'b0;
        end else begin
            load_addr <= addr[31:16];
        end
    end

    always @(*) begin
        load_data = 32'b0;

        if(load_addr == BRAM_ADDR) begin
            load_data = bram_data;
        end else if(load_addr == TIMER_ADDR) begin
            load_data = timer_data;
        end else if(load_addr == UART_ADDR) begin
            //TODO UART
        end else if(load_addr == GPIO_ADDR) begin
            //TODO GPIO
        end
    end

endmodule