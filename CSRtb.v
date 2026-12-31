//CSR testbench

`timescale 1ns / 1ps
`include "CSR.v"

module CSR_tb;

    reg clk;
    reg rst;

    reg csr_enable;
    reg csr_write;
    reg [1:0] csr_op; //01 - RW, 10 - RS, 11 - RC
    reg [11:0] csr_addr;
    reg [31:0] csr_wdata;
    wire [31:0] csr_rdata;
    wire csr_illegal;

    reg trap_enter;
    reg [31:0] trap_cause;
    reg [31:0] trap_pc;
    reg [31:0] trap_value;
    reg mret;

    wire [31:0] mtvec_out;
    wire [31:0] mepc_out;
    wire irq_pending;

    reg timer_irq;
    reg [63:0] mtime;
    reg instr_retired;

    integer errors;

    CSR csr(
        .clk(clk),
        .rst(rst),
        .csr_enable(csr_enable),
        .csr_write(csr_write),
        .csr_op(csr_op),
        .csr_addr(csr_addr),
        .csr_wdata(csr_wdata),
        .csr_rdata(csr_rdata),
        .csr_illegal(csr_illegal),
        .trap_enter(trap_enter),
        .trap_cause(trap_cause),
        .trap_pc(trap_pc),
        .trap_value(trap_value),
        .mret(mret),
        .mtvec_out(mtvec_out),
        .mepc_out(mepc_out),
        .irq_pending(irq_pending),
        .timer_irq(timer_irq),
        .mtime(mtime),
        .instr_retired(instr_retired)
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

    task write(input [1:0] op, input [11:0] addr, input [31:0] data);
        begin
            csr_enable = 1;
            csr_write = 1;
            csr_op = op;
            csr_addr = addr;
            csr_wdata = data;
            @(negedge clk);
            csr_enable = 0;
            csr_write = 0;
        end
    endtask

    task read(input [11:0] addr, input [31:0] expected, input [8*32-1:0] name); //no clock edge needed
        begin
            csr_addr = addr;
            #1;
            check(csr_rdata, expected, name);
        end
    endtask

    task illegal(input w, input [11:0] addr, input expected, input [8*32-1:0] name);
        begin
            csr_enable = 1;
            csr_write = w;
            csr_op = 2'b10;
            csr_addr = addr;
            csr_wdata = 0;
            #1;
            check(csr_illegal, expected, name);
            csr_enable = 0;
            csr_write = 0;
        end
    endtask

    task trap(input [31:0] cause, input [31:0] pc, input [31:0] value);
        begin
            trap_enter = 1;
            trap_cause = cause;
            trap_pc = pc;
            trap_value = value;
            @(negedge clk);
            trap_enter = 0;
        end
    endtask

    task do_mret;
        begin
            mret = 1;
            @(negedge clk);
            mret = 0;
        end
    endtask

    initial begin
        clk = 0;
        rst = 1;
        errors = 0;
        csr_enable = 0;
        csr_write = 0;
        csr_op = 0;
        csr_addr = 0;
        csr_wdata = 0;
        trap_enter = 0;
        trap_cause = 0;
        trap_pc = 0;
        trap_value = 0;
        mret = 0;
        timer_irq = 0;
        mtime = 64'h1122334455667788;
        instr_retired = 0;
        @(negedge clk);

        // reset
        read(12'h300, 32'h00001800, "reset mstatus");
        read(12'h304, 32'h00000000, "reset mie");
        read(12'h305, 32'h00000000, "reset mtvec");
        read(12'h340, 32'h00000000, "reset mscratch");
        read(12'h341, 32'h00000000, "reset mepc");
        read(12'h342, 32'h00000000, "reset mcause");
        read(12'h343, 32'h00000000, "reset mtval");
        read(12'hB00, 32'h00000000, "reset mcycle");
        read(12'hB02, 32'h00000000, "reset minstret");
        @(negedge clk);
        rst = 0;

        // constants
        read(12'h301, 32'h40000100, "misa");
        read(12'h310, 32'h00000000, "mstatush");
        read(12'hF11, 32'h00000000, "mvendorid");
        read(12'hF12, 32'h00000000, "marchid");
        read(12'hF13, 32'h00000000, "mimpid");
        read(12'hF14, 32'h00000000, "mhartid");
        @(negedge clk);

        // CSRRW, CSRRS, CSRRC
        write(2'b01, 12'h340, 32'hDEADBE00);
        read(12'h340, 32'hDEADBE00, "RW mscratch");
        @(negedge clk);
        write(2'b10, 12'h340, 32'h000000FF);
        read(12'h340, 32'hDEADBEFF, "RS mscratch");
        @(negedge clk);
        write(2'b11, 12'h340, 32'h0000000F);
        read(12'h340, 32'hDEADBEF0, "RC mscratch");
        @(negedge clk);

        // rd should get the old value
        csr_enable = 1;
        csr_write = 1;
        csr_op = 2'b01;
        csr_addr = 12'h340;
        csr_wdata = 32'h12345678;
        #1;
        check(csr_rdata, 32'hDEADBEF0, "rdata is old value");
        @(negedge clk);
        check(csr_rdata, 32'h12345678, "rdata after write");

        // csr_write = 0 or csr_enable = 0, nothing should be written
        csr_write = 0;
        csr_wdata = 32'hFFFFFFFF;
        @(negedge clk);
        read(12'h340, 32'h12345678, "no write, csr_write = 0");
        csr_enable = 0;
        csr_write = 1;
        @(negedge clk);
        read(12'h340, 32'h12345678, "no write, csr_enable = 0");
        csr_write = 0;
        @(negedge clk);

        // which bits can be written
        write(2'b01, 12'h300, 32'hFFFFFFFF);
        read(12'h300, 32'h00001888, "mstatus write mask");
        @(negedge clk);
        write(2'b01, 12'h300, 32'h00000000);
        read(12'h300, 32'h00001800, "mstatus MPP stays 11");
        @(negedge clk);
        write(2'b01, 12'h304, 32'hFFFFFFFF);
        read(12'h304, 32'h00000080, "mie write mask");
        @(negedge clk);
        write(2'b01, 12'h304, 32'h00000000);
        write(2'b01, 12'h305, 32'h00000103);
        read(12'h305, 32'h00000100, "mtvec write mask");
        check(mtvec_out, 32'h00000100, "mtvec_out");
        @(negedge clk);
        write(2'b01, 12'h341, 32'h00000207);
        read(12'h341, 32'h00000204, "mepc write mask");
        check(mepc_out, 32'h00000204, "mepc_out");
        @(negedge clk);
        write(2'b01, 12'h342, 32'h80000007);
        read(12'h342, 32'h80000007, "RW mcause");
        @(negedge clk);
        write(2'b01, 12'h343, 32'hCAFEBABE);
        read(12'h343, 32'hCAFEBABE, "RW mtval");
        @(negedge clk);
        write(2'b01, 12'h301, 32'h00000000);
        read(12'h301, 32'h40000100, "misa write ignored");
        @(negedge clk);
        write(2'b01, 12'h344, 32'hFFFFFFFF);
        read(12'h344, 32'h00000000, "mip write ignored");
        @(negedge clk);

        // illegal flag
        illegal(1'b0, 12'hC00, 1'b0, "read cycle ok");
        illegal(1'b1, 12'hC00, 1'b1, "write cycle illegal");
        illegal(1'b0, 12'hF14, 1'b0, "read mhartid ok");
        illegal(1'b1, 12'hF14, 1'b1, "write mhartid illegal");
        illegal(1'b1, 12'h301, 1'b0, "write misa ok");
        illegal(1'b1, 12'h344, 1'b0, "write mip ok");
        illegal(1'b0, 12'h7C0, 1'b1, "unknown CSR illegal");
        csr_addr = 12'h7C0;
        #1;
        check(csr_illegal, 1'b0, "not illegal when disabled");
        @(negedge clk);

        // interrupt needs timer_irq, MTIE and MIE
        timer_irq = 1;
        read(12'h344, 32'h00000080, "mip shows timer");
        check(irq_pending, 1'b0, "no irq, both off");
        @(negedge clk);
        write(2'b10, 12'h304, 32'h00000080);
        check(irq_pending, 1'b0, "no irq, MIE off");
        write(2'b10, 12'h300, 32'h00000008);
        check(irq_pending, 1'b1, "irq pending");
        write(2'b11, 12'h304, 32'h00000080);
        check(irq_pending, 1'b0, "no irq, MTIE off");
        write(2'b10, 12'h304, 32'h00000080);
        timer_irq = 0;
        #1;
        check(irq_pending, 1'b0, "no irq, timer off");
        @(negedge clk);
        timer_irq = 1;

        // trap
        trap(32'h80000007, 32'h00000400, 32'h00000009);
        check(irq_pending, 1'b0, "irq off in handler");
        check(mepc_out, 32'h00000400, "trap mepc");
        read(12'h342, 32'h80000007, "trap mcause");
        read(12'h343, 32'h00000009, "trap mtval");
        read(12'h300, 32'h00001880, "trap MIE -> MPIE");
        @(negedge clk);

        // mret
        do_mret;
        check(irq_pending, 1'b1, "irq back on after mret");
        read(12'h300, 32'h00001888, "mret MPIE -> MIE");
        @(negedge clk);

        // trap with interrupts off, mret should keep them off
        write(2'b11, 12'h300, 32'h00000008);
        trap(32'h0000000B, 32'h00000500, 32'h00000000);
        read(12'h300, 32'h00001800, "trap with MIE off");
        @(negedge clk);
        do_mret;
        read(12'h300, 32'h00001880, "mret with MPIE off");
        @(negedge clk);

        // trap in the same cycle as a CSR write or mret, trap wins
        csr_enable = 1;
        csr_write = 1;
        csr_op = 2'b01;
        csr_addr = 12'h340;
        csr_wdata = 32'hFFFFFFFF;
        trap(32'h00000002, 32'h00000600, 32'h00000000);
        csr_enable = 0;
        csr_write = 0;
        read(12'h340, 32'h12345678, "trap blocks CSR write");
        check(mepc_out, 32'h00000600, "trap during CSR write");
        @(negedge clk);
        mret = 1;
        trap(32'h00000002, 32'h00000700, 32'h00000000);
        mret = 0;
        read(12'h300, 32'h00001800, "trap beats mret");
        @(negedge clk);

        // mcycle
        write(2'b01, 12'hB80, 32'h00000007);
        write(2'b01, 12'hB00, 32'hFFFFFFFF);
        read(12'hB00, 32'hFFFFFFFF, "RW mcycle");
        read(12'hB80, 32'h00000007, "RW mcycleh");
        read(12'hC00, 32'hFFFFFFFF, "cycle");
        read(12'hC80, 32'h00000007, "cycleh");
        @(negedge clk);
        read(12'hB00, 32'h00000000, "mcycle rolls over");
        read(12'hB80, 32'h00000008, "mcycleh gets the carry");
        @(negedge clk);

        // minstret
        write(2'b01, 12'hB82, 32'h00000003);
        instr_retired = 1;
        write(2'b01, 12'hB02, 32'hFFFFFFFF);
        instr_retired = 0;
        read(12'hB02, 32'hFFFFFFFF, "minstret write beats count");
        @(negedge clk);
        read(12'hB02, 32'hFFFFFFFF, "minstret holds");
        @(negedge clk);
        instr_retired = 1;
        @(negedge clk);
        instr_retired = 0;
        read(12'hB02, 32'h00000000, "minstret rolls over");
        read(12'hB82, 32'h00000004, "minstreth gets the carry");
        read(12'hC02, 32'h00000000, "instret");
        read(12'hC82, 32'h00000004, "instreth");
        @(negedge clk);

        // trapped CSR write should not touch the counters
        csr_enable = 1;
        csr_write = 1;
        csr_op = 2'b01;
        csr_addr = 12'hB02;
        csr_wdata = 32'h00000055;
        trap(32'h00000002, 32'h00000800, 32'h00000000);
        csr_enable = 0;
        csr_write = 0;
        read(12'hB02, 32'h00000000, "trap blocks minstret write");
        @(negedge clk);

        // time
        read(12'hC01, 32'h55667788, "time");
        read(12'hC81, 32'h11223344, "timeh");

        if(errors == 0) begin
            $display("ALL PASSED");
        end else begin
            $display("%0d FAILED", errors);
        end
        $finish;
    end

endmodule