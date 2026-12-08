library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;

entity tb_surface_global is end entity;
architecture bench of tb_surface_global is
    constant W : positive := 8;
    constant H : positive := 4;
    subtype rgb24 is std_logic_vector(23 downto 0);
    type colors_t is array(0 to W-1) of rgb24;
    constant INPUTS : colors_t := (x"909090",x"B98B66",x"EB4444",x"DFD030",
                                  x"35B744",x"29BBD0",x"3665DF",x"CF45D0");
    constant EXPECTED : colors_t := (x"8A898B",x"B17F62",x"823435",x"E3D286",
                                    x"377741",x"85CDD2",x"3D4D8D",x"CB89D3");
    signal clk : std_logic := '0';
    signal reset_n, sv, sr, ss, se, mv, mr, ms, me : std_logic := '0';
    signal sd, md : std_logic_vector(31 downto 0) := (others=>'0');
    signal test_passed : std_logic := '0';
    function expand(c : rgb24) return std_logic_vector is
    begin return "00" & c(23 downto 16) & "00" & c(15 downto 8) & "00" & c(7 downto 0) & "00"; end;
    function sample_index(n : natural) return natural is
    begin
        if n<W*H then return n mod W; else return W-1-n mod W; end if;
    end;
begin
    clk <= not clk after 5 ns;
    dut : entity work.surface_contour_select
        generic map (G_MAX_WIDTH=>W,G_MAX_HEIGHT=>H)
        port map (aclk=>clk,aresetn=>reset_n,enable=>'1',
                  dimensions=>std_logic_vector(to_unsigned(H,16)) & std_logic_vector(to_unsigned(W,16)),
                  s_axis_tdata=>sd,s_axis_tvalid=>sv,s_axis_tready=>sr,s_axis_tuser=>ss,s_axis_tlast=>se,
                  m_axis_tdata=>md,m_axis_tvalid=>mv,m_axis_tready=>mr,m_axis_tuser=>ms,m_axis_tlast=>me,
                  filtered=>open);
    process
        variable sent, received, cycles : natural := 0;
        variable held : std_logic_vector(33 downto 0);
        variable stalled : boolean := false;
        variable bubble : boolean := false;
    begin
        wait for 40 ns;
        reset_n<='1';
        while received<2*W*H loop
            sv<='0';
            if sent<2*W*H and not bubble then
                sv<='1'; sd<=expand(INPUTS(sample_index(sent)));
                ss<='1' when sent mod (W*H)=0 else '0';
                se<='1' when sent mod W=W-1 else '0';
            end if;
            mr<='0' when cycles mod 7=1 or cycles mod 7=2 else '1';
            wait until rising_edge(clk);
            if stalled then
                assert mv='1' and held=(ms & me & md) report "Output changed while stalled" severity failure;
            end if;
            stalled:=mv='1' and mr='0';
            held:=ms & me & md;
            bubble:=false;
            if sv='1' and sr='1' then
                sent:=sent+1; bubble:=sent mod 5=0;
            end if;
            if mv='1' and mr='1' then
                assert received<sent report "Spurious output" severity failure;
                assert (ms='1')=(received mod (W*H)=0) and (me='1')=(received mod W=W-1)
                    report "SOF/EOL mismatch" severity failure;
                assert md=expand(EXPECTED(sample_index(received)))
                    report "Unexpected palette colour at pixel " & integer'image(received) severity failure;
                received:=received+1;
            end if;
            cycles:=cycles+1;
            assert cycles<1000 report "Stream timeout" severity failure;
        end loop;
        assert sent=2*W*H severity failure;
        report "PASS global surface: all eight families, two frames, bubbles and stalls";
        test_passed<='1';
        wait for 0 ns;
        finish;
        wait;
    end process;
end architecture;
