-- SPDX-License-Identifier: MIT
-- HFT V050R1: B RX-domain application reset gate.
-- ONLY structural change from V050: asynchronous CLR uses the already
-- RX-domain reset-release signal rx_axi_resetn, NOT the 125 MHz reset net.
-- rx_axi_resetn is asynchronously asserted and synchronously released by
-- hft_v033_reset_release on the same rx_clk. Its asynchronous assertion
-- remains effective even when rx_clk stops.
-- The legacy global_mac_resetn input remains for drop-in top compatibility,
-- but is intentionally not used; all necessary reset assertion flows through
-- rx_axi_resetn. PHY-ready inputs must be synchronized to rx_clk upstream.
library ieee;
use ieee.std_logic_1164.all;

entity hft_v050_app_reset_gate is
  port (
    rx_clk            : in  std_logic;
    global_mac_resetn : in  std_logic; -- compatibility port; intentionally unused
    rx_axi_resetn     : in  std_logic;
    rx_mac_reset      : in  std_logic;
    phy_a_ready       : in  std_logic;
    phy_b_ready       : in  std_logic;
    allow_nreset      : out std_logic
  );
end entity;

architecture rtl of hft_v050_app_reset_gate is
  signal allow_q : std_logic := '0';
begin
  process(rx_clk, rx_axi_resetn)
  begin
    if rx_axi_resetn = '0' then
      allow_q <= '0';
    elsif rising_edge(rx_clk) then
      allow_q <= (not rx_mac_reset) and phy_a_ready and phy_b_ready;
    end if;
  end process;
  allow_nreset <= allow_q;
end architecture;
