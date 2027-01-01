//CPU testbench
//fetch, decoder, ALU, writeback, forwarding, branches, jumps, loads and stores, CSR and traps

`timescale 1ns / 1ps
`include "BRAM.v"
`include "CPU.v"

module CPU_tb;

    reg clk;
    reg rst;

    wire fetch_enable;
    wire [31:0] fetch_addr;
    wire [31:0] instruction;

    wire load_request;
    wire store_request;
    wire [31:0] addr;
    wire [2:0] mode;
    wire [31:0] store_data;
    wire [31:0] load_data;
    wire misaligned;
    wire access_fault;

    reg timer_irq;

    integer load_count;
    integer store_count;

    integer errors;
    integer i;
    integer j;
    integer k;
    integer sweep_errors;

    integer count;
    reg [4:0] test_rd [63:0];
    reg [31:0] test_expected [63:0];
    reg [8*32-1:0] test_name [63:0];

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
        .mtime(64'h1122334455667788),
        .timer_irq(timer_irq)
    );

    // only BRAM is connected, every other address is a fault
    wire in_bram = (addr[31:16] == 16'h0000);
    assign access_fault = (load_request | store_request) & ~in_bram;

    BRAM bram(
        .clk(clk),
        .fetch_enable(fetch_enable),
        .fetch_addr(fetch_addr[15:0]),
        .instruction_out(instruction),
        .read_enable(load_request & in_bram),
        .write_enable(store_request & in_bram),
        .data_addr(addr[15:0]),
        .mode(mode),
        .data_in(store_data),
        .data_out(load_data),
        .misaligned(misaligned)
    );

    always #5 clk = ~clk;

    always @(posedge clk) begin //counts the requests
        if(load_request)
            load_count = load_count + 1;
        if(store_request)
            store_count = store_count + 1;
    end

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

    task add(input [31:0] instr, input [4:0] rd, input [31:0] expected, input [8*32-1:0] name); //puts the instruction at the next address
        begin
            bram.Mem[count] = instr;
            test_rd[count] = rd;
            test_expected[count] = expected;
            test_name[count] = name;
            count = count + 1;
        end
    endtask

    task check_program;
        begin
            for(i = 0; i < count; i = i + 1) begin
                check(cpu.registry.registers[test_rd[i]], test_expected[i], test_name[i]);
            end
        end
    endtask

    task new_program; //reset and empty the memory
        begin
            rst = 1;
            count = 0;
            timer_irq = 0;
            for(i = 0; i < 16384; i = i + 1) begin
                bram.Mem[i] = NOP;
            end
            @(negedge clk);
            @(negedge clk);
        end
    endtask

    task put(input [31:0] instr); //same as add, but without a check
        begin
            bram.Mem[count] = instr;
            count = count + 1;
        end
    endtask

    task check_reg(input [4:0] register, input [31:0] expected, input [8*32-1:0] name);
        begin
            check(cpu.registry.registers[register], expected, name);
        end
    endtask

    task test_branch(input [2:0] funct3, input [11:0] a, input [11:0] b, input taken, input [8*32-1:0] name);
        begin
            new_program;
            put({a, 5'd0, 3'b000, 5'd1, 7'b0010011}); //addi x1, x0, a
            put({b, 5'd0, 3'b000, 5'd2, 7'b0010011}); //addi x2, x0, b
            put({7'b0, 5'd2, 5'd1, funct3, 5'b01000, 7'b1100011}); //branch x1, x2, +8
            put(32'h00100193); //addi x3, x0, 1 - only runs if not taken
            put(32'h00100213); //addi x4, x0, 1 - always runs
            rst = 0;
            repeat(12) @(negedge clk);
            check({cpu.registry.registers[4][0], cpu.registry.registers[3][0]}, {1'b1, !taken}, name);
        end
    endtask

    task test_trap(input [31:0] instr, input [31:0] cause, input [31:0] value, input [8*32-1:0] name); //rd of instr has to be x5
        begin
            new_program;
            put(32'h20000093); //00 addi x1, x0, 0x200
            put(32'h30509073); //04 csrrw x0, mtvec, x1
            put(32'h00010137); //08 lui x2, 0x10
            put(32'h00700293); //0C addi x5, x0, 7
            put(instr); //10
            put(32'h00100313); //14 addi x6, x0, 1
            put(32'hB02023F3); //18 csrrs x7, minstret, x0

            bram.Mem[128] = 32'h34202573; //csrrs x10, mcause, x0
            bram.Mem[129] = 32'h341025F3; //csrrs x11, mepc, x0
            bram.Mem[130] = 32'h34302673; //csrrs x12, mtval, x0
            bram.Mem[131] = 32'h00168693; //addi x13, x13, 1
            bram.Mem[132] = 32'h00458713; //addi x14, x11, 4
            bram.Mem[133] = 32'h34171073; //csrrw x0, mepc, x14
            bram.Mem[134] = 32'h30200073; //mret
            rst = 0;
            repeat(30) @(negedge clk);

            check_reg(10, cause, name);
            check_reg(11, 32'h00000010, "  mepc");
            check_reg(12, value, "  mtval");
            check_reg(5, 32'h00000007, "  rd not written");
            check({cpu.registry.registers[13][15:0], cpu.registry.registers[6][15:0]}, 32'h00010001, "  one trap, then returned");
            check_reg(7, 32'd12, "  not counted in minstret");
            check(bram.Mem[256], NOP, "  0x400 not written");
            check(bram.Mem[0], 32'h20000093, "  0x0 not written");
        end
    endtask

    task test_irq(input integer clocks);
        begin
            new_program;
            put(32'h20000093); //00 addi x1, x0, 0x200
            put(32'h30509073); //04 csrrw x0, mtvec, x1
            put(32'h08000113); //08 addi x2, x0, 0x80
            put(32'h30411073); //0C csrrw x0, mie, x2
            put(32'h30046073); //10 csrrsi x0, mstatus, 8 - interrupts on
            put(32'h00300193); //14 addi x3, x0, 3
            put(32'h40302023); //18 sw x3, 0x400(x0) - loop start
            put(32'h40002203); //1C lw x4, 0x400(x0)
            put(32'h004282B3); //20 add x5, x5, x4
            put(32'h34029373); //24 csrrw x6, mscratch, x5
            put(32'hFFF18193); //28 addi x3, x3, -1
            put(32'hFE0196E3); //2C bne x3, x0, -20
            put(32'h008003EF); //30 jal x7, +8
            put(32'h00000293); //34 addi x5, x0, 0 - cancelled
            put(32'h00100413); //38 addi x8, x0, 1
            put(32'h0000006F); //3C jal x0, . - stays here

            bram.Mem[128] = 32'h34202573; //csrrs x10, mcause, x0
            bram.Mem[129] = 32'h341025F3; //csrrs x11, mepc, x0
            bram.Mem[130] = 32'h00168693; //addi x13, x13, 1
            bram.Mem[131] = 32'h30200073; //mret
            load_count = 0;
            store_count = 0;
            rst = 0;

            repeat(clocks) @(negedge clk);
            timer_irq = 1;
            for(j = 0; j < 20 && fetch_addr != 32'h00000200; j = j + 1) begin
                @(negedge clk);
            end
            repeat(4) @(negedge clk);
            timer_irq = 0;
            repeat(60) @(negedge clk);
        end
    endtask

    initial begin
        clk = 0;
        rst = 1;
        errors = 0;
        count = 0;
        load_count = 0;
        store_count = 0;
        timer_irq = 0;

        for(i = 0; i < 16384; i = i + 1) begin
            bram.Mem[i] = NOP;
        end

        // x1 = 5 and x2 = -3 are used by everything else
        add(32'h00500093, 1, 32'h00000005, "addi x1, x0, 5");
        add(32'hFFD00113, 2, 32'hFFFFFFFD, "addi x2, x0, -3");
        add(NOP, 0, 32'h00000000, "nop");

        // I-type
        add(32'h7FF08193, 3, 32'h00000804, "addi x3, x1, 2047");
        add(32'h00512213, 4, 32'h00000001, "slti x4, x2, 5");
        add(32'h00513293, 5, 32'h00000000, "sltiu x5, x2, 5");
        add(32'hFFF0C313, 6, 32'hFFFFFFFA, "xori x6, x1, -1");
        add(32'h7000E393, 7, 32'h00000705, "ori x7, x1, 0x700");
        add(32'h0FF17413, 8, 32'h000000FD, "andi x8, x2, 0xFF");
        add(32'h00409493, 9, 32'h00000050, "slli x9, x1, 4");
        add(32'h01C15513, 10, 32'h0000000F, "srli x10, x2, 28");
        add(32'h40115593, 11, 32'hFFFFFFFE, "srai x11, x2, 1");

        // R-type
        add(32'h00208633, 12, 32'h00000002, "add x12, x1, x2");
        add(32'h402086B3, 13, 32'h00000008, "sub x13, x1, x2");
        add(32'h00109733, 14, 32'h000000A0, "sll x14, x1, x1");
        add(32'h001127B3, 15, 32'h00000001, "slt x15, x2, x1");
        add(32'h00113833, 16, 32'h00000000, "sltu x16, x2, x1");
        add(32'h0020C8B3, 17, 32'hFFFFFFF8, "xor x17, x1, x2");
        add(32'h00115933, 18, 32'h07FFFFFF, "srl x18, x2, x1");
        add(32'h401159B3, 19, 32'hFFFFFFFF, "sra x19, x2, x1");
        add(32'h0020EA33, 20, 32'hFFFFFFFD, "or x20, x1, x2");
        add(32'h0020FAB3, 21, 32'h00000005, "and x21, x1, x2");

        // U-type, PC is count * 4
        add(32'h12345B37, 22, 32'h12345000, "lui x22, 0x12345");
        add(32'hFFFFFBB7, 23, 32'hFFFFF000, "lui x23, 0xFFFFF");
        add(32'h00001C17, 24, 32'h00001060, "auipc x24, 1"); //at 0x60
        add(32'h00000C97, 25, 32'h00000064, "auipc x25, 0"); //at 0x64

        // jumps to the next instruction, only checks PC + 4 -> rd
        add(32'h00400D6F, 26, 32'h0000006C, "jal x26, 4"); //at 0x68
        add(32'h07000DE7, 27, 32'h00000070, "jalr x27, 0x70(x0)"); //at 0x6C

        // x0 has to stay 0, also for the next instruction
        add(32'h00700013, 0, 32'h00000000, "addi x0, x0, 7");
        add(32'h00100E33, 28, 32'h00000005, "add x28, x0, x1");

        // same rd twice, last one wins
        add(32'h00100F13, 30, 32'h00000002, "addi x30 twice");
        add(32'h00200F13, 30, 32'h00000002, "addi x30, x0, 2");

        add(32'h0FF0000F, 0, 32'h00000000, "fence");
        add(32'hFFF00F93, 31, 32'hFFFFFFFF, "addi x31, x0, -1");
        add(32'h02108EB3, 29, 32'h00000000, "mul x29 is illegal, no write");

        // reset
        @(negedge clk);
        @(negedge clk);
        check(fetch_enable, 1'b1, "fetch always enabled");
        check(fetch_addr, 32'h00000000, "reset PC");
        check(cpu.registry.registers[1], 32'h00000000, "nothing runs during reset");
        rst = 0;

        // first instruction goes through the 3 stages
        @(negedge clk);
        check(fetch_addr, 32'h00000004, "PC after 1 clock");
        check(instruction, 32'h00500093, "first instruction in de");
        check(cpu.registry.registers[1], 32'h00000000, "x1 after 1 clock");
        @(negedge clk);
        check(fetch_addr, 32'h00000008, "PC after 2 clocks");
        check(cpu.registry.registers[1], 32'h00000000, "x1 after 2 clocks"); //written too early if de_valid is ignored
        @(negedge clk);
        check(fetch_addr, 32'h0000000C, "PC after 3 clocks");
        check(cpu.registry.registers[1], 32'h00000005, "x1 after 3 clocks");

        // the rest of the program
        repeat(60) @(negedge clk);
        check_program;

        // reset while running
        rst = 1;
        #1;
        check(fetch_addr, 32'h00000000, "PC after second reset");
        check(cpu.registry.registers[1], 32'h00000000, "x1 after second reset");
        @(negedge clk);
        rst = 0;
        repeat(60) @(negedge clk);
        check(cpu.registry.registers[13], 32'h00000008, "sub after second reset");
        check(cpu.registry.registers[24], 32'h00001060, "auipc after second reset");

        // forwarding, branches and jumps
        new_program;
        put(32'h00500093); //00 addi x1, x0, 5
        put(32'h00108113); //04 addi x2, x1, 1
        put(32'h002081B3); //08 add x3, x1, x2
        put(32'h00700013); //0C addi x0, x0, 7
        put(32'h00000233); //10 add x4, x0, x0
        put(32'h00208463); //14 beq x1, x2, +8 - not taken
        put(32'h00100293); //18 addi x5, x0, 1
        put(32'h00209463); //1C bne x1, x2, +8 - taken
        put(32'h00100313); //20 addi x6, x0, 1 - cancelled
        put(32'h008003EF); //24 jal x7, +8
        put(32'h00200313); //28 addi x6, x0, 2 - cancelled
        put(32'h01038413); //2C addi x8, x7, 16
        put(32'h00140467); //30 jalr x8, 1(x8) - to 0x38
        put(32'h00300313); //34 addi x6, x0, 3 - cancelled
        put(32'h00300493); //38 addi x9, x0, 3
        put(32'h00158593); //3C addi x11, x11, 1 - loop start
        put(32'hFFF48493); //40 addi x9, x9, -1
        put(32'hFE049CE3); //44 bne x9, x0, -8
        put(32'h00100513); //48 addi x10, x0, 1
        put(32'h00000463); //4C beq x0, x0, +8 - taken
        put(32'h00C0006F); //50 jal x0, +12 - cancelled, must not jump
        put(32'h00100613); //54 addi x12, x0, 1
        put(32'h00100693); //58 addi x13, x0, 1
        put(32'h00200693); //5C addi x13, x0, 2
        put(32'h00D68733); //60 add x14, x13, x13
        put(32'h00100463); //64 beq x0, x1, +8 - not taken, its imm looks like rd = x8
        put(32'h000407B3); //68 add x15, x8, x0
        rst = 0;

        repeat(28) @(negedge clk);
        check_reg(10, 32'h00000000, "x10 after 28 clocks");
        @(negedge clk);
        check_reg(10, 32'h00000001, "x10 after 29 clocks"); //1 empty cycle for each taken branch/jump
        repeat(20) @(negedge clk);

        check_reg(2, 32'h00000006, "forward to rs1");
        check_reg(3, 32'h0000000B, "forward to rs2");
        check_reg(4, 32'h00000000, "x0 is not forwarded");
        check_reg(5, 32'h00000001, "beq not taken");
        check_reg(6, 32'h00000000, "wrong instructions cancelled");
        check_reg(7, 32'h00000028, "jal rd");
        check_reg(8, 32'h00000034, "jalr rd, same as rs1");
        check_reg(9, 32'h00000000, "loop counter");
        check_reg(11, 32'h00000003, "loop ran 3 times");
        check_reg(12, 32'h00000001, "cancelled jal does not jump");
        check_reg(14, 32'h00000004, "forward newest value to both");
        check_reg(15, 32'h00000034, "branch is not forwarded");
        check(fetch_addr[1:0], 2'b00, "jalr clears bit 0"); //PC would stay odd

        // branches, b is always forwarded
        test_branch(3'b000, -12'd3, 12'd5, 1'b0, "BEQ -3, 5");
        test_branch(3'b000, 12'd5, -12'd3, 1'b0, "BEQ 5, -3");
        test_branch(3'b000, 12'd5, 12'd5, 1'b1, "BEQ 5, 5");
        test_branch(3'b001, -12'd3, 12'd5, 1'b1, "BNE -3, 5");
        test_branch(3'b001, 12'd5, -12'd3, 1'b1, "BNE 5, -3");
        test_branch(3'b001, 12'd5, 12'd5, 1'b0, "BNE 5, 5");
        test_branch(3'b100, -12'd3, 12'd5, 1'b1, "BLT -3, 5");
        test_branch(3'b100, 12'd5, -12'd3, 1'b0, "BLT 5, -3");
        test_branch(3'b100, 12'd5, 12'd5, 1'b0, "BLT 5, 5");
        test_branch(3'b101, -12'd3, 12'd5, 1'b0, "BGE -3, 5");
        test_branch(3'b101, 12'd5, -12'd3, 1'b1, "BGE 5, -3");
        test_branch(3'b101, 12'd5, 12'd5, 1'b1, "BGE 5, 5");
        test_branch(3'b110, -12'd3, 12'd5, 1'b0, "BLTU -3, 5"); //-3 is a big number here
        test_branch(3'b110, 12'd5, -12'd3, 1'b1, "BLTU 5, -3");
        test_branch(3'b110, 12'd5, 12'd5, 1'b0, "BLTU 5, 5");
        test_branch(3'b111, -12'd3, 12'd5, 1'b1, "BGEU -3, 5");
        test_branch(3'b111, 12'd5, -12'd3, 1'b0, "BGEU 5, -3");
        test_branch(3'b111, 12'd5, 12'd5, 1'b1, "BGEU 5, 5");

        // loads and stores, data is at 0x400
        new_program;
        put(32'h40000093); //00 addi x1, x0, 0x400
        put(32'h87654137); //04 lui x2, 0x87654
        put(32'h32110113); //08 addi x2, x2, 0x321
        put(32'h0020A023); //0C sw x2, 0(x1) - store the value from the previous instruction
        put(32'h0000A183); //10 lw x3, 0(x1) - load right after the store
        put(32'h00318233); //14 add x4, x3, x3 - use the loaded value right away
        put(32'h00308283); //18 lb x5, 3(x1)
        put(32'h0030C303); //1C lbu x6, 3(x1)
        put(32'h00209383); //20 lh x7, 2(x1)
        put(32'h0020D403); //24 lhu x8, 2(x1)
        put(32'h00108483); //28 lb x9, 1(x1)
        put(32'h0000A223); //2C sw x0, 4(x1)
        put(32'h002082A3); //30 sb x2, 5(x1)
        put(32'h00209523); //34 sh x2, 10(x1)
        put(32'hFFC0A503); //38 lw x10, -4(x1)
        put(32'h0000A583); //3C lw x11, 0(x1)
        put(32'h00B0A623); //40 sw x11, 12(x1) - store the loaded value
        put(32'h40400613); //44 addi x12, x0, 0x404
        put(32'h00C0A823); //48 sw x12, 16(x1)
        put(32'h0100A683); //4C lw x13, 16(x1)
        put(32'h0006A703); //50 lw x14, 0(x13) - loaded value is the address
        put(32'h0000A783); //54 lw x15, 0(x1)
        put(32'h00278463); //58 beq x15, x2, +8 - taken, compares the loaded value
        put(32'h0000A023); //5C sw x0, 0(x1) - cancelled
        put(32'h00100813); //60 addi x16, x0, 1
        put(32'h00000463); //64 beq x0, x0, +8 - taken
        put(32'h0000A883); //68 lw x17, 0(x1) - cancelled
        put(32'h0000A003); //6C lw x0, 0(x1)
        put(32'h00000933); //70 add x18, x0, x0
        put(32'h0000A983); //74 lw x19, 0(x1)
        put(32'h00900A13); //78 addi x20, x0, 9
        bram.Mem[255] = 32'hCAFEBABE; //0x3FC
        load_count = 0;
        store_count = 0;
        rst = 0;

        repeat(32) @(negedge clk);
        check_reg(20, 32'h00000000, "x20 after 32 clocks");
        @(negedge clk);
        check_reg(20, 32'h00000009, "x20 after 33 clocks"); //loads never stall
        repeat(5) @(negedge clk);

        check_reg(3, 32'h87654321, "lw after sw");
        check_reg(4, 32'h0ECA8642, "forward loaded value");
        check_reg(5, 32'hFFFFFF87, "lb");
        check_reg(6, 32'h00000087, "lbu");
        check_reg(7, 32'hFFFF8765, "lh");
        check_reg(8, 32'h00008765, "lhu");
        check_reg(9, 32'h00000043, "lb positive");
        check_reg(10, 32'hCAFEBABE, "lw negative offset");
        check_reg(13, 32'h00000404, "lw pointer");
        check_reg(14, 32'h00002100, "forward loaded value to address");
        check_reg(16, 32'h00000001, "after the taken branch");
        check_reg(17, 32'h00000000, "cancelled lw");
        check_reg(18, 32'h00000000, "lw x0 is not forwarded");
        check_reg(19, 32'h87654321, "cancelled sw");

        check(bram.Mem[256], 32'h87654321, "sw");
        check(bram.Mem[257], 32'h00002100, "sb");
        check(bram.Mem[258], 32'h43210013, "sh"); //the rest is still NOP
        check(bram.Mem[259], 32'h87654321, "forward loaded value to sw");
        check(load_count, 13, "load requests"); //cancelled ones are not sent
        check(store_count, 6, "store requests");

        // CSR instructions
        new_program;
        put(32'h0F000093); //00 addi x1, x0, 0xF0
        put(32'h34009173); //04 csrrw x2, mscratch, x1 - forwarded to CSR
        put(32'h3407E1F3); //08 csrrsi x3, mscratch, 15
        put(32'h3400F273); //0C csrrci x4, mscratch, 1
        put(32'h3400B2F3); //10 csrrc x5, mscratch, x1
        put(32'h34002373); //14 csrrs x6, mscratch, x0
        put(32'h006303B3); //18 add x7, x6, x6 - CSR value forwarded
        put(32'h3402D073); //1C csrrwi x0, mscratch, 5
        put(32'h34002473); //20 csrrs x8, mscratch, x0
        put(32'hC01024F3); //24 csrrs x9, time, x0
        put(32'hC8102573); //28 csrrs x10, timeh, x0
        put(32'h00000463); //2C beq x0, x0, +8 - taken
        put(32'h00000073); //30 ecall - cancelled, must not trap
        put(32'hB02025F3); //34 csrrs x11, minstret, x0
        put(32'h00001363); //38 bne x0, x0, +6 - misaligned but not taken, must not trap
        put(32'h00000463); //3C beq x0, x0, +8 - taken
        put(32'h30200073); //40 mret - cancelled
        put(32'h00000463); //44 beq x0, x0, +8 - taken
        put(32'h3404D073); //48 csrrwi x0, mscratch, 9 - cancelled
        put(32'h34002773); //4C csrrs x14, mscratch, x0
        put(32'h00100613); //50 addi x12, x0, 1
        put(32'h342026F3); //54 csrrs x13, mcause, x0
        rst = 0;
        repeat(40) @(negedge clk);

        check_reg(2, 32'h00000000, "csrrw rd is old value");
        check_reg(3, 32'h000000F0, "csrrw wrote, csrrsi rd");
        check_reg(4, 32'h000000FF, "csrrsi wrote, csrrci rd");
        check_reg(5, 32'h000000FE, "csrrci wrote, csrrc rd");
        check_reg(6, 32'h0000000E, "csrrc wrote, csrrs rd");
        check_reg(7, 32'h0000001C, "forward CSR value");
        check_reg(8, 32'h00000005, "csrrwi wrote");
        check_reg(9, 32'h55667788, "time");
        check_reg(10, 32'h11223344, "timeh");
        check_reg(11, 32'd12, "minstret");
        check_reg(12, 32'h00000001, "ran to the end");
        check_reg(13, 32'h00000000, "no trap");
        check_reg(14, 32'h00000005, "cancelled csrrwi");

        test_trap(32'h021082B3, 32'd2, 32'h021082B3, "mul x5, x1, x1");
        test_trap(32'h7C0022F3, 32'd2, 32'h7C0022F3, "unknown CSR");
        test_trap(32'hC00012F3, 32'd2, 32'hC00012F3, "write to read only CSR");
        test_trap(32'h00000073, 32'd11, 32'h00000000, "ecall");
        test_trap(32'h00100073, 32'd3, 32'h00000010, "ebreak");
        test_trap(32'h006002EF, 32'd0, 32'h00000016, "jal x5, +6");
        test_trap(32'h00000363, 32'd0, 32'h00000016, "beq x0, x0, +6");
        test_trap(32'h402002E7, 32'd0, 32'h00000402, "jalr x5, 0x402(x0)");
        test_trap(32'h40202283, 32'd4, 32'h00000402, "misaligned lw");
        test_trap(32'h40101283, 32'd4, 32'h00000401, "misaligned lh");
        test_trap(32'h40202123, 32'd6, 32'h00000402, "misaligned sw");
        test_trap(32'h402010A3, 32'd6, 32'h00000401, "misaligned sh");
        test_trap(32'h00012283, 32'd5, 32'h00010000, "lw access fault");
        test_trap(32'h00212023, 32'd7, 32'h00010000, "sw access fault");

        new_program;
        put(32'h40002023); //00 sw x0, 0x400(x0)
        put(32'h20000093); //04 addi x1, x0, 0x200
        put(32'h30509073); //08 csrrw x0, mtvec, x1
        put(32'h00010137); //0C lui x2, 0x10
        put(32'h000102E7); //10 jalr x5, 0(x2)
        put(32'h00100313); //14 addi x6, x0, 1

        bram.Mem[128] = 32'h34202573; //csrrs x10, mcause, x0
        bram.Mem[129] = 32'h341025F3; //csrrs x11, mepc, x0
        bram.Mem[130] = 32'h34302673; //csrrs x12, mtval, x0
        bram.Mem[131] = 32'h34129073; //csrrw x0, mepc, x5
        bram.Mem[132] = 32'h30200073; //mret
        store_count = 0;
        rst = 0;
        repeat(25) @(negedge clk);

        check_reg(10, 32'h00000001, "fetch fault");
        check_reg(11, 32'h00010000, "  mepc");
        check_reg(12, 32'h00010000, "  mtval");
        check_reg(5, 32'h00000014, "  jalr rd written");
        check_reg(6, 32'h00000001, "  returned");
        check(store_count, 1, "  sw at 0x0 ran only once");

        test_irq(0);
        check_reg(10, 32'h80000007, "timer interrupt");
        check_reg(11, 32'h00000014, "  right after csrrsi mstatus");
        check_reg(13, 32'h00000001, "  only once");

        sweep_errors = 0;
        for(k = 0; k < 45; k = k + 1) begin
            test_irq(k);
            if(cpu.registry.registers[10] !== 32'h80000007 || cpu.registry.registers[13] !== 32'd1)
                sweep_errors = sweep_errors + 1;
            if(cpu.registry.registers[5] !== 32'd6 || cpu.registry.registers[6] !== 32'd5)
                sweep_errors = sweep_errors + 1;
            if(cpu.registry.registers[7] !== 32'h00000034 || cpu.registry.registers[8] !== 32'd1)
                sweep_errors = sweep_errors + 1;
            if(load_count !== 3 || store_count !== 3)
                sweep_errors = sweep_errors + 1;
        end
        check(sweep_errors, 0, "interrupt at 45 different clocks");

        if(errors == 0) begin
            $display("ALL PASSED");
        end else begin
            $display("%0d FAILED", errors);
        end
        $finish;
    end

endmodule