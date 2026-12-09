library ieee;
use ieee.std_logic_1164.all;
use work.rgb_cluster_pkg.all;
use work.rgb_live_matte_pkg.all;

-- Complement the upstream vertical tone pass with a causal horizontal pass.
-- Reset horizontal support at row and colour-family boundaries.
entity rgb_feedback_surface is
    port (clk, rst_n : in std_logic; source : in channel;
          source_family : in natural range 0 to 7;
          filtered : out channel; filtered_family : out natural range 0 to 7);
end entity;

architecture rtl of rgb_feedback_surface is
    signal left : rgb8;
    signal left_family : natural range 0 to 7;
begin
    process(clk)
        variable c : rgb8;
        variable connected : boolean;
        variable word : std_logic_vector(23 downto 0);
    begin
        if rising_edge(clk) then
            if rst_n='0' then
                filtered <= CHANNEL_ZERO; filtered_family <= 0;
                left <= (others => 0); left_family <= 0;
            else
                filtered <= source;
                if source.valid='1' then
                    c := unpack(source.red(9 downto 2) & source.green(9 downto 2) & source.blue(9 downto 2));
                    connected := source.xcnt /= 0 and source_family = left_family;
                    for k in c'range loop
                        connected := connected and c(k) <= left(k)+64 and left(k) <= c(k)+64;
                    end loop;
                    if connected then
                        for k in c'range loop c(k) := (3*left(k)+c(k)+2)/4; end loop;
                    end if;
                    left <= c; left_family <= source_family;
                    filtered_family <= source_family;
                    word := pack(c);
                    filtered.red <= word(23 downto 16) & "00";
                    filtered.green <= word(15 downto 8) & "00";
                    filtered.blue <= word(7 downto 0) & "00";
                end if;
            end if;
        end if;
    end process;
end architecture;
