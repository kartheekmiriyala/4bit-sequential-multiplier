# Design Walkthrough & Interview Study Guide: 4-Bit Sequential Multiplier

This guide explains the **4-bit unsigned sequential multiplier** (`top_mul_add`) from first principles—how the hardware works cycle by cycle, why each architectural decision was made, how the input-stability bug was caught and fixed, and how to walk someone through the design clearly in an interview or code review.

---

## 1. The Core Idea: Trading Area for Time

A combinational $4 \times 4$ array multiplier uses many adders in parallel to compute $A \times B$ in a single clock cycle, consuming larger silicon area. A **sequential multiplier using repeated addition** computes the exact same result using **only one 8-bit adder** by adding the multiplicand $A$ to an accumulator $B$ times:

$$A \times B = \underbrace{A + A + \cdots + A}_{B \text{ times}}$$

* **Best-case / minimum hardware:** 1 adder, 1 down-counter, 1 multiplicand register, 1 accumulator, and a 4-state FSM.
* **Width sizing:** Maximum unsigned 4-bit inputs are $15 \times 15 = 225$. Since $2^8 - 1 = 255 \ge 225$, an **8-bit accumulator** (`acc_reg[7:0]`) holds every possible product without overflow.

---

## 2. Datapath & Controlpath Split

Hardware systems separate **what manipulates data** (**Datapath**) from **what decides when things happen** (**Controlpath**).

```text
                    +-------------------------------------------+
                    |                top_mul_add                |
                    |                                           |
   a[3:0] --------->|---> [a_reg] ---> zero-ext ---> (+)        |
   b[3:0] --------->|---> [cnt]                      |  ^       |
                    |       |                        v  |       |
                    |       +--> (cnt == 0)       [acc_reg] --->|---> prod[7:0]
                    |              |                            |
                    |          cnt_done                         |
                    |              |                            |
                    |              v                            |
   start ---------->|---> [ controlpath_ma (4-state FSM) ] ---->|---> done
                    |       |    |     |      |                 |
                    |   acc_clr acc_en cnt_clr cnt_en           |
                    +-------------------------------------------+
```

### Datapath ([`rtl/datapath_ma.v`](rtl/datapath_ma.v))
1. **Dedicated Multiplicand Register (`a_reg[3:0]`):** Captures `a` when `cnt_clr == 1` (`INIT`), then holds it steady for the entire multiplication.
2. **Zero-Extender (`a_out[7:0]`):** Pads `a_reg` with four leading zeros (`{4'b0000, a_reg}`) so a 4-bit operand can be added cleanly to the 8-bit accumulator.
3. **Down-Counter (`cnt[3:0]`):** Loads `b` when `cnt_clr == 1` (`INIT`) and decrements by `1` on each clock edge where `cnt_en == 1`.
4. **Zero Detector (`cnt_done`):** Combinational comparator `(cnt == 4'b0000)` that signals the controller when all $B$ additions are complete.
5. **Accumulator (`acc_reg[7:0]`):** Reset to `8'd0` on `rst` or `acc_clr`; adds `a_out` each cycle when `acc_en == 1`.

### Controlpath ([`rtl/controlpath_ma.v`](rtl/controlpath_ma.v))
A synchronous Moore-style 4-state FSM (`IDLE`, `INIT`, `COMPUTE`, `DONE_ST`):
- **`IDLE` (`2'b00`):** Waits for `start == 1`.
- **`INIT` (`2'b01`):** Asserts `acc_clr = 1` and `cnt_clr = 1` for one cycle so the next rising clock edge clears `acc_reg`, loads `a_reg <= a`, and loads `cnt <= b`, while moving unconditionally to `COMPUTE`.
- **`COMPUTE` (`2'b10`):**
  - While `cnt_done == 0`: asserts `acc_en = 1` and `cnt_en = 1` (adds `a_reg`, decrements `cnt`).
  - Once `cnt_done == 1`: deasserts `acc_en = 0` and `cnt_en = 0` immediately (so no extra addition happens!) and transitions to `DONE_ST`.
- **`DONE_ST` (`2'b11`):** Pulses `done = 1` for a single clock cycle, then returns unconditionally to `IDLE`.

---

## 3. Cycle-by-Cycle Walkthrough (`3 x 4 = 12`)

Let's trace `a = 3`, `b = 4` clock edge by clock edge:

| Cycle (from `INIT`) | Current State | Control Asserted | `a_reg` (after edge) | `cnt` (after edge) | `acc_reg` / `prod` (after edge) | `done` |
| :---: | :---: | :--- | :---: | :---: | :---: | :---: |
| *(Pre-`INIT`)* | `IDLE` | `start = 1` sampled | `prev` | `0` | `prev` | `0` |
| **1** | `INIT` | `acc_clr=1`, `cnt_clr=1` | **`3`** | **`4`** | **`0`** | `0` |
| **2** | `COMPUTE` | `acc_en=1`, `cnt_en=1` (`cnt!=0`) | `3` | `3` | `3` | `0` |
| **3** | `COMPUTE` | `acc_en=1`, `cnt_en=1` (`cnt!=0`) | `3` | `2` | `6` | `0` |
| **4** | `COMPUTE` | `acc_en=1`, `cnt_en=1` (`cnt!=0`) | `3` | `1` | `9` | `0` |
| **5** | `COMPUTE` | `acc_en=1`, `cnt_en=1` (`cnt!=0`) | `3` | **`0`** | **`12`** | `0` |
| **6** | `COMPUTE` | `cnt_done==1` -> enables `0` | `3` | `0` | `12` | **`1`** *(enters `DONE_ST`)* |
| *(Next)* | `DONE_ST` | `done = 1` -> returns to `IDLE` | `3` | `0` | `12` | `0` *(back in `IDLE`)* |

**Why the latency formula is `b + 2` cycles:**
* **1 cycle** in `INIT` (loading `a_reg`, `cnt`, clearing `acc_reg`),
* **`b` cycles** in `COMPUTE` performing the `b` repeated additions (`4` cycles above),
* **1 cycle** in `COMPUTE` where `cnt_done == 1` is seen and the FSM transitions into `DONE_ST`.
* Total = **`1 + b + 1 = b + 2` clock cycles** (`4 + 2 = 6` cycles for `3 x 4`).

**Special Case (`b = 0`, e.g., `8 x 0 = 0`):**
In `INIT`, `cnt` loads `0` and `acc_reg` clears to `0`. Upon entering `COMPUTE`, `cnt_done` is immediately `1`, so `acc_en` and `cnt_en` remain `0` and the FSM steps straight into `DONE_ST` in `0 + 2 = 2` cycles with `prod = 0`.

---

## 4. Engineering Fix: Why `a_reg` Matters

### The Original Vulnerability
In the initial draft of `datapath_ma`, the zero-extender read the external input port `a` directly:
```verilog
// BUGGY: direct combinational wire from primary input `a`
assign a_out = {4'b0000, a};
```
If external logic drove `a = 3, b = 4` to start a multiplication and then changed `a` to `15` on cycle 2 (for instance, preparing the next transaction on a shared bus), the accumulator added `15` instead of `3`, yielding a corrupted product (`3 + 15 + 15 + 15 = 48` instead of `12`)!

### The Rectified Hardware & Proof
Adding `reg [3:0] a_reg;` updated only when `cnt_clr == 1` (`INIT`) freezes the multiplicand internally alongside `cnt <= b`:
```verilog
reg [3:0] a_reg;
always @(posedge clk) begin
    if (rst)
        a_reg <= 4'b0000;
    else if (cnt_clr)
        a_reg <= a;
end
assign a_out = {4'b0000, a_reg};
```
In [`tb/tb_top_mul_add.v`](tb/tb_top_mul_add.v), `run_test_input_change` intentionally corrupts `a` and `b` right after `INIT` (e.g., driving `a=15, b=15` mid-way through `3 x 4`). In simulation (`sim/sim_transcript.txt` and `sim/wave.vcd` viewed in GTKWave), `u_dp.a_reg` stays locked at `3` and the output completes cleanly as `12` in `6` cycles.

---

## 5. How the Self-Checking Testbench Verifies Everything

Rather than inspecting waveforms by eye alone, [`tb/tb_top_mul_add.v`](tb/tb_top_mul_add.v) computes golden expectations in Verilog (`expected_prod = a_in * b_in`, `expected_cycles = b_in + 2`) and checks **product value, exact cycle count, and single-cycle `done` pulse clearance** across 269 total runs:

1. **Corner Cases (`6/6`):** `0x0`, `0x7`, `8x0`, `1x1`, `1x15`, `15x1`.
2. **8-Bit Boundary (`1/1`):** `15x15 = 225` (proving no accumulator wrap-around).
3. **Commutativity (`2/2`):** `3x12` (`14` cycles) vs `12x3` (`5` cycles) — proving smaller-$B$ operand ordering reduces latency by 2.8x.
4. **Input Stability (`2/2`):** External `a, b` mutated mid-`COMPUTE` (`3x4 -> 15x15`, `9x6 -> 0x0`).
5. **Synchronous Reset Recovery (`2/2`):** `rst` asserted mid-`COMPUTE` immediately clears `prod=0` and `done=0`, followed by an error-free `7x6 = 42` run.
6. **Exhaustive Sweep (`256/256`):** Loops through every combination `a = 0..15, b = 0..15` with zero mismatches.

---

## 6. Quick Interview Q&A Reference

* **Q: Why did you separate `datapath_ma` and `controlpath_ma` instead of putting everything in one `always` block?**
  * *A:* Clean separation keeps data-width scaling (e.g., upgrading from 4-bit to 8-bit operands) isolated to `datapath_ma` while keeping the FSM (`controlpath_ma`) untouched, and makes synthesis timing analysis and formal verification cleaner.
* **Q: What happens if external inputs `a` or `b` change during multiplication?**
  * *A:* Both `a` and `b` are latched on the `INIT` edge (`cnt_clr = 1`) into `a_reg` and `cnt`. During `COMPUTE` and `DONE_ST`, `cnt_clr` is low, so external changes cannot corrupt the active calculation.
* **Q: Notice in `INIT`, `cnt_clr` is high one cycle after `start` is sampled—what is the input-hold requirement?**
  * *A:* External `a` and `b` must remain valid while `start` is sampled in `IDLE` and through the `INIT` clock edge (1 cycle later). If single-cycle `start`-only sampling were required, `a_reg` and `cnt` would instead be latched directly on `state == IDLE && start` (Mealy load), which is a 2-line change.
* **Q: How could you make this multiplier faster without switching to a fully combinational array?**
  * *A:* Two ways: (1) exploit commutativity in hardware by swapping `a` and `b` at load time so the smaller operand always drives `cnt` (capping max cycles at `min(a,b)+2`), or (2) replace repeated addition with a **shift-and-add** datapath, reducing worst-case latency from $O(2^N)$ cycles ($17$) down to $O(N)$ cycles ($4$-$6$).
