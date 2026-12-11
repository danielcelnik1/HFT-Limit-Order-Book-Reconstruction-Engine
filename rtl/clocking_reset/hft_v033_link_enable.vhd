-- SPDX-License-Identifier: MIT
-- VHDL-2008: individually synchronize PHY qualification and remote MAC RX
-- readiness before combining them in J10A TX domain. No multi-clock fan-in
-- to the first stage of any synchronizer.
library ieee;
use ieee.std_logic_1164.all;

entity hft_v033_link_enable is
  port (
    tx_clk : in std_logic;
    tx_rst : in std_logic;
    phy_a_1000_full : in std_logic;
    phy_b_1000_full : in std_logic;
    mac_a_ready : in std_logic; -- already generated in TX clock domain
    mac_b_ready : in std_logic; -- generated in J10B RX clock domain
    frame_start_enable : out std_logic
  );
end entity;

architecture rtl of hft_v033_link_enable is
  signal phy_a_meta, phy_a_sync : std_logic := '0';
  signal phy_b_meta, phy_b_sync : std_logic := '0';
  signal mac_b_meta, mac_b_sync : std_logic := '0';
  attribute ASYNC_REG : string;
  attribute ASYNC_REG of phy_a_meta, phy_a_sync : signal is "TRUE";
  attribute ASYNC_REG of phy_b_meta, phy_b_sync : signal is "TRUE";
  attribute ASYNC_REG of mac_b_meta, mac_b_sync : signal is "TRUE";
  attribute SHREG_EXTRACT : string;
  attribute SHREG_EXTRACT of phy_a_meta, phy_a_sync : signal is "NO";
  attribute SHREG_EXTRACT of phy_b_meta, phy_b_sync : signal is "NO";
  attribute SHREG_EXTRACT of mac_b_meta, mac_b_sync : signal is "NO";
begin
  process(tx_clk)
  begin
    if rising_edge(tx_clk) then
      if tx_rst = '1' then
        phy_a_meta <= '0'; phy_a_sync <= '0';
        phy_b_meta <= '0'; phy_b_sync <= '0';
        mac_b_meta <= '0'; mac_b_sync <= '0';
      else
        phy_a_meta <= phy_a_1000_full;
        phy_a_sync <= phy_a_meta;
        phy_b_meta <= phy_b_1000_full;
        phy_b_sync <= phy_b_meta;
        mac_b_meta <= mac_b_ready;
        mac_b_sync <= mac_b_meta;
      end if;
    end if;
  end process;
  frame_start_enable <= phy_a_sync and phy_b_sync and
                        mac_a_ready and mac_b_sync;
end architecture;
