-- SPDX-License-Identifier: MIT
-- VHDL-2008. TI DP83867 PS-free PHY reset, identification and link monitoring.
-- Safely READ ONLY: no undocumented RGMII delay or autoneg writes are made.
-- Expected PHY ID is 0x2000A23x, where the low revision nibble varies.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity hft_v02_phy_monitor is
  generic (
    G_CLK_HZ : positive := 25000000;
    G_MDC_TARGET_HZ : positive := 1000000;
    G_PHY_ADDR : natural range 0 to 31 := 2;
    G_RESET_HOLD_CYCLES : positive := 250000;
    G_SETTLE_CYCLES : positive := 250000;
    G_POLL_CYCLES : positive := 25000
  );
  port (
    clk : in std_logic;
    rst : in std_logic;
    phy_reset_n : out std_logic;
    mdc : out std_logic;
    mdio_i : in std_logic;
    mdio_o : out std_logic;
    mdio_oe : out std_logic;
    id1_o : out std_logic_vector(15 downto 0);
    id2_o : out std_logic_vector(15 downto 0);
    physts_o : out std_logic_vector(15 downto 0);
    phy_id_ok : out std_logic;
    link_up : out std_logic;
    link_1000_full : out std_logic;
    status_valid : out std_logic;
    mdio_error_count : out std_logic_vector(15 downto 0);
    poll_count : out std_logic_vector(31 downto 0)
  );
end entity;

architecture rtl of hft_v02_phy_monitor is
  type t_state is (RESET_HOLD, SETTLE, ID1_REQ, ID1_WAIT,
                   ID2_REQ, ID2_WAIT, STS_REQ, STS_WAIT, POLL_PAUSE);
  signal state : t_state := RESET_HOLD;
  signal delay_count : natural := 0;
  signal req : std_logic := '0';
  signal regnum : std_logic_vector(4 downto 0) := (others => '0');
  signal done : std_logic;
  signal ack : std_logic;
  signal busy : std_logic;
  signal rd : std_logic_vector(15 downto 0);
  signal id1_q, id2_q, sts_q : std_logic_vector(15 downto 0) := (others => '0');
  signal id1_ack, id2_ack, sts_valid_q : std_logic := '0';
  signal mdio_err_q : unsigned(15 downto 0) := (others => '0');
  signal polls_q : unsigned(31 downto 0) := (others => '0');
begin
  u_mdio : entity work.hft_v02_mdio_clause22
    generic map(G_CLK_HZ => G_CLK_HZ, G_MDC_TARGET_HZ => G_MDC_TARGET_HZ)
    port map(clk => clk, rst => rst, request => req, write_not_read => '0',
             phy_addr => std_logic_vector(to_unsigned(G_PHY_ADDR,5)),
             reg_addr => regnum, write_data => (others => '0'),
             read_data => rd, ack_ok => ack, busy => busy, done => done,
             mdc => mdc, mdio_i => mdio_i, mdio_o => mdio_o, mdio_oe => mdio_oe);

  phy_reset_n <= '0' when rst = '1' or state = RESET_HOLD else '1';
  id1_o <= id1_q;
  id2_o <= id2_q;
  physts_o <= sts_q;
  phy_id_ok <= '1' when id1_ack = '1' and id2_ack = '1' and
                        id1_q = x"2000" and id2_q(15 downto 4) = x"A23" else '0';
  status_valid <= sts_valid_q;
  link_up <= sts_q(10) and sts_valid_q;
  link_1000_full <= sts_q(10) and sts_q(15) and sts_q(13) and
                    sts_valid_q and id1_ack and id2_ack when
                    (id1_q = x"2000" and id2_q(15 downto 4) = x"A23") else '0';
  mdio_error_count <= std_logic_vector(mdio_err_q);
  poll_count <= std_logic_vector(polls_q);

  process(clk)
  begin
    if rising_edge(clk) then
      if rst = '1' then
        state <= RESET_HOLD;
        delay_count <= 0;
        req <= '0';
        regnum <= (others => '0');
        id1_q <= (others => '0');
        id2_q <= (others => '0');
        sts_q <= (others => '0');
        id1_ack <= '0';
        id2_ack <= '0';
        sts_valid_q <= '0';
        mdio_err_q <= (others => '0');
        polls_q <= (others => '0');
      else
        req <= '0';
        case state is
          when RESET_HOLD =>
            if delay_count = G_RESET_HOLD_CYCLES-1 then
              delay_count <= 0;
              state <= SETTLE;
            else
              delay_count <= delay_count + 1;
            end if;
          when SETTLE =>
            if delay_count = G_SETTLE_CYCLES-1 then
              delay_count <= 0;
              state <= ID1_REQ;
            else
              delay_count <= delay_count + 1;
            end if;
          when ID1_REQ =>
            regnum <= "00010"; -- standard PHY ID1 register 2
            req <= '1';
            state <= ID1_WAIT;
          when ID1_WAIT =>
            if done = '1' then
              id1_q <= rd;
              id1_ack <= ack;
              if ack = '0' then mdio_err_q <= mdio_err_q + 1; end if;
              state <= ID2_REQ;
            end if;
          when ID2_REQ =>
            regnum <= "00011"; -- standard PHY ID2 register 3
            req <= '1';
            state <= ID2_WAIT;
          when ID2_WAIT =>
            if done = '1' then
              id2_q <= rd;
              id2_ack <= ack;
              if ack = '0' then mdio_err_q <= mdio_err_q + 1; end if;
              state <= STS_REQ;
            end if;
          when STS_REQ =>
            regnum <= "10001"; -- TI DP83867 PHY_STATUS register 0x11
            req <= '1';
            state <= STS_WAIT;
          when STS_WAIT =>
            if done = '1' then
              sts_q <= rd;
              sts_valid_q <= ack;
              if ack = '0' then mdio_err_q <= mdio_err_q + 1; end if;
              polls_q <= polls_q + 1;
              delay_count <= 0;
              state <= POLL_PAUSE;
            end if;
          when POLL_PAUSE =>
            if delay_count = G_POLL_CYCLES-1 then
              delay_count <= 0;
              state <= STS_REQ;
            else
              delay_count <= delay_count + 1;
            end if;
        end case;
      end if;
    end if;
  end process;
end architecture;
