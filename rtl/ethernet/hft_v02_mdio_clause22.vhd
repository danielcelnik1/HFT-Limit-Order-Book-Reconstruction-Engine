-- SPDX-License-Identifier: MIT
-- VHDL-2008. Clause 22 MDIO transaction engine; one outstanding operation.
-- Drive MDIO low/high through a top-level IOBUF. This core never drives Z.
-- MDC changes on clk rising edges. Data launched on falling MDC and sampled on rising MDC.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity hft_v02_mdio_clause22 is
  generic (
    G_CLK_HZ : positive := 25000000;
    G_MDC_TARGET_HZ : positive := 1000000
  );
  port (
    clk : in std_logic;
    rst : in std_logic;
    request : in std_logic;
    write_not_read : in std_logic;
    phy_addr : in std_logic_vector(4 downto 0);
    reg_addr : in std_logic_vector(4 downto 0);
    write_data : in std_logic_vector(15 downto 0);
    read_data : out std_logic_vector(15 downto 0);
    ack_ok : out std_logic;
    busy : out std_logic;
    done : out std_logic;
    mdc : out std_logic;
    mdio_i : in std_logic;
    mdio_o : out std_logic;
    mdio_oe : out std_logic
  );
end entity;

architecture rtl of hft_v02_mdio_clause22 is
  constant C_HALF_DIV : positive := G_CLK_HZ / (2 * G_MDC_TARGET_HZ);
  type t_state is (IDLE, LOW_PHASE, HIGH_PHASE, FINISH);
  signal state : t_state := IDLE;
  signal half_count : natural range 0 to C_HALF_DIV-1 := 0;
  signal bit_pos : integer range 0 to 63 := 63;
  signal tx_word : std_logic_vector(63 downto 0) := (others => '1');
  signal read_mode : std_logic := '0';
  signal read_q : std_logic_vector(15 downto 0) := (others => '0');
  signal ack_q : std_logic := '0';
  signal done_q : std_logic := '0';
  signal mdc_q : std_logic := '0';
begin
  assert C_HALF_DIV >= 2 report "MDIO clock divider too small" severity failure;
  assert (G_CLK_HZ / (2 * C_HALF_DIV)) <= 2500000
    report "MDC exceeds Clause 22 maximum 2.5 MHz" severity failure;
  read_data <= read_q;
  ack_ok <= ack_q;
  done <= done_q;
  busy <= '0' when state = IDLE else '1';
  mdc <= mdc_q;
  mdio_o <= tx_word(bit_pos);
  mdio_oe <= '1' when ((state = LOW_PHASE) or (state = HIGH_PHASE)) and
                      ((read_mode = '0') or (bit_pos >= 18)) else '0';

  process(clk)
  begin
    if rising_edge(clk) then
      if rst = '1' then
        state <= IDLE;
        half_count <= 0;
        bit_pos <= 63;
        tx_word <= (others => '1');
        read_mode <= '0';
        read_q <= (others => '0');
        ack_q <= '0';
        done_q <= '0';
        mdc_q <= '0';
      else
        done_q <= '0';
        case state is
          when IDLE =>
            mdc_q <= '0';
            if request = '1' then
              -- 32 preamble ones, start 01, opcode, PHY, reg, TA, data.
              if write_not_read = '1' then
                tx_word <= x"FFFFFFFF" & "01" & "01" & phy_addr & reg_addr & "10" & write_data;
              else
                tx_word <= x"FFFFFFFF" & "01" & "10" & phy_addr & reg_addr & "11" & x"FFFF";
              end if;
              read_mode <= not write_not_read;
              bit_pos <= 63;
              half_count <= 0;
              read_q <= (others => '0');
              ack_q <= '0';
              state <= LOW_PHASE;
            end if;
          when LOW_PHASE =>
            if half_count = C_HALF_DIV-1 then
              half_count <= 0;
              mdc_q <= '1';
              if read_mode = '1' then
                if bit_pos = 16 then
                  if mdio_i = '0' then ack_q <= '1'; end if;
                elsif bit_pos <= 15 then
                  read_q <= read_q(14 downto 0) & mdio_i;
                end if;
              end if;
              state <= HIGH_PHASE;
            else
              half_count <= half_count + 1;
            end if;
          when HIGH_PHASE =>
            if half_count = C_HALF_DIV-1 then
              half_count <= 0;
              mdc_q <= '0';
              if bit_pos = 0 then
                state <= FINISH;
              else
                bit_pos <= bit_pos - 1;
                state <= LOW_PHASE;
              end if;
            else
              half_count <= half_count + 1;
            end if;
          when FINISH =>
            done_q <= '1';
            state <= IDLE;
        end case;
      end if;
    end if;
  end process;
end architecture;
