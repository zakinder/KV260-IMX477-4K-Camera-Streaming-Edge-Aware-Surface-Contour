-- Simulation-only architecture for whole-frame numerical regression. It collapses
-- the serial MAC cycles into integer loops; the DUT's other stages remain clocked.
-- Compile in a separate simulation library from the cycle-accurate regression.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.anchor_constants.all;

architecture batch_sim of anchor_predictor is
  function unpack(table_in:weights12) return ints is
    variable table_out:ints(table_in'range);
  begin
    for i in table_in'range loop table_out(i):=to_integer(table_in(i));end loop;
    return table_out;
  end;
  constant w0:ints(k_w0'range):=unpack(k_w0);
  constant w1:ints(k_w1'range):=unpack(k_w1);
  constant w2:ints(k_w2'range):=unpack(k_w2);
  function limit(x,lo,hi:integer) return integer is
  begin return maximum(lo,minimum(hi,x));end;
  function rounded(x:integer;shift:natural) return integer is
    constant scale:positive:=2**shift;
    variable v:integer:=x+scale/2;
  begin
    if v<0 then return -((-v+scale-1)/scale);end if;
    return v/scale;
  end;
  function dense(x,w,b:ints;shift:natural;lo,hi:integer) return ints is
    variable y:ints(b'range):=b;
  begin
    for k in x'range loop
      for j in b'range loop
        y(j):=y(j)+x(k)*w(k*b'length+j);
      end loop;
    end loop;
    for j in b'range loop y(j):=limit(rounded(y(j),shift),lo,hi);end loop;
    return y;
  end;
  signal valid:std_logic:='0';
begin
  feature_ready<=not valid and not rst;
  result_valid<=valid and not rst;
  process(clk)
    variable tap:natural range 0 to 263:=0;
    variable x:ints(0 to 263);
    variable h1:ints(0 to 159);
    variable h2:ints(0 to 127);
    variable output_values:ints(0 to 74);
    variable first,second,mix,shade,color:integer;
  begin
    if rising_edge(clk) then
      if rst='1' then valid<='0';tap:=0;
      elsif valid='1' then
        if result_ready='1' then valid<='0';end if;
      elsif feature_valid='1' then
        x(tap):=limit(rounded((to_integer(feature_value)-k_center(tap))*k_gain(tap),7),-1024,1024);
        if tap<263 then tap:=tap+1;
        else
          tap:=0;
          h1:=dense(x,w0,k_b0,10,0,1536);
          h2:=dense(h1,w1,k_b1,10,0,1536);
          output_values:=dense(h2,w2,k_b2,13,-4096,4095);
          first:=0;second:=1;
          if output_values(second)>output_values(first) then first:=1;second:=0;end if;
          for j in 2 to 71 loop
            if output_values(j)>output_values(first) then second:=first;first:=j;
            elsif output_values(j)>output_values(second) then second:=j;end if;
          end loop;
          mix:=limit(8-2*(output_values(first)-output_values(second)),0,8);
          for c in 0 to 2 loop
            shade:=((16-mix)*k_palette(3*first+c)+mix*k_palette(3*second+c)+8)/16;
            color:=(5*shade+3*limit(output_values(72+c)+128,0,255)+4)/8;
            result_rgb(23-8*c downto 16-8*c)<=std_logic_vector(to_unsigned(color,8));
          end loop;
          valid<='1';
        end if;
      end if;
    end if;
  end process;
end architecture;
