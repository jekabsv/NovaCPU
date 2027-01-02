//GPIO
//memory mapped at 0x1001_xxxx
//32 inputs, 32 outputs
//only LW/SW


module GPIO(
    input wire clk,
    input wire rst,

    input wire read_enable,
    input wire write_enable,

    input wire [15:0] addr,

    input wire [31:0] data_in,
    output reg [31:0] data_out,

    input wire [31:0] gpio_in,
    output reg [31:0] gpio_out
);

    localparam IN = 16'h0000;
    localparam OUT = 16'h0004;
    localparam SET = 16'h0008;
    localparam CLEAR = 16'h000C;
    localparam TOGGLE = 16'h0010;

    reg [31:0] in_sync1;
    reg [31:0] in_sync2;


    always @(posedge clk or posedge rst) begin //input pins are not synced to clk
        if(rst) begin
            in_sync1 <= 32'b0;
            in_sync2 <= 32'b0;
        end else begin
            in_sync1 <= gpio_in;
            in_sync2 <= in_sync1;
        end
    end

    always @(posedge clk or posedge rst) begin //register writes
        if(rst) begin
            gpio_out <= 32'b0;
        end else if(write_enable) begin
            case(addr)
                OUT: gpio_out <= data_in;
                SET: gpio_out <= gpio_out | data_in;
                CLEAR: gpio_out <= gpio_out & ~data_in;
                TOGGLE: gpio_out <= gpio_out ^ data_in;
                default: ; //IN is read only
            endcase
        end
    end

    always @(posedge clk) begin //register reads
        if(read_enable) begin
            case(addr)
                IN: data_out <= in_sync2;
                OUT: data_out <= gpio_out;
                default: data_out <= 32'b0;
            endcase
        end
    end

endmodule