-- SPDX-License-Identifier: MIT
-- VHDL-2008 stand-alone test of Clause-22 MMD read/write transaction sequence.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
entity tb_hft_v035_phy_monitor is end entity;
architecture sim of tb_hft_v035_phy_monitor is
  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal phy_rstn, mdc, mdio_i, mdio_o, mdio_oe : std_logic := '0';
  signal id1, id2, sts, ctl, delayreg : std_logic_vector(15 downto 0);
  signal id_ok, link, gig, sts_valid, diag_valid, diag_done, diag_ok : std_logic;
  signal errors, writes : std_logic_vector(15 downto 0);
  signal polls : std_logic_vector(31 downto 0);
  signal cmd_toggle : std_logic := '0';
  signal cmd_sel : std_logic := '0';
  signal cmd_value : std_logic_vector(7 downto 0) := (others => '0');
begin
  clk <= not clk after 20 ns;
  dut : entity work.hft_v035_phy_monitor
    generic map (G_RESET_HOLD_CYCLES => 4, G_SETTLE_CYCLES => 4,
                 G_POLL_CYCLES => 40)
    port map (
      clk => clk, rst => rst, phy_reset_n => phy_rstn, mdc => mdc,
      mdio_i => mdio_i, mdio_o => mdio_o, mdio_oe => mdio_oe,
      id1_o => id1, id2_o => id2, physts_o => sts,
      phy_id_ok => id_ok, link_up => link, link_1000_full => gig,
      status_valid => sts_valid, mdio_error_count => errors,
      poll_count => polls,
      diag_request_toggle => cmd_toggle, diag_reg_ctl_select => cmd_sel,
      diag_value => cmd_value, rgmii_ctl => ctl, rgmii_delay => delayreg,
      diag_valid => diag_valid, diag_done_toggle => diag_done,
      diag_last_ok => diag_ok, diag_writes => writes);

  -- Behavioural PHY Clause 22 slave, including DEVAD=31 MMD register window.
  -- MDC samples MDIO on rising edges, PHY launches responses on falling edges.
  phy_model : process(mdc)
    variable pos : integer range 0 to 63 := 63;
    variable opcode : std_logic_vector(1 downto 0) := (others => '0');
    variable regidx : std_logic_vector(4 downto 0) := (others => '0');
    variable wrdata : std_logic_vector(15 downto 0) := (others => '0');
    variable address : std_logic_vector(15 downto 0) := (others => '0');
    variable mode : std_logic := '0';
    variable ctlmem : std_logic_vector(15 downto 0) := x"00D3";
    variable dlymem : std_logic_vector(15 downto 0) := x"0077";
    variable rdword : std_logic_vector(15 downto 0) := x"FFFF";
  begin
    if rising_edge(mdc) then
      if pos = 29 then opcode(1) := mdio_o; end if;
      if pos = 28 then opcode(0) := mdio_o; end if;
      if pos >= 18 and pos <= 22 then regidx(pos-18) := mdio_o; end if;
      if pos = 17 and opcode = "10" then
        case to_integer(unsigned(regidx)) is
          when 2 => rdword := x"2000";
          when 3 => rdword := x"A231";
          when 17 => rdword := x"AC02";
          when 14 =>
            if mode = '0' then rdword := address;
            elsif address = x"0032" then rdword := ctlmem;
            elsif address = x"0086" then rdword := dlymem;
            else rdword := x"0000"; end if;
          when others => rdword := x"0000";
        end case;
      end if;
      if opcode = "01" and pos <= 15 then wrdata(pos) := mdio_o; end if;
      if pos = 0 then
        if opcode = "01" then
          if regidx = "01101" then mode := wrdata(14);
          elsif regidx = "01110" then
            if mode = '0' then address := wrdata;
            elsif address = x"0032" then ctlmem := wrdata;
            elsif address = x"0086" then dlymem := wrdata;
            end if;
          end if;
        end if;
        pos := 63; opcode := (others => '0');
      else
        pos := pos - 1;
      end if;
    elsif falling_edge(mdc) then
      if pos = 16 then mdio_i <= '0';
      elsif pos <= 15 then mdio_i <= rdword(pos);
      else mdio_i <= '1'; end if;
    end if;
  end process;

  stimulus : process
  begin
    wait for 120 ns; rst <= '0';
    wait until diag_valid = '1' for 2 ms;
    assert diag_valid = '1' report "MMD readback timeout" severity failure;
    assert id1 = x"2000" and id2 = x"A231" and id_ok = '1'
      report "PHY identity invalid" severity failure;
    assert ctl = x"00D3" and delayreg = x"0077"
      report "Initial 0x32/0x86 MMD readback mismatch" severity failure;
    wait until sts_valid = '1' for 500 us;
    assert link = '1' and gig = '1' and sts_valid = '1'
      report "PHY status invalid" severity failure;
    cmd_sel <= '0'; cmd_value <= x"56"; cmd_toggle <= '1';
    wait until diag_done = '1' for 1 ms;
    assert diag_done = '1' and diag_ok = '1' and delayreg = x"0056"
      report "0x86 readback-after-write mismatch" severity failure;
    cmd_sel <= '1'; cmd_value <= x"02"; cmd_toggle <= '0';
    wait until diag_done = '0' for 1 ms;
    assert diag_done = '0' and diag_ok = '1' and ctl = x"00D2"
      report "0x32 masked readback-after-write mismatch" severity failure;
    assert errors = x"0000" and writes = x"0002"
      report "Unexpected MDIO read errors or write count" severity failure;
    report "PASS tb_hft_v035_phy_monitor: MMD 0x32/0x86 reads, two masked writes, readback" severity note;
    std.env.stop;
    wait;
  end process;
end architecture;
