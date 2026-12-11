-- SPDX-License-Identifier: MIT
-- v0.4.5 coherent RX-clock-domain, three-stock BBO shadow bank.
-- Static laboratory association: 0x0042=AAPL, 0x0043=MSFT, 0x0044=NVDA.
-- Each stock holds its last committed quote and a per-stock update count.
-- One round-robin readout (one stable stock row per RX clock) minimizes ILA BRAM.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
entity hft_v045_bbo_snapshot_bank is
  port (
    clk, rst : in std_logic;
    commit_valid : in std_logic;
    commit_symbol : in std_logic_vector(15 downto 0);
    commit_bid_valid, commit_ask_valid : in std_logic;
    commit_bid_price, commit_bid_qty : in std_logic_vector(31 downto 0);
    commit_ask_price, commit_ask_qty : in std_logic_vector(31 downto 0);
    commit_seq : in std_logic_vector(31 downto 0);
    scan_symbol : out std_logic_vector(15 downto 0);
    scan_bid_price, scan_bid_qty : out std_logic_vector(31 downto 0);
    scan_ask_price, scan_ask_qty : out std_logic_vector(31 downto 0);
    scan_last_seq, scan_updates : out std_logic_vector(31 downto 0);
    scan_flags : out std_logic_vector(7 downto 0)
  );
end entity;
architecture rtl of hft_v045_bbo_snapshot_bank is
  type words is array(0 to 2) of std_logic_vector(31 downto 0);
  type flag_array is array(0 to 2) of std_logic_vector(2 downto 0);
  signal bidp, bidq, askp, askq, seqs, counts : words := (others=>(others=>'0'));
  signal flags : flag_array := (others=>(others=>'0'));
  signal scan_idx : natural range 0 to 2 := 0;
  signal unexpected_symbol_sticky : std_logic := '0';
  -- Register the entire diagnostic row together. The bank's small 3-to-1
  -- read multiplexers terminate at these FFs rather than at a routed ILA input.
  signal out_symbol : std_logic_vector(15 downto 0) := x"0042";
  signal out_bidp,out_bidq,out_askp,out_askq,out_seq,out_count : std_logic_vector(31 downto 0) := (others=>'0');
  signal out_flags : std_logic_vector(7 downto 0) := (others=>'0');
  function index_of(id : std_logic_vector(15 downto 0)) return integer is
  begin
    case id is
      when x"0042" => return 0;
      when x"0043" => return 1;
      when x"0044" => return 2;
      when others => return -1;
    end case;
  end function;
begin
  scan_symbol <= out_symbol;
  scan_bid_price <= out_bidp;
  scan_bid_qty <= out_bidq;
  scan_ask_price <= out_askp;
  scan_ask_qty <= out_askq;
  scan_last_seq <= out_seq;
  scan_updates <= out_count;
  -- [7] unknown stock commit seen; [6:3]=0; [2] ever committed;
  -- [1] bid valid; [0] ask valid.
  scan_flags <= out_flags;
  process(clk)
    variable ix : integer;
  begin
    if rising_edge(clk) then
      if rst='1' then
        scan_idx<=0;
        out_symbol<=x"0042";
        out_bidp<=(others=>'0');out_bidq<=(others=>'0');
        out_askp<=(others=>'0');out_askq<=(others=>'0');
        out_seq<=(others=>'0');out_count<=(others=>'0');
        out_flags<=(others=>'0');
        unexpected_symbol_sticky<='0';
        bidp<=(others=>(others=>'0'));
        bidq<=(others=>(others=>'0'));
        askp<=(others=>(others=>'0'));
        askq<=(others=>(others=>'0'));
        seqs<=(others=>(others=>'0'));
        counts<=(others=>(others=>'0'));
        flags<=(others=>(others=>'0'));
      else
        out_symbol<=std_logic_vector(to_unsigned(66+scan_idx,16));
        out_bidp<=bidp(scan_idx);out_bidq<=bidq(scan_idx);
        out_askp<=askp(scan_idx);out_askq<=askq(scan_idx);
        out_seq<=seqs(scan_idx);out_count<=counts(scan_idx);
        out_flags<=unexpected_symbol_sticky & "0000" & flags(scan_idx);
        if scan_idx=2 then scan_idx<=0; else scan_idx<=scan_idx+1;end if;
        if commit_valid='1' then
          ix:=index_of(commit_symbol);
          if ix<0 then
            unexpected_symbol_sticky<='1';
          else
            bidp(ix)<=commit_bid_price;
            bidq(ix)<=commit_bid_qty;
            askp(ix)<=commit_ask_price;
            askq(ix)<=commit_ask_qty;
            seqs(ix)<=commit_seq;
            counts(ix)<=std_logic_vector(unsigned(counts(ix))+1);
            flags(ix)<= '1' & commit_bid_valid & commit_ask_valid;
          end if;
        end if;
      end if;
    end if;
  end process;
end architecture;
