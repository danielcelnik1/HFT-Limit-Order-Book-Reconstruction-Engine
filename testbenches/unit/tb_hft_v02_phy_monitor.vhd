-- SPDX-License-Identifier: MIT
-- VHDL-2008 behavioral DP83867 response model for a PHY monitor.
-- Tests reset, IDs, 1Gb/full link recognition, subsequent link loss.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use std.env.all;

entity tb_hft_v02_phy_monitor is end entity;
architecture test of tb_hft_v02_phy_monitor is
  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal phy_reset_n, mdc, mdi, mdo, moe : std_logic;
  signal id1, id2, sts : std_logic_vector(15 downto 0);
  signal id_ok, link, gig, valid_sts : std_logic;
  signal errs : std_logic_vector(15 downto 0);
  signal polls : std_logic_vector(31 downto 0);
  signal phy_drive : std_logic := '1';
  signal phy_link : std_logic := '1';
  signal bit_idx : integer range 0 to 63 := 63;
  signal framebits : std_logic_vector(63 downto 0) := (others => '1');
  signal reply_word : std_logic_vector(15 downto 0) := (others => '1');
begin
  clk <= not clk after 10 ns;
  mdi <= mdo when moe = '1' else phy_drive;

  dut: entity work.hft_v02_phy_monitor
    generic map(G_CLK_HZ => 50000000, G_MDC_TARGET_HZ => 1000000,
                G_PHY_ADDR => 2, G_RESET_HOLD_CYCLES => 8,
                G_SETTLE_CYCLES => 8, G_POLL_CYCLES => 50)
    port map(clk=>clk, rst=>rst, phy_reset_n=>phy_reset_n,
             mdc=>mdc, mdio_i=>mdi, mdio_o=>mdo, mdio_oe=>moe,
             id1_o=>id1, id2_o=>id2, physts_o=>sts, phy_id_ok=>id_ok,
             link_up=>link, link_1000_full=>gig, status_valid=>valid_sts,
             mdio_error_count=>errs, poll_count=>polls);

  -- Decode every 64-bit Clause 22 transaction, MSB first.
  process(mdc)
  begin
    if rising_edge(mdc) then
      framebits(bit_idx) <= mdi;
      if bit_idx = 0 then bit_idx <= 63;
      else bit_idx <= bit_idx - 1; end if;
    end if;
  end process;

  process(mdc)
  begin
    if falling_edge(mdc) then
      -- At the following low phase the master presents the next bit.
      if bit_idx = 17 then
        case framebits(22 downto 18) is
          when "00010" => reply_word <= x"2000";
          when "00011" => reply_word <= x"A231";
          when "10001" =>
            if phy_link = '1' then reply_word <= x"A400";
            else reply_word <= x"0000"; end if;
          when others => reply_word <= x"FFFF";
        end case;
        phy_drive <= '1'; -- Z turnaround bit supplied by pull-up.
      elsif bit_idx = 16 then
        phy_drive <= '0'; -- PHY turnaround acknowledge.
      elsif bit_idx >= 0 and bit_idx <= 15 then
        phy_drive <= reply_word(bit_idx);
      else
        phy_drive <= '1';
      end if;
    end if;
  end process;

  stimulus: process
    file csv : text open write_mode is "hft_v02_phy_diag_events.csv";
    variable line_out : line;
  begin
    write(line_out, string'("time_ns,event,id1,id2,physts,phy_id_ok,link_1000_full,mdio_errors"));
    writeline(csv, line_out);
    wait for 100 ns;
    wait until rising_edge(clk);
    rst <= '0';
    wait until phy_reset_n = '1';
    wait until valid_sts = '1';
    wait for 50 ns;
    assert id1 = x"2000" and id2 = x"A231"
      report "DP83867 PHY ID mismatch" severity failure;
    assert id_ok = '1' report "PHY ID validation did not pass" severity failure;
    assert link = '1' and gig = '1' report "1Gb/full link was not detected" severity failure;
    assert errs = x"0000" report "Unexpected MDIO errors" severity failure;
    write(line_out, integer(now / 1 ns));
    write(line_out, string'(",LINK_UP,2000,A231,A400,1,1,0"));
    writeline(csv, line_out);

    phy_link <= '0';
    wait for 150 us;
    assert link = '0' and gig = '0' report "Lost link was not detected" severity failure;
    write(line_out, integer(now / 1 ns));
    write(line_out, string'(",LINK_DOWN,2000,A231,0000,1,0,0"));
    writeline(csv, line_out);
    report "PASS tb_hft_v02_phy_monitor: IDs=2000/A231, 1Gb/full up, link loss detected" severity note;
    finish;
    wait;
  end process;
  watchdog : process
  begin
    wait for 2 ms;
    assert false report "TIMEOUT tb_hft_v02_phy_monitor.vhd" severity failure;
    wait;
  end process;
end architecture;
