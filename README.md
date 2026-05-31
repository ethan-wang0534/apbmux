# APB4 Mux

`apb_mux` is a parameterized APB4 one-master to multi-slave mux. It decodes the master address, selects one slave, forwards APB4 control/data signals, and returns the selected slave response to the master.

All module outputs are registered by `pclk_i` and reset by active-low `presetn_i`.

## Files

- `apb_mux.v`: synthesizable RTL.
- `tb_apb_mux.v`: basic simulation testbench.

## Parameters

| Parameter | Default | Description |
| --- | --- | --- |
| `ADDR_WIDTH` | `32` | APB address width. |
| `DATA_WIDTH` | `32` | APB data width. Must be a multiple of 8. |
| `SLAVE_NUM` | `4` | Number of downstream APB slaves. |
| `SLAVE_BASE_ADDR` | all zero | Flattened base address vector, one `ADDR_WIDTH` field per slave. |
| `SLAVE_ADDR_MASK` | all one | Flattened address mask vector, one `ADDR_WIDTH` field per slave. |

Address hit rule:

```verilog
(master_paddr_i & SLAVE_ADDR_MASK[i*ADDR_WIDTH +: ADDR_WIDTH]) ==
(SLAVE_BASE_ADDR[i*ADDR_WIDTH +: ADDR_WIDTH] &
 SLAVE_ADDR_MASK[i*ADDR_WIDTH +: ADDR_WIDTH])
```

If multiple address windows overlap, the lower slave index has priority. Avoid overlapping windows in normal integration.

## Interface

Master-side APB4 signals:

- Clock/reset: `pclk_i`, `presetn_i`
- Inputs: `master_paddr_i`, `master_psel_i`, `master_penable_i`, `master_pwrite_i`, `master_pwdata_i`, `master_pstrb_i`, `master_pprot_i`
- Outputs: `master_prdata_o`, `master_pready_o`, `master_pslverr_o`

Slave-side signals are flattened by slave index:

- Outputs: `paddr_o`, `psel_o`, `penable_o`, `pwrite_o`, `pwdata_o`, `pstrb_o`, `pprot_o`
- Inputs: `prdata_i`, `pready_i`, `pslverr_i`

For slave `i`, use these slices:

```verilog
paddr_o [i*ADDR_WIDTH +: ADDR_WIDTH]
pwdata_o[i*DATA_WIDTH +: DATA_WIDTH]
pstrb_o [i*(DATA_WIDTH/8) +: (DATA_WIDTH/8)]
pprot_o [i*3 +: 3]
prdata_i[i*DATA_WIDTH +: DATA_WIDTH]
psel_o[i]
penable_o[i]
pwrite_o[i]
pready_i[i]
pslverr_i[i]
```

## Decode Miss Behavior

When `master_psel_i` is asserted and no slave address window matches:

- No slave is selected.
- `master_pready_o` is asserted.
- `master_pslverr_o` is asserted.
- `master_prdata_o` returns zero.

This completes the APB transfer immediately and reports a decode error instead of hanging the master.

## Registered Timing

The mux is not a purely combinational interconnect. It samples a master setup phase, drives a registered slave setup phase, then drives a registered slave access phase. For a hit with `pready_i=1`, the master normally sees `master_pready_o=1` after the downstream access has been sampled, so the mux inserts wait cycles on the master side.

On reset:

- All slave selects and enables are cleared.
- `master_pready_o` is set to `1'b1`.
- `master_pslverr_o` and `master_prdata_o` are cleared.

## Example Address Map

This example creates four 4KB slave windows:

```verilog
apb_mux #(
    .ADDR_WIDTH(32),
    .DATA_WIDTH(32),
    .SLAVE_NUM(4),
    .SLAVE_BASE_ADDR({
        32'h0000_3000,
        32'h0000_2000,
        32'h0000_1000,
        32'h0000_0000
    }),
    .SLAVE_ADDR_MASK({
        32'hFFFF_F000,
        32'hFFFF_F000,
        32'hFFFF_F000,
        32'hFFFF_F000
    })
) u_apb_mux (
    .pclk_i(pclk),
    .presetn_i(presetn),
    // connect APB master and slave buses here
);
```

The rightmost field maps to slave index 0, matching Verilog packed vector slicing.

## Simulation

With Icarus Verilog:

```sh
iverilog -g2005-sv -o tb_apb_mux.vvp apb_mux.v tb_apb_mux.v
vvp tb_apb_mux.vvp
```

Expected output:

```text
PASS: tb_apb_mux
```
