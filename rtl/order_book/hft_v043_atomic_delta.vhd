-- SPDX-License-Identifier: MIT
-- KR260 HFT v0.4.3 simulation-only building block.
-- Converts an accepted order-index response into ONE atomic level update.
-- Removing and adding the two sides of a replace must be committed together
-- by the downstream price-level store. No partial BBO publication is allowed.
-- Clock domain: same 125 MHz J10B RX clock as the v0.4.2 order index.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity hft_v043_atomic_delta is
  port (
    clk             : in  std_logic;
    rst             : in  std_logic;
    in_valid        : in  std_logic;
    in_ready        : out std_logic;
    in_status       : in  std_logic_vector(2 downto 0);
    in_opcode       : in  std_logic_vector(2 downto 0);
    in_symbol       : in  std_logic_vector(15 downto 0);
    in_side         : in  std_logic;
    in_old_price    : in  std_logic_vector(31 downto 0);
    in_old_qty      : in  std_logic_vector(31 downto 0);
    in_new_price    : in  std_logic_vector(31 downto 0);
    in_new_qty      : in  std_logic_vector(31 downto 0);
    out_valid       : out std_logic;
    out_ready       : in  std_logic;
    out_error       : out std_logic;
    out_symbol      : out std_logic_vector(15 downto 0);
    out_side        : out std_logic;
    out_remove      : out std_logic;
    out_remove_order : out std_logic;
    out_remove_price: out std_logic_vector(31 downto 0);
    out_remove_qty  : out std_logic_vector(31 downto 0);
    out_add         : out std_logic;
    out_add_order : out std_logic;
    out_add_price   : out std_logic_vector(31 downto 0);
    out_add_qty     : out std_logic_vector(31 downto 0)
  );
end entity;

architecture rtl of hft_v043_atomic_delta is
  constant C_ADD     : std_logic_vector(2 downto 0) := "000";
  constant C_ADD_F   : std_logic_vector(2 downto 0) := "001";
  constant C_EXEC    : std_logic_vector(2 downto 0) := "010";
  constant C_EXEC_PX : std_logic_vector(2 downto 0) := "011";
  constant C_CANCEL  : std_logic_vector(2 downto 0) := "100";
  constant C_DELETE  : std_logic_vector(2 downto 0) := "101";
  constant C_REPLACE : std_logic_vector(2 downto 0) := "110";
  signal valid_q, error_q, remove_q, add_q : std_logic := '0';
  signal remove_order_q, add_order_q : std_logic := '0';
  signal symbol_q : std_logic_vector(15 downto 0) := (others => '0');
  signal side_q : std_logic := '0';
  signal remove_price_q, remove_qty_q, add_price_q, add_qty_q :
    std_logic_vector(31 downto 0) := (others => '0');
begin
  in_ready <= '1' when valid_q = '0' or out_ready = '1' else '0';
  out_valid <= valid_q;
  out_error <= error_q;
  out_symbol <= symbol_q;
  out_side <= side_q;
  out_remove <= remove_q;
  out_remove_order <= remove_order_q;
  out_remove_price <= remove_price_q;
  out_remove_qty <= remove_qty_q;
  out_add <= add_q;
  out_add_order <= add_order_q;
  out_add_price <= add_price_q;
  out_add_qty <= add_qty_q;

  process(clk)
    variable old_q, new_q : unsigned(31 downto 0);
    variable bad : boolean;
  begin
    if rising_edge(clk) then
      if rst = '1' then
        valid_q <= '0'; error_q <= '0'; remove_q <= '0'; add_q <= '0';
        remove_order_q <= '0'; add_order_q <= '0';
        symbol_q <= (others => '0'); side_q <= '0';
        remove_price_q <= (others => '0'); remove_qty_q <= (others => '0');
        add_price_q <= (others => '0'); add_qty_q <= (others => '0');
      elsif valid_q = '0' or out_ready = '1' then
        valid_q <= in_valid;
        if in_valid = '1' then
          old_q := unsigned(in_old_qty);
          new_q := unsigned(in_new_qty);
          bad := (in_status /= "000");
          symbol_q <= in_symbol;
          side_q <= in_side;
          error_q <= '0';
          remove_q <= '0'; add_q <= '0';
          remove_order_q <= '0'; add_order_q <= '0';
          remove_price_q <= (others => '0'); remove_qty_q <= (others => '0');
          add_price_q <= (others => '0'); add_qty_q <= (others => '0');
          if not bad then
            case in_opcode is
              when C_ADD | C_ADD_F =>
                bad := new_q = to_unsigned(0, 32) or
                       in_new_price = x"00000000" or old_q /= to_unsigned(0, 32);
                if not bad then
                  add_q <= '1'; add_order_q <= '1';
                  add_price_q <= in_new_price;
                  add_qty_q <= in_new_qty;
                end if;
              when C_EXEC | C_EXEC_PX | C_CANCEL =>
                -- C execution price is *not* the book resting price.
                -- Index response old/new prices must both be resting price.
                bad := old_q = to_unsigned(0, 32) or new_q >= old_q or
                       in_old_price /= in_new_price;
                if not bad then
                  remove_q <= '1';
                  if new_q=to_unsigned(0,32) then remove_order_q <= '1'; end if;
                  remove_price_q <= in_old_price;
                  remove_qty_q <= std_logic_vector(old_q - new_q);
                end if;
              when C_DELETE =>
                bad := old_q = to_unsigned(0, 32) or new_q /= to_unsigned(0, 32);
                if not bad then
                  remove_q <= '1'; remove_order_q <= '1';
                  remove_price_q <= in_old_price;
                  remove_qty_q <= in_old_qty;
                end if;
              when C_REPLACE =>
                bad := old_q = to_unsigned(0, 32) or new_q = to_unsigned(0, 32) or
                       in_new_price = x"00000000";
                if not bad then
                  -- ONE indivisible transaction, even for same-price replace.
                  remove_q <= '1'; add_q <= '1';
                  remove_order_q <= '1'; add_order_q <= '1';
                  remove_price_q <= in_old_price;
                  remove_qty_q <= in_old_qty;
                  add_price_q <= in_new_price;
                  add_qty_q <= in_new_qty;
                end if;
              when others =>
                bad := true;
            end case;
          end if;
          if bad then
            error_q <= '1';
            remove_q <= '0'; add_q <= '0';
            remove_order_q <= '0'; add_order_q <= '0';
          end if;
        else
          error_q <= '0';
          remove_q <= '0'; add_q <= '0';
          remove_order_q <= '0'; add_order_q <= '0';
        end if;
      end if;
    end if;
  end process;
end architecture;
