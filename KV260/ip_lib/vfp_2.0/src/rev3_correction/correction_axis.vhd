library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.rev3_math.all;
-- Revision 3 correction following the baseline filter. Both input colors
-- belong to the same pixel. Geometry is fixed between resets.
entity correction_axis is
  generic(width:positive:=2048;height:positive:=1152);
  port(clk,rst:in std_logic;s_valid:in std_logic;s_ready:out std_logic;
       s_camera:in std_logic_vector(29 downto 0);s_baseline:in std_logic_vector(23 downto 0);
       m_valid:out std_logic;m_ready:in std_logic;
       m_sof,m_eol:out std_logic;m_rgb:out std_logic_vector(29 downto 0));
end;
architecture rtl of correction_axis is
  constant cols:positive:=(width+3)/4;
  constant rows:positive:=(height+3)/4;
  constant depth:positive:=min_int(height,76)*width;
  subtype rgb is std_logic_vector(23 downto 0);
  type fifo_type is array(0 to depth-1) of std_logic_vector(47 downto 0);
  type grid_type is array(0 to 2*cols-1) of rgb;
  signal fifo:fifo_type;
  attribute ram_style : string;
  attribute ram_style of fifo : signal is "ultra";
  signal grid:grid_type;
  signal wr,rd:natural range 0 to depth-1:=0;
  signal used:natural range 0 to depth:=0;
  signal input_count:natural range 0 to width*height:=0;
  signal ax:natural range 0 to cols-1:=0;
  signal ay:natural range 0 to rows-1:=0;
  signal x:natural range 0 to width-1:=0;
  signal y:natural range 0 to height-1:=0;
  signal render:std_logic:='0';
  signal tile_input_valid:std_logic;
  signal camera,anchor:rgb;
  signal fields:std_logic_vector(71 downto 0);
  signal feature:signed(9 downto 0);
  signal enable_input,tiles_in,tiles_valid,tiles_ready,feat_valid,feat_ready:std_logic;
  signal anchor_valid,anchor_ready,load,issue,pipe_ready:std_logic;
  signal q_valid,q_sof,q_eol:std_logic:='0';
  signal ul,ur,ll,lr,src,base:rgb;
  signal fx,fy:unsigned(2 downto 0);
  function next_index(i,limit:natural) return natural is
  begin if i+1=limit then return 0;else return i+1;end if;end;
begin
  camera<=s_camera(29 downto 22)&s_camera(19 downto 12)&s_camera(9 downto 2);
  enable_input<='1' when used<depth and input_count<width*height and rst='0' else '0';
  s_ready<=enable_input and tiles_in;
  load<=s_valid and enable_input and tiles_in;
  tile_input_valid<=s_valid and enable_input;
  tiles:entity work.tile_features generic map(width,height)
    port map(clk,rst,tile_input_valid,tiles_in,camera,s_baseline,tiles_valid,tiles_ready,fields,open,open);
  desc:entity work.descriptor_stream generic map(cols,rows)
    port map(clk,rst,tiles_valid,tiles_ready,fields,feat_valid,feat_ready,feature);
  predict:entity work.anchor_predictor
    port map(clk,rst,feat_valid,feat_ready,feature,anchor_valid,anchor_ready,anchor);
  anchor_ready<=not render and not rst;
  issue<=render and (not q_valid or pipe_ready) when used>0 else '0';
  finish:entity work.pixel_finish
    port map(clk,rst,q_valid,pipe_ready,q_sof,q_eol,ul,ur,ll,lr,src,base,fx,fy,m_valid,m_ready,m_sof,m_eol,m_rgb);
  process(clk)
    variable lx,rx,top,bot,delta_y,coarse:integer;
  begin
    if rising_edge(clk) then
      if rst='1' then
        wr<=0;rd<=0;used<=0;input_count<=0;ax<=0;ay<=0;x<=0;y<=0;render<='0';q_valid<='0';
      else
        if load='1' then
          fifo(wr)<=camera & s_baseline;wr<=next_index(wr,depth);input_count<=input_count+1;
        end if;
        if load='1' and issue='0' then used<=used+1;
        elsif load='0' and issue='1' then used<=used-1;end if;
        if anchor_valid='1' and anchor_ready='1' then
          grid((ay mod 2)*cols+ax)<=anchor;
          if ax=cols-1 then ax<=0;render<='1';else ax<=ax+1;end if;
        end if;
        if pipe_ready='1' then q_valid<='0';end if;
        if issue='1' then
          coarse:=x/4;
          if x mod 4<2 then coarse:=coarse-1;end if;
          lx:=max_int(0,coarse);rx:=min_int(cols-1,coarse+1);
          fx<=to_unsigned((2*x-3) mod 8,3);
          bot:=ay;top:=max_int(0,ay-1);
          delta_y:=2*y-(8*top+3);
          if ay=0 or delta_y>=8 then top:=bot;fy<=(others=>'0');
          else fy<=to_unsigned(max_int(0,delta_y),3);end if;
          ul<=grid((top mod 2)*cols+lx);ur<=grid((top mod 2)*cols+rx);
          ll<=grid((bot mod 2)*cols+lx);lr<=grid((bot mod 2)*cols+rx);
          src<=fifo(rd)(47 downto 24);base<=fifo(rd)(23 downto 0);
          rd<=next_index(rd,depth);q_valid<='1';
          if x=0 and y=0 then q_sof<='1'; else q_sof<='0'; end if;
          if x=width-1 then q_eol<='1'; else q_eol<='0'; end if;
          if x=width-1 then
            x<=0;
            if y=height-1 then y<=0;ay<=0;input_count<=0;render<='0';
            else
              y<=y+1;
              if ay<rows-1 and y+1>=4*ay+2 then ay<=ay+1;render<='0';end if;
            end if;
          else x<=x+1;end if;
        end if;
      end if;
    end if;
  end process;
end;
