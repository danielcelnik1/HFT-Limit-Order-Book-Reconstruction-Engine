-- SPDX-License-Identifier: MIT
-- HFT v0.3.5: single-owner DP83867 management, polls plus readback and
-- explicitly requested, bounded RGMII delay controls. VHDL-2008.
-- Never writes to PHY on boot. Only REGCR(0x0D)/ADDAR(0x0E) MMD DEVAD31.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity hft_v036_phy_monitor is
  generic (
    G_CLK_HZ : positive := 25000000;
    G_MDC_TARGET_HZ : positive := 1000000;
    G_PHY_ADDR : natural range 0 to 31 := 2;
    G_AUTO_TX_DELAY_1500PS : boolean := false; -- only enabled for J10A
    G_RESET_HOLD_CYCLES : positive := 250000;
    G_SETTLE_CYCLES : positive := 250000;
    G_POLL_CYCLES : positive := 25000
  );
  port (
    clk, rst : in std_logic;
    phy_reset_n, mdc : out std_logic;
    mdio_i : in std_logic;
    mdio_o, mdio_oe : out std_logic;
    id1_o, id2_o, physts_o : out std_logic_vector(15 downto 0);
    phy_id_ok, link_up, link_1000_full, status_valid : out std_logic;
    mdio_error_count : out std_logic_vector(15 downto 0);
    poll_count : out std_logic_vector(31 downto 0);
    -- All diagnostic inputs are generated in the same 25 MHz clock domain.
    diag_request_toggle : in std_logic;
    diag_reg_ctl_select : in std_logic; -- 0:0x0086; 1:0x0032
    diag_value : in std_logic_vector(7 downto 0);
    rgmii_ctl, rgmii_delay : out std_logic_vector(15 downto 0);
    diag_valid, diag_done_toggle, diag_last_ok : out std_logic;
    diag_writes : out std_logic_vector(15 downto 0);
    auto_timing_ready : out std_logic
  );
end entity;

architecture rtl of hft_v036_phy_monitor is
  type t_state is (RESET_HOLD, SETTLE, CMD_START, CMD_WAIT, POLL_PAUSE);
  type t_task is (READ_ID1, READ_ID2, READ_STATUS,
                  READ_CTL, READ_DELAY, WRITE_CTL, WRITE_DELAY);
  signal state : t_state := RESET_HOLD;
  signal task : t_task := READ_ID1;
  signal wait_count : natural range 0 to G_RESET_HOLD_CYCLES + G_SETTLE_CYCLES + G_POLL_CYCLES := 0;
  signal phase : natural range 0 to 3 := 0;
  signal req, wr : std_logic := '0';
  signal addr : std_logic_vector(4 downto 0) := (others => '0');
  signal wdata, rdata : std_logic_vector(15 downto 0);
  signal ack, busy, done : std_logic;
  signal id1_q, id2_q, sts_q, ctl_q, delay_q : std_logic_vector(15 downto 0) := (others => '0');
  signal id1_ack, id2_ack, sts_ack, ctl_ack, delay_ack : std_logic := '0';
  signal mdio_errors : unsigned(15 downto 0) := (others => '0');
  signal polls : unsigned(31 downto 0) := (others => '0');
  signal writes : unsigned(15 downto 0) := (others => '0');
  signal refresh_count : unsigned(5 downto 0) := (others => '0');
  signal req_seen, cmd_done_q, cmd_ok_q : std_logic := '0';
  signal last_value : std_logic_vector(7 downto 0) := (others => '0');
  signal write_ok : std_logic := '0';
  signal read_which_after_write : std_logic := '0';
  signal diag_active : std_logic := '0';
  signal complete_reads : std_logic := '0';
  signal auto_attempts : natural range 0 to 3 := 0;
  signal mmd_reg : std_logic_vector(15 downto 0);
  signal diag_data : std_logic_vector(15 downto 0);
begin
  u_mdio : entity work.hft_v02_mdio_clause22
    generic map(G_CLK_HZ => G_CLK_HZ, G_MDC_TARGET_HZ => G_MDC_TARGET_HZ)
    port map (clk => clk, rst => rst, request => req, write_not_read => wr,
      phy_addr => std_logic_vector(to_unsigned(G_PHY_ADDR, 5)),
      reg_addr => addr, write_data => wdata, read_data => rdata,
      ack_ok => ack, busy => busy, done => done,
      mdc => mdc, mdio_i => mdio_i, mdio_o => mdio_o, mdio_oe => mdio_oe);

  phy_reset_n <= '0' when rst = '1' or state = RESET_HOLD else '1';
  id1_o <= id1_q; id2_o <= id2_q; physts_o <= sts_q;
  phy_id_ok <= '1' when id1_ack = '1' and id2_ack = '1' and
     id1_q = x"2000" and id2_q(15 downto 4) = x"A23" else '0';
  status_valid <= sts_ack;
  link_up <= sts_q(10) and sts_ack;
  link_1000_full <= sts_q(10) and sts_q(15) and sts_q(13) and sts_ack and
     id1_ack and id2_ack when id1_q = x"2000" and id2_q(15 downto 4) = x"A23" else '0';
  mdio_error_count <= std_logic_vector(mdio_errors);
  poll_count <= std_logic_vector(polls);
  rgmii_ctl <= ctl_q; rgmii_delay <= delay_q;
  diag_valid <= ctl_ack and delay_ack and complete_reads;
  diag_done_toggle <= cmd_done_q;
  diag_last_ok <= cmd_ok_q;
  diag_writes <= std_logic_vector(writes);
  -- For the TX source, no packets may leave until the actual PHY readback
  -- proves 0x86[7:4]=5 (1.50 ns) and 0x32[1] enables TX clock delay.
  -- J10B does not change its power-up PHY settings.
  auto_timing_ready <= '1' when not G_AUTO_TX_DELAY_1500PS else
    '1' when id1_ack = '1' and id2_ack = '1' and
             id1_q = x"2000" and id2_q(15 downto 4) = x"A23" and
             ctl_ack = '1' and ctl_q(1) = '1' and
             delay_ack = '1' and delay_q(7 downto 4) = x"5" else '0';

  -- Four Clause-22 accesses for a single MMD read or write.  REGCR=0x001F
  -- selects address, ADDAR picks 0x0032/0x0086, REGCR=0x401F selects data.
  mmd_reg <= x"0032" when task = READ_CTL or task = WRITE_CTL else x"0086";
  diag_data <= (ctl_q(15 downto 2) & last_value(1 downto 0))
        when task = WRITE_CTL else delay_q(15 downto 8) & last_value;
  process(clk)
  begin
    if rising_edge(clk) then
      if rst = '1' then
        state <= RESET_HOLD; task <= READ_ID1;
        wait_count <= 0; phase <= 0; req <= '0'; wr <= '0';
        addr <= (others => '0'); wdata <= (others => '0');
        id1_q <= (others => '0'); id2_q <= (others => '0');
        sts_q <= (others => '0'); ctl_q <= (others => '0');
        delay_q <= (others => '0');
        id1_ack <= '0'; id2_ack <= '0'; sts_ack <= '0';
        ctl_ack <= '0'; delay_ack <= '0';
        mdio_errors <= (others => '0'); polls <= (others => '0');
        writes <= (others => '0'); refresh_count <= (others => '0');
        req_seen <= '0'; cmd_done_q <= '0'; cmd_ok_q <= '0';
        last_value <= (others => '0');
        write_ok <= '0'; read_which_after_write <= '0';
        diag_active <= '0'; complete_reads <= '0'; auto_attempts <= 0;
      else
        req <= '0';
        case state is
          when RESET_HOLD =>
            if wait_count = G_RESET_HOLD_CYCLES-1 then
              wait_count <= 0; state <= SETTLE;
            else
              wait_count <= wait_count + 1;
            end if;
          when SETTLE =>
            if wait_count = G_SETTLE_CYCLES-1 then
              wait_count <= 0; task <= READ_ID1; phase <= 0; state <= CMD_START;
            else
              wait_count <= wait_count + 1;
            end if;
          when CMD_START =>
            req <= '1';
            if task = READ_ID1 then
              wr <= '0'; addr <= "00010"; wdata <= (others => '0');
            elsif task = READ_ID2 then
              wr <= '0'; addr <= "00011"; wdata <= (others => '0');
            elsif task = READ_STATUS then
              wr <= '0'; addr <= "10001"; wdata <= (others => '0');
            else
              case phase is
                when 0 => wr <= '1'; addr <= "01101"; wdata <= x"001F";
                when 1 => wr <= '1'; addr <= "01110"; wdata <= mmd_reg;
                when 2 => wr <= '1'; addr <= "01101"; wdata <= x"401F";
                when others =>
                  addr <= "01110";
                  if task = WRITE_CTL or task = WRITE_DELAY then
                    wr <= '1'; wdata <= diag_data;
                  else
                    wr <= '0'; wdata <= (others => '0');
                  end if;
              end case;
            end if;
            state <= CMD_WAIT;
          when CMD_WAIT =>
            if done = '1' then
              if phase < 3 and task /= READ_ID1 and task /= READ_ID2 and
                                        task /= READ_STATUS then
                phase <= phase + 1; state <= CMD_START;
              else
                phase <= 0;
                case task is
                  when READ_ID1 =>
                    id1_q <= rdata; id1_ack <= ack;
                    if ack = '0' then mdio_errors <= mdio_errors + 1; end if;
                    task <= READ_ID2;
                  when READ_ID2 =>
                    id2_q <= rdata; id2_ack <= ack;
                    if ack = '0' then mdio_errors <= mdio_errors + 1; end if;
                    task <= READ_CTL;
                  when READ_CTL =>
                    ctl_q <= rdata; ctl_ack <= ack;
                    if ack = '0' then mdio_errors <= mdio_errors + 1; end if;
                    if diag_active = '1' and read_which_after_write = '1' then
                      if write_ok = '1' and ack = '1' and
                          rdata(1 downto 0) = last_value(1 downto 0) then
                        cmd_ok_q <= '1';
                      else cmd_ok_q <= '0'; end if;
                      cmd_done_q <= not cmd_done_q;
                      diag_active <= '0'; task <= READ_STATUS;
                    else
                      task <= READ_DELAY;
                    end if;
                  when READ_DELAY =>
                    delay_q <= rdata; delay_ack <= ack; complete_reads <= '1';
                    if ack = '0' then mdio_errors <= mdio_errors + 1; end if;
                    task <= READ_STATUS;
                    if diag_active = '1' and read_which_after_write = '0' then
                      if write_ok = '1' and ack = '1' and rdata(7 downto 0) = last_value then
                        cmd_ok_q <= '1';
                      else cmd_ok_q <= '0'; end if;
                      cmd_done_q <= not cmd_done_q;
                      diag_active <= '0';
                    elsif G_AUTO_TX_DELAY_1500PS and diag_active = '0' and
                          ack = '1' and ctl_ack = '1' and ctl_q(1) = '1' and
                          id1_ack = '1' and id2_ack = '1' and
                          id1_q = x"2000" and id2_q(15 downto 4) = x"A23" then
                      if rdata(7 downto 4) = x"5" then
                        auto_attempts <= 0; -- Readback of 1.50 ns verified.
                      elsif auto_attempts < 3 then
                        -- Modify only J10A TX delay; preserve J10A RX bits.
                        last_value <= x"5" & rdata(3 downto 0);
                        task <= WRITE_DELAY;
                        auto_attempts <= auto_attempts + 1;
                      end if;
                    end if;
                  when WRITE_CTL =>
                    writes <= writes + 1; write_ok <= '1';
                    read_which_after_write <= '1'; task <= READ_CTL;
                  when WRITE_DELAY =>
                    writes <= writes + 1; write_ok <= '1';
                    read_which_after_write <= '0'; task <= READ_DELAY;
                  when READ_STATUS =>
                    sts_q <= rdata; sts_ack <= ack; polls <= polls + 1;
                    if ack = '0' then mdio_errors <= mdio_errors + 1; end if;
                    wait_count <= 0; state <= POLL_PAUSE;
                end case;
                if task /= READ_STATUS then state <= CMD_START; end if;
              end if;
            end if;
          when POLL_PAUSE =>
            -- A toggled one-shot command is queued only between MDIO polls.
            -- Writes are guarded by the PHY ID, cannot occur at power-up.
            if diag_request_toggle /= req_seen then
              req_seen <= diag_request_toggle;
              last_value <= diag_value;
              if G_AUTO_TX_DELAY_1500PS and diag_reg_ctl_select = '0' and
                   diag_value(7 downto 4) /= x"5" then
                -- Lock the validated J10A TX delay: refuse incompatible
                -- manual VIO writes, but acknowledge command completion.
                cmd_ok_q <= '0'; cmd_done_q <= not cmd_done_q;
              elsif id1_ack = '1' and id2_ack = '1' and
                 id1_q = x"2000" and id2_q(15 downto 4) = x"A23" and
                 ctl_ack = '1' and delay_ack = '1' then
                diag_active <= '1'; write_ok <= '0';
                if diag_reg_ctl_select = '1' then
                  task <= WRITE_CTL;
                else
                  task <= WRITE_DELAY;
                end if;
                phase <= 0; state <= CMD_START;
              else
                cmd_ok_q <= '0'; cmd_done_q <= not cmd_done_q;
              end if;
            elsif wait_count = G_POLL_CYCLES-1 then
              wait_count <= 0;
              if refresh_count = to_unsigned(31, 6) then
                refresh_count <= (others => '0'); task <= READ_CTL;
              else
                refresh_count <= refresh_count + 1; task <= READ_STATUS;
              end if;
              phase <= 0; state <= CMD_START;
            else
              wait_count <= wait_count + 1;
            end if;
        end case;
      end if;
    end if;
  end process;
end architecture;
