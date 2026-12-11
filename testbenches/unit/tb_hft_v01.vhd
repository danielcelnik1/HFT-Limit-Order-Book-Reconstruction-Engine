-- VHDL-2008 self-checking behavioral testbench for the application-side core.
-- No vendor Ethernet MAC model is required for this simulation.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use work.hft_v01_pkg.all;

entity tb_hft_v01 is
end entity;

architecture test of tb_hft_v01 is
  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal enable : std_logic := '0';
  signal inject : std_logic := '0';
  signal inject_data : std_logic_vector(7 downto 0) := (others => '0');
  signal inject_valid, inject_last, inject_user : std_logic := '0';
  signal tx_data, rx_data : std_logic_vector(7 downto 0);
  signal tx_valid, tx_last, tx_user, tx_ready : std_logic;
  signal rx_valid, rx_last, rx_user : std_logic;
  signal tx_frames, tx_seq, rx_total, rx_good, rx_inorder, rx_bad,
         rx_dup, rx_gap, rx_missing, rx_expected, rx_last_seq : std_logic_vector(31 downto 0);
  signal accepted, stream_halted : std_logic;
  signal accepted_count : natural := 0;
  signal cycles : natural := 0;
begin
  clk <= not clk after 4 ns;
  process(clk)
  begin
    if rising_edge(clk) then
      if rst = '1' then cycles <= 0;
      elsif cycles = 100000 then cycles <= 0;
      else cycles <= cycles + 1;
      end if;
    end if;
  end process;
  -- No RX TREADY in TEMAC. Gate simulated wire reception on TX *handshake*.
  tx_ready <= '0' when (cycles mod 5) = 0 else '1';
  rx_valid <= inject_valid when inject = '1' else (tx_valid and tx_ready);
  rx_data  <= inject_data when inject = '1' else tx_data;
  rx_last  <= inject_last when inject = '1' else (tx_last and tx_ready);
  rx_user  <= inject_user when inject = '1' else tx_user;

  dut: entity work.hft_v01_axis_application
    generic map (G_GAP_CYCLES => 15)
    port map (
      tx_clk=>clk, tx_rst=>rst, rx_clk=>clk, rx_rst=>rst, tx_enable=>enable,
      tx_axis_tdata=>tx_data, tx_axis_tvalid=>tx_valid,
      tx_axis_tready=>tx_ready, tx_axis_tlast=>tx_last, tx_axis_tuser=>tx_user,
      rx_axis_tdata=>rx_data, rx_axis_tvalid=>rx_valid,
      rx_axis_tlast=>rx_last, rx_axis_tuser=>rx_user,
      tx_frames=>tx_frames, tx_next_seq=>tx_seq,
      rx_frames_total=>rx_total, rx_frames_valid=>rx_good,
      rx_frames_in_order=>rx_inorder, rx_frames_bad=>rx_bad,
      rx_duplicate=>rx_dup, rx_gap_events=>rx_gap,
      rx_missing_total=>rx_missing, rx_expected_seq=>rx_expected,
      rx_last_seq=>rx_last_seq, rx_accepted_pulse=>accepted,
      rx_stream_halted=>stream_halted
    );

  process(clk)
  begin
    if rising_edge(clk) then
      if rst = '1' then accepted_count <= 0;
      elsif accepted = '1' then accepted_count <= accepted_count + 1;
      end if;
    end if;
  end process;

  -- TX client must never change a stalled beat until it is accepted.
  hold_check: process(clk)
    variable had_stall : boolean := false;
    variable prev_data : std_logic_vector(7 downto 0) := (others => '0');
    variable prev_last : std_logic := '0';
  begin
    if rising_edge(clk) then
      if rst = '1' then
        had_stall := false;
      else
        if had_stall then
          assert tx_valid = '1' and tx_data = prev_data and tx_last = prev_last
            report "TX AXI-Stream beat changed during TREADY stall" severity failure;
        end if;
        had_stall := tx_valid = '1' and tx_ready = '0';
        prev_data := tx_data;
        prev_last := tx_last;
      end if;
    end if;
  end process;

  stimulus: process
    procedure send_test_frame(
      constant seq : in natural;
      constant corrupt_index : in integer;
      constant bad_mac : in boolean
    ) is
      variable b : std_logic_vector(7 downto 0);
    begin
      for i in 0 to 63 loop
        wait until falling_edge(clk);
        b := frame_byte(i, to_unsigned(seq, 32));
        if i = corrupt_index then b := not b; end if;
        inject_valid <= '1';
        inject_data <= b;
        if i = 63 then
          inject_last <= '1';
          if bad_mac then inject_user <= '1'; else inject_user <= '0'; end if;
        else
          inject_last <= '0';
          inject_user <= '0';
        end if;
      end loop;
      wait until falling_edge(clk);
      inject_valid <= '0';
      inject_last <= '0';
      inject_user <= '0';
      for j in 1 to 3 loop wait until falling_edge(clk); end loop;
    end procedure;
  begin
    for i in 1 to 8 loop wait until falling_edge(clk); end loop;
    rst <= '0';
    enable <= '1';
    wait until unsigned(tx_frames) = to_unsigned(5, 32);
    wait until falling_edge(clk);
    enable <= '0';
    for i in 1 to 25 loop wait until falling_edge(clk); end loop;
    assert to_integer(unsigned(tx_frames)) = 5 and
           to_integer(unsigned(rx_total)) = 5 and
           to_integer(unsigned(rx_good)) = 5 and
           to_integer(unsigned(rx_inorder)) = 5
       report "Initial transmit/receive handshakes failed" severity failure;

    inject <= '1';
    send_test_frame(5, -1, false);  -- Valid next sequence
    send_test_frame(5, -1, false);  -- Duplicate
    send_test_frame(7, -1, false);  -- Missing sequence 6
    send_test_frame(8, 40, false);  -- Malformed payload (reject)
    send_test_frame(8, -1, false);  -- Valid seq 8
    send_test_frame(9, -1, true);   -- MAC bad-frame status (reject)
    for i in 1 to 5 loop wait until falling_edge(clk); end loop;

    assert to_integer(unsigned(rx_total)) = 11 and
           to_integer(unsigned(rx_good)) = 9 and
           to_integer(unsigned(rx_inorder)) = 6 and
           to_integer(unsigned(rx_bad)) = 2 and
           to_integer(unsigned(rx_dup)) = 1 and
           to_integer(unsigned(rx_gap)) = 1 and
           to_integer(unsigned(rx_missing)) = 1 and
           to_integer(unsigned(rx_expected)) = 6 and
           stream_halted = '1' and accepted_count = 6
      report "RX diagnostics mismatch" severity failure;
    report "PASS hft_v01_vhdl: tx=5 rx=11 valid=9 in_order=6 bad=2 dup=1 gap=1 missing=1 halted=1" severity note;
    finish;
    wait;
  end process;

  watchdog: process
  begin
    wait for 200 us;
    assert false report "TIMEOUT: testbench did not complete" severity failure;
    wait;
  end process;
end architecture;
