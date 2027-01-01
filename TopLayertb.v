//Top layer testbench

`timescale 1ns / 1ps
`include "TopLayer.v"

module TopLayer_tb;

    reg clk;
    reg rst;

    integer errors;
    integer i;
    integer count;

    TopLayer toplayer(
        .clk(clk),
        .rst(rst)
    );

    always #5 clk = ~clk;

    localparam NOP = 32'h00000013;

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

    task check_reg(input [4:0] register, input [31:0] expected, input [8*32-1:0] name);
        begin
            check(toplayer.cpu.registry.registers[register], expected, name);
        end
    endtask

    task new_program; //reset and empty the memory
        begin
            rst = 1;
            count = 0;
            for(i = 0; i < 16384; i = i + 1) begin
                toplayer.bram.Mem[i] = NOP;
            end
            @(negedge clk);
            @(negedge clk);
        end
    endtask

    task put(input [31:0] instr); //puts the instruction at the next address
        begin
            toplayer.bram.Mem[count] = instr;
            count = count + 1;
        end
    endtask

    task test_fault(input [31:0] instr, input [19:0] page, input [31:0] cause, input [31:0] value, input [8*32-1:0] name); //x2 = page << 12, rd of instr has to be x5
        begin
            new_program;
            put(32'h20000093); //00 addi x1, x0, 0x200
            put(32'h30509073); //04 csrrw x0, mtvec, x1
            put({page, 5'd2, 7'b0110111}); //08 lui x2, page
            put(32'h00700293); //0C addi x5, x0, 7
            put(instr); //10
            put(32'h00100313); //14 addi x6, x0, 1

            toplayer.bram.Mem[128] = 32'h34202573; //csrrs x10, mcause, x0
            toplayer.bram.Mem[129] = 32'h341025F3; //csrrs x11, mepc, x0
            toplayer.bram.Mem[130] = 32'h34302673; //csrrs x12, mtval, x0
            toplayer.bram.Mem[131] = 32'h00168693; //addi x13, x13, 1
            toplayer.bram.Mem[132] = 32'h00458713; //addi x14, x11, 4
            toplayer.bram.Mem[133] = 32'h34171073; //csrrw x0, mepc, x14
            toplayer.bram.Mem[134] = 32'h30200073; //mret
            rst = 0;
            repeat(30) @(negedge clk);

            check_reg(10, cause, name);
            check_reg(12, value, "  mtval");
            check_reg(5, 32'h00000007, "  rd not written");
            check({toplayer.cpu.registry.registers[13][15:0], toplayer.cpu.registry.registers[6][15:0]}, 32'h00010001, "  one trap, then returned");
            check(toplayer.bram.Mem[value[15:2]], NOP, "  BRAM not written");
            check(toplayer.timers.mtimecmp[31:0], 32'hFFFFFFFF, "  mtimecmp not written");
            check(toplayer.timers.mtimecmp[63:32], 32'hFFFFFFFF, "  mtimecmp high not written");
        end
    endtask

    initial begin
        clk = 0;
        rst = 1;
        errors = 0;
        count = 0;

        new_program;
        put(32'h020040B7); //00 lui x1, 0x2004 - mtimecmp
        put(32'h00004137); //04 lui x2, 0x4 - same lower 16 bits, but in BRAM
        put(32'h0000A183); //08 lw x3, 0(x1)
        put(32'h0040A203); //0C lw x4, 4(x1)
        put(32'h04D00293); //10 addi x5, x0, 77
        put(32'h06300313); //14 addi x6, x0, 99
        put(32'h00512023); //18 sw x5, 0(x2) - BRAM
        put(32'h0060A023); //1C sw x6, 0(x1) - timer
        put(32'h00612223); //20 sw x6, 4(x2) - BRAM
        put(32'h0050A223); //24 sw x5, 4(x1) - timer
        put(32'h00012383); //28 lw x7, 0(x2)
        put(32'h0000A403); //2C lw x8, 0(x1)
        put(32'h00412483); //30 lw x9, 4(x2)
        put(32'h0040A503); //34 lw x10, 4(x1)
        put(32'h00A505B3); //38 add x11, x10, x10 - forward timer value
        put(32'h0000A603); //3C lw x12, 0(x1)
        put(32'h00000693); //40 addi x13, x0, 0 - ALU result looks like a BRAM address
        put(32'h00012703); //44 lw x14, 0(x2)
        put(32'h020047B7); //48 lui x15, 0x2004 - ALU result looks like a timer address
        put(32'h0000A803); //4C lw x16, 0(x1)
        put(32'h01012423); //50 sw x16, 8(x2) - timer value to BRAM
        put(32'h00012883); //54 lw x17, 0(x2)
        put(32'h0110A023); //58 sw x17, 0(x1) - BRAM value to timer
        put(32'h0000A903); //5C lw x18, 0(x1)
        put(32'h020009B7); //60 lui x19, 0x2000
        put(32'h0009AA03); //64 lw x20, 0(x19) - empty address in the timer
        rst = 0;
        repeat(35) @(negedge clk);

        check_reg(3, 32'hFFFFFFFF, "mtimecmp after reset");
        check_reg(4, 32'hFFFFFFFF, "mtimecmp high after reset");
        check_reg(7, 32'd77, "lw BRAM");
        check_reg(8, 32'd99, "lw timer after lw BRAM");
        check_reg(9, 32'd99, "lw BRAM after lw timer");
        check_reg(10, 32'd77, "lw timer high");
        check_reg(11, 32'd154, "forward timer value");
        check_reg(12, 32'd99, "lw timer, then addi");
        check_reg(14, 32'd77, "lw BRAM, then lui");
        check_reg(18, 32'd77, "BRAM value to timer");
        check_reg(20, 32'd0, "empty timer address");
        check(toplayer.bram.Mem[4096], 32'd77, "sw BRAM");
        check(toplayer.bram.Mem[4097], 32'd99, "sw BRAM + 4");
        check(toplayer.bram.Mem[4098], 32'd99, "timer value to BRAM");
        check(toplayer.timers.mtimecmp[31:0], 32'd77, "sw timer");
        check(toplayer.timers.mtimecmp[63:32], 32'd77, "sw timer high");

        new_program;
        put(32'hFFE00093); //00 addi x1, x0, -2
        put(32'h401000A3); //04 sb x1, 0x401(x0)
        put(32'h40101323); //08 sh x1, 0x406(x0)
        put(32'h40100103); //0C lb x2, 0x401(x0)
        put(32'h40104183); //10 lbu x3, 0x401(x0)
        put(32'h40601203); //14 lh x4, 0x406(x0)
        put(32'h40605283); //18 lhu x5, 0x406(x0)
        put(32'h00010337); //1C lui x6, 0x10
        put(32'hFE132E23); //20 sw x1, -4(x6) - 0xFFFC
        put(32'hFFC32383); //24 lw x7, -4(x6)
        rst = 0;
        repeat(20) @(negedge clk);

        check(toplayer.bram.Mem[256], 32'h0000FE13, "sb");
        check(toplayer.bram.Mem[257], 32'hFFFE0013, "sh");
        check_reg(2, 32'hFFFFFFFE, "lb");
        check_reg(3, 32'h000000FE, "lbu");
        check_reg(4, 32'hFFFFFFFE, "lh");
        check_reg(5, 32'h0000FFFE, "lhu");
        check_reg(7, 32'hFFFFFFFE, "last BRAM address");

        // mtime
        new_program;
        put(32'h0200C0B7); //00 lui x1, 0x200C
        put(32'hFF80A103); //04 lw x2, -8(x1)
        put(32'hFF80A183); //08 lw x3, -8(x1)
        put(32'hC0102273); //0C csrrs x4, time, x0
        put(32'hFE00AC23); //10 sw x0, -8(x1) - read only
        put(32'hFE00AE23); //14 sw x0, -4(x1)
        put(32'hFF80A283); //18 lw x5, -8(x1)
        put(32'hFFC0A303); //1C lw x6, -4(x1)
        put(32'hC81023F3); //20 csrrs x7, timeh, x0
        put(32'h40218433); //24 sub x8, x3, x2
        put(32'h403204B3); //28 sub x9, x4, x3
        put(32'h40228533); //2C sub x10, x5, x2
        rst = 0;
        toplayer.timers.mtime = 64'h0000000500001000;
        repeat(20) @(negedge clk);

        check_reg(8, 32'd1, "mtime counts every clock");
        check_reg(9, 32'd1, "time CSR is the same mtime");
        check_reg(10, 32'd5, "mtime is read only");
        check_reg(6, 32'd5, "mtime high");
        check_reg(7, 32'd5, "timeh");

        // access faults
        test_fault(32'h40012283, 20'h00010, 32'd5, 32'h00010400, "lw after BRAM");
        test_fault(32'h40512023, 20'h00010, 32'd7, 32'h00010400, "sw after BRAM");
        test_fault(32'h00512023, 20'h02014, 32'd7, 32'h02014000, "sw after timer");
        test_fault(32'h00512023, 20'h01FF4, 32'd7, 32'h01FF4000, "sw before timer");
        test_fault(32'h00012283, 20'h80004, 32'd5, 32'h80004000, "lw 0x80004000");
        test_fault(32'h00512023, 20'h82004, 32'd7, 32'h82004000, "sw 0x82004000");

        // timer is only LW/SW
        test_fault(32'h00010283, 20'h02004, 32'd5, 32'h02004000, "lb timer");
        test_fault(32'h00011283, 20'h02004, 32'd5, 32'h02004000, "lh timer");
        test_fault(32'h00014283, 20'h02004, 32'd5, 32'h02004000, "lbu timer");
        test_fault(32'h00015283, 20'h02004, 32'd5, 32'h02004000, "lhu timer");
        test_fault(32'h00510023, 20'h02004, 32'd7, 32'h02004000, "sb timer");
        test_fault(32'h00511223, 20'h02004, 32'd7, 32'h02004004, "sh timer");

        // misaligned
        test_fault(32'h00212283, 20'h02004, 32'd4, 32'h02004002, "misaligned lw timer");
        test_fault(32'h00512123, 20'h02004, 32'd6, 32'h02004002, "misaligned sw timer");
        test_fault(32'h40212283, 20'h00000, 32'd4, 32'h00000402, "misaligned lw BRAM");
        test_fault(32'h405110A3, 20'h00000, 32'd6, 32'h00000401, "misaligned sh BRAM");

        // UART and GPIO 
        test_fault(32'h00012283, 20'h10004, 32'd5, 32'h10004000, "lw UART");
        test_fault(32'h00512023, 20'h10004, 32'd7, 32'h10004000, "sw UART");
        test_fault(32'h00012283, 20'h10014, 32'd5, 32'h10014000, "lw GPIO");
        test_fault(32'h00512023, 20'h10014, 32'd7, 32'h10014000, "sw GPIO");

        // timer interrupt every 100 clocks
        new_program;
        put(32'h20000093); //00 addi x1, x0, 0x200
        put(32'h30509073); //04 csrrw x0, mtvec, x1
        put(32'h020040B7); //08 lui x1, 0x2004 - mtimecmp
        put(32'h0200C137); //0C lui x2, 0x200C - mtime + 8
        put(32'h06400193); //10 addi x3, x0, 100
        put(32'h0030A023); //14 sw x3, 0(x1)
        put(32'h0000A223); //18 sw x0, 4(x1)
        put(32'h08000213); //1C addi x4, x0, 0x80
        put(32'h30421073); //20 csrrw x0, mie, x4
        put(32'h30046073); //24 csrrsi x0, mstatus, 8 - interrupts on
        put(32'h00128293); //28 addi x5, x5, 1 - loop start
        put(32'h40502023); //2C sw x5, 0x400(x0)
        put(32'h40002303); //30 lw x6, 0x400(x0)
        put(32'hFE628AE3); //34 beq x5, x6, .-12
        put(32'h00100393); //38 addi x7, x0, 1 - only if the interrupt broke something
        put(32'h0000006F); //3C jal x0, . - stays here

        toplayer.bram.Mem[128] = 32'hFF812603; //lw x12, -8(x2)
        toplayer.bram.Mem[129] = 32'h34202573; //csrrs x10, mcause, x0
        toplayer.bram.Mem[130] = 32'h0000A583; //lw x11, 0(x1)
        toplayer.bram.Mem[131] = 32'h00168693; //addi x13, x13, 1
        toplayer.bram.Mem[132] = 32'h06458713; //addi x14, x11, 100
        toplayer.bram.Mem[133] = 32'h00E0A023; //sw x14, 0(x1) - next tick
        toplayer.bram.Mem[134] = 32'h30200073; //mret - right after sw, must not interrupt again
        rst = 0;

        repeat(95) @(negedge clk);
        check_reg(13, 32'd0, "no interrupt before mtimecmp");
        check({31'b0, toplayer.cpu.registry.registers[5] > 32'd10}, 32'd1, "  loop is running");
        repeat(955) @(negedge clk);
        check_reg(13, 32'd10, "10 ticks in 1050 clocks");
        check_reg(10, 32'h80000007, "  mcause");
        check_reg(11, 32'd1000, "  last tick");
        check({31'b0, toplayer.cpu.registry.registers[12] - 32'd1000 < 32'd6}, 32'd1, "  on time");
        check(toplayer.timers.mtimecmp[31:0], 32'd1100, "  next tick");
        check({31'b0, toplayer.cpu.registry.registers[5] > 32'd150}, 32'd1, "  loop is still running");
        check_reg(7, 32'd0, "  loop not broken");

        if(errors == 0) begin
            $display("ALL PASSED");
        end else begin
            $display("%0d FAILED", errors);
        end
        $finish;
    end

endmodule