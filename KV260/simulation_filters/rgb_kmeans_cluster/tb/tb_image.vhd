library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use work.jpeg_reader_pkg.all;
use work.bmp_writer_pkg.all;
use work.rgb_cluster_pkg.all;

entity tb_image is
  generic (G_INPUT,G_OUTPUT,G_LUT : string; G_WIDTH,G_HEIGHT : positive; G_GAPS : boolean := false; G_DECODED_BMP : string := "");
end;
architecture bench of tb_image is
  signal clk,rst_n,test_passed : std_logic := '0';
  signal src : channel := ('0','0','0','0',0,0,(others=>'0'),(others=>'0'),(others=>'0'));
  signal dst : channel;
  signal mode : natural := 15;
  signal addr : natural := 255;
  signal data : std_logic_vector(23 downto 0) := (others=>'0');
  function flag(b : boolean) return std_logic is
  begin
    if b then return '1'; else return '0'; end if;
  end;
begin
  clk <= not clk after 5 ns;
  dut : entity work.rgb_kmeans_cluster_engine
    port map(clk,rst_n,src,mode,data,open,addr,0,dst);
  process
    file cfg : text open read_mode is G_LUT;
    variable row : line;
    variable m,a,w,h : natural;
    variable v : std_logic_vector(23 downto 0);
    variable img : frame_ptr;
    variable rng : unsigned(15 downto 0) := x"ACE1";
  begin
    wait for 50 ns;
    rst_n <= '1';
    assert not endfile(cfg) report "Empty LUT file" severity failure;
    while not endfile(cfg) loop
      readline(cfg,row);
      read(row,m); read(row,a); hread(row,v);
      mode <= m; addr <= a; data <= v;
      wait until rising_edge(clk);
      wait until rising_edge(clk);
    end loop;
    addr <= 255;
    for i in 1 to 40 loop wait until rising_edge(clk); end loop;
    read_image(G_INPUT,G_DECODED_BMP,img,w,h);
    assert w=G_WIDTH and h=G_HEIGHT severity failure;
    for y in 0 to h-1 loop
      for x in 0 to w-1 loop
        if G_GAPS then
          rng := rng(14 downto 0) & (rng(15) xor rng(13) xor rng(12) xor rng(10));
          if rng(2 downto 0)="000" then
            src.valid <= '0'; src.sof <= '0'; src.eol <= '0'; src.eof <= '0';
            wait until rising_edge(clk);
          end if;
        end if;
        v := std_logic_vector(to_unsigned(img(y*w+x),24));
        src <= ('1',flag(x=0 and y=0),flag(x=w-1),flag(x=w-1 and y=h-1),
                x,y,v(23 downto 16)&"00",v(15 downto 8)&"00",v(7 downto 0)&"00");
        wait until rising_edge(clk);
      end loop;
    end loop;
    deallocate(img);
    src.valid <= '0'; src.sof <= '0'; src.eol <= '0'; src.eof <= '0';
    wait for 2 us;
    assert false report "Output frame timed out" severity failure;
    wait;
  end process;
  process
    file bmp : bmp_file_t;
    variable n : natural := 0;
    variable pixel : std_logic_vector(23 downto 0);
  begin
    file_open(bmp,G_OUTPUT,write_mode);
    bmp_header(bmp,G_WIDTH,G_HEIGHT);
    while n<G_WIDTH*G_HEIGHT loop
      wait until falling_edge(clk);
      if dst.valid='1' then
        assert dst.sof=flag(n=0) and dst.eol=flag(n mod G_WIDTH=G_WIDTH-1)
          and dst.eof=flag(n=G_WIDTH*G_HEIGHT-1) report "Frame sync error" severity failure;
        pixel := dst.red(9 downto 2)&dst.green(9 downto 2)&dst.blue(9 downto 2);
        assert not is_x(pixel) report "Undefined RGB output" severity failure;
        bmp_pixel(bmp,to_integer(unsigned(pixel)));
        if dst.eol='1' then bmp_end_line(bmp,G_WIDTH); end if;
        n := n+1;
      end if;
    end loop;
    file_close(bmp);
    test_passed <= '1';
    wait for 0 ns;
    std.env.finish;
    wait;
  end process;
end;
