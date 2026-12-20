# 5-Stage Pipelined MIPS32 Processor in Verilog

A synthesizable **5-stage pipelined MIPS32 processor** implemented in Verilog HDL with full hazard handling (data forwarding, load-use stalling, and branch flushing).

## Pipeline Architecture
1. **IF (Instruction Fetch):** Program Counter (PC), instruction memory fetch, and branch target mux.
2. **ID (Instruction Decode):** Control unit, 32×32-bit register file, sign extension, and load-use hazard detection.
3. **EX (Execute):** 32-bit ALU (`ADD`, `SUB`, `AND`, `OR`, `SLT`), forwarding muxes (`EX/MEM` and `MEM/WB` → `EX`), and branch resolution.
4. **MEM (Memory Access):** Data memory read/write (`LW`, `SW`).
5. **WB (Write Back):** Writes ALU or memory result back to the register file.

## Simulation Results (GTKWave)
![MIPS32 Pipeline Waveform](MIPS32_Waveform.png)

## How to Run (Icarus Verilog & GTKWave)
```bash
iverilog -o mips32.vvp mips32_pipeline.v tb_mips32_pipeline.v
vvp mips32.vvp
gtkwave mips32_pipeline.vcd
