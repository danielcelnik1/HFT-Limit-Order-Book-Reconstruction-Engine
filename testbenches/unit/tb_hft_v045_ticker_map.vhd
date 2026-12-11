-- SPDX-License-Identifier: MIT
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use std.textio.all;
entity tb_hft_v045_ticker_map is end entity;
architecture sim of tb_hft_v045_ticker_map is
  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal req : std_logic := '0';
  signal ticker : std_logic_vector(63 downto 0) := (others=>'0');
  signal rsp, hit : std_logic;
  signal locate : std_logic_vector(15 downto 0);
begin
  clk<=not clk after 4 ns;
  u_dut : entity work.hft_v045_ticker_to_locate
    port map(clk=>clk,rst=>rst,request_valid=>req,ticker_ascii8=>ticker,
      response_valid=>rsp,response_hit=>hit,stock_locate=>locate);
  watchdog : process
  begin
    wait for 5 us;
    assert false report "Ticker-map TB WATCHDOG" severity failure;
    finish;
  end process;
  stimulus : process
    file f : text;
    variable ln : line;
    procedure query(constant n : std_logic_vector(63 downto 0);
                    constant expected : std_logic_vector(15 downto 0);
                    constant expected_hit : std_logic) is
    begin
      wait until falling_edge(clk);ticker<=n;req<='1';
      wait until rising_edge(clk);wait for 1 ns;
      assert rsp='1' and hit=expected_hit and locate=expected
        report "Wrong stock locate mapping for ticker " & to_hstring(n) severity failure;
      wait until falling_edge(clk);req<='0';
      wait until rising_edge(clk);wait for 1 ns;
      assert rsp='0' report "Ticker lookup response not one cycle" severity failure;
    end procedure;
  begin
    wait for 32 ns;wait until falling_edge(clk);rst<='0';
    query(x"4141504C20202020",x"0042",'1');
    query(x"4D53465420202020",x"0043",'1');
    query(x"4E56444120202020",x"0044",'1');
    query(x"5445535420202020",x"0000",'0'); -- TEST unknown
    query(x"6161706C20202020",x"0000",'0'); -- lowercase rejected
    query(x"4141504C00000000",x"0000",'0'); -- zero padding rejected
    query(x"4141504C20202020",x"0042",'1');
    wait until falling_edge(clk);rst<='1';
    wait until rising_edge(clk);wait for 1 ns;
    assert rsp='0' and hit='0' and locate=x"0000"
      report "Mapping reset not deterministic" severity failure;
    file_open(f,"HFT_V045_TICKER_MAP_PASS.flag",write_mode);
    write(ln,string'("PASS tb_hft_v045_ticker_map seven cases incl invalid/reset"));
    writeline(f,ln);file_close(f);
    report "PASS tb_hft_v045_ticker_map" severity note;
    finish;
  end process;
end architecture;
