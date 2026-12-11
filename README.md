# FPGA-Accelerated Level-3 Limit Order Book

A VHDL-based market-data processing and order-book engine developed on the AMD Kria KR260. The project investigates low-latency Ethernet ingestion, individual order tracking, price-level aggregation, best bid and offer (BBO) publication, and hardware performance measurement.

## Reported performance

| Metric | V048R2 | V049CR1 |
|---|---:|---:|
| Sustained order-book updates/s | 141,555 | 334,708 |
| Relative throughput | 1.00x | 2.36x |
| Mean processing latency (histogram estimate) | — | 1.671 µs |

Application clock: 125 MHz. The reported mean latency is a histogram-midpoint estimate for RX frame completion to commit, not the reciprocal of sustained throughput. These values are from prior project discussions; the original hardware CSVs and timing reports were not supplied for this repository. They are not fresh measurements from this package. V050R1 is the final RTL/constraint revision, focused on timing and CDC rather than a new throughput benchmark.

## Architecture

```mermaid
flowchart LR
    TX[Compressed market-data generator] --> MA[Ethernet MAC A]
    MA --> NET[Ethernet link]
    NET --> MB[Ethernet MAC B]
    MB --> FS[BRAM frame store]
    MB --> DEC[Streaming predecoder]
    FS --> CTRL[Feed-book controller]
    DEC --> CTRL
    CTRL --> OI[URAM order index]
    OI --> CTRL
    CTRL --> AD[Atomic delta engine]
    AD --> PL[Banked BRAM price levels and BBO cache]
    PL --> CTRL
    PL --> BBO[BBO publication and stock snapshots]
    CTRL --> PERF[Latency and performance monitors]
    BBO --> ILA[ILA debug instrumentation]
    PERF --> ILA
```

The diagram is a functional dataflow view, not a literal Vivado netlist. See [architecture and optimization notes](docs/architecture.md) and the [ILA probe guide](docs/ila.md).

## RTL optimization

- Hash-indexed order and price-level lookup reduces unnecessary scanning.
- Cached BBO state avoids full recalculation on updates that do not invalidate the cached best price.
- Banked BRAM parallelizes fallback price-level search.
- Pipelined byte replay and streaming predecode reduce serial buffering overhead.
- URAM read-ahead overlaps collision-chain traversal with order-ID comparison.
- Final reset qualification and scoped CDC constraints address implementation correctness.

## Repository layout

| Path | Purpose |
|---|---|
| `rtl/` | Final enabled design sources, grouped by function |
| `testbenches/unit/`, `integration/`, `equivalence/`, `stress/` | Self-checking VHDL verification |
| `testbenches/historical_rtl/`, `reference/` | Simulation-only dependencies; not part of final synthesis |
| `testbenches/catalog.csv` | Test IDs, source dependencies, revision caveats and expected pass markers |
| `scripts/build/` | Project creation, original pre-place hook and report export |
| `scripts/simulation/` | Isolated XSim runner and generated test manifest |
| `scripts/hardware/` | ILA inventory and diagnostic capture helper |
| `constraints/` | Final active XDC constraints |
| `ip/` | Original XCI configuration files for seven vendor IP definitions |
| `results/` | Reported performance and locations for original experimental evidence |
| `docs/` | Architecture, verification notes and source provenance |

## Build and verification

Requirements: Vivado 2024.1, XCK26 device support, KR260 SOM board definition (`xilinx.com:kr260_som:part0:1.1`), and required IP support/licensing. Part: `xck26-sfvc784-2LV-c`. Final top: `hft_v050_hft_top`.

Extract or clone into a writable directory. From the Vivado Tcl console (with no project open), substitute your repository path:

```tcl
set repo /path/to/FPGA-HFT-Order-Book
source [file join $repo scripts build create_project.tcl]
```

The script creates `build/vivado/HFT.xpr`, adds the final sources and IP, restores active constraint usage/order and the pre-place hook, and adds the retained final-source testbenches. It intentionally does not synthesize, implement or program hardware. Verify generated clock-IP XDC disable, IP status, compile order and constraints in Vivado before launching a build. Generated output is ignored by Git.

To run the default lean XSim regression, close the design project first:

```tcl
source [file join $repo scripts simulation run_tests.tcl]
```

For a specific test:

```tcl
set ::hft_selection {tb_hft_v049a1_fifo_equivalence tb_hft_v049c_order_chain}
source [file join $repo scripts simulation run_tests.tcl]
```

Each test gets an isolated simulation project so older entities cannot conflict with final RTL. The runner checks the test's own success marker and stops on failure. See [verification notes](docs/verification.md) for the historical revision caveats and full selection controls.

## Hardware and reproducibility

After implementing and manually programming the board with the matching debug probes, use the existing Ethernet test setup and inspect the ten ILA instances. The new capture helper collects immediate diagnostic snapshots; it does not reproduce the original sustained-load test automatically. See [ILA guide](docs/ila.md) and [results provenance](results/README.md).

The predecoder and frame store receive the RX stream in parallel; their completed-frame metadata and storage slots are claimed together.

All retained original HDL, XDC, XCI and the original hook are byte-preserved. Build/capture/regression scripts and documentation were newly prepared for this repository. Static source checks and archive integrity checks were performed; Vivado simulation, synthesis, implementation and hardware capture were not rerun here. See [source manifest](docs/source_manifest.csv) for SHA-256 provenance.

## GitHub language statistics

GitHub Linguist counts source bytes. `.gitattributes` includes VHDL and Tcl/XDC and excludes vendor IP configuration, generated test catalog and documentation/results. Historical simulation code is included as authored verification work, not final synthesis RTL. No language percentage has been artificially inflated.

## Licensing

No license was supplied with the project files. Review ownership, course publication rules, and AMD IP redistribution terms before making the repository public. A license has not been assigned automatically.
