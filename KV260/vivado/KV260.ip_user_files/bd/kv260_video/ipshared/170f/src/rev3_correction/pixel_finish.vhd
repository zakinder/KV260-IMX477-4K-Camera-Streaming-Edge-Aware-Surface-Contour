library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.rev3_math.all;
use work.swatch_constants.all;

entity pixel_finish is
  port (clk, rst : in std_logic;
    s_valid : in std_logic; s_ready : out std_logic;
    s_sof, s_eol : in std_logic;
    s_ul, s_ur, s_ll, s_lr, s_src, s_base : in std_logic_vector(23 downto 0);
    s_fx, s_fy : in unsigned(2 downto 0);
    m_valid : out std_logic; m_ready : in std_logic;
    m_sof, m_eol : out std_logic; m_rgb : out std_logic_vector(29 downto 0));
end;

architecture rtl of pixel_finish is
  type channels is array(0 to 2) of integer range 0 to 255;
  type wide is array(0 to 2) of integer range 0 to 2040;
  type channel_pipe is array(natural range <>) of channels;
  signal source_pipe:channel_pipe(0 to 5);
  signal base_pipe:channel_pipe(0 to 1);
  signal color_pipe:channel_pipe(1 to 6);
  signal vertical_fraction:natural range 0 to 7;
  signal mid_index,low_index2,low_index3:natural range 0 to 63;
  signal upper,lower : wide;
  signal page_no : integer range 0 to block_id'length/64-1;
  signal block_no : integer range 0 to entry'length/64-1;
  signal code : integer range 0 to 256;
  signal output_word : std_logic_vector(29 downto 0);
  signal valid,sof,eol : std_logic_vector(7 downto 0) := (others=>'0');
  signal advance : std_logic;
  function rgb(v:std_logic_vector(23 downto 0)) return channels is
  begin
    return (to_integer(unsigned(v(23 downto 16))),to_integer(unsigned(v(15 downto 8))),to_integer(unsigned(v(7 downto 0))));
  end;
  function bound(v,lo,hi:integer) return integer is
  begin if v<lo then return lo; elsif v>hi then return hi; else return v; end if; end;
  function dominant(a:channels) return natural is
    variable best:natural:=0;
  begin for c in 1 to 2 loop if a(c)>a(best) then best:=c; end if; end loop; return best; end;
  function smallest(a:channels) return integer is
  begin return min_int(a(0),min_int(a(1),a(2))); end;
  function guard(src,base,col:channels) return channels is
    variable result:channels;
    variable top:integer:=dominant(src);
    variable mix:boolean:=src(top)-smallest(src)>52 and dominant(base)=top and dominant(col)/=top;
  begin
    for c in 0 to 2 loop
      result(c):=base(c)+bound(col(c)-base(c),-70,70);
      if mix then result(c):=(3*base(c)+result(c)+2)/4; end if;
    end loop;
    return result;
  end;
  function protect(src,col:channels) return channels is
    type signed_rgb is array(0 to 2) of integer range -512 to 767;
    variable outc:signed_rgb:=(col(0),col(1),col(2));
    variable other,threshold1,threshold2,support,gap,delta:integer;
  begin
    for dom in 1 to 2 loop
      if dom=1 then other:=2; threshold1:=25;threshold2:=20;
      else other:=1;threshold1:=35;threshold2:=12;end if;
      support:=bound(min_int(src(dom)-src(0)-threshold1+8,src(dom)-src(other)-threshold2+8),0,8);
      gap:=max_int(0,max_int(outc(0),outc(other))+2-outc(dom));
      delta:=(gap*support+4)/8;
      outc(dom):=outc(dom)+(delta+1)/2;
      outc(0):=outc(0)-delta/2;
      outc(other):=outc(other)-delta/2;
    end loop;
    return (bound(outc(0),0,255),bound(outc(1),0,255),bound(outc(2),0,255));
  end;
begin
  advance<=m_ready or not valid(7);
  s_ready<=advance and not rst;
  m_valid<=valid(7);m_sof<=sof(7);m_eol<=eol(7);m_rgb<=output_word;
  process(clk)
    variable ul,ur,ll,lr,col,finished:channels;
    variable fx,fy:integer range 0 to 7;
    variable v:unsigned(7 downto 0);
  begin
    if rising_edge(clk) then
      if rst='1' then valid<=(others=>'0');sof<=(others=>'0');eol<=(others=>'0');
      elsif advance='1' then
        valid<=valid(6 downto 0)&s_valid;sof<=sof(6 downto 0)&s_sof;eol<=eol(6 downto 0)&s_eol;
        if s_valid='1' then
          ul:=rgb(s_ul);ur:=rgb(s_ur);ll:=rgb(s_ll);lr:=rgb(s_lr);fx:=to_integer(s_fx);
          for c in 0 to 2 loop
            upper(c)<=(8-fx)*ul(c)+fx*ur(c);lower(c)<=(8-fx)*ll(c)+fx*lr(c);
          end loop;
          source_pipe(0)<=rgb(s_src);base_pipe(0)<=rgb(s_base);vertical_fraction<=to_integer(s_fy);
        end if;
        if valid(0)='1' then
          fy:=vertical_fraction;
          for c in 0 to 2 loop color_pipe(1)(c)<=((8-fy)*upper(c)+fy*lower(c)+32)/64;end loop;
          source_pipe(1)<=source_pipe(0);base_pipe(1)<=base_pipe(0);
        end if;
        if valid(1)='1' then
          col:=guard(source_pipe(1),base_pipe(1),color_pipe(1));
          color_pipe(2)<=col;source_pipe(2)<=source_pipe(1);
          page_no<=page((col(0)/16)*256+(col(1)/16)*16+col(2)/16);
          mid_index<=(col(0)/4 mod 4)*16+(col(1)/4 mod 4)*4+col(2)/4 mod 4;
          low_index2<=(col(0) mod 4)*16+(col(1) mod 4)*4+col(2) mod 4;
        end if;
        if valid(2)='1' then block_no<=block_id(page_no*64+mid_index);color_pipe(3)<=color_pipe(2);source_pipe(3)<=source_pipe(2);low_index3<=low_index2;end if;
        if valid(3)='1' then code<=entry(block_no*64+low_index3);color_pipe(4)<=color_pipe(3);source_pipe(4)<=source_pipe(3);end if;
        if valid(4)='1' then
          source_pipe(5)<=source_pipe(4);
          if code=0 then color_pipe(5)<=color_pipe(4);
          else for c in 0 to 2 loop color_pipe(5)(c)<=palette((code-1)*3+c);end loop;end if;
        end if;
        if valid(5)='1' then color_pipe(6)<=protect(source_pipe(5),color_pipe(5));end if;
        if valid(6)='1' then
          finished:=color_pipe(6);
          for c in 0 to 2 loop
            v:=to_unsigned(finished(c),8);
            output_word(29-c*10 downto 20-c*10)<=std_logic_vector(v & v(7 downto 6));
          end loop;
        end if;
      end if;
    end if;
  end process;
end;
