library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.rev3_math.all;
-- Input is a raster of eight-field tiles. Only 33 tile rows are retained.
-- Pauses tile input while emitting every descriptor in a completed center row.
entity descriptor_stream is
  generic(cols:positive:=512; rows:positive:=288);
  port(clk,rst:in std_logic;
       tile_valid:in std_logic;tile_ready:out std_logic;fields:in std_logic_vector(71 downto 0);
       feature_valid:out std_logic;feature_ready:in std_logic;feature_value:out signed(9 downto 0));
end;
architecture rtl of descriptor_stream is
  type ram_type is array(0 to 33*cols-1) of std_logic_vector(71 downto 0);
  signal ram:ram_type;
  attribute ram_style : string;
  attribute ram_style of ram : signal is "ultra";
  type phase is (collect,read_center,read_tap,send_fields);
  signal state:phase:=collect;
  signal gx,out_x:natural range 0 to cols-1:=0;
  signal gy,out_y:natural range 0 to rows-1:=0;
  signal tap:natural range 0 to 32:=0;
  signal channel:natural range 0 to 7:=0;
  signal center,neighbor:std_logic_vector(71 downto 0);
  type offsets is array(0 to 7) of integer;
  constant dx:offsets:=(-1,0,1,-1,1,-1,0,1);
  constant dy:offsets:=(-1,-1,-1,0,0,1,1,1);
  constant radius:offsets:=(1,3,8,16,0,0,0,0);
begin
  tile_ready<='1' when state=collect and rst='0' else '0';
  feature_valid<='1' when state=send_fields and rst='0' else '0';
  process(center, neighbor, tap, channel)
    variable c,n:signed(9 downto 0);
  begin
    c:=(others=>'0');n:=(others=>'0');
    for i in 0 to 7 loop
      if channel=i then
        c:=resize(signed(center(9*i+8 downto 9*i)),10);
        n:=resize(signed(neighbor(9*i+8 downto 9*i)),10);
      end if;
    end loop;
    if tap=0 then feature_value<=c;else feature_value<=n-c;end if;
  end process;
  process(clk)
    variable nx,ny,rad,direction:integer;
  begin
    if rising_edge(clk) then
      if rst='1' then state<=collect;gx<=0;gy<=0;out_x<=0;out_y<=0;tap<=0;channel<=0;
      else
        case state is
        when collect =>
          if tile_valid='1' then
            ram((gy mod 33)*cols+gx)<=fields;
            if gx=cols-1 then
              gx<=0;
              if gy=rows-1 or gy>=out_y+16 then state<=read_center;
              else gy<=gy+1;end if;
            else gx<=gx+1;end if;
          end if;
        when read_center =>
          center<=ram((out_y mod 33)*cols+out_x);
          state<=send_fields;
        when read_tap =>
          rad:=radius((tap-1)/8);direction:=(tap-1) mod 8;
          nx:=max_int(0,min_int(cols-1,out_x+dx(direction)*rad));
          ny:=max_int(0,min_int(rows-1,out_y+dy(direction)*rad));
          neighbor<=ram((ny mod 33)*cols+nx);state<=send_fields;
        when send_fields =>
          if feature_ready='1' then
            if channel<7 then channel<=channel+1;
            else
              channel<=0;
              if tap<32 then tap<=tap+1;state<=read_tap;
              else
                tap<=0;
                if out_x<cols-1 then out_x<=out_x+1;state<=read_center;
                else
                  out_x<=0;
                  if out_y=rows-1 then out_y<=0;gy<=0;state<=collect;
                  elsif gy=rows-1 then out_y<=out_y+1;state<=read_center;
                  else out_y<=out_y+1;gy<=gy+1;state<=collect;end if;
                end if;
              end if;
            end if;
          end if;
        end case;
      end if;
    end if;
  end process;
end;
