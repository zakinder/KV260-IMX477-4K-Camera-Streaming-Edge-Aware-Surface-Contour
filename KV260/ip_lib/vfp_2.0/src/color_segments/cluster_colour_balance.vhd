library ieee;
use ieee.std_logic_1164.all;
use work.vpf_records.all;

-- One estimator per input stream, shared by every centroid in a cluster bank.
entity cluster_colour_balance is
    port (
        clk, rst_l : in std_logic;
        iRgb       : in channel;
        oRgb       : out channel
    );
end entity;

architecture rtl of cluster_colour_balance is
    component rgb_colour_balance is
        port (
            clk, rst_n, cfg_enable, cfg_manual : in std_logic;
            cfg_gain_r, cfg_gain_g, cfg_gain_b : in std_logic_vector(15 downto 0);
            sts_gain_r, sts_gain_g, sts_gain_b : out std_logic_vector(15 downto 0);
            sts_used_gray : out std_logic;
            s_valid, s_sof, s_eol : in std_logic;
            s_r, s_g, s_b : in std_logic_vector(7 downto 0);
            m_valid, m_sof, m_eol : out std_logic;
            m_r, m_g, m_b : out std_logic_vector(7 downto 0)
        );
    end component;
    signal red, green, blue : std_logic_vector(7 downto 0);
    signal eof_d : std_logic;
    signal x_d, y_d : integer;
begin
    balance : rgb_colour_balance
        port map (
            clk => clk, rst_n => rst_l, cfg_enable => '1', cfg_manual => '0',
            cfg_gain_r => x"1000", cfg_gain_g => x"1000", cfg_gain_b => x"1000",
            sts_gain_r => open, sts_gain_g => open, sts_gain_b => open,
            sts_used_gray => open,
            s_valid => iRgb.valid, s_sof => iRgb.sof, s_eol => iRgb.eol,
            s_r => iRgb.red(9 downto 2), s_g => iRgb.green(9 downto 2),
            s_b => iRgb.blue(9 downto 2),
            m_valid => oRgb.valid, m_sof => oRgb.sof, m_eol => oRgb.eol,
            m_r => red, m_g => green, m_b => blue
        );
    oRgb.red   <= red & "00";
    oRgb.green <= green & "00";
    oRgb.blue  <= blue & "00";

    process (clk, rst_l)
    begin
        if rst_l = '0' then
            eof_d <= '0';
            oRgb.eof <= '0';
            x_d <= 0;
            y_d <= 0;
            oRgb.xcnt <= 0;
            oRgb.ycnt <= 0;
        elsif rising_edge(clk) then
            eof_d <= iRgb.valid and iRgb.eof;
            oRgb.eof <= eof_d;
            x_d <= iRgb.xcnt;
            y_d <= iRgb.ycnt;
            oRgb.xcnt <= x_d;
            oRgb.ycnt <= y_d;
        end if;
    end process;
end architecture;
