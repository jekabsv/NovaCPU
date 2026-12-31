//Machine timer
//mtime / mtimecmp, memory mapped at 0x0200_xxxx
//only LW/SW


module Timers(
    input wire clk,
    input wire rst,

    input wire read_enable,
    input wire write_enable,

    input wire [15:0] addr,

    input wire [31:0] data_in,
    output reg [31:0] data_out,

    output reg [63:0] mtime,
    output wire timer_irq
);

    reg [63:0] mtimecmp;

    assign timer_irq = (mtime >= mtimecmp);

    always @(posedge clk or posedge rst) begin
        if(rst) begin
            mtime <= 64'b0;
        end else begin
            mtime <= mtime + 64'd1;
        end
    end

    always @(posedge clk or posedge rst) begin
        if(rst) begin
            mtimecmp <= 64'hFFFFFFFFFFFFFFFF; //no interrupt
        end else if(write_enable) begin
            case(addr)
                16'h4000: mtimecmp[31:0] <= data_in;
                16'h4004: mtimecmp[63:32] <= data_in;
                default: ; //mtime is read only
            endcase
        end
    end

    always @(posedge clk) begin
        if(read_enable) begin
            case(addr)
                16'h4000: data_out <= mtimecmp[31:0];
                16'h4004: data_out <= mtimecmp[63:32];
                16'hBFF8: data_out <= mtime[31:0];
                16'hBFFC: data_out <= mtime[63:32];
                default: data_out <= 32'b0;
            endcase
        end
    end

endmodule