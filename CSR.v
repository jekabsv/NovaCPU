

module CSR(
    input wire clk,
    input wire rst,


    input wire csr_enable,
    input wire csr_write,

    input wire [1:0] csr_op, //funct3[1:0]
    input wire [11:0] csr_addr,
    input wire [31:0] csr_wdata, //rs1 or zero extended uimm


    output reg [31:0] csr_rdata,
    output reg csr_illegal,

    input wire trap_enter,
    input wire [31:0] trap_cause,
    input wire [31:0] trap_pc,
    input wire [31:0] trap_value,
    input wire mret,

    output wire [31:0] mtvec_out,
    output wire [31:0] mepc_out,
    output wire irq_pending,

    input wire timer_irq,
    input wire [63:0] mtime,
    input wire instr_retired
);

    reg mstatus_mie; // interrupt enabled
    reg mstatus_mpie; // previous interrupt enabled (before trap)
    reg mie_mtie; //timer interrupt enabled

    reg [31:0] mtvec;
    reg [31:0] mscratch;
    reg [31:0] mepc;
    reg [31:0] mcause;
    reg [31:0] mtval;

    reg [63:0] mcycle;
    reg [63:0] minstret;

    reg csr_valid;
    reg [31:0] csr_new;

    assign mtvec_out = mtvec;
    assign mepc_out = mepc;
    assign irq_pending = mstatus_mie & mie_mtie & timer_irq;

    always @(*) begin
        csr_valid = 1'b1;

        case(csr_addr)
            12'h300: csr_rdata = {19'b0, 2'b11, 3'b0, mstatus_mpie, 3'b0, mstatus_mie, 3'b0}; //mstatus, always runs in machine mode (MPP = 11)
            12'h301: csr_rdata = 32'h40000100; //misa - RV32I
            12'h304: csr_rdata = {24'b0, mie_mtie, 7'b0}; //mie
            12'h305: csr_rdata = mtvec;
            12'h310: csr_rdata = 32'b0; //mstatush

            12'h340: csr_rdata = mscratch;
            12'h341: csr_rdata = mepc;
            12'h342: csr_rdata = mcause;
            12'h343: csr_rdata = mtval;
            12'h344: csr_rdata = {24'b0, timer_irq, 7'b0}; //mip

            12'hB00: csr_rdata = mcycle[31:0];
            12'hB80: csr_rdata = mcycle[63:32]; //mcycleh
            12'hB02: csr_rdata = minstret[31:0];
            12'hB82: csr_rdata = minstret[63:32]; //minstreth

            12'hC00: csr_rdata = mcycle[31:0]; //cycle
            12'hC80: csr_rdata = mcycle[63:32]; //cycleh
            12'hC01: csr_rdata = mtime[31:0]; //time
            12'hC81: csr_rdata = mtime[63:32]; //timeh
            12'hC02: csr_rdata = minstret[31:0]; //instret
            12'hC82: csr_rdata = minstret[63:32]; //instreth

            12'hF11: csr_rdata = 32'b0; //mvendorid
            12'hF12: csr_rdata = 32'b0; //marchid
            12'hF13: csr_rdata = 32'b0; //mimpid
            12'hF14: csr_rdata = 32'b0; //mhartid

            default: begin
                csr_rdata = 32'b0;
                csr_valid = 1'b0;
            end
        endcase
    end

    always @(*) begin
      if(csr_enable && !csr_valid) begin
        csr_illegal = 1'b1; 
      end else if(csr_enable && csr_write && csr_addr[11:10] == 2'b11) begin
        csr_illegal = 1'b1;
      end else begin
        csr_illegal = 1'b0;
      end
    end


    always @(*) begin
        if(csr_op == 2'b01) begin //RW
            csr_new = csr_wdata;
        end else if(csr_op == 2'b10) begin //RS
            csr_new = csr_rdata | csr_wdata;
        end else if(csr_op == 2'b11) begin //RC
            csr_new = csr_rdata & ~csr_wdata;
        end else begin
            csr_new = csr_rdata;
        end
    end


    wire write_ok = csr_enable & csr_write & ~csr_illegal & ~trap_enter;

    always @(posedge clk or posedge rst) begin
        if(rst) begin
            mstatus_mie <= 1'b0;
            mstatus_mpie <= 1'b0;
            mie_mtie <= 1'b0;
            mtvec <= 32'b0;
            mscratch <= 32'b0;
            mepc <= 32'b0;
            mcause <= 32'b0;
            mtval <= 32'b0;

        end else if(trap_enter) begin
            mepc <= {trap_pc[31:2], 2'b00};
            mcause <= trap_cause;
            mtval <= trap_value;
            mstatus_mpie <= mstatus_mie;
            mstatus_mie <= 1'b0;

        end else if(mret) begin
            mstatus_mie <= mstatus_mpie;
            mstatus_mpie <= 1'b1;

        end else if(write_ok) begin
            case (csr_addr)
                12'h300: begin //mstatus
                    mstatus_mie <= csr_new[3];
                    mstatus_mpie <= csr_new[7];
                end
                12'h304: mie_mtie <= csr_new[7];
                12'h305: mtvec <= {csr_new[31:2], 2'b00}; //direct mode only
                12'h340: mscratch <= csr_new;
                12'h341: mepc <= {csr_new[31:2], 2'b00};
                12'h342: mcause <= csr_new;
                12'h343: mtval <= csr_new;
                default: ; //misa, mstatush, mip - writes ignored
            endcase
        end
    end

    always @(posedge clk or posedge rst) begin
        if(rst) begin
            mcycle <= 64'b0;
        end else if(write_ok && csr_addr == 12'hB00) begin
            mcycle[31:0] <= csr_new;
        end else if(write_ok && csr_addr == 12'hB80) begin
            mcycle[63:32] <= csr_new;
        end else begin
            mcycle <= mcycle + 64'd1;
        end
    end

    always @(posedge clk or posedge rst) begin //minstret
        if(rst) begin
            minstret <= 64'b0;
        end else if(write_ok && csr_addr == 12'hB02) begin
            minstret[31:0] <= csr_new;
        end else if(write_ok && csr_addr == 12'hB82) begin
            minstret[63:32] <= csr_new;
        end else if(instr_retired) begin
            minstret <= minstret + 64'd1;
        end
    end

endmodule