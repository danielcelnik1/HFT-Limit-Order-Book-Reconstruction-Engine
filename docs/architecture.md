# Architecture and optimization

## Main components

| Block | Source | Function |
|---|---|---|
| Top | `rtl/top/hft_v050_hft_top.vhd` | Integrates both Ethernet MACs, clocks, reset, application, traffic generator, book and debugging |
| Feed book | `rtl/order_book/hft_v049c_feed_book.vhd` | Coordinates ingress storage, decode and book operations |
| Frame store | `rtl/feed_handler/hft_v049a2b_frame_store.vhd` | Stores received frames in BRAM |
| Predecoder | `rtl/feed_handler/hft_v049a2_stream_predecode.vhd` | Decodes incoming data; final V049CR1 revision retains the earlier entity name |
| Order index | `rtl/order_book/hft_v049c_order_index.vhd` | Hash-indexed individual order records and linked collision chains |
| Atomic delta | `rtl/order_book/hft_v043_atomic_delta.vhd` | Converts old/new order state into price-level adjustments |
| Level book | `rtl/order_book/hft_v049b_level_book.vhd` | Aggregates price levels, uses cached BBO and parallel bank fallback |
| Monitoring | `rtl/monitoring/` | Latency, performance, stock snapshots, event log and telemetry |
| Market data | `rtl/market_data/` | Synthetic workload generation and recipe/ROM logic |
| Clocking/reset | `rtl/clocking_reset/` | Reset release, qualification, link gating and IDELAYCTRL reset |

The frame store and streaming predecoder ingest RX bytes concurrently. The feed-book controller claims the completed storage slot and pops the corresponding metadata on the same clock edge. The price-level table uses 16 banks with 256 total slots at the final `G_LEVEL_BITS=8` configuration.

The top uses 12-bit bucket and record addresses for the order book and a 4-bit pending-timestamp queue address for latency tracking. These are address widths, not a claim about usable capacity of every internal structure.

## Optimization sequence

| Iteration | Change | Verification example |
|---|---|---|
| V048/V048R2 | Indexed price levels and quote caching | `tb_hft_v048r2_matched_v047`, fast-path/full-level tests |
| V049A1 | BRAM FIFO byte read-ahead | `tb_hft_v049a1_fifo_equivalence` |
| V049A2 | Streaming message predecode | `tb_hft_v049a2_predecode` |
| V049A2B | Direct frame storage | `tb_hft_v049a2b_frame_store` |
| V049B | Parallel-banked price-level memory | `tb_hft_v049b_matched_v049a2b` |
| V049C | Order-index linked-record read-ahead | `tb_hft_v049c_order_chain` |
| V049CR1 | Final predecoder correction | `tb_hft_v049cr1_predecode_equivalence` |
| V050R1 | Reset and CDC closure | Final reset RTL and XDC files |

Earlier revision numbers remain in the final hierarchy when the underlying module did not need replacement. Historical comparison sources are isolated in `testbenches/historical_rtl/`; they are not added to the final project.
