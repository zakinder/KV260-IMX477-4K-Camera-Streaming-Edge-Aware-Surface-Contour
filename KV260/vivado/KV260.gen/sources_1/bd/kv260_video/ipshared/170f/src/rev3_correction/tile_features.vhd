library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.rev3_math.all;

-- Source and baseline are two aligned RGB8 streams. The eight signed fields are
-- packed low-to-high as Ymean, R-G, G-B, Yrange for source, then baseline.
entity tile_features is
  generic(width:positive:=2048; height:positive:=1152);
  port(clk,rst:in std_logic;
       s_valid:in std_logic;s_ready:out std_logic;
       s_src,s_base:in std_logic_vector(23 downto 0);
       m_valid:out std_logic;m_ready:in std_logic;
       m_fields:out std_logic_vector(71 downto 0);m_sof,m_eol:out std_logic);
end;
architecture rtl of tile_features is
  type summary is record
    r,g,b:natural range 0 to 4080;
    lo,hi:natural range 0 to 255;
  end record;
  constant empty:summary:=(0,0,0,255,0);
  type pair is array(0 to 1) of summary;
  type partials is array(0 to (width-1)/4) of pair;
  signal previous:partials;
  signal horizontal:pair;
  signal x:natural range 0 to width-1:=0;
  signal y:natural range 0 to height-1:=0;
  signal valid:std_logic:='0';
  function merge(a,b:summary;n:positive) return summary is
  begin
    return (a.r+n*b.r,a.g+n*b.g,a.b+n*b.b,min_int(a.lo,b.lo),max_int(a.hi,b.hi));
  end;
  function sample(v:std_logic_vector(23 downto 0)) return summary is
    variable r,g,b,l:natural;
  begin
    r:=to_integer(unsigned(v(23 downto 16)));g:=to_integer(unsigned(v(15 downto 8)));
    b:=to_integer(unsigned(v(7 downto 0)));l:=(r+2*g+b+2)/4;
    return (r,g,b,l,l);
  end;
  function fields(a:summary) return std_logic_vector is
    variable r,g,b:natural;
  begin
    r:=(a.r+8)/16;g:=(a.g+8)/16;b:=(a.b+8)/16;
    return std_logic_vector(to_signed(a.hi-a.lo,9) & to_signed(g-b,9) &
                            to_signed(r-g,9) & to_signed((r+2*g+b+2)/4,9));
  end;
begin
  m_valid<=valid;
  s_ready<=(not valid or m_ready) and not rst;
  process(clk)
    variable horizontal_sum,total:pair;
    variable horizontal_count,vertical_count:positive range 1 to 4;
    variable v:std_logic_vector(23 downto 0);
  begin
    if rising_edge(clk) then
      if rst='1' then x<=0;y<=0;valid<='0';m_sof<='0';m_eol<='0';
      elsif valid='0' or m_ready='1' then
        valid<='0';
        if s_valid='1' then
          horizontal_count:=1;vertical_count:=1;
          if x=width-1 then horizontal_count:=4-x mod 4;end if;
          if y=height-1 then vertical_count:=4-y mod 4;end if;
          for i in 0 to 1 loop
            if i=0 then v:=s_src;else v:=s_base;end if;
            if x mod 4=0 then horizontal_sum(i):=empty;else horizontal_sum(i):=horizontal(i);end if;
            horizontal_sum(i):=merge(horizontal_sum(i),sample(v),horizontal_count);
          end loop;
          horizontal<=horizontal_sum;
          if x mod 4=3 or x=width-1 then
            if y mod 4=0 then total:=(others=>empty);else total:=previous(x/4);end if;
            for i in 0 to 1 loop total(i):=merge(total(i),horizontal_sum(i),vertical_count);end loop;
            if y mod 4=3 or y=height-1 then
              m_fields<=fields(total(1)) & fields(total(0));valid<='1';
              if x<4 and y<4 then m_sof<='1'; else m_sof<='0'; end if;
              if x=width-1 then m_eol<='1'; else m_eol<='0'; end if;
            else previous(x/4)<=total;end if;
          end if;
          if x=width-1 then
            x<=0;if y=height-1 then y<=0;else y<=y+1;end if;
          else x<=x+1;end if;
        end if;
      end if;
    end if;
  end process;
end;
