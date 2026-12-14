# 4-Bit Sequential Multiplier Using Repeated Addition

Modular RTL implementation and self-checking verification of a **4-bit unsigned sequential multiplier** (`top_mul_add`) using a repeated-addition architecture, cleanly partitioned into a synchronous datapath (`datapath_ma`) and a 4-state finite state machine controller (`controlpath_ma`).

> **New to the codebase or preparing to explain it?** Read the full layman-to-interview guide in [`DESIGN_WALKTHROUGH.md`](DESIGN_WALKTHROUGH.md) — covering cycle-by-cycle execution (`3 x 4`), why the dedicated `a_reg` fix was added, and interview Q&A.

---

## Key Highlights

- **Modular Datapath / Controlpath Architecture:** Clean separation between [`datapath_ma`](rtl/datapath_ma.v) and [`controlpath_ma`](rtl/controlpath_ma.v) coordinated via `start` / `done` handshake signals in [`top_mul_add`](rtl/top_mul_add.v).
- **Input Isolation During Computation:** Dedicated 4-bit multiplicand register (`a_reg`) and synchronous 4-bit down-counter (`cnt`) latch `a` and `b` during `INIT` (`cnt_clr = 1`), guaranteeing immune execution even if external inputs `a` or `b` change during `COMPUTE`.
- **Deterministic Latency (`b + 2` cycles):** Execution latency from `INIT` entry to `DONE_ST` assertion is `b + 2` clock cycles (1 `INIT` cycle + `b` accumulation cycles + 1 terminal-count check cycle), with `done` asserted as a clean single-cycle pulse.
- **Exhaustive Self-Checking Verification:** Verified with **269 / 269 passing tests (0 failures, 0 compile warnings under `iverilog -Wall`)** — covering directed corner cases (`0 x 0`, `0 x N`, `N x 0`, `1 x 1`, `15 x 15`), commutativity latency scaling, mid-computation input corruption, mid-run synchronous reset recovery, and an **exhaustive 256-vector sweep** over all `(a, b) in [0..15] x [0..15]`.

---

## Repository Structure

```text
4bit-sequential-multiplier/
├── .gitignore
├── README.md
├── DESIGN_WALKTHROUGH.md    # Detailed architecture walkthrough, cycle trace, bug-fix proof & Q&A
├── rtl/
│   ├── controlpath_ma.v     # 4-state FSM controller (IDLE, INIT, COMPUTE, DONE_ST)
│   ├── datapath_ma.v        # Dedicated a_reg, 4-bit down-counter, zero-extender, 8-bit accumulator
│   └── top_mul_add.v        # Top-level wrapper connecting datapath_ma and controlpath_ma
├── tb/
│   └── tb_top_mul_add.v     # Self-checking testbench (directed, input-stability, reset, 256 exhaustive)
└── sim/
    ├── run_sim.ps1          # Reproducible Windows PowerShell build & verify script
    ├── run_sim.sh           # Reproducible Linux/macOS build & verify script
    ├── sim_transcript.txt   # Verbatim Icarus Verilog log matching exact committed RTL & testbench
    ├── wave.vcd             # Full post-fix VCD dump (open in GTKWave: gtkwave sim/wave.vcd)
    ├── wave_2x3.png         # QuestaSim 2022.4 waveform capture (2 x 3 = 6, 5 x 4 = 20)
    ├── wave_0x10.png        # QuestaSim 2022.4 waveform capture (0 x 10 = 0 corner case)
    ├── wave_7x6.png         # QuestaSim 2022.4 waveform capture (7 x 6 = 42)
    └── wave_15x15.png       # QuestaSim 2022.4 waveform capture (15 x 15 = 225 max case)
```

---

## Architecture Overview

```mermaid
flowchart LR
    subgraph TOP ["top_mul_add"]
        direction LR
        subgraph DP ["datapath_ma"]
            AREG["4-bit Multiplicand Reg<br/>(a_reg)"]
            ZEXT["Zero Extender<br/>{4'b0000, a_reg}"]
            CNT["4-bit Down Counter<br/>(cnt)"]
            ZDET["Zero Detector<br/>(cnt == 0)"]
            ADD["8-bit Adder"]
            ACC["8-bit Accumulator<br/>(acc_reg)"]
            AREG --> ZEXT --> ADD
            ACC --> ADD --> ACC
            CNT --> ZDET
        end

        subgraph CTRL ["controlpath_ma (FSM)"]
            FSM["IDLE -> INIT -> COMPUTE -> DONE_ST"]
        end

        CTRL -- "acc_clr, acc_en, cnt_clr, cnt_en" --> DP
        ZDET -- "cnt_done" --> CTRL
    end

    A["a[3:0]"] --> AREG
    B["b[3:0]"] --> CNT
    START["start"] --> CTRL
    ACC --> PROD["prod[7:0]"]
    CTRL --> DONE["done"]
```

### Module Interfaces

| Module | File | Role |
| :--- | :--- | :--- |
| `top_mul_add` | [`rtl/top_mul_add.v`](rtl/top_mul_add.v) | Top-level integration of datapath and FSM controller with `start` / `done` handshake |
| `datapath_ma` | [`rtl/datapath_ma.v`](rtl/datapath_ma.v) | `a_reg` (4-bit), `cnt` (4-bit down-counter), `cnt_done` comparator, `{4'b0000, a_reg}` zero-extender, `acc_reg` (8-bit) |
| `controlpath_ma` | [`rtl/controlpath_ma.v`](rtl/controlpath_ma.v) | Synchronous 4-state FSM generating `acc_clr`, `acc_en`, `cnt_clr`, `cnt_en`, and `done` |

### Operand Capture Contract
Operands `a[3:0]` and `b[3:0]` must remain valid when `start` is sampled in `IDLE` through the subsequent `INIT` clock edge (`cnt_clr = 1`), where `a_reg <= a` and `cnt <= b` are synchronously registered. Throughout `COMPUTE` and `DONE_ST`, `cnt_clr = 0` holds both internal registers stable regardless of external input transitions.

---

## FSM Design & Latency Analysis

| State | Encoding (`state[1:0]`) | Condition | Next State | Control Signals Asserted |
| :--- | :---: | :--- | :--- | :--- |
| `IDLE` | `2'b00` | `start == 1'b1` | `INIT` | All control signals `0` |
| `IDLE` | `2'b00` | `start == 1'b0` | `IDLE` | All control signals `0` |
| `INIT` | `2'b01` | Unconditional | `COMPUTE` | `acc_clr = 1`, `cnt_clr = 1` |
| `COMPUTE` | `2'b10` | `cnt_done == 1'b0` | `COMPUTE` | `acc_en = 1`, `cnt_en = 1` |
| `COMPUTE` | `2'b10` | `cnt_done == 1'b1` | `DONE_ST` | `acc_en = 0`, `cnt_en = 0` |
| `DONE_ST` | `2'b11` | Unconditional | `IDLE` | `done = 1` (single-cycle pulse) |

### Execution Cycle Breakdown
Measured from entering `INIT` (right after `start` is accepted in `IDLE`) to `done == 1` in `DONE_ST`:
- **1 cycle** in `INIT` (clears `acc_reg` to `0`, latches `a_reg <= a` and `cnt <= b`)
- **`b` cycles** in `COMPUTE` with `cnt_done == 0` (accumulates `a_reg` `b` times while decrementing `cnt`)
- **1 cycle** in `COMPUTE` with `cnt_done == 1` (disables enables and transitions to `DONE_ST`)

$$\text{Execution Latency} = b + 2 \text{ clock cycles}$$

*(For `b = 0`, `cnt_done` is immediately `1` upon entering `COMPUTE`, completing in `0 + 2 = 2` cycles with `prod = 0`. Exploiting commutativity by placing the smaller operand on `b` reduces latency, e.g., `12 x 3` completes in `5` cycles vs. `14` cycles for `3 x 12`.)*

---

## Verification Results

All checks are executed in [`tb/tb_top_mul_add.v`](tb/tb_top_mul_add.v) and captured verbatim in [`sim/sim_transcript.txt`](sim/sim_transcript.txt).

| Verification Suite | Cases Checked | Result | Key Validations |
| :--- | :---: | :---: | :--- |
| **1. Directed Corner Cases** | 6 | **6 / 6 PASS** | `0x0`, `0x7`, `8x0`, `1x1`, `1x15`, `15x1` |
| **2. Maximum 8-Bit Boundary** | 1 | **1 / 1 PASS** | `15 x 15 = 225` in `17` cycles (no overflow) |
| **3. Commutativity Scaling** | 2 | **2 / 2 PASS** | `3 x 12` (`14` cycles) vs. `12 x 3` (`5` cycles) |
| **4. Mid-Run Input Isolation** | 2 | **2 / 2 PASS** | External `a,b` corrupted during `COMPUTE` (`3x4 -> 15x15`, `9x6 -> 0x0`); `a_reg` preserves exact product |
| **5. Sync Reset Recovery** | 2 | **2 / 2 PASS** | Mid-`COMPUTE` `rst=1` clears `prod=0, done=0`; subsequent `7x6=42` passes |
| **6. Exhaustive 4x4 Sweep** | 256 | **256 / 256 PASS** | Every `(a, b) in [0..15] x [0..15]` matches `a*b`, `b+2` cycles, and 1-cycle `done` pulse |
| **Total** | **269** | **269 / 269 PASS** | **`0` compile warnings (`iverilog -Wall`), `0` failures** |

### Waveforms (Mentor QuestaSim 2022.4)

Functional waveform captures taken directly in **Mentor QuestaSim 2022.4** (`Wave - Default`):

#### Corner & Standard Multiplication (`2 x 3 = 6`, `5 x 4 = 20`)
![QuestaSim 2x3 Waveform](sim/wave_2x3.png)

#### Zero-Operand Corner Case (`0 x 10 = 0`)
![QuestaSim 0x10 Waveform](sim/wave_0x10.png)

#### Maximum 8-Bit Product (`15 x 15 = 225`, `0xe1`)
![QuestaSim 15x15 Waveform](sim/wave_15x15.png)

> To inspect the post-`a_reg` input-isolation, reset-recovery, and 256-case exhaustive regression waveforms locally in **GTKWave**, run `gtkwave sim/wave.vcd`.

---

## How to Run Simulation

### Icarus Verilog (Automated Scripts)

**Windows (PowerShell):**
```powershell
.\sim\run_sim.ps1
```

**Linux / macOS:**
```bash
bash sim/run_sim.sh
```

**Manual `iverilog` + `vvp`:**
```bash
iverilog -Wall -o sim/sim_out.vvp rtl/datapath_ma.v rtl/controlpath_ma.v rtl/top_mul_add.v tb/tb_top_mul_add.v
vvp sim/sim_out.vvp
gtkwave sim/wave.vcd
```

### QuestaSim / ModelSim
```bash
vlib work
vlog rtl/datapath_ma.v rtl/controlpath_ma.v rtl/top_mul_add.v tb/tb_top_mul_add.v
vsim -c -do "run -all; quit" tb_top_mul_add
```

### Xilinx Vivado (XSim Batch Flow)
```bash
xvlog rtl/datapath_ma.v rtl/controlpath_ma.v rtl/top_mul_add.v tb/tb_top_mul_add.v
xelab tb_top_mul_add -s sim_snapshot
xsim sim_snapshot -runall
```
