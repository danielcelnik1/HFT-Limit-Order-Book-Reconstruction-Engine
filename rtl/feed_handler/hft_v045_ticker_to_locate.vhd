-- SPDX-License-Identifier: MIT
-- v0.4.5 laboratory ticker -> ITCH stock-locate translator.
-- This is a STATIC TEST FIXTURE mapping, NOT an exchange-issued identifier
-- and NOT a substitute for NASDAQ Stock Directory (R) session messages.
-- One-cycle synchronous response; unknown tickers fail closed.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
entity hft_v045_ticker_to_locate is
  port (
    clk, rst : in std_logic;
    request_valid : in std_logic;
    ticker_ascii8 : in std_logic_vector(63 downto 0);
    response_valid, response_hit : out std_logic;
    stock_locate : out std_logic_vector(15 downto 0)
  );
end entity;
architecture rtl of hft_v045_ticker_to_locate is
  signal valid_q, hit_q : std_logic := '0';
  signal id_q : std_logic_vector(15 downto 0) := (others=>'0');
begin
  response_valid <= valid_q;
  response_hit <= hit_q;
  stock_locate <= id_q;
  process(clk)
  begin
    if rising_edge(clk) then
      valid_q <= '0';
      if rst='1' then
        valid_q<='0'; hit_q<='0'; id_q<=(others=>'0');
      elsif request_valid='1' then
        valid_q<='1';
        hit_q<='1';
        case ticker_ascii8 is
          when x"4141504C20202020" => id_q<=x"0042"; -- AAPL[spaces]
          when x"4D53465420202020" => id_q<=x"0043"; -- MSFT[spaces]
          when x"4E56444120202020" => id_q<=x"0044"; -- NVDA[spaces]
          when others =>
            hit_q<='0'; id_q<=(others=>'0');
        end case;
      end if;
    end if;
  end process;
end architecture;
