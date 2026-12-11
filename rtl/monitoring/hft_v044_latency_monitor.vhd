-- SPDX-License-Identifier: MIT
-- Same-clock hardware measurement of RX frame completion -> BBO commit.
-- Per-event timestamp FIFO ensures bursts are correlated in order.
-- These are RX-frame-to-BBO cycles, NOT TX/wire-to-BBO total latency.
-- This block does not control feed, reset, or transmit logic.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
entity hft_v044_latency_monitor is
  generic (G_PENDING_BITS : positive := 4);
  port (
    clk, rst : in std_logic;
    frame_end, quote_commit : in std_logic;
    last_cycles, min_cycles, max_cycles : out std_logic_vector(31 downto 0);
    measured_count, rx_frame_count : out std_logic_vector(31 downto 0);
    pending_count, pending_peak : out std_logic_vector(7 downto 0);
    overflow_sticky, underflow_sticky : out std_logic
  );
end entity;
architecture rtl of hft_v044_latency_monitor is
  constant C_DEPTH : natural := 2**G_PENDING_BITS;
  type t_times is array (0 to C_DEPTH-1) of unsigned(31 downto 0);
  signal times : t_times;
  signal ticks, last_q, min_q, max_q, measured_q, rx_q : unsigned(31 downto 0) := (others=>'0');
  signal wptr, rptr : natural range 0 to C_DEPTH-1 := 0;
  signal pending, peak : natural range 0 to C_DEPTH := 0;
  signal overflow_q, underflow_q : std_logic := '0';
begin
  assert G_PENDING_BITS >= 1 and G_PENDING_BITS <= 5 severity failure;
  last_cycles<=std_logic_vector(last_q);
  min_cycles<=std_logic_vector(min_q);
  max_cycles<=std_logic_vector(max_q);
  measured_count<=std_logic_vector(measured_q);
  rx_frame_count<=std_logic_vector(rx_q);
  pending_count<=std_logic_vector(to_unsigned(pending,8));
  pending_peak<=std_logic_vector(to_unsigned(peak,8));
  overflow_sticky<=overflow_q;
  underflow_sticky<=underflow_q;

  process(clk)
    variable push, pop : natural range 0 to 1;
    variable next_pending : integer;
    variable dt : unsigned(31 downto 0);
  begin
    if rising_edge(clk) then
      if rst='1' then
        ticks<=(others=>'0');last_q<=(others=>'0');
        min_q<=(others=>'0');max_q<=(others=>'0');
        measured_q<=(others=>'0');rx_q<=(others=>'0');
        wptr<=0;rptr<=0;pending<=0;peak<=0;
        overflow_q<='0';underflow_q<='0';
      else
        ticks<=ticks+1;
        push:=0;pop:=0;
        if frame_end='1' then
          rx_q<=rx_q+1;
          if pending<C_DEPTH then
            push:=1;
            times(wptr)<=ticks;
            if wptr=C_DEPTH-1 then wptr<=0; else wptr<=wptr+1; end if;
          else
            overflow_q<='1';
          end if;
        end if;
        if quote_commit='1' then
          if pending>0 then
            pop:=1;
            dt:=ticks-times(rptr);
            last_q<=dt;
            if measured_q=to_unsigned(0,32) or dt<min_q then min_q<=dt; end if;
            if measured_q=to_unsigned(0,32) or dt>max_q then max_q<=dt; end if;
            measured_q<=measured_q+1;
            if rptr=C_DEPTH-1 then rptr<=0; else rptr<=rptr+1; end if;
          else
            underflow_q<='1';
          end if;
        end if;
        next_pending:=pending+push-pop;
        if next_pending>=0 and next_pending<=C_DEPTH then
          pending<=next_pending;
          if next_pending>peak then peak<=next_pending; end if;
        else
          overflow_q<='1';
        end if;
      end if;
    end if;
  end process;
end architecture;
