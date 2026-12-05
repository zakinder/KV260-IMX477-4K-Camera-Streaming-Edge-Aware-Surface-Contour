--------------------------------------------------------------------------------
-- File        : recip_lut_rom.vhd
-- Description : 4096x18-bit Q0.24 reciprocal ROM: round(2^24 / W).
--               Declared as an architecture-local initialized signal with
--               rom_style="block" per AMD UG901 -> infers 2x RAMB36E2.
-- Latency     : Exactly 1 clock cycle.
--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity recip_lut_rom is
  port (
    clk    : in  std_logic;
    i_addr : in  unsigned(11 downto 0);
    o_data : out unsigned(17 downto 0)
  );
end entity;

architecture rtl of recip_lut_rom is

  type recip_rom_t is array (0 to 4095) of unsigned(17 downto 0);

  function init_recip_rom return recip_rom_t is
    variable rom : recip_rom_t := (others => (others => '0'));
  begin
    -- The center tap alone contributes 8 * 32. Lower addresses are idle or unreachable.
    for w in 256 to rom'high loop
      rom(w) := to_unsigned((16777216 + (w / 2)) / w, 18);
    end loop;
    return rom;
  end function;

  signal recip_rom : recip_rom_t := init_recip_rom;
  attribute rom_style : string;
  attribute rom_style of recip_rom : signal is "block";

  signal data_r : unsigned(17 downto 0) := (others => '0');

begin

  process(clk)
  begin
    if rising_edge(clk) then
      data_r <= recip_rom(to_integer(i_addr));
    end if;
  end process;

  o_data <= data_r;

end architecture;