-- SPDX-License-Identifier: MIT
-- v0.4.7 initialized BRAM ROM: 64 deterministic 24-event groups.
-- 1536 x 16 bits = 3072 bytes of recipe storage vs >=140 KiB of raw
-- serialized Ethernet packets. Registered, single-clock ROM lookup.
-- Bits: [10:5] recipe group (0..63), [4] delete, [3:2] order slot,
-- [1:0] ticker selector (0=AAPL,1=MSFT,2=NVDA).
-- The group field varies additive quantities and prices, while the
-- sender independently assigns unique order IDs and MoldUDP sequences.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
entity hft_v047_recipe_rom is
  port (clk : in std_logic;
        read_en : in std_logic;
        addr : in std_logic_vector(10 downto 0);
        recipe : out std_logic_vector(15 downto 0));
end entity;
architecture rtl of hft_v047_recipe_rom is
  constant C_DEPTH : natural := 1536;
  type t_rom is array(0 to C_DEPTH-1) of std_logic_vector(15 downto 0);
  function init return t_rom is
    variable mem : t_rom;
    variable e, slot, sym, group_id, action, value : natural;
  begin
    for i in 0 to C_DEPTH-1 loop
      e := i mod 24; group_id := i/24; sym := e mod 3;
      if e<12 then slot:=e/3;action:=0;
      else slot:=3-(e-12)/3;action:=1;end if;
      value := group_id*32 + action*16 + slot*4 + sym;
      mem(i) := std_logic_vector(to_unsigned(value,16));
    end loop;
    return mem;
  end function;
  signal recipes : t_rom := init;
  signal recipe_q : std_logic_vector(15 downto 0) := (others=>'0');
  attribute rom_style : string;
  attribute rom_style of recipes : signal is "block";
begin
  process(clk)
  begin
    if rising_edge(clk) then
      if read_en='1' then
        if unsigned(addr)<to_unsigned(C_DEPTH,addr'length) then
          recipe_q <= recipes(to_integer(unsigned(addr)));
        else
          recipe_q <= (others=>'1');
        end if;
      end if;
    end if;
  end process;
  recipe <= recipe_q;
end architecture;
