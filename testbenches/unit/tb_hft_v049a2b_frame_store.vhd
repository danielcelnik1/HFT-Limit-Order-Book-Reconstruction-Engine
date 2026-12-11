-- SPDX-License-Identifier: MIT
-- V049A2B direct-BRAM frame-store byte, ordering and fail-closed oracle.
-- Checks that no frame slot is released before all parser work is complete.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use std.textio.all;
entity tb_hft_v049a2b_frame_store is end entity;
architecture sim of tb_hft_v049a2b_frame_store is
  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal data : std_logic_vector(7 downto 0) := (others=>'0');
  signal valid,last,user_error : std_logic := '0';
  signal claim,release_slot : std_logic := '0';
  signal avail : std_logic;
  signal length : std_logic_vector(12 downto 0);
  signal rd_en : std_logic := '0';
  signal rd_pos : std_logic_vector(12 downto 0) := (others=>'0');
  signal rd_data : std_logic_vector(7 downto 0);
  signal fatal : std_logic;
  signal reason : std_logic_vector(3 downto 0);
  signal frame_in,frame_out : std_logic_vector(31 downto 0);
  signal occ,high : std_logic_vector(7 downto 0);
begin
  clk<=not clk after 4 ns;
  uut:entity work.hft_v049a2b_frame_store
    generic map(G_FRAME_BYTES=>64,G_SLOT_BITS=>2)
    port map(clk=>clk,rst=>rst,rx_data=>data,rx_valid=>valid,
      rx_last=>last,rx_user=>user_error,claim=>claim,release_slot=>release_slot,
      frame_available=>avail,frame_length=>length,
      rd_en=>rd_en,rd_pos=>rd_pos,rd_data=>rd_data,
      fatal=>fatal,fatal_reason=>reason,
      frames_in=>frame_in,frames_out=>frame_out,
      occupancy=>occ,high_watermark=>high);
  process
    file f : text;
    variable ln : line;
    procedure send_frame(seed:natural; count:natural) is
    begin
      for i in 0 to count-1 loop
        wait until falling_edge(clk);
        valid<='1';data<=std_logic_vector(to_unsigned((seed+i) mod 256,8));
        if i=count-1 then last<='1'; else last<='0'; end if;
      end loop;
      wait until falling_edge(clk);
      valid<='0';last<='0';data<=(others=>'0');
    end procedure;
    procedure read_frame(seed:natural; count:natural) is
    begin
      assert avail='1' report "No frame head offered in expected order" severity failure;
      assert unsigned(length)=count report "Incorrect complete-frame length" severity failure;
      claim<='1';
      wait until falling_edge(clk);
      claim<='0';
      assert avail='0' report "Claimed frame not reserved" severity failure;
      for i in 0 to count-1 loop
        rd_en<='1';rd_pos<=std_logic_vector(to_unsigned(i,13));
        wait until rising_edge(clk);
        wait for 1 ns;
        assert rd_data=std_logic_vector(to_unsigned((seed+i) mod 256,8))
          report "Direct BRAM read mismatch at byte " & integer'image(i)
          severity failure;
        wait until falling_edge(clk);
      end loop;
      rd_en<='0';
      assert unsigned(occ)>0 report "Claimed frame was released before commit" severity failure;
      release_slot<='1';
      wait until falling_edge(clk);
      release_slot<='0';
    end procedure;
  begin
    for n in 0 to 5 loop wait until falling_edge(clk); end loop;
    rst<='0';
    send_frame(16,12);
    send_frame(90,14);
    assert unsigned(frame_in)=2 and unsigned(frame_out)=0
      report "Unexpected frame counters after two writes" severity failure;
    assert unsigned(occ)=2 and fatal='0'
      report "Frame occupancy mismatch" severity failure;
    read_frame(16,12);
    assert unsigned(frame_out)=1 report "Release counter incorrect" severity failure;
    read_frame(90,14);
    assert unsigned(frame_out)=2 and unsigned(occ)=0 and avail='0'
      report "Frame order, release or empty state incorrect" severity failure;

    -- A separate run checks bounded four-slot failure and the sticky reason.
    rst<='1';
    for n in 0 to 3 loop wait until falling_edge(clk); end loop;
    rst<='0';
    for n in 0 to 3 loop send_frame(20*n,8); end loop;
    assert unsigned(occ)=4 and unsigned(high)=4 and fatal='0'
      report "Four-slot capacity accounting incorrect" severity failure;
    send_frame(200,8);
    assert fatal='1' and reason=x"1" and unsigned(frame_out)=0
      report "Full frame FIFO did not poison closed with reason 1" severity failure;
    file_open(f,"HFT_V049A2B_FRAME_STORE_PASS.flag",write_mode);
    write(ln,string'("PASS V049A2B direct BRAM byte, FIFO order, claim/release, sticky overflow"));
    writeline(f,ln);file_close(f);
    report "PASS V049A2B direct frame-store all tests" severity note;
    finish;
  end process;
end architecture;
