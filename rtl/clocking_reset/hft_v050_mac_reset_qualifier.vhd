-- SPDX-License-Identifier: MIT
-- HFT V050: registered, glitch-free reset qualification in the always-running
-- 25 MHz clock domain; asynchronous assertion on MMCM LOCKED deassertion.
-- IDELAY RDY and POR are sampled/synchronized and therefore are NOT instant
-- resets on this path. Their latency is explicitly verified in the TB.
library ieee;
use ieee.std_logic_1164.all;

entity hft_v050_mac_reset_qualifier is
  port (
    clk25        : in  std_logic;
    mmcm_locked  : in  std_logic;
    idelay_ready : in  std_logic;
    rst25        : in  std_logic;
    allow_nreset : out std_logic
  );
end entity;

architecture rtl of hft_v050_mac_reset_qualifier is
  signal ready_meta, ready_sync : std_logic := '0';
  signal allow_q : std_logic := '0';
  attribute ASYNC_REG : string;
  attribute ASYNC_REG of ready_meta, ready_sync : signal is "TRUE";
  attribute SHREG_EXTRACT : string;
  attribute SHREG_EXTRACT of ready_meta, ready_sync : signal is "NO";
begin
  process(clk25, mmcm_locked)
  begin
    if mmcm_locked = '0' then
      ready_meta <= '0';
      ready_sync <= '0';
      allow_q <= '0';
    elsif rising_edge(clk25) then
      ready_meta <= idelay_ready;
      ready_sync <= ready_meta;
      allow_q <= ready_sync and (not rst25);
    end if;
  end process;
  allow_nreset <= allow_q;
end architecture;
