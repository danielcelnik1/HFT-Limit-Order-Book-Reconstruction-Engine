-- SPDX-License-Identifier: MIT
-- V049CR1 timing repair: preserve V049A2 interface and packet validation.
-- Replace wide 32-bit, fourfold checksum reductions on the EOF status path
-- with rolling 16-bit ones-complement accumulators.
-- V049A2: Parse/validate Ethernet IPv4 UDP Mold header concurrently with
-- the original MAC byte stream. Metadata FIFO is in EXACT complete-frame
-- order; consumer pops only at replayed frame EOF. Never commits an event.
-- All logic is in the same 125MHz RX domain; no TREADY on MAC RX.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
entity hft_v049a2_stream_predecode is
  generic (G_MAX_FRAME_BYTES:positive:=1536; G_UDP_PORT:natural:=26477;
           G_SLOT_BITS:positive:=3);
  port (
    clk,rst:in std_logic;
    rx_data:in std_logic_vector(7 downto 0);
    rx_valid,rx_last,rx_user:in std_logic;
    consume:in std_logic;
    head_valid:out std_logic;
    head_status:out std_logic_vector(1 downto 0); -- 00 good;01 ignore;10 fatal
    head_reason:out std_logic_vector(3 downto 0);
    head_session:out std_logic_vector(79 downto 0);
    head_sequence:out std_logic_vector(63 downto 0);
    head_count:out std_logic_vector(15 downto 0);
    head_payload_end:out std_logic_vector(12 downto 0);
    fatal:out std_logic;
    fatal_reason:out std_logic_vector(3 downto 0)
  );
end entity;
architecture rtl of hft_v049a2_stream_predecode is
  constant C_SLOTS:natural:=2**G_SLOT_BITS;
  type t_entry is record
    status:std_logic_vector(1 downto 0);
    reason:std_logic_vector(3 downto 0);
    session:std_logic_vector(79 downto 0);
    seq:std_logic_vector(63 downto 0);
    count:std_logic_vector(15 downto 0);
    pend:std_logic_vector(12 downto 0);
  end record;
  type t_queue is array(0 to C_SLOTS-1) of t_entry;
  signal q:t_queue;
  signal wr,rd:natural range 0 to C_SLOTS-1:=0;
  signal used:natural range 0 to C_SLOTS:=0;
  signal bad:std_logic:='0';
  signal why:std_logic_vector(3 downto 0):=(others=>'0');
  -- Carry-fold every 16-bit word as it arrives rather than at packet EOF.
  -- An end-around carry is associative: ones_add(ones_add(a,b),c)
  -- equals the 16-bit fold of (a+b+c) for these nonnegative operands.
  function ones_add16(a,b:unsigned(15 downto 0)) return unsigned is
    variable wide:unsigned(16 downto 0);
    variable folded:unsigned(16 downto 0);
  begin
    wide:=('0' & a)+('0' & b);
    folded:=('0' & wide(15 downto 0))+unsigned'(16 downto 1 => '0', 0 => wide(16));
    return folded(15 downto 0);
  end function;
  function bump(n:natural) return natural is
  begin
    if n=C_SLOTS-1 then return 0; else return n+1; end if;
  end function;
begin
  assert G_MAX_FRAME_BYTES>=128 and G_MAX_FRAME_BYTES<=4096 severity failure;
  assert G_UDP_PORT<=65535 severity failure;
  assert G_SLOT_BITS>=1 and G_SLOT_BITS<=5 severity failure;
  fatal<=bad; fatal_reason<=why;
  head_valid<='1' when used/=0 and bad='0' else '0';
  head_status<=q(rd).status when used/=0 else "10";
  head_reason<=q(rd).reason when used/=0 else x"D";
  head_session<=q(rd).session when used/=0 else (others=>'0');
  head_sequence<=q(rd).seq when used/=0 else (others=>'0');
  head_count<=q(rd).count when used/=0 else (others=>'0');
  head_payload_end<=q(rd).pend when used/=0 else (others=>'0');

  process(clk)
    variable pos:natural range 0 to G_MAX_FRAME_BYTES:=0;
    variable et,iplen,udp_dst_port,udplen,ck:natural range 0 to 65535:=0;
    variable ips,udps:unsigned(15 downto 0):=(others=>'0');
    variable ipgood:boolean:=true;
    variable hi:std_logic_vector(7 downto 0):=(others=>'0');
    variable sess:std_logic_vector(79 downto 0):=(others=>'0');
    variable sq:std_logic_vector(63 downto 0):=(others=>'0');
    variable cnt:std_logic_vector(15 downto 0):=(others=>'0');
    variable n:natural;
    variable entry:t_entry;
    variable put,take:natural range 0 to 1;
    variable end_udp:natural;
    variable udp_word:unsigned(15 downto 0):=(others=>'0');
    variable udp_add:boolean:=false;
  begin
    if rising_edge(clk) then
      if rst='1' then
        wr<=0;rd<=0;used<=0;bad<='0';why<=(others=>'0');
        pos:=0;et:=0;iplen:=0;udp_dst_port:=0;udplen:=0;ck:=0;
        ips:=(others=>'0');udps:=to_unsigned(17,16);ipgood:=true;
        sess:=(others=>'0');sq:=(others=>'0');cnt:=(others=>'0');
      elsif bad='0' then
        put:=0;take:=0;
        if consume='1' then
          if used=0 then bad<='1';why<=x"D";
          else take:=1;rd<=bump(rd);end if;
        end if;
        if rx_valid='1' then
          if pos=0 then
            et:=0;iplen:=0;udp_dst_port:=0;udplen:=0;ck:=0;
            ips:=(others=>'0');udps:=to_unsigned(17,16);ipgood:=true;
            sess:=(others=>'0');sq:=(others=>'0');cnt:=(others=>'0');
          end if;
          if pos=G_MAX_FRAME_BYTES then
            bad<='1';why<=x"2";
          else
            -- Select at most ONE UDP accumulator update per RX byte.
            -- This avoids chaining multiple checksum adders through
            -- independent if statements in one 125 MHz clock period.
            udp_add:=false;
            -- Byte-serial checks folded in parallel with MAC receive.
            case pos is
              when 12 | 13 => et:=(et*256+to_integer(unsigned(rx_data))) mod 65536;
              when 14 => if rx_data/=x"45" then ipgood:=false;end if;
              when 16 | 17 => iplen:=(iplen*256+to_integer(unsigned(rx_data))) mod 65536;
              when 20 => if (unsigned(rx_data) and to_unsigned(16#BF#,8))/=to_unsigned(0,8) then ipgood:=false;end if;
              when 21 => if rx_data/=x"00" then ipgood:=false;end if;
              when 23 => if rx_data/=x"11" then ipgood:=false;end if;
              when 36 | 37 => udp_dst_port:=(udp_dst_port*256+to_integer(unsigned(rx_data))) mod 65536;
              when 38 | 39 => udplen:=(udplen*256+to_integer(unsigned(rx_data))) mod 65536;
              when 40 | 41 => ck:=(ck*256+to_integer(unsigned(rx_data))) mod 65536;
              when others => null;
            end case;
            if pos>=14 and pos<=33 then
              if ((pos-14) mod 2)=0 then hi:=rx_data;
              else ips:=ones_add16(ips,unsigned(hi & rx_data));end if;
            end if;
            if pos>=26 and pos<=33 then
              -- Source/destination bytes share IP checksum word boundaries.
              if ((pos-26) mod 2)=0 then hi:=rx_data;
              else udp_word:=unsigned(hi & rx_data);udp_add:=true;end if;
            end if;
            -- UDP length is not known until bytes 38..39. Accumulate
            -- bytes 34..39 unconditionally, then respect the decoded limit.
            if pos>=34 then
              end_udp:=34+udplen;
              if pos<=39 or pos<end_udp then
                if ((pos-34) mod 2)=0 then hi:=rx_data;
                else udp_word:=unsigned(hi & rx_data);udp_add:=true;end if;
                if pos=end_udp-1 and udplen mod 2=1 then
                  udp_word:=unsigned(rx_data & x"00");udp_add:=true;
                end if;
              end if;
            end if;
            -- Pseudoheader's UDP length becomes known at byte 39.
            -- Byte 42 is an even byte (no completed UDP 16-bit word), so
            -- this addition does not cascade behind another checksum add.
            if pos=42 then udp_word:=to_unsigned(udplen,16);udp_add:=true;end if;
            if udp_add then udps:=ones_add16(udps,udp_word);end if;
            if pos>=42 and pos<=51 then sess:=sess(71 downto 0)&rx_data;end if;
            if pos>=52 and pos<=59 then sq:=sq(55 downto 0)&rx_data;end if;
            if pos=60 or pos=61 then cnt:=cnt(7 downto 0)&rx_data;end if;
            if rx_last='1' then
              n:=pos+1;
              entry.status:="00";entry.reason:=(others=>'0');
              entry.session:=sess;entry.seq:=sq;entry.count:=cnt;
              entry.pend:=std_logic_vector(to_unsigned((34+udplen) mod 8192,13));
              if rx_user='1' or n<62 then entry.status:="10";entry.reason:=x"1";
              elsif et/=16#0800# or udp_dst_port/=G_UDP_PORT then entry.status:="01";
              elsif not ipgood or iplen<48 or udplen<28 or
                    iplen/=20+udplen or 14+iplen>n then
                entry.status:="10";entry.reason:=x"2";
              elsif ips/=to_unsigned(65535,16) then
                entry.status:="10";entry.reason:=x"3";
              elsif ck/=0 and udps/=to_unsigned(65535,16) then
                entry.status:="10";entry.reason:=x"4";
              elsif unsigned(cnt)=to_unsigned(65535,16) then
                entry.status:="10";entry.reason:=x"A";
              end if;
              if used=C_SLOTS and take=0 then
                bad<='1';why<=x"1";
              else
                q(wr)<=entry;
                wr<=bump(wr);
                put:=1;
              end if;
              pos:=0;
            else
              pos:=pos+1;
            end if;
          end if;
        end if;
        if used+put<take or used+put-take>C_SLOTS then
          bad<='1';why<=x"1";
        else
          used<=used+put-take;
        end if;
      end if;
    end if;
  end process;
end architecture;
