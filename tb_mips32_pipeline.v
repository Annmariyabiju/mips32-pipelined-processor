`timescale 1ns/1ps

module tb_mips32_pipeline;
    reg         clk, rst;
    wire [31:0] pc_out, alu_result_out, wb_data_out;

    mips32_pipeline dut (
        .clk            (clk),
        .rst            (rst),
        .pc_out         (pc_out),
        .alu_result_out (alu_result_out),
        .wb_data_out    (wb_data_out)
    );

    initial clk = 0;
    always #5 clk = ~clk;

    initial begin
        $dumpfile("mips32_pipeline.vcd");
        $dumpvars(0, tb_mips32_pipeline);
    end

    integer i;
    initial begin
        // Initialize instruction and data memories to 0 (NOP)
        for (i = 0; i < 64; i = i + 1) begin
            dut.imem[i] = 32'd0;
            dut.dmem[i] = 32'd0;
        end

        // Load sample MIPS32 program:
        // 0: addi $t1, $zero, 10    -> $t1 ($9)  = 10
        dut.imem[0] = 32'h2009000A;
        // 1: addi $t2, $zero, 20    -> $t2 ($10) = 20
        dut.imem[1] = 32'h200A0014;
        // 2: add  $t3, $t1, $t2     -> $t3 ($11) = 30 (tests EX/MEM & MEM/WB forwarding)
        dut.imem[2] = 32'h012A5820;
        // 3: sw   $t3, 0($zero)     -> dmem[0]   = 30
        dut.imem[3] = 32'hAC0B0000;
        // 4: lw   $t4, 0($zero)     -> $t4 ($12) = 30
        dut.imem[4] = 32'h8C0C0000;
        // 5: sub  $t5, $t4, $t1     -> $t5 ($13) = 20 (tests load-use STALL!)
        dut.imem[5] = 32'h01896822;
        // 6: beq  $t5, $t2, +1      -> taken! skips instr 7
        dut.imem[6] = 32'h11AA0001;
        // 7: addi $t6, $zero, 99    -> FLUSHED by branch
        dut.imem[7] = 32'h200E0063;
        // 8: addi $t7, $zero, 55    -> $t7 ($15) = 55
        dut.imem[8] = 32'h200F0037;

        rst = 1'b1;
        #15;
        rst = 1'b0;

        #200;

        $display("---- Simulation Results ----");
        $display("$t1 (reg 9)  = %0d (expected 10)", dut.regfile[9]);
        $display("$t2 (reg 10) = %0d (expected 20)", dut.regfile[10]);
        $display("$t3 (reg 11) = %0d (expected 30)", dut.regfile[11]);
        $display("$t4 (reg 12) = %0d (expected 30)", dut.regfile[12]);
        $display("$t5 (reg 13) = %0d (expected 20)", dut.regfile[13]);
        $display("$t6 (reg 14) = %0d (expected 0 - flushed)", dut.regfile[14]);
        $display("$t7 (reg 15) = %0d (expected 55)", dut.regfile[15]);
        $finish;
    end
endmodule