library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.jpeg_reader_pkg.all;
use work.bmp_writer_pkg.all;

entity tb_surface_image is
  generic (G_INPUT, G_OUTPUT : string; G_WIDTH, G_HEIGHT : positive; G_GAPS : boolean := false; G_DECODED_BMP : string := ""; G_EXACT_FILL : boolean := true);
end;
architecture bench of tb_surface_image is
  signal clk, rst_n, test_passed : std_logic := '0';
  signal sv, ss, sl : std_logic := '0';
  signal sr, mv, ms, ml : std_logic;
  signal mr : std_logic := '1';
  signal sd, md : std_logic_vector(23 downto 0) := (others => '0');
  signal in10,out10 : std_logic_vector(31 downto 0);
  function flag(b : boolean) return std_logic is
  begin
    if b then return '1'; else return '0'; end if;
  end;
begin
  clk <= not clk after 5 ns;
  in10 <= "00" & sd(23 downto 16) & "00" & sd(15 downto 8) & "00" & sd(7 downto 0) & "00";
  md <= out10(29 downto 22) & out10(19 downto 12) & out10(9 downto 2);
  dut : entity work.surface_contour_select
    generic map (G_MAX_WIDTH => G_WIDTH, G_MAX_HEIGHT => G_HEIGHT, G_EXACT_FILL => G_EXACT_FILL)
    port map (clk, rst_n, '1', std_logic_vector(to_unsigned(G_HEIGHT,16) & to_unsigned(G_WIDTH,16)),
              in10, sv, sr, ss, sl, out10, mv, mr, ms, open, ml);
  process
    variable img : frame_ptr;
    variable w,h : natural;
  begin
    read_image(G_INPUT,G_DECODED_BMP,img,w,h);
    assert w=G_WIDTH and h=G_HEIGHT severity failure;
    wait until falling_edge(clk); rst_n <= '1';
    for frame in 1 to 2 loop
      for y in 0 to h-1 loop
        for x in 0 to w-1 loop
          if G_GAPS and (x+y) mod 11=0 then
            sv <= '0'; wait until rising_edge(clk);
          end if;
          sd <= std_logic_vector(to_unsigned(img(y*w+x),24));
          sv <= '1'; ss <= flag(x=0 and y=0); sl <= flag(x=w-1);
          wait until rising_edge(clk) and sr='1';
        end loop;
      end loop;
    end loop;
    sv <= '0'; deallocate(img); wait;
  end process;
  process
    file bmp : bmp_file_t;
    variable cycles, idle : natural := 0;
  begin
    file_open(bmp,G_OUTPUT,write_mode); bmp_header(bmp,G_WIDTH,G_HEIGHT);
    for frame in 1 to 2 loop
      for n in 0 to G_WIDTH*G_HEIGHT-1 loop
        loop
          wait until rising_edge(clk);
          cycles := cycles+1; idle := idle+1;
          mr <= flag(not G_GAPS or cycles mod 131 >= 68);
          assert idle < 10000+200*G_WIDTH report "Surface stream timed out" severity failure;
          exit when mv='1' and mr='1';
        end loop;
        idle := 0;
        assert ms=flag(n=0) and ml=flag(n mod G_WIDTH=G_WIDTH-1)
          report "Surface frame markers misaligned" severity failure;
        assert not is_x(md) report "Undefined surface RGB" severity failure;
        if frame=2 then
          bmp_pixel(bmp,to_integer(unsigned(md)));
          if ml='1' then bmp_end_line(bmp,G_WIDTH); end if;
        end if;
      end loop;
    end loop;
    file_close(bmp); test_passed <= '1'; wait for 0 ns; std.env.finish; wait;
  end process;
end;
