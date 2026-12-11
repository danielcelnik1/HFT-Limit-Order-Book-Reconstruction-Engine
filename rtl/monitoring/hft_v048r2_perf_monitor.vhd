-- V048R2 validation-only performance monitor leaf (UNINTEGRATED).
-- VHDL-2008, single synchronous clock domain. Does not modify the datapath.
-- VALID signals must be single-cycle, clock-domain aligned to clk_i.
-- Do not instantiate until correct source timing and event association are checked.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity hft_v048r2_perf_monitor is
    port (
        clk_i                  : in  std_logic;
        rst_i                  : in  std_logic;
        lookup_valid_i         : in  std_logic;
        lookup_fast_i          : in  std_logic;
        lookup_fallback_i      : in  std_logic;
        accepted_event_i       : in  std_logic;
        completed_event_i      : in  std_logic;
        latency_valid_i        : in  std_logic;
        latency_cycles_i       : in  unsigned(31 downto 0);
        fifo_occupancy_i       : in  unsigned(7 downto 0);
        lookup_count_o         : out unsigned(31 downto 0);
        fast_count_o           : out unsigned(31 downto 0);
        fallback_count_o       : out unsigned(31 downto 0);
        unclassified_count_o   : out unsigned(31 downto 0);
        accepted_count_o       : out unsigned(31 downto 0);
        completed_count_o      : out unsigned(31 downto 0);
        latency_samples_o      : out unsigned(31 downto 0);
        latency_min_cycles_o   : out unsigned(31 downto 0);
        latency_max_cycles_o   : out unsigned(31 downto 0);
        fifo_high_water_o      : out unsigned(7 downto 0);
        -- hist_flat[31:0] = zero-cycle bin; [63:32] = one cycle;
        -- bin 2 = 2..3 cycles, bin 3 = 4..7; bin 15 >= 16384 cycles.
        latency_hist_flat_o    : out std_logic_vector(511 downto 0);
        path_violation_o       : out std_logic;
        counter_saturated_o    : out std_logic
    );
end entity;

architecture rtl of hft_v048r2_perf_monitor is
    subtype count_t is unsigned(31 downto 0);
    type hist_t is array(0 to 15) of count_t;
    constant ZERO32 : count_t := (others => '0');
    constant ONES32 : count_t := (others => '1');
    signal histogram : hist_t := (others => ZERO32);
    signal lookup_count, fast_count, fallback_count, unclassified_count : count_t := ZERO32;
    signal accepted_count, completed_count, sample_count : count_t := ZERO32;
    signal min_lat : count_t := ONES32;
    signal max_lat : count_t := ZERO32;
    signal high_water : unsigned(7 downto 0) := (others => '0');
    signal path_violation, overflow_flag : std_logic := '0';

    function sat_inc(v : count_t) return count_t is
    begin
        if v = ONES32 then
            return v;
        else
            return v + 1;
        end if;
    end function;

    function latency_bin(v : count_t) return natural is
    begin
        for j in 31 downto 0 loop
            if v(j) = '1' then
                if j >= 14 then
                    return 15;
                else
                    return j + 1;
                end if;
            end if;
        end loop;
        return 0;
    end function;
begin
    lookup_count_o       <= lookup_count;
    fast_count_o         <= fast_count;
    fallback_count_o     <= fallback_count;
    unclassified_count_o <= unclassified_count;
    accepted_count_o     <= accepted_count;
    completed_count_o    <= completed_count;
    latency_samples_o    <= sample_count;
    latency_min_cycles_o <= min_lat when sample_count /= ZERO32 else ZERO32;
    latency_max_cycles_o <= max_lat;
    fifo_high_water_o    <= high_water;
    path_violation_o     <= path_violation;
    counter_saturated_o  <= overflow_flag;

    histogram_outputs: for i in 0 to 15 generate
        latency_hist_flat_o((i+1)*32-1 downto i*32) <= std_logic_vector(histogram(i));
    end generate;

    process(clk_i)
        variable bin_num : natural range 0 to 15;
    begin
        if rising_edge(clk_i) then
            if rst_i = '1' then
                histogram <= (others => ZERO32);
                lookup_count <= ZERO32;
                fast_count <= ZERO32;
                fallback_count <= ZERO32;
                unclassified_count <= ZERO32;
                accepted_count <= ZERO32;
                completed_count <= ZERO32;
                sample_count <= ZERO32;
                min_lat <= ONES32;
                max_lat <= ZERO32;
                high_water <= (others => '0');
                path_violation <= '0';
                overflow_flag <= '0';
            else
                if fifo_occupancy_i > high_water then
                    high_water <= fifo_occupancy_i;
                end if;
                if lookup_valid_i = '1' then
                    if lookup_count = ONES32 then overflow_flag <= '1'; end if;
                    lookup_count <= sat_inc(lookup_count);
                    if lookup_fast_i = '1' and lookup_fallback_i = '0' then
                        if fast_count = ONES32 then overflow_flag <= '1'; end if;
                        fast_count <= sat_inc(fast_count);
                    elsif lookup_fast_i = '0' and lookup_fallback_i = '1' then
                        if fallback_count = ONES32 then overflow_flag <= '1'; end if;
                        fallback_count <= sat_inc(fallback_count);
                    else
                        if unclassified_count = ONES32 then overflow_flag <= '1'; end if;
                        unclassified_count <= sat_inc(unclassified_count);
                        path_violation <= '1';
                    end if;
                elsif lookup_fast_i = '1' or lookup_fallback_i = '1' then
                    -- Path classification must never be asserted without lookup_valid.
                    path_violation <= '1';
                end if;
                if accepted_event_i = '1' then
                    if accepted_count = ONES32 then overflow_flag <= '1'; end if;
                    accepted_count <= sat_inc(accepted_count);
                end if;
                if completed_event_i = '1' then
                    if completed_count = ONES32 then overflow_flag <= '1'; end if;
                    completed_count <= sat_inc(completed_count);
                end if;
                if latency_valid_i = '1' then
                    if sample_count = ONES32 then overflow_flag <= '1'; end if;
                    sample_count <= sat_inc(sample_count);
                    if latency_cycles_i < min_lat then min_lat <= latency_cycles_i; end if;
                    if latency_cycles_i > max_lat then max_lat <= latency_cycles_i; end if;
                    bin_num := latency_bin(latency_cycles_i);
                    if histogram(bin_num) = ONES32 then overflow_flag <= '1'; end if;
                    histogram(bin_num) <= sat_inc(histogram(bin_num));
                end if;
            end if;
        end if;
    end process;
end architecture;
