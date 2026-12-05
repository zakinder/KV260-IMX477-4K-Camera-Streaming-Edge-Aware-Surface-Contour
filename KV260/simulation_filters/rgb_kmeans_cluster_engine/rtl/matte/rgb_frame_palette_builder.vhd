library ieee;
use ieee.std_logic_1164.all;

-- Stream a prepared table of 30 RGB888 words into the engine's direct bank 2.
-- Provide combinational palette_word for palette_slot and keep the source table
-- fixed until palette_ready. Pulse start in a safe window, or hold it until
-- accepted. The controller must drain the classifier before opening the window
-- and withhold the next SOF until ready. Individual writes change the active
-- bank; this interface cannot swap tables atomically during an active frame.
entity rgb_frame_palette_builder is
    port (
        clk, rst_n     : in std_logic;
        start          : in std_logic;
        window_safe    : in std_logic;
        palette_slot   : out natural range 1 to 30;
        palette_word   : in std_logic_vector(23 downto 0);
        k_ind_w        : out natural;
        centroid_lut_in : out std_logic_vector(23 downto 0);
        palette_ready  : out std_logic
    );
end entity;

architecture rtl of rgb_frame_palette_builder is
    type state_t is (idle, writing, commit_last);
    signal state : state_t;
    signal slot : natural range 1 to 30;
begin
    palette_slot <= slot;
    centroid_lut_in <= palette_word;
    k_ind_w <= 61 - slot when rst_n = '1' and window_safe = '1' and state /= idle else 255;

    process (clk)
    begin
        if rising_edge(clk) then
            if rst_n = '0' then
                state <= idle;
                slot <= 1;
                palette_ready <= '0';
            else
                case state is
                    when idle =>
                        if start = '1' and window_safe = '1' then
                            slot <= 1;
                            palette_ready <= '0';
                            state <= writing;
                        end if;
                    when writing =>
                        if window_safe = '1' then
                            if slot = 30 then
                                state <= commit_last;
                            else
                                slot <= slot + 1;
                            end if;
                        end if;
                    when commit_last =>
                        if window_safe = '1' then
                            -- The engine captures the old shadow on each write.
                            -- Repeating slot 30 makes the last entry visible.
                            palette_ready <= '1';
                            state <= idle;
                        end if;
                end case;
            end if;
        end if;
    end process;
end architecture;
