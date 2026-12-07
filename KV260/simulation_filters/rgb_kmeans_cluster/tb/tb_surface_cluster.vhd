-- Three consecutive scenes check same-frame bypass, previous-frame training,
-- nearest palette output, EOL/SOF, and FIFO backpressure with a free-running DUT.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_surface_cluster is end;
architecture test of tb_surface_cluster is
  constant WIDTH : positive := 80;
  constant HEIGHT : positive := 2;
  signal clk, rst_n, sv, ss, sl, mr : std_logic := '0';
  signal sr, mv, ms, ml : std_logic;
  signal sd, mean, md : std_logic_vector(23 downto 0) := (others => '0');
  function flag(b : boolean) return std_logic is
  begin
    if b then return '1'; else return '0'; end if;
  end;
  function query(n : natural) return std_logic_vector is
  begin
    if n mod 3=0 then return x"fa1010"; else return x"10fa10"; end if;
  end;
begin
  clk <= not clk after 5 ns;
  dut : entity work.axis_surface_cluster generic map (WIDTH,HEIGHT)
    port map (clk,rst_n,x"0002",mean,sd,sv,ss,sl,sr,md,mv,ms,ml,mr);
  process
  begin
    wait until falling_edge(clk); rst_n <= '1';
    for frame in 0 to 2 loop
      for n in 0 to WIDTH*HEIGHT-1 loop
        if n mod 7=0 then sv <= '0'; wait until rising_edge(clk); end if;
        sv <= '1'; ss <= flag(n=0); sl <= flag(n mod WIDTH=WIDTH-1); sd <= query(n);
        if frame=0 then
          case n mod 4 is
            when 0 => mean <= x"d01010";
            when 1 => mean <= x"10d010";
            when 2 => mean <= x"f01010";
            when others => mean <= x"10f010";
          end case;
        else mean <= x"1010e0"; end if;
        wait until rising_edge(clk) and sr='1';
      end loop;
    end loop;
    sv <= '0'; wait;
  end process;
  process
    variable cycles : natural := 0;
    variable expected, held : std_logic_vector(25 downto 0);
    variable stalled : boolean := false;
  begin
    for frame in 0 to 2 loop
      for n in 0 to WIDTH*HEIGHT-1 loop
        loop
          wait until rising_edge(clk);
          if stalled then assert mv='1' and (ms & ml & md)=held severity failure; end if;
          stalled := mv='1' and mr='0'; held := ms & ml & md;
          cycles := cycles+1; mr <= flag(cycles mod 157 >= 85);
          assert cycles < 20000 report "Cluster stream timeout frame " & integer'image(frame) & " pixel " & integer'image(n) severity failure;
          exit when mv='1' and mr='1';
        end loop;
        expected(25 downto 24) := flag(n=0) & flag(n mod WIDTH=WIDTH-1);
        if frame=0 then expected(23 downto 0) := query(n);
        elsif frame=2 then
          if n mod 3=0 then expected(23 downto 0) := x"f71013";
          else expected(23 downto 0) := x"10f713"; end if;
        elsif n mod 3=0 then expected(23 downto 0) := x"f71010";
        else expected(23 downto 0) := x"10f710"; end if;
        assert (ms & ml & md)=expected report "Pixel mismatch, frame " & integer'image(frame)
          & " pixel " & integer'image(n) & " actual " & to_hstring(md) severity failure;
      end loop;
    end loop;
    report "PASS: three-frame palette and AXI scoreboard"; std.env.finish;
  end process;
end;
