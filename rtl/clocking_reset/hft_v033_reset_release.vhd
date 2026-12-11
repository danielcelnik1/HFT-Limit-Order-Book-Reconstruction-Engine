-- SPDX-License-Identifier: MIT
-- VHDL-2008 reset release: asynchronous ASSERT, synchronous DEASSERT.
-- The combinational asynchronous reset request terminates only at this
-- synchronizer; a registered output drives the vendor MAC reset inputs.
library ieee;
use ieee.std_logic_1164.all;

entity hft_v033_reset_release is
  port (
    clk : in std_logic;
    allow_nreset : in std_logic;
    resetn : out std_logic
  );
end entity;

architecture rtl of hft_v033_reset_release is
  signal pipe : std_logic_vector(3 downto 0) := (others => '0');
  attribute ASYNC_REG : string;
  attribute ASYNC_REG of pipe : signal is "TRUE";
  attribute SHREG_EXTRACT : string;
  attribute SHREG_EXTRACT of pipe : signal is "NO";
begin
  process(clk, allow_nreset)
  begin
    if allow_nreset = '0' then
      pipe <= (others => '0');
    elsif rising_edge(clk) then
      pipe <= pipe(2 downto 0) & '1';
    end if;
  end process;
  resetn <= pipe(3);
end architecture;
