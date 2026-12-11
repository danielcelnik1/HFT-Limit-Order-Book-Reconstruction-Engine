-- SPDX-License-Identifier: MIT
-- Validate every compressed recipe, registered read timing and wrap contract.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use std.textio.all;
entity tb_hft_v047_recipe_rom is end;
architecture sim of tb_hft_v047_recipe_rom is
  signal clk : std_logic := '0';
  signal re : std_logic := '0';
  signal addr : std_logic_vector(10 downto 0) := (others=>'0');
  signal recipe : std_logic_vector(15 downto 0);
begin
  clk<=not clk after 4 ns;
  dut : entity work.hft_v047_recipe_rom
    port map(clk=>clk,read_en=>re,addr=>addr,recipe=>recipe);
  watchdog: process
  begin
    wait for 80 us;
    assert false report "Recipe ROM watchdog" severity failure;
    finish;
  end process;
  stimulus: process
    variable event_no, group_no, sym, slot, action, v : natural;
    variable expected : std_logic_vector(15 downto 0);
    variable f : text; variable ln : line;
  begin
    for i in 0 to 1535 loop
      wait until falling_edge(clk);
      addr<=std_logic_vector(to_unsigned(i,11));re<='1';
      -- Read is sampled on the rising edge and registered at the output.
      wait until rising_edge(clk);wait for 1 ns;
      event_no:=i mod 24;group_no:=i/24;sym:=event_no mod 3;
      if event_no<12 then slot:=event_no/3;action:=0;
      else slot:=3-(event_no-12)/3;action:=1;end if;
      v:=group_no*32+action*16+slot*4+sym;
      expected:=std_logic_vector(to_unsigned(v,16));
      assert recipe=expected report "Recipe value/latency mismatch at index " & integer'image(i) severity failure;
    end loop;
    wait until falling_edge(clk);re<='0';
    file_open(f,"HFT_V047_RECIPE_ROM_PASS.flag",write_mode);
    write(ln,string'("PASS tb_hft_v047_recipe_rom 1536 exact synchronous ROM entries"));
    writeline(f,ln);file_close(f);
    report "PASS tb_hft_v047_recipe_rom" severity note;
    finish;
  end process;
end architecture;
