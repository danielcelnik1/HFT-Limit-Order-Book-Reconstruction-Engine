# Hardware debug guide

The final top has ten ILA instances, sharing three configured ILA IP definitions. The probe mapping below is based on the port maps in `rtl/top/hft_v050_hft_top.vhd`.

| ILA instance | Representative signals |
|---|---|
| `u_ila_phy` | `a_id1`, `b_id1`, PHY status, link flags |
| `u_ila_tx` | `feed_tx_count`, `feed_tx_seq`, `feed_tx_bytes`, ready/valid/last |
| `u_ila_rx` | `feed_seen`, `feed_accepted`, `feed_ignored`, RX error frames |
| `u_ila_map` | `map_requests`, `map_locate`, `map_ticker`, mapping flags |
| `u_ila_fifo` | `fifo_frames_in`, `fifo_frames_out`, `fifo_high_watermark` |
| `u_ila_book` | `book_completed`, `book_active`, `feed_messages`, fatal/reason |
| `u_ila_bbo` | `event_bp`, `event_bq`, `event_ap`, `event_aq`, `event_sym`, `event_seq` |
| `u_ila_stocks` | `scan_bp`, `scan_bq`, `scan_ap`, `scan_aq`, `scan_stock` |
| `u_ila_latency` | `lat_last`, `lat_max`, `lat_min`, `lat_commits`, `lat_rx_frames`, `lat_peak` |
| `u_ila_perf` | fast/fallback counts, histogram word/slot, accepted/sample counters |

## Diagnostic capture

Manually program the correct bitstream and load the matching LTX in Vivado Hardware Manager. Select the KR260 target and set the JTAG frequency to 2 MHz. Source the helper:

```tcl
source [file join $repo scripts hardware capture_ila.tcl]
hft_ila_inventory
hft_capture_ila u_ila_perf
```

The helper arms a single ILA with an immediate trigger, waits up to one minute, and exports a CSV to the ignored `build/` directory. It never programs the FPGA or changes VIO/traffic configuration. Immediate captures are diagnostic, not a reconstruction of the original endurance workload. Save selected genuine captures under `results/ila/` with firmware version, traffic configuration, trigger settings and sample clock.

## Performance interpretation

Throughput is the number of committed events divided by elapsed measurement time; for a 125 MHz measurement clock this is `delta_commits * 125e6 / delta_cycles`. Use the appropriate clock and coherent counter snapshots. Average latency can be approximated as the histogram-count-weighted midpoint of each occupied bin multiplied by 8 ns, with care for the terminal bin and saturation. The performance ILA scans histogram slots; reconstruct a coherent histogram rather than summing repeated samples. The original capture window and traffic settings are not present in the uploaded sources.
