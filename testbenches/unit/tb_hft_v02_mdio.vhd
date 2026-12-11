-- SPDX-License-Identifier: MIT
-- VHDL-2008 simulation of Clause 22 reads, ACK and missing-ACK handling.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;

entity tb_hft_v02_mdio is end entity;

architecture test of tb_hft_v02_mdio is
  constant C_PERIOD : time := 20 ns;
  constant C_REPLY : std_logic_vector(15 downto 0) := x"2000";
  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal request : std_logic := '0';
  signal wr : std_logic := '0';
  signal regaddr : std_logic_vector(4 downto 0) := "00010";
  signal busy, done, ack, mdc, mdio_o, mdio_oe, mdio_i : std_logic;
  signal rd : std_logic_vector(15 downto 0);
  signal phy_drive : std_logic := '1';
  signal respond : std_logic := '1';
begin
  clk <= not clk after C_PERIOD/2;
  mdio_i <= mdio_o when mdio_oe = '1' else phy_drive;

  dut : entity work.hft_v02_mdio_clause22
    generic map(G_CLK_HZ => 50000000, G_MDC_TARGET_HZ => 1000000)
    port map(clk => clk, rst => rst, request => request, write_not_read => wr,
             phy_addr => "00010", reg_addr => regaddr, write_data => x"1140",
             read_data => rd, ack_ok => ack, busy => busy, done => done,
             mdc => mdc, mdio_i => mdio_i, mdio_o => mdio_o, mdio_oe => mdio_oe);

  phy : process
    variable pos : integer;
  begin
    wait until busy = '1';
    pos := 63;
    phy_drive <= '1';
    while busy = '1' loop
      wait on busy, mdc;
      exit when busy = '0';
      if mdc'event and mdc = '0' then
        pos := pos - 1;
        if respond = '1' and pos = 16 then
          phy_drive <= '0'; -- Read turnaround: PHY acknowledge.
        elsif respond = '1' and pos >= 0 and pos <= 15 then
          phy_drive <= C_REPLY(pos);
        else
          phy_drive <= '1';
        end if;
      end if;
    end loop;
    phy_drive <= '1';
  end process;

  stimulus : process
  begin
    wait for 6*C_PERIOD;
    wait until rising_edge(clk);
    rst <= '0';
    wait until rising_edge(clk);
    request <= '1';
    wait until rising_edge(clk);
    request <= '0';
    wait until rising_edge(done);
    wait for 1 ns;
    assert ack = '1' report "PHY ACK missing during valid read" severity failure;
    assert rd = C_REPLY report "MDIO read data mismatch" severity failure;

    wait until rising_edge(clk);
    respond <= '0'; -- PHY absent, bus reads high, no ACK.
    wait until rising_edge(clk);
    request <= '1';
    wait until rising_edge(clk);
    request <= '0';
    wait until rising_edge(done);
    wait for 1 ns;
    assert ack = '0' report "Unexpected ACK with PHY absent" severity failure;
    assert rd = x"FFFF" report "Disconnected MDIO was not all ones" severity failure;

    report "PASS tb_hft_v02_mdio: read=0x2000, ACK checked, missing-ACK detected" severity note;
    finish;
    wait;
  end process;
  watchdog : process
  begin
    wait for 2 ms;
    assert false report "TIMEOUT tb_hft_v02_mdio.vhd" severity failure;
    wait;
  end process;
end architecture;
