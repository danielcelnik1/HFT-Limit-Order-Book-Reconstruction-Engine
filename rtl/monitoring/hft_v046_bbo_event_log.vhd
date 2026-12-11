-- SPDX-License-Identifier: MIT
-- VHDL-2008, same-clock BBO event journal. 64 coherent last-commit rows.
-- One row per BBO commit, and a circular scan interface for an existing ILA.
-- Replaces sampling sparse pulses with deterministic replay; bounded history.
-- No new CDC, reset on counters only (not inferred memory), no new vendor IP.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity hft_v046_bbo_event_log is
  generic (G_HISTORY_BITS : positive := 6);
  port (
    clk, rst : in std_logic;
    commit_valid : in std_logic;
    commit_seq : in std_logic_vector(31 downto 0);
    commit_symbol : in std_logic_vector(15 downto 0);
    commit_bid_valid, commit_ask_valid : in std_logic;
    commit_bid_price,commit_bid_qty : in std_logic_vector(31 downto 0);
    commit_ask_price,commit_ask_qty : in std_logic_vector(31 downto 0);
    scan_bid_price,scan_bid_qty : out std_logic_vector(31 downto 0);
    scan_ask_price,scan_ask_qty : out std_logic_vector(31 downto 0);
    scan_seq : out std_logic_vector(31 downto 0);
    scan_symbol : out std_logic_vector(15 downto 0);
    scan_flags, scan_index : out std_logic_vector(7 downto 0);
    event_count : out std_logic_vector(31 downto 0)
  );
end entity;

architecture rtl of hft_v046_bbo_event_log is
  constant C_DEPTH : positive := 2**G_HISTORY_BITS;
  -- Five 32-bit values + a 16-bit stock ID + two validity bits = 178
  constant C_WIDTH : positive := 178;
  type t_ram is array (0 to C_DEPTH-1) of std_logic_vector(C_WIDTH-1 downto 0);
  signal mem : t_ram;
  attribute ram_style : string;
  attribute ram_style of mem : signal is "block";
  signal wrptr, rdptr : unsigned(G_HISTORY_BITS-1 downto 0) := (others=>'0');
  signal count : unsigned(31 downto 0) := (others=>'0');
  signal occupied : natural range 0 to C_DEPTH := 0;
  signal rd_q : std_logic_vector(C_WIDTH-1 downto 0) := (others=>'0');
  signal rd_idx_q : unsigned(G_HISTORY_BITS-1 downto 0) := (others=>'0');
  signal rd_valid_q : std_logic := '0';
  signal mem_we : std_logic;
  signal write_row : std_logic_vector(C_WIDTH-1 downto 0);
begin
  assert G_HISTORY_BITS>=2 and G_HISTORY_BITS<=8
    report "BBO history depth must be 4..256" severity failure;
  -- row [177:146] sequence, [145:130] locate, [129:98] bid price,
  -- [97:66] bid qty, [65:34] ask price, [33:2] ask qty,
  -- [1]=bid valid, [0]=ask valid.
  write_row <= commit_seq & commit_symbol & commit_bid_price &
               commit_bid_qty & commit_ask_price & commit_ask_qty &
               commit_bid_valid & commit_ask_valid;
  mem_we <= commit_valid and not rst;

  -- Explicit simple-dual-port RAM (independent write and synchronous read).
  ram_proc : process(clk)
  begin
    if rising_edge(clk) then
      if mem_we='1' then
        mem(to_integer(wrptr)) <= write_row;
      end if;
      rd_q <= mem(to_integer(rdptr));
    end if;
  end process;

  ctrl : process(clk)
  begin
    if rising_edge(clk) then
      if rst='1' then
        wrptr <= (others=>'0');
        rdptr <= (others=>'0');
        rd_idx_q <= (others=>'0');
        rd_valid_q <= '0';
        occupied <= 0;
        count <= (others=>'0');
      else
        rd_idx_q <= rdptr;
        if occupied=C_DEPTH or to_integer(rdptr)<occupied then
          rd_valid_q <= '1';
        else
          rd_valid_q <= '0';
        end if;
        rdptr <= rdptr + 1;
        if commit_valid='1' then
          wrptr <= wrptr + 1;
          count <= count + 1;
          if occupied<C_DEPTH then occupied<=occupied+1; end if;
        end if;
      end if;
    end if;
  end process;

  scan_bid_price <= rd_q(129 downto 98) when rd_valid_q='1' else (others=>'0');
  scan_bid_qty   <= rd_q(97 downto 66)  when rd_valid_q='1' else (others=>'0');
  scan_ask_price <= rd_q(65 downto 34)  when rd_valid_q='1' else (others=>'0');
  scan_ask_qty   <= rd_q(33 downto 2)   when rd_valid_q='1' else (others=>'0');
  scan_seq       <= rd_q(177 downto 146) when rd_valid_q='1' else (others=>'0');
  scan_symbol    <= rd_q(145 downto 130) when rd_valid_q='1' else (others=>'0');
  scan_flags     <= ('1' & rd_q(1 downto 0) & "00000") when rd_valid_q='1' else (others=>'0');
  scan_index     <= std_logic_vector(resize(rd_idx_q,8));
  event_count    <= std_logic_vector(count);
end architecture;
