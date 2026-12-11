-- Standalone self-checking VHDL-2008 monitor regression.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use std.textio.all;

entity tb_hft_v048r2_perf_monitor is
end entity;

architecture tb of tb_hft_v048r2_perf_monitor is
    signal clk : std_logic := '0';
    signal rst : std_logic := '1';
    signal lookup_valid, fast, fallback, accepted, completed, latency_valid : std_logic := '0';
    signal latency : unsigned(31 downto 0) := (others => '0');
    signal fifo : unsigned(7 downto 0) := (others => '0');
    signal lookups, fasts, fallbacks, unclassified, accepted_count, completed_count : unsigned(31 downto 0);
    signal sample_count, lat_min, lat_max : unsigned(31 downto 0);
    signal highwater : unsigned(7 downto 0);
    signal hist : std_logic_vector(511 downto 0);
    signal violation, saturated : std_logic;
begin
    clk <= not clk after 5 ns;
    dut: entity work.hft_v048r2_perf_monitor
        port map (
            clk_i => clk, rst_i => rst,
            lookup_valid_i => lookup_valid, lookup_fast_i => fast,
            lookup_fallback_i => fallback,
            accepted_event_i => accepted, completed_event_i => completed,
            latency_valid_i => latency_valid, latency_cycles_i => latency,
            fifo_occupancy_i => fifo,
            lookup_count_o => lookups, fast_count_o => fasts,
            fallback_count_o => fallbacks, unclassified_count_o => unclassified,
            accepted_count_o => accepted_count, completed_count_o => completed_count,
            latency_samples_o => sample_count, latency_min_cycles_o => lat_min,
            latency_max_cycles_o => lat_max, fifo_high_water_o => highwater,
            latency_hist_flat_o => hist, path_violation_o => violation,
            counter_saturated_o => saturated);
    stimulus: process
        file f : text; variable l : line;
    begin
        wait until rising_edge(clk);
        wait for 1 ns;
        assert lookups = to_unsigned(0, 32) report "reset did not clear" severity failure;
        wait until falling_edge(clk);
        rst <= '0'; lookup_valid <= '1'; fast <= '1'; accepted <= '1';
        latency_valid <= '1'; latency <= to_unsigned(0, 32); fifo <= to_unsigned(2, 8);
        wait until rising_edge(clk); wait for 1 ns;
        assert lookups = to_unsigned(1, 32) and fasts = to_unsigned(1,32)
            report "fast count wrong" severity failure;
        assert lat_min = to_unsigned(0,32) and sample_count = to_unsigned(1,32)
            report "initial latency sample wrong" severity failure;
        wait until falling_edge(clk);
        lookup_valid <= '1'; fast <= '0'; fallback <= '1'; accepted <= '0';
        completed <= '1'; latency <= to_unsigned(1,32); fifo <= to_unsigned(5,8);
        wait until rising_edge(clk); wait for 1 ns;
        assert lookups = to_unsigned(2,32) and fallbacks = to_unsigned(1,32)
            report "fallback count wrong" severity failure;
        assert highwater = to_unsigned(5,8) report "highwater wrong" severity failure;
        wait until falling_edge(clk);
        lookup_valid <= '1'; fast <= '1'; fallback <= '1';
        completed <= '0'; latency <= to_unsigned(3,32); fifo <= to_unsigned(1,8);
        wait until rising_edge(clk); wait for 1 ns;
        assert unclassified = to_unsigned(1,32) and violation = '1'
            report "invalid classification not detected" severity failure;
        assert sample_count = to_unsigned(3,32) and lat_max = to_unsigned(3,32)
            report "latency extrema wrong" severity failure;
        assert unsigned(hist(31 downto 0)) = to_unsigned(1,32)
            report "zero-cycle histogram wrong" severity failure;
        assert unsigned(hist(63 downto 32)) = to_unsigned(1,32)
            report "one-cycle histogram wrong" severity failure;
        assert unsigned(hist(95 downto 64)) = to_unsigned(1,32)
            report "two-to-three-cycle histogram wrong" severity failure;
        assert accepted_count = to_unsigned(1,32) and completed_count = to_unsigned(1,32)
            report "event counts wrong" severity failure;
        assert saturated = '0' report "unexpected saturation" severity failure;
        wait until falling_edge(clk);
        lookup_valid <= '0'; fast <= '0'; fallback <= '0'; latency_valid <= '0';
        wait until rising_edge(clk); wait for 1 ns;
        assert sample_count = to_unsigned(3,32) report "spurious sample" severity failure;
        wait until falling_edge(clk);
        rst <= '1';
        wait until rising_edge(clk); wait for 1 ns;
        assert lookups = to_unsigned(0,32) and violation = '0'
            report "reset failed after traffic" severity failure;
        assert unsigned(hist(95 downto 64)) = to_unsigned(0,32)
            report "histogram reset failed" severity failure;
        file_open(f,"HFT_V048R2_MONITOR_PASS.flag",write_mode);
        write(l,string'("PASS HFT_V048R2_MONITOR"));writeline(f,l);file_close(f);
        report "HFT_V048R2_MONITOR_TB_PASS" severity note;
        finish;
    end process;
end architecture;
