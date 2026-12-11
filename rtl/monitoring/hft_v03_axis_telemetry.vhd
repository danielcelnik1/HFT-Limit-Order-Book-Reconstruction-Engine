-- SPDX-License-Identifier: MIT
-- MAC-client activity telemetry. TX and RX counters live in their own clock domains.
-- Do not read the counters in an unrelated clock domain without CDC protection.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity hft_v03_axis_telemetry is
  port (
    tx_clk, tx_rst : in std_logic;
    tx_tvalid, tx_tready, tx_tlast : in std_logic;
    rx_clk, rx_rst : in std_logic;
    rx_tvalid, rx_tlast, rx_tuser : in std_logic;
    tx_accepted_bytes : out std_logic_vector(31 downto 0);
    tx_backpressure_cycles : out std_logic_vector(31 downto 0);
    tx_completed_frames : out std_logic_vector(31 downto 0);
    rx_received_bytes : out std_logic_vector(31 downto 0);
    rx_completed_frames : out std_logic_vector(31 downto 0);
    rx_error_frames : out std_logic_vector(31 downto 0)
  );
end entity;

architecture rtl of hft_v03_axis_telemetry is
  signal tx_bytes_q, tx_wait_q, tx_frames_q : unsigned(31 downto 0) := (others => '0');
  signal rx_bytes_q, rx_frames_q, rx_errors_q : unsigned(31 downto 0) := (others => '0');
begin
  tx_accepted_bytes <= std_logic_vector(tx_bytes_q);
  tx_backpressure_cycles <= std_logic_vector(tx_wait_q);
  tx_completed_frames <= std_logic_vector(tx_frames_q);
  rx_received_bytes <= std_logic_vector(rx_bytes_q);
  rx_completed_frames <= std_logic_vector(rx_frames_q);
  rx_error_frames <= std_logic_vector(rx_errors_q);

  process(tx_clk)
  begin
    if rising_edge(tx_clk) then
      if tx_rst = '1' then
        tx_bytes_q <= (others => '0');
        tx_wait_q <= (others => '0');
        tx_frames_q <= (others => '0');
      else
        if tx_tvalid = '1' then
          if tx_tready = '1' then
            tx_bytes_q <= tx_bytes_q + 1;
            if tx_tlast = '1' then tx_frames_q <= tx_frames_q + 1; end if;
          else
            tx_wait_q <= tx_wait_q + 1;
          end if;
        end if;
      end if;
    end if;
  end process;

  -- TEMAC receive client has no TREADY. Only count TVALID cycles.
  process(rx_clk)
  begin
    if rising_edge(rx_clk) then
      if rx_rst = '1' then
        rx_bytes_q <= (others => '0');
        rx_frames_q <= (others => '0');
        rx_errors_q <= (others => '0');
      else
        if rx_tvalid = '1' then
          rx_bytes_q <= rx_bytes_q + 1;
          if rx_tlast = '1' then
            rx_frames_q <= rx_frames_q + 1;
            if rx_tuser = '1' then rx_errors_q <= rx_errors_q + 1; end if;
          end if;
        end if;
      end if;
    end if;
  end process;
end architecture;
