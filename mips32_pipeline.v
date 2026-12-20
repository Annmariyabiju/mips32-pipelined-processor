`timescale 1ns/1ps

module mips32_pipeline (
    input  wire        clk,
    input  wire        rst,
    output wire [31:0] pc_out,
    output wire [31:0] alu_result_out,
    output wire [31:0] wb_data_out
);

    // =========================================================================
    // Pipeline Registers
    // =========================================================================
    // IF/ID
    reg [31:0] if_id_pc_plus4, if_id_instr;

    // ID/EX
    reg        id_ex_reg_write, id_ex_mem_to_reg, id_ex_mem_read, id_ex_mem_write;
    reg        id_ex_alu_src, id_ex_reg_dst, id_ex_branch;
    reg [2:0]  id_ex_alu_ctrl;
    reg [31:0] id_ex_pc_plus4, id_ex_rd1, id_ex_rd2, id_ex_imm;
    reg [4:0]  id_ex_rs, id_ex_rt, id_ex_rd;

    // EX/MEM
    reg        ex_mem_reg_write, ex_mem_mem_to_reg, ex_mem_mem_read, ex_mem_mem_write;
    reg [31:0] ex_mem_alu_res, ex_mem_rd2;
    reg [4:0]  ex_mem_rd;

    // MEM/WB
    reg        mem_wb_reg_write, mem_wb_mem_to_reg;
    reg [31:0] mem_wb_read_data, mem_wb_alu_res;
    reg [4:0]  mem_wb_rd;

    // =========================================================================
    // 1. IF Stage (Instruction Fetch)
    // =========================================================================
    reg  [31:0] pc;
    wire [31:0] pc_plus4 = pc + 32'd4;
    wire [31:0] instr_if;
    wire        pc_src;
    wire [31:0] branch_target;
    wire        stall;

    // Instruction Memory (64 words)
    reg [31:0] imem [0:63];
    assign instr_if = imem[pc[7:2]];
    assign pc_out   = pc;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            pc <= 32'd0;
        end else if (pc_src) begin
            pc <= branch_target;
        end else if (!stall) begin
            pc <= pc_plus4;
        end
    end

    // IF/ID Register Update
    always @(posedge clk or posedge rst) begin
        if (rst || pc_src) begin
            if_id_pc_plus4 <= 32'd0;
            if_id_instr    <= 32'd0; // NOP
        end else if (!stall) begin
            if_id_pc_plus4 <= pc_plus4;
            if_id_instr    <= instr_if;
        end
    end

    // =========================================================================
    // 2. ID Stage (Instruction Decode & Register File)
    // =========================================================================
    wire [5:0]  opcode = if_id_instr[31:26];
    wire [4:0]  rs_id  = if_id_instr[25:21];
    wire [4:0]  rt_id  = if_id_instr[20:16];
    wire [4:0]  rd_id  = if_id_instr[15:11];
    wire [5:0]  funct  = if_id_instr[5:0];
    wire [31:0] imm_id = {{16{if_id_instr[15]}}, if_id_instr[15:0]};

    // Register File (32 x 32-bit)
    reg [31:0] regfile [0:31];
    wire [31:0] wb_data;
    wire [31:0] rd1_id = (rs_id == 5'd0) ? 32'd0 :
                         (mem_wb_reg_write && (mem_wb_rd == rs_id)) ? wb_data : regfile[rs_id];
    wire [31:0] rd2_id = (rt_id == 5'd0) ? 32'd0 :
                         (mem_wb_reg_write && (mem_wb_rd == rt_id)) ? wb_data : regfile[rt_id];

    // Writeback to Register File
    integer k;
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            for (k = 0; k < 32; k = k + 1)
                regfile[k] <= 32'd0;
        end else if (mem_wb_reg_write && (mem_wb_rd != 5'd0)) begin
            regfile[mem_wb_rd] <= wb_data;
        end
    end

    // Control Unit
    reg       c_reg_write, c_mem_to_reg, c_mem_read, c_mem_write;
    reg       c_alu_src, c_reg_dst, c_branch;
    reg [2:0] c_alu_ctrl;

    always @(*) begin
        c_reg_write  = 1'b0;
        c_mem_to_reg = 1'b0;
        c_mem_read   = 1'b0;
        c_mem_write  = 1'b0;
        c_alu_src    = 1'b0;
        c_reg_dst    = 1'b0;
        c_branch     = 1'b0;
        c_alu_ctrl   = 3'b010; // default ADD

        case (opcode)
            6'b000000: begin // R-type
                if (if_id_instr != 32'd0) begin
                    c_reg_write = 1'b1;
                    c_reg_dst   = 1'b1;
                    case (funct)
                        6'b100000: c_alu_ctrl = 3'b010; // ADD
                        6'b100010: c_alu_ctrl = 3'b110; // SUB
                        6'b100100: c_alu_ctrl = 3'b000; // AND
                        6'b100101: c_alu_ctrl = 3'b001; // OR
                        6'b101010: c_alu_ctrl = 3'b111; // SLT
                        default:   c_alu_ctrl = 3'b010;
                    endcase
                end
            end
            6'b001000: begin // ADDI
                c_reg_write = 1'b1;
                c_alu_src   = 1'b1;
                c_alu_ctrl  = 3'b010;
            end
            6'b100011: begin // LW
                c_reg_write  = 1'b1;
                c_mem_to_reg = 1'b1;
                c_mem_read   = 1'b1;
                c_alu_src    = 1'b1;
                c_alu_ctrl   = 3'b010;
            end
            6'b101011: begin // SW
                c_mem_write = 1'b1;
                c_alu_src   = 1'b1;
                c_alu_ctrl  = 3'b010;
            end
            6'b000100: begin // BEQ
                c_branch   = 1'b1;
                c_alu_ctrl = 3'b110; // SUB
            end
            default: ;
        endcase
    end

    // Load-Use Hazard Detection Unit
    assign stall = id_ex_mem_read &&
                   ((id_ex_rt == rs_id) || (id_ex_rt == rt_id)) &&
                   (id_ex_rt != 5'd0);

    // ID/EX Register Update
    always @(posedge clk or posedge rst) begin
        if (rst || stall || pc_src) begin
            id_ex_reg_write  <= 1'b0;
            id_ex_mem_to_reg <= 1'b0;
            id_ex_mem_read   <= 1'b0;
            id_ex_mem_write  <= 1'b0;
            id_ex_alu_src    <= 1'b0;
            id_ex_reg_dst    <= 1'b0;
            id_ex_branch     <= 1'b0;
            id_ex_alu_ctrl   <= 3'b000;
            id_ex_pc_plus4   <= 32'd0;
            id_ex_rd1        <= 32'd0;
            id_ex_rd2        <= 32'd0;
            id_ex_imm        <= 32'd0;
            id_ex_rs         <= 5'd0;
            id_ex_rt         <= 5'd0;
            id_ex_rd         <= 5'd0;
        end else begin
            id_ex_reg_write  <= c_reg_write;
            id_ex_mem_to_reg <= c_mem_to_reg;
            id_ex_mem_read   <= c_mem_read;
            id_ex_mem_write  <= c_mem_write;
            id_ex_alu_src    <= c_alu_src;
            id_ex_reg_dst    <= c_reg_dst;
            id_ex_branch     <= c_branch;
            id_ex_alu_ctrl   <= c_alu_ctrl;
            id_ex_pc_plus4   <= if_id_pc_plus4;
            id_ex_rd1        <= rd1_id;
            id_ex_rd2        <= rd2_id;
            id_ex_imm        <= imm_id;
            id_ex_rs         <= rs_id;
            id_ex_rt         <= rt_id;
            id_ex_rd         <= rd_id;
        end
    end

    // =========================================================================
    // 3. EX Stage (Execute & Data Forwarding)
    // =========================================================================
    reg [1:0] forward_a, forward_b;

    // Forwarding Unit
    always @(*) begin
        forward_a = 2'b00;
        forward_b = 2'b00;

        // EX hazard (from EX/MEM)
        if (ex_mem_reg_write && (ex_mem_rd != 5'd0) && (ex_mem_rd == id_ex_rs))
            forward_a = 2'b10;
        else if (mem_wb_reg_write && (mem_wb_rd != 5'd0) && (mem_wb_rd == id_ex_rs))
            forward_a = 2'b01;

        if (ex_mem_reg_write && (ex_mem_rd != 5'd0) && (ex_mem_rd == id_ex_rt))
            forward_b = 2'b10;
        else if (mem_wb_reg_write && (mem_wb_rd != 5'd0) && (mem_wb_rd == id_ex_rt))
            forward_b = 2'b01;
    end

    wire [31:0] alu_in1 = (forward_a == 2'b10) ? ex_mem_alu_res :
                          (forward_a == 2'b01) ? wb_data : id_ex_rd1;

    wire [31:0] forwarded_rd2 = (forward_b == 2'b10) ? ex_mem_alu_res :
                                (forward_b == 2'b01) ? wb_data : id_ex_rd2;

    wire [31:0] alu_in2 = id_ex_alu_src ? id_ex_imm : forwarded_rd2;

    // ALU
    reg [31:0] alu_res_ex;
    always @(*) begin
        case (id_ex_alu_ctrl)
            3'b000: alu_res_ex = alu_in1 & alu_in2;                          // AND
            3'b001: alu_res_ex = alu_in1 | alu_in2;                          // OR
            3'b010: alu_res_ex = alu_in1 + alu_in2;                          // ADD
            3'b110: alu_res_ex = alu_in1 - alu_in2;                          // SUB
            3'b111: alu_res_ex = ($signed(alu_in1) < $signed(alu_in2)) ? 32'd1 : 32'd0; // SLT
            default: alu_res_ex = 32'd0;
        endcase
    end

    wire [4:0] write_reg_ex = id_ex_reg_dst ? id_ex_rd : id_ex_rt;
    assign branch_target    = id_ex_pc_plus4 + (id_ex_imm << 2);
    assign pc_src           = id_ex_branch && (alu_res_ex == 32'd0);
    assign alu_result_out   = alu_res_ex;

    // EX/MEM Register Update
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            ex_mem_reg_write  <= 1'b0;
            ex_mem_mem_to_reg <= 1'b0;
            ex_mem_mem_read   <= 1'b0;
            ex_mem_mem_write  <= 1'b0;
            ex_mem_alu_res    <= 32'd0;
            ex_mem_rd2        <= 32'd0;
            ex_mem_rd         <= 5'd0;
        end else begin
            ex_mem_reg_write  <= id_ex_reg_write;
            ex_mem_mem_to_reg <= id_ex_mem_to_reg;
            ex_mem_mem_read   <= id_ex_mem_read;
            ex_mem_mem_write  <= id_ex_mem_write;
            ex_mem_alu_res    <= alu_res_ex;
            ex_mem_rd2        <= forwarded_rd2;
            ex_mem_rd         <= write_reg_ex;
        end
    end

    // =========================================================================
    // 4. MEM Stage (Data Memory Access)
    // =========================================================================
    reg [31:0] dmem [0:63];
    wire [31:0] read_data_mem = ex_mem_mem_read ? dmem[ex_mem_alu_res[7:2]] : 32'd0;

    always @(posedge clk) begin
        if (ex_mem_mem_write)
            dmem[ex_mem_alu_res[7:2]] <= ex_mem_rd2;
    end

    // MEM/WB Register Update
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            mem_wb_reg_write  <= 1'b0;
            mem_wb_mem_to_reg <= 1'b0;
            mem_wb_read_data  <= 32'd0;
            mem_wb_alu_res    <= 32'd0;
            mem_wb_rd         <= 5'd0;
        end else begin
            mem_wb_reg_write  <= ex_mem_reg_write;
            mem_wb_mem_to_reg <= ex_mem_mem_to_reg;
            mem_wb_read_data  <= read_data_mem;
            mem_wb_alu_res    <= ex_mem_alu_res;
            mem_wb_rd         <= ex_mem_rd;
        end
    end

    // =========================================================================
    // 5. WB Stage (Write Back)
    // =========================================================================
    assign wb_data     = mem_wb_mem_to_reg ? mem_wb_read_data : mem_wb_alu_res;
    assign wb_data_out = wb_data;

endmodule