//Simple FIFO
//16 bytes


module FIFO(
    input wire clk,
    input wire rst,

    input wire push,
    input wire [7:0] data_in,

    input wire pop,
    output wire [7:0] data_out,

    output wire empty,
    output wire full
);

    reg [7:0] Mem [15:0];

    reg [3:0] write_ptr; //next free place
    reg [3:0] read_ptr; //oldest byte
    reg [4:0] count;

    assign empty = (count == 5'd0);
    assign full = (count == 5'd16);

    wire push_run = push & ~full; //full - new byte is ignored
    wire pop_run = pop & ~empty;

    assign data_out = Mem[read_ptr];

    always @(posedge clk) begin
        if(push_run) begin
            Mem[write_ptr] <= data_in;
        end
    end

    always @(posedge clk or posedge rst) begin
        if(rst) begin
            write_ptr <= 4'd0;
            read_ptr <= 4'd0;
            count <= 5'd0;
        end else begin
            if(push_run) begin
                write_ptr <= write_ptr + 4'd1; //15 + 1 = 0
            end

            if(pop_run) begin
                read_ptr <= read_ptr + 4'd1;
            end

            if(push_run && !pop_run) begin
                count <= count + 5'd1;
            end else if(pop_run && !push_run) begin
                count <= count - 5'd1;
            end
        end
    end

endmodule