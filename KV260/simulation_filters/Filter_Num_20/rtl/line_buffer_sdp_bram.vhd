--------------------------------------------------------------------------------
-- File        : line_buffer_sdp_bram.vhd
-- Description : UG901-compliant Simple Dual-Port BRAM line buffer (1-cycle
--               synchronous read, zero collision when rd_addr /= wr_addr).
--               Infers RAMB36E2 on AMD UltraScale+ (KV260 / XCK26).
--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity line_buffer_sdp_bram is
  generic (
    DATA_WIDTH : positive := 24;
    DEPTH      : positive := 2048;
    ADDR_WIDTH : positive := 11
  );
  port (
    clk       : in  std_logic;
    i_wr_en   : in  std_logic;
    i_wr_addr : in  unsigned(ADDR_WIDTH - 1 downto 0);
    i_wr_data : in  std_logic_vector(DATA_WIDTH - 1 downto 0);
    i_rd_en   : in  std_logic;
    i_rd_addr : in  unsigned(ADDR_WIDTH - 1 downto 0);
    o_rd_data : out std_logic_vector(DATA_WIDTH - 1 downto 0)
  );
end entity;

architecture rtl of line_buffer_sdp_bram is
  type ram_t is array (0 to DEPTH - 1) of std_logic_vector(DATA_WIDTH - 1 downto 0);
  signal ram_mem : ram_t := (others => (others => '0'));
  attribute ram_style : string;
  attribute ram_style of ram_mem : signal is "block";
begin

  process(clk)
  begin
    if rising_edge(clk) then
      if i_wr_en = '1' then
        ram_mem(to_integer(i_wr_addr)) <= i_wr_data;
      end if;
      if i_rd_en = '1' then
        o_rd_data <= ram_mem(to_integer(i_rd_addr));
      end if;
    end if;
  end process;

end architecture;